import 'dart:convert';

import 'package:dentapp_mobile/core/router/app_router.dart';
import 'package:dentapp_mobile/features/auth/auth_controller.dart';
import 'package:dentapp_mobile/features/auth/auth_providers.dart';
import 'package:dentapp_mobile/features/auth/mfa_flow.dart';
import 'package:dentapp_mobile/features/bloqueo/biometria.dart';
import 'package:dentapp_mobile/features/bloqueo/bloqueo_controller.dart';
import 'package:dentapp_mobile/features/bloqueo/bloqueo_providers.dart';
import 'package:dentapp_mobile/features/bloqueo/pin_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/agenda_harness.dart' show esperarHasta;
import '../../support/fakes.dart';

class BiometriaFalsa implements Biometria {
  bool hay = true;
  bool resultado = true;
  int llamadas = 0;
  Future<void> Function()? alAutenticar;
  @override
  Future<bool> disponible() async => hay;
  @override
  Future<bool> autenticar(String motivo) async {
    llamadas++;
    await alAutenticar?.call();
    return resultado;
  }
}

void main() {
  pruebasEsperaPin();
  late FakeAlmacen almacen;
  late DateTime ahora;
  late PinStore pin;
  setUp(() {
    almacen = FakeAlmacen();
    ahora = DateTime.utc(2026, 12, 10, 14);
    pin = PinStore(almacen,
        iteraciones: 1000, usarIsolate: false, ahora: () => ahora);
  });

  group('PIN', () {
    test(
        'no se guarda en claro: pin_v1 = base64(sal ‖ hash) con iteraciones aparte',
        () async {
      await pin.guardar('482915');
      final raw = almacen.datos['pin_v1']!;
      final bytes = base64.decode(raw);
      expect(bytes.length, 16 + 32);
      expect(raw, isNot(contains('482915')));
      expect(almacen.datos['pin_iter'], '1000');
      expect(await pin.tienePin(), isTrue);
      expect((await pin.verificar('482915')).resultado, ResultadoPin.correcto);
    });

    test('la sal es aleatoria: el mismo PIN da registros distintos', () async {
      await pin.guardar('482915');
      final a = almacen.datos['pin_v1'];
      await pin.guardar('482915');
      expect(almacen.datos['pin_v1'], isNot(a));
    });

    test('rechaza PIN triviales o mal formados', () {
      for (final malo in [
        '000000',
        '111111',
        '123456',
        '654321',
        '234567',
        '121212',
        '12345',
        'abcdef',
        '1234567'
      ]) {
        expect(PinStore.validar(malo), isNotNull, reason: malo);
      }
      expect(PinStore.validar('482915'), isNull);
      expect(() => pin.guardar('123456'), throwsArgumentError);
    });

    test(
        '4 fallos sin espera; del 5.º en adelante espera de 30 s que se duplica',
        () async {
      await pin.guardar('482915');
      for (var i = 1; i <= 4; i++) {
        final r = await pin.verificar('000001');
        expect(r.resultado, ResultadoPin.incorrecto);
        expect(r.esperaHasta, isNull);
      }
      final quinto = await pin.verificar('000001');
      expect(quinto.esperaHasta, ahora.add(const Duration(seconds: 30)));
      // Durante la espera ni el PIN correcto entra.
      expect((await pin.verificar('482915')).resultado, ResultadoPin.esperando);
      ahora = ahora.add(const Duration(seconds: 31));
      final sexto = await pin.verificar('000001');
      expect(sexto.esperaHasta, ahora.add(const Duration(seconds: 60)));
    });

    test(
        'el contador sobrevive a reinicios, el acierto lo reinicia y a los 10 fallos se agota',
        () async {
      await pin.guardar('482915');
      await pin.verificar('000001');
      await pin.verificar('000001');
      final otroProceso = PinStore(almacen,
          iteraciones: 1000, usarIsolate: false, ahora: () => ahora);
      expect((await otroProceso.verificar('000001')).fallos, 3);
      expect((await otroProceso.verificar('482915')).resultado,
          ResultadoPin.correcto);
      expect(almacen.datos.containsKey('pin_fallos'), isFalse);
      for (var i = 0; i < 9; i++) {
        ahora = ahora.add(const Duration(hours: 5));
        await pin.verificar('000001');
      }
      ahora = ahora.add(const Duration(hours: 5));
      expect((await pin.verificar('000001')).resultado, ResultadoPin.agotado);
      expect((await pin.verificar('482915')).resultado, ResultadoPin.agotado);
    });

    test('borrar elimina PIN, contador y biometría', () async {
      await pin.guardar('482915');
      await pin.activarBiometria(true);
      await pin.verificar('000001');
      await pin.borrar();
      expect(almacen.datos.keys.where((k) => k.startsWith('pin_')), isEmpty);
    });
  });

  group('bloqueo de la app', () {
    late Entorno env;
    late BiometriaFalsa bio;
    late Duration reloj;
    late ProviderContainer c;

    setUp(() async {
      env = Entorno(bloqueoReal: true);
      bio = BiometriaFalsa();
      reloj = Duration.zero;
      env.sesionGuardada();
      c = ProviderContainer(overrides: [
        ...env.overrides,
        pinStoreProvider.overrideWithValue(PinStore(env.almacen,
            iteraciones: 1000, usarIsolate: false, ahora: () => ahora)),
        biometriaProvider.overrideWithValue(bio),
        cronometroProvider.overrideWithValue(() => reloj),
      ]);
      addTearDown(c.dispose);
      env.adapter.rutas['POST /auth/refresh'] = (_) => json(200, sesionJson());
    });

    Future<void> conSesionYPin({bool biometria = false}) async {
      await c.read(pinStoreProvider).guardar('482915');
      await c.read(pinStoreProvider).activarBiometria(biometria);
      await c.read(authControllerProvider.notifier).iniciar();
    }

    test('al abrir con sesión y PIN pide desbloqueo antes de la agenda',
        () async {
      await conSesionYPin();
      await c.read(bloqueoControllerProvider.notifier).iniciar();
      expect(c.read(bloqueoControllerProvider).estado, EstadoBloqueo.bloqueada);
      expect(
          decidirRedireccion('/agenda', c.read(authControllerProvider),
              const MfaFlowState(), c.read(bloqueoControllerProvider)),
          '/bloqueo');
      // También mientras se comprueba la sesión (antes del chequeo del tope).
      expect(
          decidirRedireccion(
              '/cargando',
              const AuthState(estado: EstadoSesion.iniciando),
              const MfaFlowState(),
              c.read(bloqueoControllerProvider)),
          '/bloqueo');
    });

    test('sin sesión no hay nada que bloquear; sesión sin PIN obliga a crearlo',
        () async {
      final limpio = Entorno(bloqueoReal: true);
      final c2 = ProviderContainer(overrides: [
        ...limpio.overrides,
        pinStoreProvider.overrideWithValue(
            PinStore(limpio.almacen, iteraciones: 1000, usarIsolate: false)),
      ]);
      addTearDown(c2.dispose);
      await c2.read(bloqueoControllerProvider.notifier).iniciar();
      expect(c2.read(bloqueoControllerProvider).estado,
          EstadoBloqueo.desbloqueada);
      await c
          .read(bloqueoControllerProvider.notifier)
          .iniciar(); // hay sesión y no hay PIN
      expect(c.read(bloqueoControllerProvider).estado,
          EstadoBloqueo.configurarPin);
      expect(
          decidirRedireccion(
              '/agenda',
              const AuthState(estado: EstadoSesion.autenticada),
              const MfaFlowState(),
              c.read(bloqueoControllerProvider)),
          '/bloqueo/configurar');
    });

    test('la biometría desbloquea; si falla o se cancela se usa el PIN',
        () async {
      await conSesionYPin(biometria: true);
      final n = c.read(bloqueoControllerProvider.notifier);
      await n.iniciar();
      expect(c.read(bloqueoControllerProvider).biometria, isTrue);
      bio.resultado = false;
      expect(await n.desbloquearConBiometria(), isFalse);
      expect(c.read(bloqueoControllerProvider).bloqueada, isTrue);
      await n.desbloquearConPin('482915');
      expect(
          c.read(bloqueoControllerProvider).estado, EstadoBloqueo.desbloqueada);
      bio.resultado = true;
      await n.configurar('482915', usarBiometria: true);
      bio.resultado = false;
      n.alPausar();
      reloj = const Duration(minutes: 6);
      c.read(authControllerProvider); // sesión abierta
      await n.alReanudar();
      expect(c.read(bloqueoControllerProvider).bloqueada, isTrue);
      bio.resultado = true;
      expect(await n.desbloquearConBiometria(), isTrue);
      expect(
          c.read(bloqueoControllerProvider).estado, EstadoBloqueo.desbloqueada);
      expect(bio.llamadas, 3);
    });

    test('sin biometría disponible no se ofrece aunque esté activada',
        () async {
      await conSesionYPin(biometria: true);
      bio.hay = false;
      await c.read(bloqueoControllerProvider.notifier).iniciar();
      expect(c.read(bloqueoControllerProvider).biometria, isFalse);
    });

    test(
        'menos de 5 min en segundo plano no bloquea; 5 min o más sí (reloj monotónico)',
        () async {
      await conSesionYPin();
      final n = c.read(bloqueoControllerProvider.notifier);
      await n.iniciar();
      await n.desbloquearConPin('482915');
      n.alPausar();
      reloj = const Duration(minutes: 4, seconds: 59);
      await n.alReanudar();
      expect(
          c.read(bloqueoControllerProvider).estado, EstadoBloqueo.desbloqueada);
      n.alPausar();
      reloj += const Duration(minutes: 5);
      await n.alReanudar();
      expect(c.read(bloqueoControllerProvider).bloqueada, isTrue);
    });

    test(
        'M1: el reloj de pared también cuenta (el monotónico no avanza con el teléfono dormido)',
        () async {
      await conSesionYPin();
      final n = c.read(bloqueoControllerProvider.notifier);
      await n.iniciar();
      await n.desbloquearConPin('482915');
      n.alPausar();
      env.ahora =
          env.ahora.add(const Duration(minutes: 6)); // el monotónico quedó en 0
      await n.alReanudar();
      expect(c.read(bloqueoControllerProvider).bloqueada, isTrue);
    });

    test('M1: si el reloj de pared retrocedió se bloquea (alguien lo movió)',
        () async {
      await conSesionYPin();
      final n = c.read(bloqueoControllerProvider.notifier);
      await n.iniciar();
      await n.desbloquearConPin('482915');
      n.alPausar();
      env.ahora = env.ahora.subtract(const Duration(minutes: 10));
      await n.alReanudar();
      expect(c.read(bloqueoControllerProvider).bloqueada, isTrue);
    });

    test('M1: con ambos relojes por debajo de 5 minutos no se bloquea',
        () async {
      await conSesionYPin();
      final n = c.read(bloqueoControllerProvider.notifier);
      await n.iniciar();
      await n.desbloquearConPin('482915');
      n.alPausar();
      env.ahora = env.ahora.add(const Duration(minutes: 4));
      reloj = const Duration(minutes: 4);
      await n.alReanudar();
      expect(
          c.read(bloqueoControllerProvider).estado, EstadoBloqueo.desbloqueada);
    });

    test(
        'M3: el PIN se guarda antes y la biometría se verifica una vez al activarla',
        () async {
      await c.read(bloqueoControllerProvider.notifier).iniciar(); // sin PIN
      final vistoPin = <bool>[];
      bio.alAutenticar =
          () async => vistoPin.add(await c.read(pinStoreProvider).tienePin());
      await c
          .read(bloqueoControllerProvider.notifier)
          .configurar('482915', usarBiometria: true);
      expect(bio.llamadas, 1);
      expect(vistoPin, [true], reason: 'primero el PIN, luego la biometría');
      expect(await c.read(pinStoreProvider).biometriaActivada(), isTrue);
    });

    test('M3: si la biometría no se verifica no se activa (queda solo el PIN)',
        () async {
      bio.resultado = false;
      await c.read(bloqueoControllerProvider.notifier).iniciar();
      final r = await c
          .read(bloqueoControllerProvider.notifier)
          .configurar('482915', usarBiometria: true);
      expect(r.biometriaActivada, isFalse);
      expect(await c.read(pinStoreProvider).tienePin(), isTrue);
      expect(await c.read(pinStoreProvider).biometriaActivada(), isFalse);
      expect(
          c.read(bloqueoControllerProvider).estado, EstadoBloqueo.desbloqueada);
    });

    test(
        '10 fallos: cierra la sesión (tokens) pero conserva los datos y borra el PIN',
        () async {
      await conSesionYPin();
      env.almacen.datos['dueno_datos_id'] = 'u1';
      final n = c.read(bloqueoControllerProvider.notifier);
      await n.iniciar();
      for (var i = 0; i < 10; i++) {
        ahora = ahora.add(const Duration(hours: 5));
        await n.desbloquearConPin('000001');
      }
      expect(c.read(authControllerProvider).estado, EstadoSesion.sinSesion);
      expect(c.read(avisoLoginProvider), AvisoLogin.pinAgotado);
      expect(env.almacen.datos.containsKey('refresh_token'), isFalse);
      expect(env.datos.borrados, 0); // los datos locales se conservan (UX-3)
      expect(env.almacen.datos['dueno_datos_id'], 'u1');
      expect(await c.read(pinStoreProvider).tienePin(), isFalse);
      // Tras el login completo se pide un PIN nuevo.
      await n.sesionIniciada();
      expect(c.read(bloqueoControllerProvider).estado,
          EstadoBloqueo.configurarPin);
    });

    test('"Olvidé mi PIN" hace lo mismo sin esperar a los 10 fallos', () async {
      await conSesionYPin();
      final n = c.read(bloqueoControllerProvider.notifier);
      await n.iniciar();
      await n.olvideMiPin();
      expect(c.read(authControllerProvider).estado, EstadoSesion.sinSesion);
      expect(env.datos.borrados, 0);
    });
  });

  group('CUENTA_DESACTIVADA (H-10)', () {
    late Entorno env;
    late ProviderContainer c;
    setUp(() {
      env = Entorno();
      c = env.contenedor();
      addTearDown(c.dispose);
      env.sesionGuardada();
      env.almacen.datos['pin_v1'] = 'x';
    });

    test(
        'un 401 con ese código borra datos locales (llave y base), PIN y tokens, sin enviar pendientes',
        () async {
      env.adapter.rutas['GET /agenda/citas'] =
          (_) => json(401, errorJson(401, 'CUENTA_DESACTIVADA'));
      await c.read(authControllerProvider.notifier).iniciar();
      env.sync.pendientes = 3;
      await expectLater(
          c.read(dioProvider).get<dynamic>('/agenda/citas'), throwsA(anything));
      await esperarHasta(
          () => c.read(avisoLoginProvider) == AvisoLogin.cuentaDesactivada);
      expect(env.datos.borrados, 1);
      expect(env.almacen.datos.containsKey('refresh_token'), isFalse);
      expect(env.almacen.datos.containsKey('dueno_datos_id'), isFalse);
      expect(env.almacen.datos.containsKey('pin_v1'), isFalse);
      expect(c.read(authControllerProvider).estado, EstadoSesion.sinSesion);
      expect(c.read(avisoLoginProvider), AvisoLogin.cuentaDesactivada);
      expect(env.sync.sincronizaciones, 0); // no se intentó enviar nada
    });

    test('SESION_INVALIDA conserva los datos locales (UX-3)', () async {
      env.adapter.rutas['GET /agenda/citas'] =
          (_) => json(401, errorJson(401, 'SESION_INVALIDA'));
      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(401, errorJson(401, 'SESION_INVALIDA'));
      await c.read(authControllerProvider.notifier).iniciar();
      await expectLater(
          c.read(dioProvider).get<dynamic>('/agenda/citas'), throwsA(anything));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(env.datos.borrados, 0);
      expect(c.read(avisoLoginProvider), AvisoLogin.sesionExpirada);
    });

    test(
        'también al renovar la sesión: refresh con CUENTA_DESACTIVADA borra todo',
        () async {
      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(401, errorJson(401, 'CUENTA_DESACTIVADA'));
      await c.read(authControllerProvider.notifier).iniciar();
      await esperarHasta(
          () => c.read(avisoLoginProvider) == AvisoLogin.cuentaDesactivada);
      expect(env.datos.borrados, 1);
      expect(c.read(avisoLoginProvider), AvisoLogin.cuentaDesactivada);
      expect(env.almacen.datos.containsKey('refresh_token'), isFalse);
    });
  });
}

// B1 (seguridad): la espera del PIN usa el reloj de pared; si retrocedió no puede dejar al usuario esperando días.
void pruebasEsperaPin() {
  test(
      'B1: si el reloj retrocedió la espera guardada se ignora (no queda bloqueado por un reloj adelantado antes)',
      () async {
    final almacen = FakeAlmacen();
    var ahora = DateTime.utc(2026, 12, 10, 14);
    final pin = PinStore(almacen,
        iteraciones: 1000, usarIsolate: false, ahora: () => ahora);
    await pin.guardar('482915');
    for (var i = 0; i < 5; i++) {
      await pin.verificar('000001'); // el 5.º fija una espera de 30 s
    }
    expect((await pin.verificar('482915')).resultado, ResultadoPin.esperando);
    ahora = ahora.subtract(const Duration(days: 30)); // el reloj retrocedió
    expect((await pin.verificar('482915')).resultado, ResultadoPin.correcto);
  });

  test('B1: sin retroceso la espera sigue vigente y vence con el tiempo',
      () async {
    final almacen = FakeAlmacen();
    var ahora = DateTime.utc(2026, 12, 10, 14);
    final pin = PinStore(almacen,
        iteraciones: 1000, usarIsolate: false, ahora: () => ahora);
    await pin.guardar('482915');
    for (var i = 0; i < 5; i++) {
      await pin.verificar('000001');
    }
    ahora = ahora.add(const Duration(seconds: 10));
    expect((await pin.verificar('482915')).resultado, ResultadoPin.esperando);
    ahora = ahora.add(const Duration(seconds: 25));
    expect((await pin.verificar('482915')).resultado, ResultadoPin.correcto);
  });
}
