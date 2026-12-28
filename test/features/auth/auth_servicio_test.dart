import 'dart:async';
import 'dart:io';

import 'package:dentapp_mobile/core/config/env.dart';
import 'package:dentapp_mobile/core/network/api_client.dart';
import 'package:dentapp_mobile/core/network/api_error.dart';
import 'package:dentapp_mobile/core/storage/primera_ejecucion.dart';
import 'package:dentapp_mobile/features/auth/auth_controller.dart';
import 'package:dentapp_mobile/features/auth/auth_providers.dart';
import 'package:dentapp_mobile/features/auth/data/token_store.dart';
import 'package:dentapp_mobile/features/auth/domain/modelos.dart';
import 'package:dentapp_mobile/features/auth/domain/tope_sin_red.dart';
import 'package:dentapp_mobile/features/auth/mfa_flow.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/agenda_harness.dart' show esperarHasta;
import '../../support/fakes.dart';

void main() {
  pruebasGeneracionBaja();
  late Entorno env;
  late ProviderContainer c;

  setUp(() {
    env = Entorno();
    c = env.contenedor();
    addTearDown(c.dispose);
  });

  group('ApiFallo', () {
    DioException resp(int status, [Object? data]) => DioException(
          requestOptions: RequestOptions(path: '/x'),
          response: Response(
              requestOptions: RequestOptions(path: '/x'),
              statusCode: status,
              data: data),
        );

    test('clasifica por código y por estado', () {
      expect(
          ApiFallo.desde(resp(401, errorJson(401, 'CREDENCIALES_INVALIDAS')))
              .tipo,
          FalloTipo.credencialesInvalidas);
      expect(
          ApiFallo.desde(resp(401, errorJson(401, 'MFA_TOKEN_INVALIDO'))).tipo,
          FalloTipo.mfaTokenInvalido);
      expect(ApiFallo.desde(resp(429)).tipo,
          FalloTipo.demasiadosIntentos); // sin código propio
      expect(
          ApiFallo.desde(resp(429, errorJson(429, 'DEMASIADOS_INTENTOS'))).tipo,
          FalloTipo.demasiadosIntentos);
      expect(ApiFallo.desde(resp(503)).tipo, FalloTipo.servidor);
      expect(
          ApiFallo.desde(
                  DioException(requestOptions: RequestOptions(path: '/x')))
              .tipo,
          FalloTipo.sinRed);
    });
  });

  group('dispositivoId', () {
    test('se genera una vez, es UUID v4 y se reutiliza', () async {
      final store = c.read(tokenStoreProvider);
      final a = await store.dispositivoId();
      final b = await store.dispositivoId();
      expect(a, b);
      expect(
          a,
          matches(RegExp(
              r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
    });
  });

  group('login en dos pasos', () {
    test('login + verificación MFA deja la sesión guardada', () async {
      env.adapter.rutas['POST /auth/login'] =
          (_) => json(200, {'mfaToken': 'mfa-1', 'siguientePaso': 'VERIFICAR'});
      env.adapter.rutas['POST /auth/mfa/verificacion'] =
          (_) => json(200, sesionJson());

      final flujo = c.read(mfaFlowProvider.notifier);
      await flujo.iniciarSesion('  ANA@Clinica.GT ', 'secreta-123');

      final login = env.adapter.peticiones.single;
      expect(login.data['cliente'], 'MOVIL');
      expect(login.data['correo'], 'ana@clinica.gt');
      expect(login.data['dispositivoId'], isNotEmpty);
      expect(c.read(mfaFlowProvider).puedeVerificar, isTrue);
      expect(c.read(authControllerProvider).autenticada, isFalse);

      await flujo.verificar(codigo: '123456');
      final ver = env.adapter.peticiones.last;
      expect(ver.data, {'mfaToken': 'mfa-1', 'codigo': '123456'});

      expect(c.read(authControllerProvider).autenticada, isTrue);
      expect(env.almacen.datos['refresh_token'], 'refresh-1');
      expect(env.almacen.datos['access_token'], 'access-1');
      expect(
          c.read(mfaFlowProvider).mfaToken, isNull); // el mfaToken no sobrevive
    });

    test('verificación con código de recuperación envía solo ese campo',
        () async {
      env.adapter.rutas['POST /auth/login'] =
          (_) => json(200, {'mfaToken': 'mfa-1', 'siguientePaso': 'VERIFICAR'});
      env.adapter.rutas['POST /auth/mfa/verificacion'] =
          (_) => json(200, sesionJson());
      final flujo = c.read(mfaFlowProvider.notifier);
      await flujo.iniciarSesion('ana@clinica.gt', 'x');
      await flujo.verificar(codigoRecuperacion: '7K2M-9QXD-4PTR-8VWB');
      expect(env.adapter.peticiones.last.data,
          {'mfaToken': 'mfa-1', 'codigoRecuperacion': '7K2M-9QXD-4PTR-8VWB'});
    });

    test('primer ingreso: la sesión solo se guarda al confirmar los códigos',
        () async {
      env.adapter.rutas['POST /auth/login'] = (_) =>
          json(200, {'mfaToken': 'mfa-1', 'siguientePaso': 'CONFIGURAR'});
      env.adapter.rutas['POST /auth/mfa/activacion'] = (_) => json(200, {
            ...sesionJson(),
            'codigosRecuperacion':
                List.generate(10, (i) => 'AAAA-BBBB-CCCC-000$i')
          });

      final flujo = c.read(mfaFlowProvider.notifier);
      await flujo.iniciarSesion('ana@clinica.gt', 'x');
      expect(c.read(mfaFlowProvider).paso, PasoMfa.configurar);

      await flujo.activar('123456');
      expect(c.read(mfaFlowProvider).activacion!.codigosRecuperacion,
          hasLength(10));
      expect(c.read(authControllerProvider).autenticada, isFalse);
      expect(env.almacen.datos.containsKey('refresh_token'), isFalse);

      await flujo.confirmarCodigos();
      expect(c.read(authControllerProvider).autenticada, isTrue);
      expect(env.almacen.datos['refresh_token'], 'refresh-1');
      expect(c.read(mfaFlowProvider).activacion, isNull);
    });

    test('credenciales inválidas llegan como ApiFallo', () async {
      env.adapter.rutas['POST /auth/login'] =
          (_) => json(401, errorJson(401, 'CREDENCIALES_INVALIDAS'));
      expect(
        () => c.read(mfaFlowProvider.notifier).iniciarSesion('a@b.co', 'mala'),
        throwsA(isA<ApiFallo>()
            .having((f) => f.tipo, 'tipo', FalloTipo.credencialesInvalidas)),
      );
    });
  });

  group('refresh single-flight', () {
    void preparar({required Future<ResponseBody> Function() refresh}) {
      env.sesionGuardada();
      env.adapter.rutas['GET /auth/sesiones'] = (o) {
        if (o.headers['Authorization'] == 'Bearer nuevo') {
          return json(200, <dynamic>[]);
        }
        return json(401, errorJson(401, 'SESION_INVALIDA'));
      };
      env.adapter.rutas['POST /auth/refresh'] = (_) => refresh();
    }

    test('tres llamadas simultáneas con SESION_INVALIDA hacen un solo refresh',
        () async {
      preparar(refresh: () async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        return json(200, sesionJson(access: 'nuevo', refresh: 'refresh-nuevo'));
      });
      final repo = c.read(authRepositoryProvider);
      final r = await Future.wait<List<SesionInfo>>([
        repo.listarSesiones(),
        repo.listarSesiones(),
        repo.listarSesiones()
      ]);

      expect(r, everyElement(isEmpty));
      expect(env.adapter.contar('POST /auth/refresh'), 1);
      // El refresh enviado es el guardado, y el nuevo queda persistido.
      final refresh =
          env.adapter.peticiones.firstWhere((p) => p.path == '/auth/refresh');
      expect(refresh.data, {'refreshToken': 'refresh-viejo'});
      expect(env.almacen.datos['refresh_token'], 'refresh-nuevo');
      // Cada petición original se reintenta una sola vez (3 + 3).
      expect(env.adapter.contar('GET /auth/sesiones'), 6);
    });

    test(
        'no reintenta en bucle si el reintento vuelve a fallar con SESION_INVALIDA',
        () async {
      env.sesionGuardada();
      env.adapter.rutas['GET /auth/sesiones'] =
          (_) => json(401, errorJson(401, 'SESION_INVALIDA'));
      env.adapter.rutas['POST /auth/refresh'] =
          (_) async => json(200, sesionJson(access: 'nuevo'));
      await expectLater(
        c.read(authRepositoryProvider).listarSesiones(),
        throwsA(isA<ApiFallo>()
            .having((f) => f.tipo, 'tipo', FalloTipo.sesionInvalida)),
      );
      expect(env.adapter.contar('POST /auth/refresh'), 1);
      expect(env.adapter.contar('GET /auth/sesiones'), 2);
    });

    test('un 401 PASSWORD_ACTUAL_INCORRECTA NO dispara refresh', () async {
      env.sesionGuardada();
      env.adapter.rutas['POST /auth/password'] =
          (_) => json(401, errorJson(401, 'PASSWORD_ACTUAL_INCORRECTA'));
      await expectLater(
        c.read(authRepositoryProvider).cambiarPassword(actual: 'a', nueva: 'b'),
        throwsA(isA<ApiFallo>()
            .having((f) => f.tipo, 'tipo', FalloTipo.passwordActualIncorrecta)),
      );
      expect(env.adapter.contar('POST /auth/refresh'), 0);
    });

    test(
        'refresh reutilizado (SESION_INVALIDA) cierra la sesión sin borrar datos locales (UX-3)',
        () async {
      preparar(
          refresh: () async => sinRed(RequestOptions(path: '/auth/refresh')));
      await c
          .read(authControllerProvider.notifier)
          .iniciar(); // queda autenticada sin conexión
      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(401, errorJson(401, 'SESION_INVALIDA'));
      await expectLater(c.read(authRepositoryProvider).listarSesiones(),
          throwsA(isA<ApiFallo>()));

      expect(c.read(authControllerProvider).estado, EstadoSesion.sinSesion);
      expect(c.read(avisoLoginProvider), AvisoLogin.sesionExpirada);
      expect(env.almacen.datos.containsKey('refresh_token'), isFalse);
      expect(env.almacen.datos.containsKey('access_token'), isFalse);
      expect(env.datos.borrados, 0); // los datos locales se conservan
      expect(env.almacen.datos['dueno_datos_id'], 'u1');
    });

    test('sin red o 5xx al renovar NO es sesión inválida: no cierra sesión',
        () async {
      preparar(
          refresh: () async => sinRed(RequestOptions(path: '/auth/refresh')));
      c.read(authControllerProvider);
      await expectLater(
        c.read(authRepositoryProvider).listarSesiones(),
        throwsA(
            isA<ApiFallo>().having((f) => f.tipo, 'tipo', FalloTipo.sinRed)),
      );
      expect(env.almacen.datos['refresh_token'], 'refresh-viejo');

      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(503, {'statusCode': 503});
      await expectLater(
        c.read(authRepositoryProvider).listarSesiones(),
        throwsA(
            isA<ApiFallo>().having((f) => f.tipo, 'tipo', FalloTipo.servidor)),
      );
      expect(env.almacen.datos['refresh_token'], 'refresh-viejo');
    });
  });

  group('arranque (UX-2)', () {
    test('sin tokens va a login', () async {
      await c.read(authControllerProvider.notifier).iniciar();
      expect(c.read(authControllerProvider).estado, EstadoSesion.sinSesion);
    });

    test('con sesión guardada y sin red abre la agenda local, no login',
        () async {
      env.sesionGuardada();
      env.adapter.rutas['POST /auth/refresh'] = (o) => sinRed(o);
      await c.read(authControllerProvider.notifier).iniciar();
      final s = c.read(authControllerProvider);
      expect(s.autenticada, isTrue);
      expect(s.sinConexion, isTrue);
      expect(env.almacen.datos['refresh_token'], 'refresh-viejo');
    });

    test(
        'con sesión guardada y SESION_INVALIDA va a login y conserva los datos locales',
        () async {
      env.sesionGuardada();
      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(401, errorJson(401, 'SESION_INVALIDA'));
      await c.read(authControllerProvider.notifier).iniciar();
      expect(c.read(authControllerProvider).estado, EstadoSesion.sinSesion);
      expect(c.read(avisoLoginProvider), AvisoLogin.sesionExpirada);
      expect(env.datos.borrados, 0);
    });

    test('con sesión guardada y red: renueva y guarda el refresh nuevo',
        () async {
      env.sesionGuardada();
      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(200, sesionJson(access: 'a2', refresh: 'r2'));
      await c.read(authControllerProvider.notifier).iniciar();
      expect(c.read(authControllerProvider).sinConexion, isFalse);
      expect(env.almacen.datos['refresh_token'], 'r2');
    });
  });

  group('otra persona en el teléfono (UX-3)', () {
    test('si entra una persona distinta se borran los datos locales y se avisa',
        () async {
      env.almacen.datos['dueno_datos_id'] = 'otra-persona';
      await c
          .read(authControllerProvider.notifier)
          .establecerSesion(SesionIniciada.fromJson(sesionJson(id: 'u1')));
      expect(env.datos.borrados, 1);
      expect(c.read(avisoLoginProvider), AvisoLogin.datosAnterioresBorrados);
      expect(env.almacen.datos['dueno_datos_id'], 'u1');
    });

    test('la misma persona conserva sus datos', () async {
      env.almacen.datos['dueno_datos_id'] = 'u1';
      await c
          .read(authControllerProvider.notifier)
          .establecerSesion(SesionIniciada.fromJson(sesionJson(id: 'u1')));
      expect(env.datos.borrados, 0);
      expect(c.read(avisoLoginProvider), isNull);
    });
  });

  group('cerrar sesión', () {
    ResponseBody logoutConToken(RequestOptions o,
            {String bueno = 'Bearer viejo'}) =>
        o.headers['Authorization'] == bueno
            ? sinCuerpo(204)
            : json(401, errorJson(401, 'SESION_INVALIDA'));

    void quedoCerrada() {
      expect(env.datos.borrados, 1);
      expect(env.almacen.datos.containsKey('refresh_token'), isFalse);
      expect(env.almacen.datos.containsKey('access_token'), isFalse);
      expect(env.almacen.datos.containsKey('dueno_datos_id'), isFalse);
      expect(c.read(authControllerProvider).estado, EstadoSesion.sinSesion);
    }

    test('con red: revoca en el servidor, borra tokens y datos locales',
        () async {
      env.sesionGuardada();
      env.adapter.rutas['POST /auth/logout'] = (_) => sinCuerpo(204);
      expect(
          await c.read(authControllerProvider.notifier).cerrarSesion(), isTrue);
      expect(env.adapter.contar('POST /auth/logout'), 1);
      quedoCerrada();
      expect(c.read(avisoLoginProvider), AvisoLogin.cerroSesion);
    });

    test(
        'B1: access vencido -> 401, refresh y logout reintentado (2 logout, 1 refresh)',
        () async {
      env.sesionGuardada();
      env.adapter.rutas['POST /auth/logout'] =
          (o) => logoutConToken(o, bueno: 'Bearer nuevo');
      env.adapter.rutas['POST /auth/refresh'] = (_) =>
          json(200, sesionJson(access: 'nuevo', refresh: 'refresh-nuevo'));
      expect(
          await c.read(authControllerProvider.notifier).cerrarSesion(), isTrue);
      expect(env.adapter.contar('POST /auth/logout'), 2);
      expect(env.adapter.contar('POST /auth/refresh'), 1);
      quedoCerrada();
      expect(c.read(avisoLoginProvider), AvisoLogin.cerroSesion);
    });

    test(
        'B1: si el refresh responde SESION_INVALIDA el servidor ya no tiene la sesión: cierre local',
        () async {
      env.sesionGuardada();
      env.adapter.rutas['POST /auth/logout'] =
          (o) => logoutConToken(o, bueno: 'Bearer nuevo');
      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(401, errorJson(401, 'SESION_INVALIDA'));
      await c.read(authControllerProvider.notifier).cerrarSesion();
      expect(env.adapter.contar('POST /auth/refresh'), 1);
      quedoCerrada();
      // No se confunde con "tu sesión terminó por inactividad".
      expect(c.read(avisoLoginProvider), AvisoLogin.cerroSesion);
    });

    for (final caso in <String, Manejador>{
      'sin red': (o) => sinRed(o),
      '5xx': (_) => json(503, {'statusCode': 503}),
      'timeout': (o) => throw DioException(
          requestOptions: o, type: DioExceptionType.receiveTimeout),
    }.entries) {
      test('B1: ${caso.key} al cerrar -> cierre local con aviso "solo aquí"',
          () async {
        env.sesionGuardada();
        env.adapter.rutas['POST /auth/logout'] = caso.value;
        expect(await c.read(authControllerProvider.notifier).cerrarSesion(),
            isFalse);
        quedoCerrada();
        expect(c.read(avisoLoginProvider), AvisoLogin.cerroSesionSoloAqui);
      });
    }

    test(
        'B1: 401 y luego sin red al renovar -> cierre local con aviso "solo aquí"',
        () async {
      env.sesionGuardada();
      env.adapter.rutas['POST /auth/logout'] =
          (o) => logoutConToken(o, bueno: 'Bearer nuevo');
      env.adapter.rutas['POST /auth/refresh'] = (o) => sinRed(o);
      expect(await c.read(authControllerProvider.notifier).cerrarSesion(),
          isFalse);
      quedoCerrada();
      expect(c.read(avisoLoginProvider), AvisoLogin.cerroSesionSoloAqui);
    });

    test('M3: si falla el borrado de datos, igual pasa a sinSesion con aviso',
        () async {
      env.sesionGuardada();
      env.datos.falla = true;
      env.adapter.rutas['POST /auth/logout'] = (_) => sinCuerpo(204);
      await c.read(authControllerProvider.notifier).cerrarSesion();
      expect(c.read(authControllerProvider).estado, EstadoSesion.sinSesion);
      expect(c.read(avisoLoginProvider), AvisoLogin.cerroSesion);
      expect(env.almacen.datos.containsKey('refresh_token'), isFalse);
    });

    test('I4: un refresh en curso que termina después del cierre se descarta',
        () async {
      env.sesionGuardada();
      env.adapter.rutas['POST /auth/refresh'] = (_) async {
        await Future<void>.delayed(const Duration(milliseconds: 80));
        return json(200, sesionJson(access: 'tarde', refresh: 'refresh-tarde'));
      };
      env.adapter.rutas['POST /auth/logout'] = (_) => sinCuerpo(204);
      final auth = c.read(authControllerProvider.notifier);
      final arranque = auth.iniciar(); // el refresh queda en vuelo
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await auth.cerrarSesion();
      await arranque;

      expect(c.read(authControllerProvider).estado, EstadoSesion.sinSesion);
      expect(c.read(avisoLoginProvider), AvisoLogin.cerroSesion);
      expect(env.almacen.datos.containsKey('refresh_token'), isFalse);
      expect(env.almacen.datos.containsKey('access_token'), isFalse);
    });

    test('conserva el dispositivoId tras cerrar sesión', () async {
      env.sesionGuardada();
      final id = await c.read(tokenStoreProvider).dispositivoId();
      env.adapter.rutas['POST /auth/logout'] = (_) => sinCuerpo(204);
      await c.read(authControllerProvider.notifier).cerrarSesion();
      expect(await TokenStore(env.almacen).dispositivoId(), id);
    });
  });

  group('I1: almacén seguro roto al arrancar', () {
    test('no se queda cargando: va a sinSesion', () async {
      env.almacen.leerFalla = true;
      await c.read(authControllerProvider.notifier).iniciar();
      expect(c.read(authControllerProvider).estado, EstadoSesion.sinSesion);
    });
  });

  group('I2: guardado de la rotación', () {
    test('se guarda primero el refresh, luego access y usuario', () async {
      await TokenStore(env.almacen)
          .guardarSesion(SesionIniciada.fromJson(sesionJson()));
      expect(env.almacen.escrituras, [
        'refresh_token',
        'access_token',
        'usuario',
        'ultima_renovacion',
        'ultimo_reloj_visto'
      ]);
    });

    test('el access en memoria no cambia si no se pudo persistir', () async {
      final store = TokenStore(env.almacen);
      await store
          .guardarSesion(SesionIniciada.fromJson(sesionJson(access: 'a1')));
      env.almacen.escriturasQueFallan = -1;
      await expectLater(
          store.guardarSesion(
              SesionIniciada.fromJson(sesionJson(access: 'a2', refresh: 'r2'))),
          throwsStateError);
      expect(await store.accessToken(), 'a1');
    });

    test('si el guardado falla una vez, se reintenta y la renovación sale bien',
        () async {
      env.sesionGuardada();
      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(200, sesionJson(access: 'a2', refresh: 'r2'));
      env.almacen.escriturasQueFallan = 1;
      final s = await c.read(sesionManagerProvider).renovar();
      expect(s.refreshToken, 'r2');
      expect(env.almacen.datos['refresh_token'], 'r2');
      expect(env.adapter.contar('POST /auth/refresh'), 1);
    });

    test('si el guardado falla siempre, error genérico y sin cerrar la sesión',
        () async {
      env.sesionGuardada();
      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(200, sesionJson(access: 'a2', refresh: 'r2'));
      env.almacen.escriturasQueFallan = -1;
      c.read(authControllerProvider);
      await expectLater(
        c.read(sesionManagerProvider).renovar(),
        throwsA(isA<ApiFallo>()
            .having((f) => f.tipo, 'tipo', FalloTipo.almacenamiento)),
      );
      expect(
          c.read(authControllerProvider).estado, isNot(EstadoSesion.sinSesion));
    });

    test('M-N3: un fallo al guardar no se presenta como "sin conexión"',
        () async {
      env.sesionGuardada();
      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(200, sesionJson(access: 'a2', refresh: 'r2'));
      final auth = c.read(authControllerProvider.notifier);
      await auth.iniciar(); // renueva bien
      env.almacen.escriturasQueFallan = -1;
      await auth.renovarEnSegundoPlano();
      expect(c.read(authControllerProvider).autenticada, isTrue);
      expect(c.read(authControllerProvider).sinConexion, isFalse);
    });
  });

  group('I3: 401 tardío', () {
    test('si el access ya cambió, reintenta con el actual sin renovar',
        () async {
      env.sesionGuardada();
      env.adapter.rutas['GET /auth/sesiones'] = (o) async {
        if (o.headers['Authorization'] == 'Bearer nuevo') {
          return json(200, <dynamic>[]);
        }
        await Future<void>.delayed(const Duration(milliseconds: 40));
        return json(401, errorJson(401, 'SESION_INVALIDA'));
      };
      final repo = c.read(authRepositoryProvider);
      final f = repo.listarSesiones(); // sale con "Bearer viejo"
      await esperarHasta(() =>
          env.adapter.contar('GET /auth/sesiones') >=
          1); // ya salió (no depende de la carga)
      // Mientras vuela, otra llamada ya renovó y guardó el access nuevo.
      await c.read(tokenStoreProvider).guardarSesion(
          SesionIniciada.fromJson(sesionJson(access: 'nuevo', refresh: 'r2')));
      expect(await f, isEmpty);
      expect(env.adapter.contar('POST /auth/refresh'), 0);
      expect(env.adapter.contar('GET /auth/sesiones'), 2);
    });
  });

  group('I5: renovación exitosa', () {
    test('apaga sinConexion y actualiza el usuario', () async {
      env.sesionGuardada();
      env.adapter.rutas['POST /auth/refresh'] = (o) => sinRed(o);
      final auth = c.read(authControllerProvider.notifier);
      await auth.iniciar();
      expect(c.read(authControllerProvider).sinConexion, isTrue);

      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(200, sesionJson(access: 'a2', refresh: 'r2'));
      await auth.renovarEnSegundoPlano();
      expect(c.read(authControllerProvider).sinConexion, isFalse);
      expect(c.read(authControllerProvider).usuario!.nombre, 'Ana Pérez');
    });

    test('una renovación hecha por el interceptor también apaga sinConexion',
        () async {
      env.sesionGuardada();
      env.adapter.rutas['POST /auth/refresh'] = (o) => sinRed(o);
      await c.read(authControllerProvider.notifier).iniciar();
      expect(c.read(authControllerProvider).sinConexion, isTrue);

      env.adapter.rutas['GET /auth/sesiones'] = (o) =>
          o.headers['Authorization'] == 'Bearer nuevo'
              ? json(200, <dynamic>[])
              : json(401, errorJson(401, 'SESION_INVALIDA'));
      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(200, sesionJson(access: 'nuevo', refresh: 'r2'));
      await c.read(authRepositoryProvider).listarSesiones();
      expect(c.read(authControllerProvider).sinConexion, isFalse);
    });
  });

  group('establecerSesion falla cerrado', () {
    test('seg-M3: sin dueño conocido y con datos locales, los borra', () async {
      env.datos.hay = true;
      await c
          .read(authControllerProvider.notifier)
          .establecerSesion(SesionIniciada.fromJson(sesionJson()));
      expect(env.datos.borrados, 1);
      expect(env.almacen.datos['dueno_datos_id'], 'u1');
      expect(c.read(authControllerProvider).autenticada, isTrue);
    });

    test('sin dueño y sin datos, no borra nada', () async {
      await c
          .read(authControllerProvider.notifier)
          .establecerSesion(SesionIniciada.fromJson(sesionJson()));
      expect(env.datos.borrados, 0);
    });

    test(
        'M2/M1: si no se pueden borrar los datos, no queda sesión abierta y sale error genérico',
        () async {
      env.almacen.datos['dueno_datos_id'] = 'otra';
      env.datos.falla = true;
      await expectLater(
        c
            .read(authControllerProvider.notifier)
            .establecerSesion(SesionIniciada.fromJson(sesionJson())),
        throwsA(isA<ApiFallo>()),
      );
      expect(c.read(authControllerProvider).autenticada, isFalse);
      expect(env.almacen.datos.containsKey('refresh_token'), isFalse);
    });
  });

  group('seg-B2: primera ejecución', () {
    test(
        'sin marcador y con tokens heredados (reinstalación iOS): borra la sesión y crea el marcador',
        () async {
      env.sesionGuardada();
      final dir = Directory.systemTemp.createTempSync('dentapp_pe');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = TokenStore(env.almacen);
      expect(await verificarPrimeraEjecucion(dir, store), isTrue);
      expect(env.almacen.datos.containsKey('refresh_token'), isFalse);
      expect(env.almacen.datos.containsKey('dueno_datos_id'), isFalse);
      expect(File('${dir.path}/.primera_ejecucion').existsSync(), isTrue);
    });

    test('con marcador no toca la sesión', () async {
      env.sesionGuardada();
      final dir = Directory.systemTemp.createTempSync('dentapp_pe');
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}/.primera_ejecucion').writeAsStringSync('1');
      expect(await verificarPrimeraEjecucion(dir, TokenStore(env.almacen)),
          isFalse);
      expect(env.almacen.datos['refresh_token'], 'refresh-viejo');
    });
  });

  group('tope de $maxDiasSinRed días sin red (UX-2)', () {
    void sinRedAlRenovar() =>
        env.adapter.rutas['POST /auth/refresh'] = (o) => sinRed(o);

    test('constante única: 2 días', () => expect(maxDiasSinRed, 2));

    test('vencidaSinRed: 48 h exactas dentro, ausente o en el futuro vencida',
        () {
      final ahora = DateTime.utc(2026, 12, 2, 12);
      expect(vencidaSinRed(ahora.subtract(const Duration(hours: 48)), ahora),
          isFalse);
      expect(
          vencidaSinRed(
              ahora.subtract(const Duration(hours: 48, minutes: 1)), ahora),
          isTrue);
      expect(vencidaSinRed(null, ahora), isTrue);
      expect(vencidaSinRed(ahora.add(const Duration(days: 3)), ahora), isTrue);
      expect(vencidaSinRed(ahora.add(const Duration(minutes: 2)), ahora),
          isFalse); // reloj ajustado
    });

    test('47 h sin red: abre la agenda local con aviso sin conexión', () async {
      env.sesionGuardada(hace: const Duration(hours: 47));
      sinRedAlRenovar();
      await c.read(authControllerProvider.notifier).iniciar();
      final s = c.read(authControllerProvider);
      expect(s.autenticada, isTrue);
      expect(s.sinConexion, isTrue);
    });

    test('49 h sin red: va a login con aviso y conserva los datos locales',
        () async {
      env.sesionGuardada(hace: const Duration(hours: 49));
      sinRedAlRenovar();
      await c.read(authControllerProvider.notifier).iniciar();
      expect(c.read(authControllerProvider).estado, EstadoSesion.sinSesion);
      expect(c.read(avisoLoginProvider), AvisoLogin.sinRedVencido);
      expect(env.datos.borrados, 0);
      expect(env.almacen.datos['dueno_datos_id'],
          'u1'); // misma persona conservará sus datos
      expect(env.almacen.datos.containsKey('refresh_token'), isFalse);
    });

    test('49 h pero con red: renueva y no obliga a entrar de nuevo', () async {
      env.sesionGuardada(hace: const Duration(hours: 49));
      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(200, sesionJson(access: 'a2', refresh: 'r2'));
      await c.read(authControllerProvider.notifier).iniciar();
      expect(c.read(authControllerProvider).autenticada, isTrue);
      expect(c.read(authControllerProvider).sinConexion, isFalse);
    });

    test('49 h con el servidor caído (5xx): también va a login', () async {
      env.sesionGuardada(hace: const Duration(hours: 49));
      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(503, {'statusCode': 503});
      await c.read(authControllerProvider.notifier).iniciar();
      expect(c.read(authControllerProvider).estado, EstadoSesion.sinSesion);
      expect(c.read(avisoLoginProvider), AvisoLogin.sinRedVencido);
    });

    test('fecha ausente: login (falla cerrado)', () async {
      env.sesionGuardada(hace: null);
      sinRedAlRenovar();
      await c.read(authControllerProvider.notifier).iniciar();
      expect(c.read(authControllerProvider).estado, EstadoSesion.sinSesion);
      expect(c.read(avisoLoginProvider), AvisoLogin.sinRedVencido);
    });

    test('fecha ilegible: login (falla cerrado)', () async {
      env.sesionGuardada(hace: null);
      env.almacen.datos['ultima_renovacion'] = 'no-es-una-fecha';
      sinRedAlRenovar();
      await c.read(authControllerProvider.notifier).iniciar();
      expect(c.read(authControllerProvider).estado, EstadoSesion.sinSesion);
    });

    test('una renovación exitosa actualiza la fecha', () async {
      env.sesionGuardada(hace: const Duration(hours: 30));
      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(200, sesionJson(access: 'a2', refresh: 'r2'));
      await c.read(authControllerProvider.notifier).iniciar();
      expect(
          DateTime.parse(env.almacen.datos['ultima_renovacion']!), env.ahora);
    });

    test('el login también guarda la fecha', () async {
      await c
          .read(authControllerProvider.notifier)
          .establecerSesion(SesionIniciada.fromJson(sesionJson()));
      expect(
          DateTime.parse(env.almacen.datos['ultima_renovacion']!), env.ahora);
    });

    test('la renovación del interceptor actualiza la fecha', () async {
      env.sesionGuardada(hace: const Duration(hours: 30));
      env.adapter.rutas['GET /auth/sesiones'] = (o) =>
          o.headers['Authorization'] == 'Bearer nuevo'
              ? json(200, <dynamic>[])
              : json(401, errorJson(401, 'SESION_INVALIDA'));
      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(200, sesionJson(access: 'nuevo', refresh: 'r2'));
      await c.read(authRepositoryProvider).listarSesiones();
      expect(
          DateTime.parse(env.almacen.datos['ultima_renovacion']!), env.ahora);
    });

    test(
        'volver a primer plano tras >48 h sin red: login con aviso y datos conservados',
        () async {
      env.sesionGuardada(hace: const Duration(hours: 1));
      sinRedAlRenovar();
      final auth = c.read(authControllerProvider.notifier);
      await auth.iniciar();
      expect(c.read(authControllerProvider).autenticada, isTrue);

      env.ahora = env.ahora.add(const Duration(hours: 49));
      await auth.renovarEnSegundoPlano();
      expect(c.read(authControllerProvider).estado, EstadoSesion.sinSesion);
      expect(c.read(avisoLoginProvider), AvisoLogin.sinRedVencido);
      expect(env.datos.borrados, 0);
    });

    test('volver a primer plano a las 47 h sigue en la agenda', () async {
      env.sesionGuardada(hace: const Duration(hours: 1));
      sinRedAlRenovar();
      final auth = c.read(authControllerProvider.notifier);
      await auth.iniciar();
      env.ahora = env.ahora.add(const Duration(hours: 46));
      await auth.renovarEnSegundoPlano();
      expect(c.read(authControllerProvider).autenticada, isTrue);
      expect(c.read(authControllerProvider).sinConexion, isTrue);
    });
  });

  group('I-1 reloj atrasado, M1 y migración', () {
    void sinRedAlRenovar() =>
        env.adapter.rutas['POST /auth/refresh'] = (o) => sinRed(o);

    test('iniciar registra el reloj visto y no lo hace retroceder', () async {
      env.sesionGuardada(hace: const Duration(hours: 1));
      sinRedAlRenovar();
      await c.read(authControllerProvider.notifier).iniciar();
      expect(
          DateTime.parse(env.almacen.datos['ultimo_reloj_visto']!), env.ahora);
    });

    test(
        'reloj atrás > 5 min en iniciar(): tope vencido aunque la fecha parezca reciente',
        () async {
      env.sesionGuardada(hace: const Duration(hours: 1));
      env.almacen.datos['ultimo_reloj_visto'] =
          env.ahora.add(const Duration(minutes: 6)).toIso8601String();
      sinRedAlRenovar();
      await c.read(authControllerProvider.notifier).iniciar();
      expect(c.read(authControllerProvider).estado, EstadoSesion.sinSesion);
      expect(c.read(avisoLoginProvider), AvisoLogin.sinRedVencido);
      expect(env.datos.borrados, 0);
    });

    test('reloj atrás de 4 min (ajuste de hora) no vence el tope', () async {
      env.sesionGuardada(hace: const Duration(hours: 1));
      env.almacen.datos['ultimo_reloj_visto'] =
          env.ahora.add(const Duration(minutes: 4)).toIso8601String();
      sinRedAlRenovar();
      await c.read(authControllerProvider.notifier).iniciar();
      expect(c.read(authControllerProvider).autenticada, isTrue);
    });

    test('reloj atrás > 5 min al volver a primer plano: login', () async {
      env.sesionGuardada(hace: const Duration(hours: 1));
      sinRedAlRenovar();
      final auth = c.read(authControllerProvider.notifier);
      await auth.iniciar();
      env.ahora = env.ahora.subtract(const Duration(minutes: 30));
      await auth.renovarEnSegundoPlano();
      expect(c.read(authControllerProvider).estado, EstadoSesion.sinSesion);
      expect(c.read(avisoLoginProvider), AvisoLogin.sinRedVencido);
      expect(env.datos.borrados, 0);
    });

    test(
        'truco: abrir a las 47 h y atrasar el reloj a 1 h para estirar el tope -> login',
        () async {
      env.sesionGuardada(hace: const Duration(hours: 47));
      sinRedAlRenovar();
      final auth = c.read(authControllerProvider.notifier);
      await auth.iniciar();
      expect(c.read(authControllerProvider).autenticada, isTrue);
      env.ahora = env.ahora
          .subtract(const Duration(hours: 46)); // ahora parece que pasó 1 h
      await auth.renovarEnSegundoPlano();
      expect(c.read(authControllerProvider).estado, EstadoSesion.sinSesion);
    });

    test('una renovación exitosa reinicia el reloj visto a la hora actual',
        () async {
      env.sesionGuardada(hace: const Duration(hours: 1));
      env.almacen.datos['ultimo_reloj_visto'] =
          env.ahora.add(const Duration(days: 3)).toIso8601String();
      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(200, sesionJson(access: 'a2', refresh: 'r2'));
      await c.read(authControllerProvider.notifier).iniciar();
      expect(c.read(authControllerProvider).autenticada, isTrue);
      expect(
          DateTime.parse(env.almacen.datos['ultimo_reloj_visto']!), env.ahora);
    });

    test(
        'M1: con el tope vencido, un error desconocido va a login con aviso genérico',
        () async {
      env.sesionGuardada(hace: const Duration(hours: 49));
      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(418, {'statusCode': 418});
      await c.read(authControllerProvider.notifier).iniciar();
      expect(c.read(authControllerProvider).estado, EstadoSesion.sinSesion);
      expect(c.read(avisoLoginProvider), AvisoLogin.sesionNoRestaurada);
      expect(env.datos.borrados, 0);
    });

    test(
        'M1: con el tope vencido, un fallo de almacenamiento al renovar va a login con aviso genérico',
        () async {
      env.sesionGuardada(hace: const Duration(hours: 49));
      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(200, sesionJson(access: 'a2', refresh: 'r2'));
      env.almacen.claveQueFalla = 'ultima_renovacion';
      await c.read(authControllerProvider.notifier).iniciar();
      expect(c.read(authControllerProvider).estado, EstadoSesion.sinSesion);
      expect(c.read(avisoLoginProvider), AvisoLogin.sesionNoRestaurada);
    });

    test(
        'M1: en primer plano con el tope vencido, error desconocido también va a login',
        () async {
      env.sesionGuardada(hace: const Duration(hours: 1));
      env.adapter.rutas['POST /auth/refresh'] = (o) => sinRed(o);
      final auth = c.read(authControllerProvider.notifier);
      await auth.iniciar();
      env.ahora = env.ahora.add(const Duration(hours: 50));
      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(418, {'statusCode': 418});
      await auth.renovarEnSegundoPlano();
      expect(c.read(authControllerProvider).estado, EstadoSesion.sinSesion);
      expect(c.read(avisoLoginProvider), AvisoLogin.sesionNoRestaurada);
    });

    test(
        'fallo de escritura de ultima_renovacion: la renovación da error de almacenamiento',
        () async {
      env.sesionGuardada(hace: const Duration(hours: 1));
      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(200, sesionJson(access: 'a2', refresh: 'r2'));
      env.almacen.claveQueFalla = 'ultima_renovacion';
      await expectLater(
        c.read(sesionManagerProvider).renovar(),
        throwsA(isA<ApiFallo>()
            .having((f) => f.tipo, 'tipo', FalloTipo.almacenamiento)),
      );
    });

    test(
        'otra persona entra tras un cierre por tope: se borran los datos y se avisa',
        () async {
      env.sesionGuardada(hace: const Duration(hours: 49), id: 'u1');
      sinRedAlRenovar();
      final auth = c.read(authControllerProvider.notifier);
      await auth.iniciar();
      expect(c.read(avisoLoginProvider), AvisoLogin.sinRedVencido);
      expect(env.datos.borrados, 0);

      await auth
          .establecerSesion(SesionIniciada.fromJson(sesionJson(id: 'u2')));
      expect(env.datos.borrados, 1);
      expect(c.read(avisoLoginProvider), AvisoLogin.datosAnterioresBorrados);
      expect(c.read(authControllerProvider).autenticada, isTrue);
    });

    test('la misma persona entra tras un cierre por tope: conserva sus datos',
        () async {
      env.sesionGuardada(hace: const Duration(hours: 49), id: 'u1');
      sinRedAlRenovar();
      final auth = c.read(authControllerProvider.notifier);
      await auth.iniciar();
      await auth
          .establecerSesion(SesionIniciada.fromJson(sesionJson(id: 'u1')));
      expect(env.datos.borrados, 0);
    });

    test(
        'migración: sesión antigua sin fecha ni reloj, sin red, pide login una vez',
        () async {
      env.sesionGuardada(
          hace: null); // como una instalación anterior a este cambio
      sinRedAlRenovar();
      await c.read(authControllerProvider.notifier).iniciar();
      expect(c.read(authControllerProvider).estado, EstadoSesion.sinSesion);
      expect(c.read(avisoLoginProvider), AvisoLogin.sinRedVencido);
    });
  });

  group('REFRESH_CONCURRENTE', () {
    test('se clasifica como tipo propio', () {
      final e = DioException(
        requestOptions: RequestOptions(path: '/auth/refresh'),
        response: Response(
          requestOptions: RequestOptions(path: '/auth/refresh'),
          statusCode: 401,
          data: errorJson(401, 'REFRESH_CONCURRENTE'),
        ),
      );
      expect(ApiFallo.desde(e).tipo, FalloTipo.refreshConcurrente);
    });

    test(
        'concurrente una vez: reintenta releyendo el refresh guardado y renueva',
        () async {
      env.sesionGuardada();
      var n = 0;
      env.adapter.rutas['POST /auth/refresh'] = (_) async {
        n++;
        if (n == 1) {
          // La otra renovación ganó la carrera y dejó su refresh guardado.
          env.almacen.datos['refresh_token'] = 'refresh-del-ganador';
          return json(401, errorJson(401, 'REFRESH_CONCURRENTE'));
        }
        return json(200, sesionJson(access: 'a2', refresh: 'r2'));
      };
      final s = await c.read(sesionManagerProvider).renovar();
      expect(s.refreshToken, 'r2');
      expect(env.adapter.contar('POST /auth/refresh'), 2);
      final envios = env.adapter.peticiones
          .where((p) => p.path == '/auth/refresh')
          .toList();
      expect(envios[0].data, {'refreshToken': 'refresh-viejo'});
      expect(envios[1].data,
          {'refreshToken': 'refresh-del-ganador'}); // releído, no el mismo
      expect(env.almacen.datos['refresh_token'], 'r2');
    });

    test(
        'concurrente dos veces: fallo no fatal, tokens intactos y sin cerrar sesión',
        () async {
      env.sesionGuardada();
      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(401, errorJson(401, 'REFRESH_CONCURRENTE'));
      final auth = c.read(authControllerProvider.notifier);
      await auth
          .iniciar(); // tope vigente: agenda y renovación en segundo plano
      expect(env.adapter.contar('POST /auth/refresh'), 2); // un único reintento
      expect(c.read(authControllerProvider).autenticada, isTrue);
      expect(env.almacen.datos['refresh_token'], 'refresh-viejo');
      expect(env.almacen.datos['access_token'], 'viejo');
      expect(env.datos.borrados, 0);
      await expectLater(
        c.read(sesionManagerProvider).renovar(),
        throwsA(isA<ApiFallo>()
            .having((f) => f.tipo, 'tipo', FalloTipo.refreshConcurrente)),
      );
    });

    test(
        'concurrente dos veces con el tope vencido: a login pero sin borrar tokens',
        () async {
      env.sesionGuardada(hace: const Duration(hours: 49));
      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(401, errorJson(401, 'REFRESH_CONCURRENTE'));
      await c.read(authControllerProvider.notifier).iniciar();
      expect(c.read(authControllerProvider).estado, EstadoSesion.sinSesion);
      expect(env.almacen.datos['refresh_token'], 'refresh-viejo');
      expect(env.datos.borrados, 0);
    });

    test(
        'un 401 de una petición con REFRESH_CONCURRENTE al renovar no cierra la sesión',
        () async {
      env.sesionGuardada();
      await c
          .read(authControllerProvider.notifier)
          .iniciar()
          .catchError((_) {});
      env.adapter.rutas['GET /auth/sesiones'] =
          (_) => json(401, errorJson(401, 'SESION_INVALIDA'));
      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(401, errorJson(401, 'REFRESH_CONCURRENTE'));
      await expectLater(
        c.read(authRepositoryProvider).listarSesiones(),
        throwsA(isA<ApiFallo>()
            .having((f) => f.tipo, 'tipo', FalloTipo.refreshConcurrente)),
      );
      expect(env.almacen.datos['refresh_token'], 'refresh-viejo');
      expect(
          c.read(authControllerProvider).estado, isNot(EstadoSesion.sinSesion));
    });
  });

  group('N1/N2/M-N4/M-N5', () {
    test('N1: si el almacén seguro falla en la primera ejecución, no lanza',
        () async {
      env.almacen.leerFalla = true;
      final dir = Directory.systemTemp.createTempSync('dentapp_pe');
      addTearDown(() => dir.deleteSync(recursive: true));
      await verificarPrimeraEjecucionSegura(
          dir, TokenStore(env.almacen)); // no debe lanzar
    });

    test(
        'N2: un refresh viejo no borra el registro de uno nuevo (renovar, establecer, renovar)',
        () async {
      env.sesionGuardada();
      var n = 0;
      env.adapter.rutas['POST /auth/refresh'] = (_) async {
        n++;
        await Future<void>.delayed(Duration(milliseconds: n == 1 ? 30 : 150));
        return json(200, sesionJson(access: 'a$n', refresh: 'r$n'));
      };
      final m = c.read(sesionManagerProvider);
      final a = m.renovar();
      unawaited(a.then<void>((_) {}, onError: (_) {}));
      await m.establecer(
          SesionIniciada.fromJson(sesionJson(access: 'login', refresh: 'rl')));
      final b = m.renovar();
      await a.then<void>((_) {},
          onError: (_) {}); // el viejo termina (y se descarta) antes que b
      final otra =
          m.renovar(); // debe reutilizar b, no lanzar un tercer refresh
      expect(identical(b, otra), isTrue);
      await b;
      expect(env.adapter.contar('POST /auth/refresh'), 2);
    });

    test(
        'M-N4: si establecer falla a medias, no queda refresh sin access/usuario',
        () async {
      env.almacen.claveQueFalla = 'usuario';
      await expectLater(
        c
            .read(sesionManagerProvider)
            .establecer(SesionIniciada.fromJson(sesionJson())),
        throwsStateError,
      );
      expect(env.almacen.datos.containsKey('refresh_token'), isFalse);
      expect(env.almacen.datos.containsKey('access_token'), isFalse);
    });

    test('M-N5: Env.validar exige https fuera de depuración', () {
      expect(
          () => Env.validar(url: 'http://api.clinica.gt', depuracion: false),
          throwsA(isA<StateError>()
              .having((e) => e.message, 'mensaje', contains('https://'))));
      Env.validar(url: 'https://api.clinica.gt', depuracion: false);
      Env.validar(url: 'http://10.0.2.2:3001/api/v1', depuracion: true);
    });
  });

  test('seg-B3: dio no sigue redirecciones', () {
    expect(ApiClient.opciones().followRedirects, isFalse);
  });

  test('la contraseña temporal cambiada limpia la bandera guardada', () async {
    env.sesionGuardada();
    env.almacen.datos['usuario'] =
        '{"id":"u1","nombre":"Ana","correo":"a@b.co","rol":"ASISTENTE","clinicaId":"c1","debeCambiarPassword":true}';
    env.adapter.rutas['POST /auth/refresh'] = (o) => sinRed(o);
    await c.read(authControllerProvider.notifier).iniciar();
    expect(c.read(authControllerProvider).debeCambiarPassword, isTrue);
    await c.read(authControllerProvider.notifier).contrasenaCambiada();
    expect(c.read(authControllerProvider).debeCambiarPassword, isFalse);
    expect((await c.read(tokenStoreProvider).usuario())!.debeCambiarPassword,
        isFalse);
  });
}

// B4: una respuesta tardía de una sesión anterior no puede borrar los datos de la sesión actual.
void pruebasGeneracionBaja() {
  test(
      'B4: CUENTA_DESACTIVADA de una petición hecha en otra generación de sesión se ignora',
      () async {
    final env = Entorno();
    final c = env.contenedor();
    addTearDown(c.dispose);
    env.sesionGuardada();
    final liberar = Completer<void>();
    env.adapter.rutas['GET /agenda/citas'] = (_) async {
      await liberar
          .future; // la respuesta llega después de que otra persona inició sesión
      return json(401, errorJson(401, 'CUENTA_DESACTIVADA'));
    };
    await c.read(authControllerProvider.notifier).iniciar();
    final llamada = c.read(dioProvider).get<dynamic>('/agenda/citas');
    // Se espera a que la petición haya salido (con la generación de la sesión anterior) antes de cambiar de sesión.
    await esperarHasta(() => env.adapter.contar('GET /agenda/citas') >= 1);
    await c
        .read(sesionManagerProvider)
        .establecer(SesionIniciada.fromJson(sesionJson(id: 'u2')));
    liberar.complete();
    await expectLater(llamada, throwsA(anything));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(env.datos.borrados, 0);
    expect(
        c.read(authControllerProvider).estado, isNot(EstadoSesion.sinSesion));
  });
}
