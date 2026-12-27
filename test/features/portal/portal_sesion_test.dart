import 'dart:async';

import 'package:dentapp_mobile/core/network/api_error.dart';
import 'package:dentapp_mobile/core/storage/secure_storage.dart';
import 'package:dentapp_mobile/features/auth/auth_providers.dart';
import 'package:dentapp_mobile/features/auth/auth_controller.dart';
import 'package:dentapp_mobile/features/auth/domain/modelos.dart';
import 'package:dentapp_mobile/features/auth/domain/tipo_sesion.dart';
import 'package:dentapp_mobile/features/portal/data/portal_auth_controller.dart';
import 'package:dentapp_mobile/features/portal/data/portal_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fakes.dart';

Map<String, dynamic> tokensJson(
        {String access = 'pa-1', String refresh = 'pr-1', bool debe = false}) =>
    {
      'accessToken': access,
      'accessExpiraEn': '2030-01-01T00:00:00.000Z',
      'debeCambiarPassword': debe,
      'refreshToken': refresh,
    };

void main() {
  late Entorno e;
  late ProviderContainer c;

  setUp(() {
    e = Entorno();
    c = e.contenedor();
    addTearDown(c.dispose);
  });

  PortalAuthController ctrl() => c.read(portalAuthControllerProvider.notifier);

  Future<void> conSesion(
      {String access = 'pa-1', String refresh = 'pr-1'}) async {
    e.adapter.rutas['POST /portal/auth/login'] =
        (_) => json(200, tokensJson(access: access, refresh: refresh));
    ctrl(); // construye el controlador (engancha los avisos del manager)
    await ctrl().iniciarSesion('55512345', 'Clave-segura-123');
  }

  group('tokens y selector de sesión', () {
    test('el login guarda tokens con claves portal_* y quita los del personal',
        () async {
      e.sesionGuardada(access: 'staff-a', refresh: 'staff-r');
      await conSesion();
      expect(e.almacen.datos['portal_access_token'], 'pa-1');
      expect(e.almacen.datos['portal_refresh_token'], 'pr-1');
      // Personal y paciente no conviven: los tokens del personal se borran.
      expect(e.almacen.datos.containsKey('access_token'), isFalse);
      expect(e.almacen.datos.containsKey('refresh_token'), isFalse);
      expect(c.read(portalAuthControllerProvider).autenticada, isTrue);
      expect(c.read(tipoSesionProvider), TipoSesion.paciente);
    });

    test('el login manda cliente MOVIL y un dispositivoId, sin Bearer',
        () async {
      await conSesion();
      final p = e.adapter.peticiones
          .firstWhere((p) => p.path == '/portal/auth/login');
      final cuerpo = p.data as Map;
      expect(cuerpo['cliente'], 'MOVIL');
      expect(cuerpo['identificador'], '55512345');
      expect(cuerpo['dispositivoId'], isNotEmpty);
      expect(p.headers['Authorization'], isNull);
    });

    test('credenciales incorrectas: error y sin sesión', () async {
      e.adapter.rutas['POST /portal/auth/login'] =
          (_) => json(401, errorJson(401, 'CREDENCIALES_INVALIDAS'));
      expect(
        () => ctrl().iniciarSesion('x', 'y'),
        throwsA(isA<ApiFallo>()
            .having((f) => f.codigo, 'codigo', 'CREDENCIALES_INVALIDAS')),
      );
      await Future<void>.delayed(Duration.zero);
      expect(c.read(portalAuthControllerProvider).autenticada, isFalse);
      expect(e.almacen.datos.containsKey('portal_refresh_token'), isFalse);
    });

    test('contraseña temporal: la sesión queda marcada para cambiarla',
        () async {
      e.adapter.rutas['POST /portal/auth/login'] =
          (_) => json(200, tokensJson(debe: true));
      ctrl();
      await ctrl().iniciarSesion('55512345', 'Temporal-123');
      expect(c.read(portalAuthControllerProvider).debeCambiarPassword, isTrue);
      expect(e.almacen.datos['portal_debe_cambiar_password'], '1');
    });

    test('al arrancar con refresh guardado se abre el portal (sin red)',
        () async {
      e.almacen.datos['portal_refresh_token'] = 'pr-1';
      e.almacen.datos['portal_access_token'] = 'pa-1';
      e.almacen.datos['portal_ultima_actividad'] =
          e.ahora.millisecondsSinceEpoch.toString();
      await ctrl().iniciar();
      expect(c.read(portalAuthControllerProvider).autenticada, isTrue);
      expect(e.adapter.peticiones, isEmpty);
    });

    Future<void> arrancarConMarca(Duration? hace) async {
      e.almacen.datos['portal_refresh_token'] = 'pr-1';
      e.almacen.datos['portal_access_token'] = 'pa-1';
      if (hace != null) {
        e.almacen.datos['portal_ultima_actividad'] =
            e.ahora.subtract(hace).millisecondsSinceEpoch.toString();
      }
      e.adapter.rutas['POST /portal/auth/logout'] = (_) => sinCuerpo(204);
      await ctrl().iniciar();
    }

    test('arranque con la marca a 31 min: cierra, borra todo y avisa',
        () async {
      await arrancarConMarca(const Duration(minutes: 31));
      expect(c.read(portalAuthControllerProvider).autenticada, isFalse);
      expect(c.read(avisoPortalProvider), AvisoPortal.sesionPorInactividad);
      expect(c.read(tipoSesionProvider), TipoSesion.paciente);
      expect(
          e.almacen.datos.keys.where((k) => k.startsWith('portal_')), isEmpty);
    });

    test('arranque con la marca justo en 30 min: cierra', () async {
      await arrancarConMarca(const Duration(minutes: 30));
      expect(c.read(portalAuthControllerProvider).autenticada, isFalse);
    });

    test('arranque con la marca a 5 min: restaura y conserva la marca',
        () async {
      await arrancarConMarca(const Duration(minutes: 5));
      expect(c.read(portalAuthControllerProvider).autenticada, isTrue);
      expect(c.read(avisoPortalProvider), isNull);
      expect(c.read(actividadRestauradaPortalProvider),
          e.ahora.subtract(const Duration(minutes: 5)));
      expect(e.almacen.datos['portal_refresh_token'], 'pr-1');
    });

    test('arranque sin marca y con tokens: cierra (falla cerrado)', () async {
      await arrancarConMarca(null);
      expect(c.read(portalAuthControllerProvider).autenticada, isFalse);
      expect(c.read(avisoPortalProvider), AvisoPortal.sesionPorInactividad);
      expect(e.almacen.datos.containsKey('portal_refresh_token'), isFalse);
    });

    test('arranque con la marca ilegible: cierra', () async {
      await arrancarConMarca(null);
      e.almacen.datos['portal_refresh_token'] = 'pr-1';
      e.almacen.datos['portal_ultima_actividad'] = 'basura';
      await ctrl().iniciar();
      expect(c.read(portalAuthControllerProvider).autenticada, isFalse);
    });

    test('reloj atrasado más de 1 min respecto de la marca: cierra', () async {
      await arrancarConMarca(const Duration(minutes: -2));
      expect(c.read(portalAuthControllerProvider).autenticada, isFalse);
    });

    test('reloj atrasado menos de 1 min: no cuenta, restaura', () async {
      await arrancarConMarca(const Duration(seconds: -20));
      expect(c.read(portalAuthControllerProvider).autenticada, isTrue);
    });

    test('el logout borra la marca', () async {
      await arrancarConMarca(const Duration(minutes: 1));
      await ctrl().cerrarSesion();
      expect(e.almacen.datos.containsKey('portal_ultima_actividad'), isFalse);
    });

    test('sin tokens guardados no hay sesión de paciente', () async {
      await ctrl().iniciar();
      expect(c.read(portalAuthControllerProvider).autenticada, isFalse);
    });

    test('el login del personal descarta la sesión del paciente y deja la suya',
        () async {
      await conSesion();
      await c
          .read(authControllerProvider.notifier)
          .establecerSesion(SesionIniciada.fromJson(sesionJson()));
      expect(
          e.almacen.datos.keys.where((k) => k.startsWith('portal_')), isEmpty);
      expect(c.read(portalAuthControllerProvider).autenticada, isFalse);
      expect(c.read(tipoSesionProvider), TipoSesion.personal);
      expect(c.read(authControllerProvider).autenticada, isTrue);
      expect(e.almacen.datos['access_token'], 'access-1');
    });

    test('descartarLocal (login del personal) borra los tokens del paciente',
        () async {
      await conSesion();
      await ctrl().descartarLocal();
      expect(e.almacen.datos.containsKey('portal_refresh_token'), isFalse);
      expect(c.read(portalAuthControllerProvider).autenticada, isFalse);
    });
  });

  group('refresh y errores de autenticación', () {
    test('SESION_INVALIDA renueva una vez y reintenta la petición', () async {
      await conSesion();
      var n = 0;
      e.adapter.rutas['GET /portal/cuenta'] = (o) {
        n++;
        if (o.headers['Authorization'] == 'Bearer pa-1') {
          return json(401, errorJson(401, 'SESION_INVALIDA'));
        }
        return json(200, {'enlaces': [], 'solicitudes': []});
      };
      e.adapter.rutas['POST /portal/auth/refresh'] =
          (_) => json(200, tokensJson(access: 'pa-2', refresh: 'pr-2'));
      await c.read(portalApiProvider).cuenta();
      expect(n, 2);
      expect(e.adapter.contar('POST /portal/auth/refresh'), 1);
      expect(e.almacen.datos['portal_access_token'], 'pa-2');
      expect(e.almacen.datos['portal_refresh_token'], 'pr-2');
      expect(c.read(portalAuthControllerProvider).autenticada, isTrue);
    });

    test(
        'varias llamadas con SESION_INVALIDA hacen un solo refresh (single-flight)',
        () async {
      await conSesion();
      e.adapter.rutas['GET /portal/cuenta'] = (o) {
        if (o.headers['Authorization'] == 'Bearer pa-1') {
          return json(401, errorJson(401, 'SESION_INVALIDA'));
        }
        return json(200, {'enlaces': [], 'solicitudes': []});
      };
      final refrescoLibre = Completer<void>();
      e.adapter.rutas['POST /portal/auth/refresh'] = (_) async {
        await refrescoLibre.future;
        return json(200, tokensJson(access: 'pa-2', refresh: 'pr-2'));
      };
      final api = c.read(portalApiProvider);
      final llamadas = [api.cuenta(), api.cuenta(), api.cuenta()];
      await Future<void>.delayed(const Duration(milliseconds: 50));
      refrescoLibre.complete();
      await Future.wait(llamadas);
      expect(e.adapter.contar('POST /portal/auth/refresh'), 1);
    });

    test(
        'refresh rechazado con SESION_INVALIDA: borra tokens y avisa que la sesión terminó',
        () async {
      await conSesion();
      e.adapter.rutas['GET /portal/cuenta'] =
          (_) => json(401, errorJson(401, 'SESION_INVALIDA'));
      e.adapter.rutas['POST /portal/auth/refresh'] =
          (_) => json(401, errorJson(401, 'SESION_INVALIDA'));
      await expectLater(
          c.read(portalApiProvider).cuenta(), throwsA(isA<ApiFallo>()));
      expect(c.read(portalAuthControllerProvider).autenticada, isFalse);
      expect(c.read(avisoPortalProvider), AvisoPortal.sesionTerminada);
      expect(e.almacen.datos.containsKey('portal_refresh_token'), isFalse);
    });

    test('401 PASSWORD_ACTUAL_INCORRECTA no renueva ni cierra la sesión',
        () async {
      await conSesion();
      e.adapter.rutas['POST /portal/auth/password'] =
          (_) => json(401, errorJson(401, 'PASSWORD_ACTUAL_INCORRECTA'));
      await expectLater(
        c
            .read(portalApiProvider)
            .cambiarPassword('mala', 'Nueva-clave-segura-1'),
        throwsA(isA<ApiFallo>()
            .having((f) => f.codigo, 'codigo', 'PASSWORD_ACTUAL_INCORRECTA')),
      );
      expect(e.adapter.contar('POST /portal/auth/refresh'), 0);
      expect(c.read(portalAuthControllerProvider).autenticada, isTrue);
      expect(e.almacen.datos['portal_refresh_token'], 'pr-1');
    });

    test('sin red al renovar no cierra la sesión', () async {
      await conSesion();
      e.adapter.rutas['GET /portal/cuenta'] =
          (_) => json(401, errorJson(401, 'SESION_INVALIDA'));
      e.adapter.rutas['POST /portal/auth/refresh'] = sinRed;
      await expectLater(
          c.read(portalApiProvider).cuenta(), throwsA(isA<ApiFallo>()));
      expect(c.read(portalAuthControllerProvider).autenticada, isTrue);
      expect(e.almacen.datos['portal_refresh_token'], 'pr-1');
    });

    test('403 CAMBIO_PASSWORD_REQUERIDO lleva a cambiar la contraseña',
        () async {
      await conSesion();
      e.adapter.rutas['GET /portal/cuenta'] =
          (_) => json(403, errorJson(403, 'CAMBIO_PASSWORD_REQUERIDO'));
      await expectLater(
          c.read(portalApiProvider).cuenta(), throwsA(isA<ApiFallo>()));
      expect(c.read(portalAuthControllerProvider).debeCambiarPassword, isTrue);
      expect(c.read(portalAuthControllerProvider).autenticada, isTrue);
    });

    test('tras cambiar la contraseña se renueva y baja la bandera', () async {
      e.adapter.rutas['POST /portal/auth/login'] =
          (_) => json(200, tokensJson(debe: true));
      ctrl();
      await ctrl().iniciarSesion('55512345', 'Temporal-123');
      e.adapter.rutas['POST /portal/auth/refresh'] =
          (_) => json(200, tokensJson(access: 'pa-2', refresh: 'pr-2'));
      await ctrl().contrasenaCambiada();
      expect(c.read(portalAuthControllerProvider).debeCambiarPassword, isFalse);
      expect(c.read(portalAuthControllerProvider).autenticada, isTrue);
    });

    test('no se manda Bearer a las rutas públicas', () async {
      await conSesion();
      e.adapter.rutas['POST /portal/registro'] = (_) => json(202, {});
      await c
          .read(portalDioProvider)
          .post<dynamic>('/portal/registro', data: {});
      final p = e.adapter.peticiones.last;
      expect(p.headers['Authorization'], isNull);
    });
  });

  group('cierre de sesión', () {
    test('logout: borra tokens y memoria aunque el servidor falle', () async {
      await conSesion();
      c.read(enlaceElegidoProvider.notifier).state = 'enl-1';
      e.adapter.rutas['POST /portal/auth/logout'] = sinRed;
      final servidorSabe = await ctrl().cerrarSesion();
      expect(servidorSabe, isFalse);
      expect(e.almacen.datos.containsKey('portal_refresh_token'), isFalse);
      expect(e.almacen.datos.containsKey('portal_access_token'), isFalse);
      expect(c.read(enlaceElegidoProvider), isNull);
      expect(c.read(portalAuthControllerProvider).autenticada, isFalse);
      expect(c.read(avisoPortalProvider), AvisoPortal.cerroSesionSoloAqui);
    });

    test('logout confirmado por el servidor', () async {
      await conSesion();
      e.adapter.rutas['POST /portal/auth/logout'] = (_) => sinCuerpo(204);
      expect(await ctrl().cerrarSesion(todas: true), isTrue);
      expect(e.adapter.peticiones.last.data, {'todas': true});
      expect(c.read(avisoPortalProvider), AvisoPortal.cerroSesion);
    });

    test('eliminar cuenta con contraseña incorrecta no cierra la sesión',
        () async {
      await conSesion();
      e.adapter.rutas['DELETE /portal/cuenta'] =
          (_) => json(401, errorJson(401, 'PASSWORD_ACTUAL_INCORRECTA'));
      await expectLater(
          ctrl().eliminarCuenta('mala'), throwsA(isA<ApiFallo>()));
      expect(c.read(portalAuthControllerProvider).autenticada, isTrue);
      expect(e.adapter.contar('POST /portal/auth/refresh'), 0);
    });

    test('eliminar cuenta borra todo lo local', () async {
      await conSesion();
      e.adapter.rutas['DELETE /portal/cuenta'] = (_) => sinCuerpo(204);
      await ctrl().eliminarCuenta('Clave-segura-123');
      expect(c.read(portalAuthControllerProvider).autenticada, isFalse);
      expect(c.read(avisoPortalProvider), AvisoPortal.cuentaEliminada);
      expect(
          e.almacen.datos.keys.where((k) => k.startsWith('portal_')), isEmpty);
    });
  });

  group('exclusión de sesiones por tokens guardados', () {
    void portalGuardado() {
      e.almacen.datos['portal_refresh_token'] = 'pr-1';
      e.almacen.datos['portal_access_token'] = 'pa-1';
      e.almacen.datos['portal_ultima_actividad'] =
          e.ahora.millisecondsSinceEpoch.toString();
    }

    bool hayPortal() =>
        e.almacen.datos.keys.any((k) => k.startsWith('portal_'));

    test('dos sesiones guardadas al arrancar: queda solo la del personal',
        () async {
      e.sesionGuardada();
      portalGuardado();
      e.adapter.rutas['POST /auth/refresh'] = (_) => json(200, sesionJson());
      // Mismo orden que app.dart: primero el portal y luego el personal.
      await ctrl().iniciar();
      await c.read(authControllerProvider.notifier).iniciar();
      expect(hayPortal(), isFalse);
      expect(c.read(portalAuthControllerProvider).autenticada, isFalse);
      expect(c.read(authControllerProvider).autenticada, isTrue);
      expect(c.read(tipoSesionProvider), TipoSesion.personal);
      expect(e.almacen.datos['refresh_token'], isNotNull);
    });

    test(
        'el arranque del personal borra la del paciente aunque el portal no la viera',
        () async {
      e.sesionGuardada();
      portalGuardado();
      e.adapter.rutas['POST /auth/refresh'] = (_) => json(200, sesionJson());
      await c.read(authControllerProvider.notifier).iniciar();
      expect(hayPortal(), isFalse);
      expect(c.read(portalAuthControllerProvider).autenticada, isFalse);
    });

    test('un logout del personal no reabre el portal del paciente anterior',
        () async {
      e.sesionGuardada();
      portalGuardado();
      e.adapter.rutas['POST /auth/refresh'] = (_) => json(200, sesionJson());
      e.adapter.rutas['POST /auth/logout'] = (_) => sinCuerpo(204);
      await ctrl().iniciar();
      await c.read(authControllerProvider.notifier).iniciar();
      await c.read(authControllerProvider.notifier).cerrarSesion();
      expect(c.read(authControllerProvider).autenticada, isFalse);
      // Como en un arranque posterior: no hay nada que abrir del paciente.
      await ctrl().iniciar();
      expect(c.read(portalAuthControllerProvider).autenticada, isFalse);
      expect(hayPortal(), isFalse);
    });

    test('con las dos guardadas, el portal no abre: el personal manda',
        () async {
      e.sesionGuardada();
      portalGuardado();
      await ctrl().iniciar(); // el personal aún no arrancó: sus tokens mandan
      expect(c.read(portalAuthControllerProvider).autenticada, isFalse);
      expect(hayPortal(), isFalse);
    });

    test(
        'una renovación del personal borra la sesión del paciente guardada después',
        () async {
      e.sesionGuardada();
      e.adapter.rutas['POST /auth/refresh'] = (_) => json(200, sesionJson());
      final auth = c.read(authControllerProvider.notifier);
      await auth.iniciar();
      portalGuardado(); // aparece una sesión de paciente con el personal ya abierto
      await auth.renovarEnSegundoPlano();
      await Future<void>.delayed(Duration.zero);
      expect(hayPortal(), isFalse);
    });

    test(
        'login de paciente tras un cierre por tope con REFRESH_CONCURRENTE: borra los tokens del personal y conserva los datos locales',
        () async {
      e.sesionGuardada(hace: const Duration(hours: 49));
      e.adapter.rutas['POST /auth/refresh'] =
          (_) => json(401, errorJson(401, 'REFRESH_CONCURRENTE'));
      await c.read(authControllerProvider.notifier).iniciar();
      expect(c.read(authControllerProvider).estado, EstadoSesion.sinSesion);
      expect(e.almacen.datos['refresh_token'], 'refresh-viejo'); // quedaron
      await conSesion();
      expect(e.almacen.datos.containsKey('refresh_token'), isFalse);
      expect(e.almacen.datos.containsKey('access_token'), isFalse);
      expect(e.almacen.datos.containsKey('usuario'), isFalse);
      expect(e.almacen.datos['portal_refresh_token'], 'pr-1');
      expect(e.almacen.datos['dueno_datos_id'], 'u1'); // UX-3
      expect(e.datos.borrados, 0);
    });

    test(
        'si no se pueden borrar los tokens del personal, no se abre la sesión del paciente',
        () async {
      e.sesionGuardada();
      e.adapter.rutas['POST /portal/auth/login'] =
          (_) => json(200, tokensJson());
      // Un almacén cuyo borrado de los tokens del personal falla.
      final c2 = ProviderContainer(overrides: [
        ...e.overrides,
        almacenSeguroProvider.overrideWithValue(_AlmacenSinBorrado(e.almacen)),
      ]);
      addTearDown(c2.dispose);
      final ctrl2 = c2.read(portalAuthControllerProvider.notifier);
      await expectLater(
        ctrl2.iniciarSesion('55512345', 'Clave-segura-123'),
        throwsA(isA<ApiFallo>()),
      );
      expect(c2.read(portalAuthControllerProvider).autenticada, isFalse);
      expect(e.almacen.datos.containsKey('portal_refresh_token'), isFalse);
    });
  });
}

/// Almacén cuyo borrado siempre falla (para comprobar que se falla cerrado).
class _AlmacenSinBorrado implements AlmacenSeguro {
  _AlmacenSinBorrado(this._dentro);
  final FakeAlmacen _dentro;
  @override
  Future<String?> read(String key) => _dentro.read(key);
  @override
  Future<void> write(String key, String value) => _dentro.write(key, value);
  @override
  Future<void> delete(String key) async {
    if (!key.startsWith('portal_')) throw StateError('no se pudo borrar');
    await _dentro.delete(key);
  }
}
