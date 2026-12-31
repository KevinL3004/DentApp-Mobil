import 'dart:async';
import 'dart:convert';

import 'package:dentapp_mobile/app.dart';
import 'package:dentapp_mobile/core/config/env.dart';
import 'package:dentapp_mobile/core/network/api_error.dart';
import 'package:dentapp_mobile/features/agenda/presentation/aviso_page.dart'
    show lanzadorProvider;
import 'package:dentapp_mobile/features/auth/auth_controller.dart';
import 'package:dentapp_mobile/features/auth/auth_providers.dart';
import 'package:dentapp_mobile/features/auth/data/token_store.dart';
import 'package:dentapp_mobile/features/auth/domain/modelos.dart';
import 'package:dentapp_mobile/features/auth/presentation/login_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fakes.dart';
import 'auth_widgets_test.dart' show abrir, boton, campo;

/// 43 caracteres base64url, como el que entrega el servidor.
const _tok = 'AbCdEfGhIjKlMnOpQrStUvWxYz0123456789_-AbCdE';
const _tok2 = 'ZyXwVuTsRqPoNmLkJiHgFeDcBa9876543210-_ZyXwV';
const _clave = 'dispositivo_confianza';

Map<String, dynamic> _guardado(String correo, String token) =>
    {'correo': correo, 'token': token};

Map<String, dynamic> _dispositivo(String id,
        {String cliente = 'MOVIL', bool actual = false, String? desc}) =>
    {
      'id': id,
      'cliente': cliente,
      'descripcion': desc,
      'creadoEn': '2026-12-01T10:00:00.000Z',
      'ultimoUsoEn': '2026-12-20T15:40:00.000Z',
      'expiraEn': '2027-03-01T10:00:00.000Z',
      'actual': actual,
    };

void main() {
  late Entorno env;
  setUp(() => env = Entorno());

  group('TokenStore: dispositivo de confianza', () {
    test('se guarda por correo (sin importar mayúsculas) y no sirve a otro',
        () async {
      final store = TokenStore(env.almacen);
      expect(await store.dispositivoConfianza('ana@clinica.gt'), isNull);
      await store.guardarDispositivoConfianza(' Ana@Clinica.GT ', _tok);
      expect(await store.dispositivoConfianza('ana@clinica.gt'), _tok);
      expect(await store.dispositivoConfianza('ANA@clinica.gt'), _tok);
      expect(await store.dispositivoConfianza('otra@clinica.gt'), isNull);
    });

    test('sobrevive al cierre de sesión y se borra a propósito', () async {
      final store = TokenStore(env.almacen);
      await store.guardarDispositivoConfianza('ana@clinica.gt', _tok);
      await store.borrarSesion();
      expect(await store.dispositivoConfianza('ana@clinica.gt'), _tok);
      await store.borrarDispositivoConfianza();
      expect(await store.dispositivoConfianza('ana@clinica.gt'), isNull);
    });

    test('un valor ilegible o almacén roto equivale a «sin token»', () async {
      final store = TokenStore(env.almacen);
      env.almacen.datos[_clave] = '{no es json';
      expect(await store.dispositivoConfianza('ana@clinica.gt'), isNull);
      env.almacen.datos[_clave] = jsonEncode({'correo': 'ana@clinica.gt'});
      expect(await store.dispositivoConfianza('ana@clinica.gt'), isNull);
      env.almacen.leerFalla = true;
      expect(await store.dispositivoConfianza('ana@clinica.gt'), isNull);
    });
  });

  group('AuthRepository', () {
    ProviderContainer contenedor() {
      final c = env.contenedor();
      addTearDown(c.dispose);
      return c;
    }

    Map<String, dynamic> cuerpoLogin() => Map<String, dynamic>.from(
        env.adapter.peticiones.lastWhere((p) => p.path == '/auth/login').data
            as Map);

    test('login sin token no envía dispositivoConfianza', () async {
      env.adapter.rutas['POST /auth/login'] =
          (_) => json(200, {'mfaToken': 'm', 'siguientePaso': 'VERIFICAR'});
      final r = await contenedor()
          .read(authRepositoryProvider)
          .login('ana@clinica.gt', 'x');
      expect(r.paso, PasoMfa.verificar);
      expect(r.sesion, isNull);
      expect(cuerpoLogin().containsKey('dispositivoConfianza'), isFalse);
      expect(cuerpoLogin()['cliente'], 'MOVIL');
    });

    test('login con token lo envía y COMPLETADO devuelve la sesión sin MFA',
        () async {
      env.almacen.datos[_clave] = jsonEncode(_guardado('ana@clinica.gt', _tok));
      env.adapter.rutas['POST /auth/login'] =
          (_) => json(200, {'siguientePaso': 'COMPLETADO', ...sesionJson()});
      final r = await contenedor()
          .read(authRepositoryProvider)
          .login('Ana@Clinica.gt ', 'x');
      expect(cuerpoLogin()['dispositivoConfianza'], _tok);
      expect(r.mfaToken, isNull);
      expect(r.sesion!.accessToken, 'access-1');
      expect(r.sesion!.usuario.id, 'u1');
      expect(env.almacen.datos[_clave], isNotNull, reason: 'se conserva');
    });

    test('el token de otro correo no se envía', () async {
      env.almacen.datos[_clave] =
          jsonEncode(_guardado('otra@clinica.gt', _tok));
      env.adapter.rutas['POST /auth/login'] =
          (_) => json(200, {'mfaToken': 'm', 'siguientePaso': 'VERIFICAR'});
      await contenedor()
          .read(authRepositoryProvider)
          .login('ana@clinica.gt', 'x');
      expect(cuerpoLogin().containsKey('dispositivoConfianza'), isFalse);
      expect(env.almacen.datos[_clave], isNotNull,
          reason: 'es de otra persona: no se toca');
    });

    test('si el servidor pide MFA pese al token, el token se descarta',
        () async {
      env.almacen.datos[_clave] = jsonEncode(_guardado('ana@clinica.gt', _tok));
      env.adapter.rutas['POST /auth/login'] =
          (_) => json(200, {'mfaToken': 'm', 'siguientePaso': 'VERIFICAR'});
      final r = await contenedor()
          .read(authRepositoryProvider)
          .login('ana@clinica.gt', 'x');
      expect(r.paso, PasoMfa.verificar);
      expect(env.almacen.datos.containsKey(_clave), isFalse);
    });

    test('un login fallido (401) no borra el token', () async {
      env.almacen.datos[_clave] = jsonEncode(_guardado('ana@clinica.gt', _tok));
      env.adapter.rutas['POST /auth/login'] =
          (_) => json(401, errorJson(401, 'CREDENCIALES_INVALIDAS'));
      await expectLater(
          contenedor()
              .read(authRepositoryProvider)
              .login('ana@clinica.gt', 'x'),
          throwsA(isA<ApiFallo>()));
      expect(env.almacen.datos[_clave], isNotNull);
    });

    test('verificación y activación entregan el token en la sesión', () async {
      env.adapter.rutas['POST /auth/mfa/verificacion'] =
          (_) => json(200, {...sesionJson(), 'dispositivoConfianza': _tok});
      env.adapter.rutas['POST /auth/mfa/activacion'] = (_) => json(200, {
            ...sesionJson(),
            'dispositivoConfianza': _tok2,
            'codigosRecuperacion': ['A-B']
          });
      final repo = contenedor().read(authRepositoryProvider);
      expect(
          (await repo.verificarMfa('m', codigo: '123456')).dispositivoConfianza,
          _tok);
      expect((await repo.activarMfa('m', '123456')).sesion.dispositivoConfianza,
          _tok2);
      final body = env.adapter.peticiones
          .lastWhere((p) => p.path == '/auth/mfa/verificacion')
          .data as Map;
      expect(body.containsKey('recordarDispositivo'), isFalse,
          reason: 'el móvil siempre recuerda: no envía la bandera');
    });

    test('recordarDispositivo guarda y un fallo al guardar no lanza', () async {
      final repo = contenedor().read(authRepositoryProvider);
      await repo.recordarDispositivo('ana@clinica.gt', null);
      expect(env.almacen.datos.containsKey(_clave), isFalse);
      await repo.recordarDispositivo('ana@clinica.gt', _tok);
      expect(jsonDecode(env.almacen.datos[_clave]!),
          {'correo': 'ana@clinica.gt', 'token': _tok});
      env.almacen.claveQueFalla = _clave;
      await repo.recordarDispositivo('ana@clinica.gt', _tok2); // no lanza
    });

    test('cambiar la contraseña borra el token; si falla, no', () async {
      env.almacen.datos[_clave] = jsonEncode(_guardado('ana@clinica.gt', _tok));
      final repo = contenedor().read(authRepositoryProvider);
      env.adapter.rutas['POST /auth/password'] =
          (_) => json(401, errorJson(401, 'PASSWORD_ACTUAL_INCORRECTA'));
      await expectLater(repo.cambiarPassword(actual: 'a', nueva: 'b'),
          throwsA(isA<ApiFallo>()));
      expect(env.almacen.datos[_clave], isNotNull);
      env.adapter.rutas['POST /auth/password'] = (_) => json(204, null);
      await repo.cambiarPassword(actual: 'a', nueva: 'b');
      expect(env.almacen.datos.containsKey(_clave), isFalse);
    });

    test(
        'quitar el actual borra el token local aunque el DELETE dé 404 o falle',
        () async {
      final repo = contenedor().read(authRepositoryProvider);
      for (final respuesta in [404, 500]) {
        env.almacen.datos[_clave] =
            jsonEncode(_guardado('ana@clinica.gt', _tok));
        env.adapter.rutas['DELETE /auth/dispositivos/d9'] =
            (_) => json(respuesta, errorJson(respuesta, 'X'));
        await expectLater(
            repo.quitarDispositivoConfianza(DispositivoConfianza.fromJson(
                _dispositivo('d9', actual: true))),
            throwsA(isA<ApiFallo>()));
        expect(env.almacen.datos.containsKey(_clave), isFalse,
            reason: 'DELETE $respuesta');
      }
    });

    test('lista y quita dispositivos; quitar el actual borra el token local',
        () async {
      env.almacen.datos[_clave] = jsonEncode(_guardado('ana@clinica.gt', _tok));
      env.adapter.rutas['GET /auth/dispositivos'] = (_) => json(200, [
            _dispositivo('d1', actual: true, desc: 'Pixel · Android 14'),
            _dispositivo('d2', cliente: 'WEB'),
          ]);
      env.adapter.rutas['DELETE /auth/dispositivos/d1'] =
          (_) => json(204, null);
      env.adapter.rutas['DELETE /auth/dispositivos/d2'] =
          (_) => json(204, null);
      env.adapter.rutas['DELETE /auth/dispositivos/d3'] =
          (_) => json(404, errorJson(404, 'NO_ENCONTRADO'));
      final repo = contenedor().read(authRepositoryProvider);
      final lista = await repo.listarDispositivosConfianza();
      expect(lista.map((d) => d.id), ['d1', 'd2']);
      expect(lista.first.actual, isTrue);
      expect(lista.first.descripcion, 'Pixel · Android 14');
      expect(lista.last.descripcion, isNull);
      expect(lista.last.expiraEn, DateTime.utc(2027, 3, 1, 10));

      await repo.quitarDispositivoConfianza(lista.last);
      expect(env.almacen.datos[_clave], isNotNull, reason: 'otro dispositivo');
      await expectLater(
          repo.quitarDispositivoConfianza(
              DispositivoConfianza.fromJson(_dispositivo('d3'))),
          throwsA(isA<ApiFallo>()
              .having((f) => f.tipo, 'tipo', FalloTipo.noEncontrado)));
      expect(env.almacen.datos[_clave], isNotNull,
          reason:
              '404 de un dispositivo que no es el de este teléfono: no se toca');
      await repo.quitarDispositivoConfianza(lista.first);
      expect(env.almacen.datos.containsKey(_clave), isFalse);
    });
  });

  group('MfaFlow y pantallas', () {
    Future<void> llenarLogin(WidgetTester tester) async {
      await tester.enterText(campo('Correo'), 'ana@clinica.gt');
      await tester.enterText(campo('Contraseña'), 'x');
      await tester.tap(boton('Iniciar sesión'));
      await tester.pumpAndSettle();
    }

    testWidgets(
        'con dispositivo de confianza entra directo, sin pedir el código',
        (tester) async {
      env.almacen.datos[_clave] = jsonEncode(_guardado('ana@clinica.gt', _tok));
      env.adapter.rutas['POST /auth/login'] =
          (_) => json(200, {'siguientePaso': 'COMPLETADO', ...sesionJson()});
      await abrir(tester, env);
      await llenarLogin(tester);
      expect(find.text('Inicio'), findsOneWidget);
      expect(find.text('Código de 6 dígitos'), findsNothing);
      expect(env.adapter.contar('POST /auth/mfa/verificacion'), 0);
      expect(env.almacen.datos['refresh_token'], 'refresh-1');
      expect(env.almacen.datos['dueno_datos_id'], 'u1');
    });

    testWidgets(
        'si el servidor pide el código, se verifica y se guarda el token nuevo',
        (tester) async {
      env.almacen.datos[_clave] = jsonEncode(_guardado('ana@clinica.gt', _tok));
      env.adapter.rutas['POST /auth/login'] =
          (_) => json(200, {'mfaToken': 'm', 'siguientePaso': 'VERIFICAR'});
      env.adapter.rutas['POST /auth/mfa/verificacion'] =
          (_) => json(200, {...sesionJson(), 'dispositivoConfianza': _tok2});
      await abrir(tester, env);
      await llenarLogin(tester);
      expect(find.text('Código de 6 dígitos'), findsOneWidget);
      expect(env.almacen.datos.containsKey(_clave), isFalse,
          reason: 'el token viejo ya no vale');
      await tester.enterText(campo('Código de 6 dígitos'), '123456');
      await tester.tap(boton('Verificar'));
      await tester.pumpAndSettle();
      expect(find.text('Inicio'), findsOneWidget);
      expect(jsonDecode(env.almacen.datos[_clave]!),
          {'correo': 'ana@clinica.gt', 'token': _tok2});
    });

    testWidgets(
        'activar el MFA: el token se guarda solo al confirmar «Los guardé»',
        (tester) async {
      env.adapter.rutas['POST /auth/login'] =
          (_) => json(200, {'mfaToken': 'm', 'siguientePaso': 'CONFIGURAR'});
      env.adapter.rutas['POST /auth/mfa/configuracion'] = (_) => json(200, {
            'otpauthUrl': 'otpauth://totp/DentApp:ana?secret=ABCDEFGHIJKLMNOP',
            'qrDataUrl':
                'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
            'secretoBase32': 'ABCDEFGHIJKLMNOP',
          });
      env.adapter.rutas['POST /auth/mfa/activacion'] = (_) => json(200, {
            ...sesionJson(),
            'dispositivoConfianza': _tok,
            'codigosRecuperacion':
                List.generate(10, (i) => 'AAAA-BBBB-CCCC-000$i'),
          });
      await abrir(tester, env);
      await llenarLogin(tester);
      await tester.enterText(campo('Código de 6 dígitos'), '123456');
      await tester.tap(boton('Activar'));
      await tester.pumpAndSettle();
      expect(env.almacen.datos.containsKey(_clave), isFalse,
          reason: 'aún sin confirmar los códigos');
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.tap(boton('Continuar'));
      await tester.pumpAndSettle();
      expect(find.text('Inicio'), findsOneWidget);
      expect(jsonDecode(env.almacen.datos[_clave]!),
          {'correo': 'ana@clinica.gt', 'token': _tok});
    });

    testWidgets(
        '«¿Olvidaste tu contraseña?» abre la web en el navegador externo',
        (tester) async {
      final abiertas = <Uri>[];
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(overrides: [
        ...env.overrides,
        lanzadorProvider.overrideWithValue((u) async {
          abiertas.add(u);
          return true;
        }),
      ], child: const DentApp()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('¿Olvidaste tu contraseña?'));
      await tester.pumpAndSettle();
      expect(abiertas,
          [Uri.parse('https://dentapp.estratok11.com/recuperar-password')]);
    });

    testWidgets(
        'si no se puede abrir, muestra la dirección; sin URL queda deshabilitado',
        (tester) async {
      await tester.pumpWidget(ProviderScope(
          overrides: [
            lanzadorProvider.overrideWithValue((u) async => false),
          ],
          child: const MaterialApp(
              home: Scaffold(body: EnlaceOlvideContrasena()))));
      await tester.tap(find.text('¿Olvidaste tu contraseña?'));
      await tester.pumpAndSettle();
      expect(
          find.textContaining(
              'https://dentapp.estratok11.com/recuperar-password'),
          findsOneWidget);

      await tester.pumpWidget(ProviderScope(
          key: UniqueKey(),
          overrides: [urlRecuperarPasswordProvider.overrideWithValue(null)],
          child: const MaterialApp(
              home: Scaffold(body: EnlaceOlvideContrasena()))));
      expect(find.text('¿Olvidaste tu contraseña? (no disponible)'),
          findsOneWidget);
      expect(
          tester.widget<TextButton>(find.byType(TextButton)).onPressed, isNull);
    });

    testWidgets('el login muestra el enlace sobre la ayuda', (tester) async {
      await abrir(tester, env);
      expect(find.text('¿Olvidaste tu contraseña?'), findsOneWidget);
    });

    testWidgets('10 fallos con el PIN (cerrarPorPin) descartan el token',
        (tester) async {
      env.sesionGuardada();
      env.almacen.datos[_clave] = jsonEncode(_guardado('ana@clinica.gt', _tok));
      env.adapter.rutas['POST /auth/refresh'] = (_) => json(200, sesionJson());
      await abrir(tester, env);
      final c =
          ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
      unawaited(c.read(authControllerProvider.notifier).cerrarPorPin());
      await tester.pumpAndSettle();
      expect(env.almacen.datos.containsKey(_clave), isFalse);
    });

    testWidgets('cerrar sesión normal conserva el token', (tester) async {
      env.sesionGuardada();
      env.almacen.datos[_clave] = jsonEncode(_guardado('ana@clinica.gt', _tok));
      env.adapter.rutas['POST /auth/refresh'] = (_) => json(200, sesionJson());
      env.adapter.rutas['POST /auth/logout'] = (_) => json(204, null);
      await abrir(tester, env);
      final c =
          ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
      unawaited(c.read(authControllerProvider.notifier).cerrarSesion());
      await tester.pumpAndSettle();
      expect(env.almacen.datos[_clave], isNotNull);
    });
  });

  group('Mis sesiones: dispositivos de confianza', () {
    Future<void> irASesiones(WidgetTester tester) async {
      env.sesionGuardada();
      env.almacen.datos[_clave] = jsonEncode(_guardado('u1@clinica.gt', _tok));
      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(200, sesionJson(access: 'a', refresh: 'r'));
      env.adapter.rutas['GET /auth/sesiones'] = (_) => json(200, []);
      await abrir(tester, env);
      await tester.tap(find.byTooltip('Mi cuenta'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mis sesiones'));
      await tester.pumpAndSettle();
    }

    void conDispositivos() =>
        env.adapter.rutas['GET /auth/dispositivos'] = (_) => json(200, [
              _dispositivo('d1', actual: true, desc: 'Pixel 7 · Android 14'),
              _dispositivo('d2', cliente: 'WEB', desc: 'Chrome · macOS'),
            ]);

    Future<void> quitarUltimo(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Chrome · macOS'));
      await tester.tap(find.text('Quitar').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Quitar'));
      await tester.pumpAndSettle();
    }

    testWidgets(
        'lista los dispositivos con último uso, vencimiento y «Este dispositivo»',
        (tester) async {
      conDispositivos();
      await irASesiones(tester);
      await tester.ensureVisible(find.text('Dispositivos de confianza'));
      expect(find.text('Dispositivos de confianza'), findsOneWidget);
      expect(
          find.text(
              'En estos dispositivos no se te pide el código de verificación hasta por 90 días.'),
          findsOneWidget);
      expect(find.text('Pixel 7 · Android 14'), findsOneWidget);
      expect(find.text('Chrome · macOS'), findsOneWidget);
      expect(find.text('Este dispositivo'), findsOneWidget);
      expect(find.textContaining('Último uso:'), findsNWidgets(2));
      expect(find.textContaining('Vence:'), findsNWidgets(2));
      expect(find.text('Quitar'), findsNWidgets(2));
    });

    testWidgets('vacío: mensaje y las sesiones siguen visibles',
        (tester) async {
      env.adapter.rutas['GET /auth/dispositivos'] = (_) => json(200, []);
      await irASesiones(tester);
      expect(find.text('No tienes dispositivos de confianza.'), findsOneWidget);
      expect(
          find.text('Cerrar sesión en todos los dispositivos'), findsOneWidget);
    });

    testWidgets('error al cargar: texto y Reintentar que vuelve a pedir',
        (tester) async {
      var n = 0;
      env.adapter.rutas['GET /auth/dispositivos'] = (_) {
        n++;
        return n == 1
            ? json(500, errorJson(500, 'ERROR_INTERNO'))
            : json(200, [_dispositivo('d2', cliente: 'WEB', desc: 'Chrome')]);
      };
      await irASesiones(tester);
      expect(
          find.textContaining('No se pudo cargar la lista.'), findsOneWidget);
      expect(
          find.text('Cerrar sesión en todos los dispositivos'), findsOneWidget);
      await tester.ensureVisible(find.text('Reintentar'));
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.text('Chrome'), findsOneWidget);
    });

    testWidgets('quitar pide confirmación; cancelar no llama a la API',
        (tester) async {
      conDispositivos();
      await irASesiones(tester);
      await tester.ensureVisible(find.text('Chrome · macOS'));
      await tester.tap(find.text('Quitar').last);
      await tester.pumpAndSettle();
      expect(find.text('¿Quitar este dispositivo?'), findsOneWidget);
      expect(
          find.text(
              'La próxima vez que inicies sesión desde ahí se te pedirá el código de verificación.'),
          findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(env.adapter.contar('DELETE /auth/dispositivos/d2'), 0);
    });

    testWidgets(
        'confirmar quita el otro dispositivo, avisa y recarga; el token local se queda',
        (tester) async {
      var quitado = false;
      env.adapter.rutas['GET /auth/dispositivos'] = (_) => json(
          200,
          quitado
              ? [_dispositivo('d1', actual: true, desc: 'Pixel 7')]
              : [
                  _dispositivo('d1', actual: true, desc: 'Pixel 7'),
                  _dispositivo('d2', cliente: 'WEB', desc: 'Chrome · macOS')
                ]);
      env.adapter.rutas['DELETE /auth/dispositivos/d2'] = (_) {
        quitado = true;
        return json(204, null);
      };
      await irASesiones(tester);
      await quitarUltimo(tester);
      expect(env.adapter.contar('DELETE /auth/dispositivos/d2'), 1);
      expect(find.text('Dispositivo quitado.'), findsOneWidget);
      expect(find.text('Chrome · macOS'), findsNothing);
      expect(env.almacen.datos[_clave], isNotNull);
    });

    testWidgets('quitar el de este teléfono borra el token local',
        (tester) async {
      env.adapter.rutas['GET /auth/dispositivos'] =
          (_) => json(200, [_dispositivo('d1', actual: true, desc: 'Pixel 7')]);
      env.adapter.rutas['DELETE /auth/dispositivos/d1'] =
          (_) => json(204, null);
      await irASesiones(tester);
      await tester.ensureVisible(find.text('Quitar'));
      await tester.tap(find.text('Quitar'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Quitar'));
      await tester.pumpAndSettle();
      expect(env.almacen.datos.containsKey(_clave), isFalse);
    });

    testWidgets('error al quitar y 404: texto propio y la lista se recarga',
        (tester) async {
      conDispositivos();
      env.adapter.rutas['DELETE /auth/dispositivos/d2'] =
          (_) => json(500, errorJson(500, 'ERROR_INTERNO'));
      await irASesiones(tester);
      await quitarUltimo(tester);
      expect(
          find.text('No se pudo quitar. Inténtalo de nuevo.'), findsOneWidget);
      expect(env.almacen.datos[_clave], isNotNull);
      env.adapter.rutas['DELETE /auth/dispositivos/d2'] =
          (_) => json(404, errorJson(404, 'NO_ENCONTRADO'));
      await quitarUltimo(tester);
      expect(find.text('Ese dispositivo ya no estaba en la lista.'),
          findsOneWidget);
      expect(env.adapter.contar('GET /auth/dispositivos'), 3);
    });
  });

  group('Env.urlRecuperarPassword', () {
    test('usa solo esquema, host y puerto de la web', () {
      expect(
          Env.urlRecuperarPassword(
              base: 'https://web.clinica.gt/app/?x=1#y', depuracion: false),
          Uri.parse('https://web.clinica.gt/recuperar-password'));
      expect(
          Env.urlRecuperarPassword(
              base: 'http://localhost:4200', depuracion: true),
          Uri.parse('http://localhost:4200/recuperar-password'));
    });

    test('http solo en depuración y nunca otros esquemas', () {
      expect(Env.urlRecuperarPassword(base: 'http://x.gt', depuracion: false),
          isNull);
      expect(
          Env.urlRecuperarPassword(
              base: 'javascript:alert(1)', depuracion: true),
          isNull);
      expect(Env.urlRecuperarPassword(base: '', depuracion: true), isNull);
    });

    test('el valor por defecto es la web de producción', () {
      expect(Env.webUrl, 'https://dentapp.estratok11.com');
    });
  });
}
