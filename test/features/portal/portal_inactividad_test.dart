import 'dart:async';

import 'package:dentapp_mobile/app.dart';
import 'package:dentapp_mobile/core/router/app_router.dart' show routerProvider;
import 'package:dentapp_mobile/features/auth/auth_controller.dart';
import 'package:dentapp_mobile/features/auth/domain/tipo_sesion.dart';
import 'package:dentapp_mobile/features/portal/data/inactividad_portal.dart';
import 'package:dentapp_mobile/features/portal/data/portal_auth_controller.dart';
import 'package:dentapp_mobile/features/portal/portal_rutas.dart'
    show rutaPortalEntrar;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../support/fakes.dart';
import 'portal_ui_test.dart' show cuentaPortalJson, citaJson;

const _titulo = 'Tu sesión va a cerrarse por inactividad';
const _avisoLogin = 'Cerramos tu sesión por inactividad. Entra de nuevo.';

void main() {
  late Entorno e;

  setUp(() {
    e = Entorno()..ahora = DateTime.utc(2026, 12, 25, 18);
    e.adapter.rutas['GET /portal/cuenta'] =
        (_) => json(200, cuentaPortalJson());
    e.adapter.rutas['GET /portal/enlaces/e1/citas'] =
        (_) => json(200, [citaJson()]);
    e.adapter.rutas['POST /portal/auth/logout'] = (_) => sinCuerpo(204);
  });

  /// Abre la app real con una sesión de paciente guardada (reloj falso: `e.ahora` + `pump`).
  /// [marcaHace]: antigüedad de la última actividad guardada (matar y reabrir la app).
  Future<ProviderContainer> abrir(WidgetTester tester,
      {Duration marcaHace = Duration.zero, bool sinMarca = false}) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    e.almacen.datos['portal_refresh_token'] = 'pr-1';
    e.almacen.datos['portal_access_token'] = 'pa-1';
    if (!sinMarca) {
      e.almacen.datos['portal_ultima_actividad'] =
          e.ahora.subtract(marcaHace).millisecondsSinceEpoch.toString();
    }
    await tester.pumpWidget(
        ProviderScope(overrides: e.overrides, child: const DentApp()));
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(DentApp)));
  }

  /// El reloj y el tiempo de la prueba avanzan juntos.
  Future<void> avanzar(WidgetTester tester, Duration d) async {
    e.ahora = e.ahora.add(d);
    await tester.pump(d);
  }

  Future<void> cerrar(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  int latidos() => e.adapter.contar('GET /portal/cuenta');

  group('inactividad del portal', () {
    testWidgets('aviso a los 28 min, no antes', (tester) async {
      await abrir(tester);
      expect(find.text('Hola, Ana'), findsOneWidget);
      await avanzar(tester, const Duration(minutes: 27, seconds: 59));
      expect(find.text(_titulo), findsNothing);
      await avanzar(tester, const Duration(seconds: 1));
      expect(find.text(_titulo), findsOneWidget);
      expect(
          find.textContaining('cerraremos tu sesión en 2:00.'), findsOneWidget);
      expect(find.text('Seguir'), findsOneWidget);
      expect(find.text('Cerrar sesión'), findsWidgets);
      await cerrar(tester);
    });

    testWidgets(
        'la cuenta regresiva baja y a los 30 min cierra: tokens y memoria fuera, a /portal/entrar',
        (tester) async {
      final c = await abrir(tester);
      await avanzar(tester, const Duration(minutes: 28));
      await avanzar(tester, const Duration(seconds: 30));
      expect(find.textContaining('en 1:30.'), findsOneWidget);
      await avanzar(tester, const Duration(seconds: 89));
      expect(find.text(_titulo), findsOneWidget);
      expect(c.read(portalAuthControllerProvider).autenticada, isTrue);
      await avanzar(tester, const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(c.read(portalAuthControllerProvider).autenticada, isFalse);
      expect(
          e.almacen.datos.keys.where((k) => k.startsWith('portal_')), isEmpty);
      expect(find.text(_titulo), findsNothing);
      expect(find.text(_avisoLogin), findsOneWidget);
      expect(
          GoRouter.of(tester.element(find.text(_avisoLogin)))
              .state
              .matchedLocation,
          '/portal/entrar');
      expect(find.text('Hola, Ana'), findsNothing);
      // La revocación en el servidor va con el access ya retirado del teléfono.
      final logout = e.adapter.peticiones
          .lastWhere((p) => p.path == '/portal/auth/logout');
      expect(logout.headers['Authorization'], 'Bearer pa-1');
      await cerrar(tester);
    });

    testWidgets('«Seguir» reinicia el conteo y avisa al servidor',
        (tester) async {
      final c = await abrir(tester);
      await avanzar(tester, const Duration(minutes: 28));
      final antes = latidos();
      await tester.tap(find.text('Seguir'));
      await tester.pumpAndSettle();
      expect(latidos(), antes + 1);
      expect(find.text(_titulo), findsNothing);
      // 29 min más (31 desde el inicio): sigue abierta y sin aviso.
      await avanzar(tester, const Duration(minutes: 27, seconds: 59));
      expect(find.text(_titulo), findsNothing);
      expect(c.read(portalAuthControllerProvider).autenticada, isTrue);
      await avanzar(tester, const Duration(seconds: 1));
      expect(find.text(_titulo), findsOneWidget);
      expect(find.textContaining('en 2:00.'), findsOneWidget);
      await cerrar(tester);
    });

    testWidgets('«Cerrar sesión» del aviso cierra ya', (tester) async {
      final c = await abrir(tester);
      await avanzar(tester, const Duration(minutes: 28));
      await tester.tap(find.widgetWithText(TextButton, 'Cerrar sesión'));
      await tester.pumpAndSettle();
      expect(c.read(portalAuthControllerProvider).autenticada, isFalse);
      expect(find.text(_titulo), findsNothing);
      await cerrar(tester);
    });

    testWidgets(
        'un toque reinicia el conteo y el latido no va más de una vez cada 5 min',
        (tester) async {
      await abrir(tester);
      final base = latidos();
      await avanzar(tester, const Duration(minutes: 4));
      await tester.tapAt(const Offset(5, 5));
      await tester.pump(const Duration(milliseconds: 50));
      expect(latidos(), base,
          reason: 'faltan menos de 5 min desde la última llamada');
      await avanzar(tester, const Duration(minutes: 16)); // 20 min
      await tester.tapAt(const Offset(5, 5));
      await tester.pump(const Duration(milliseconds: 50));
      expect(latidos(), base + 1);
      await avanzar(tester, const Duration(minutes: 1));
      await tester.tapAt(const Offset(5, 5)); // otro toque a 1 min del anterior
      await tester.pump(const Duration(milliseconds: 50));
      expect(latidos(), base + 1, reason: 'a lo más un latido cada 5 min');
      // Último toque a los 21 min: el aviso llega a los 49 y no a los 28.
      await avanzar(tester, const Duration(minutes: 27, seconds: 59));
      expect(find.text(_titulo), findsNothing);
      await avanzar(tester, const Duration(seconds: 1));
      expect(find.text(_titulo), findsOneWidget);
      await cerrar(tester);
    });

    testWidgets('navegar también cuenta como actividad', (tester) async {
      final c = await abrir(tester);
      await avanzar(tester, const Duration(minutes: 25));
      GoRouter.of(tester.element(find.text('Hola, Ana'))).go('/portal/citas');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await avanzar(
          tester, const Duration(minutes: 4)); // 29 min desde el inicio
      expect(find.text(_titulo), findsNothing);
      expect(c.read(inactividadPortalProvider).aviso, isFalse);
      await cerrar(tester);
    });

    testWidgets('con el aviso abierto un toque no cuenta como actividad',
        (tester) async {
      final c = await abrir(tester);
      await avanzar(tester, const Duration(minutes: 28));
      await tester.tapAt(const Offset(5, 5));
      await tester.pump();
      expect(find.text(_titulo), findsOneWidget);
      await avanzar(tester, const Duration(minutes: 2));
      await tester.pumpAndSettle();
      expect(c.read(portalAuthControllerProvider).autenticada, isFalse);
      await cerrar(tester);
    });

    testWidgets(
        'al volver del segundo plano tras 30 min o más cierra de inmediato (marca de reloj, no timer)',
        (tester) async {
      final c = await abrir(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      e.ahora = e.ahora.add(
          const Duration(minutes: 31)); // el timer no corrió: solo la hora real
      expect(c.read(portalAuthControllerProvider).autenticada, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(c.read(portalAuthControllerProvider).autenticada, isFalse);
      expect(
          e.almacen.datos.keys.where((k) => k.startsWith('portal_')), isEmpty);
      expect(find.text(_avisoLogin), findsOneWidget);
      await cerrar(tester);
    });

    testWidgets(
        'al volver tras 29 min muestra el aviso con lo que falta, sin cerrar',
        (tester) async {
      final c = await abrir(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      e.ahora = e.ahora.add(const Duration(minutes: 29));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.text(_titulo), findsOneWidget);
      expect(find.textContaining('en 1:00.'), findsOneWidget);
      expect(c.read(portalAuthControllerProvider).autenticada, isTrue);
      await cerrar(tester);
    });

    testWidgets('al volver antes de 28 min no pasa nada', (tester) async {
      final c = await abrir(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      e.ahora = e.ahora.add(const Duration(minutes: 10));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.text(_titulo), findsNothing);
      expect(c.read(portalAuthControllerProvider).autenticada, isTrue);
      // El conteo sigue desde la última actividad: el aviso llega a los 28 min totales.
      await avanzar(tester, const Duration(minutes: 18));
      expect(find.text(_titulo), findsOneWidget);
      await cerrar(tester);
    });

    testWidgets(
        'la sesión del personal no se toca: sin sesión de paciente no hay aviso ni cierre',
        (tester) async {
      e.sesionGuardada();
      e.adapter.rutas['POST /auth/refresh'] = (o) => sinRed(o);
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
          ProviderScope(overrides: e.overrides, child: const DentApp()));
      await tester.pumpAndSettle();
      final c = ProviderScope.containerOf(tester.element(find.byType(DentApp)));
      expect(find.text('Agenda'), findsOneWidget);
      await avanzar(tester, const Duration(minutes: 45));
      expect(find.text(_titulo), findsNothing);
      expect(c.read(inactividadPortalProvider).aviso, isFalse);
      expect(c.read(authControllerProvider).autenticada, isTrue);
      expect(e.almacen.datos['refresh_token'], 'refresh-viejo');
      expect(e.adapter.contar('POST /portal/auth/logout'), 0);
      await cerrar(tester);
    });

    testWidgets(
        'el cierre del portal no toca la sesión ni los datos del personal',
        (tester) async {
      // Datos locales del personal que quedaron en el teléfono (UX-3): siguen cifrados y en su sitio.
      e.almacen.datos['dueno_datos_id'] = 'u1';
      final c = await abrir(tester);
      await avanzar(tester, const Duration(minutes: 30));
      await tester.pumpAndSettle();
      expect(c.read(portalAuthControllerProvider).autenticada, isFalse);
      expect(e.almacen.datos['dueno_datos_id'], 'u1');
      expect(e.datos.borrados, 0);
      expect(e.adapter.peticiones.where((p) => p.path.startsWith('/auth/')),
          isEmpty);
      expect(c.read(authControllerProvider).autenticada, isFalse);
      expect(c.read(tipoSesionProvider), TipoSesion.paciente);
      await cerrar(tester);
    });
  });

  group('matar y reabrir la app', () {
    int? marca() =>
        int.tryParse(e.almacen.datos['portal_ultima_actividad'] ?? '');

    testWidgets(
        'con la marca a 31 min cierra la sesión y manda a /portal/entrar',
        (tester) async {
      final c = await abrir(tester, marcaHace: const Duration(minutes: 31));
      await tester.pumpAndSettle();
      expect(c.read(portalAuthControllerProvider).autenticada, isFalse);
      expect(c.read(tipoSesionProvider), TipoSesion.paciente);
      expect(find.text(_avisoLogin), findsOneWidget);
      expect(c.read(routerProvider).routeInformationProvider.value.uri.path,
          rutaPortalEntrar);
      expect(
          e.almacen.datos.keys.where((k) => k.startsWith('portal_')), isEmpty);
      expect(e.adapter.contar('GET /portal/cuenta'), 0);
      await cerrar(tester);
    });

    testWidgets(
        'con la marca a 5 min restaura la sesión y el conteo sigue vivo',
        (tester) async {
      final c = await abrir(tester, marcaHace: const Duration(minutes: 5));
      expect(c.read(portalAuthControllerProvider).autenticada, isTrue);
      expect(find.text('Hola, Ana'), findsOneWidget);
      // Reabrir la app y la navegación inicial cuentan como actividad: el aviso llega 28 min después.
      await avanzar(tester, const Duration(minutes: 27, seconds: 59));
      expect(find.text(_titulo), findsNothing);
      await avanzar(tester, const Duration(seconds: 1));
      expect(find.text(_titulo), findsOneWidget);
      await cerrar(tester);
    });

    testWidgets('sin marca pero con tokens: vencida, cierra (falla cerrado)',
        (tester) async {
      final c = await abrir(tester, sinMarca: true);
      await tester.pumpAndSettle();
      expect(c.read(portalAuthControllerProvider).autenticada, isFalse);
      expect(find.text(_avisoLogin), findsOneWidget);
      expect(e.almacen.datos.containsKey('portal_refresh_token'), isFalse);
      await cerrar(tester);
    });

    testWidgets('un toque guarda la marca, a lo más cada 30 s', (tester) async {
      await abrir(tester);
      final inicial = marca();
      await avanzar(tester, const Duration(seconds: 10));
      await tester.tapAt(const Offset(5, 5));
      await tester.pump(const Duration(milliseconds: 50));
      expect(marca(), inicial,
          reason: 'menos de 30 s desde la última escritura');
      await avanzar(tester, const Duration(seconds: 25));
      await tester.tapAt(const Offset(5, 5));
      await tester.pump(const Duration(milliseconds: 50));
      expect(marca(), e.ahora.millisecondsSinceEpoch);
      await cerrar(tester);
    });

    testWidgets('al pasar a segundo plano guarda la marca sin esperar',
        (tester) async {
      await abrir(tester);
      await avanzar(tester, const Duration(seconds: 5));
      await tester
          .tapAt(const Offset(5, 5)); // dentro del throttle: no se escribe
      await tester.pump(const Duration(milliseconds: 50));
      final ultimoToque = e.ahora.millisecondsSinceEpoch;
      expect(marca(), isNot(ultimoToque));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(milliseconds: 50));
      expect(marca(), ultimoToque);
      await cerrar(tester);
    });

    testWidgets('el logout borra la marca', (tester) async {
      final c = await abrir(tester);
      expect(marca(), isNotNull);
      unawaited(c.read(portalAuthControllerProvider.notifier).cerrarSesion());
      await tester.pumpAndSettle();
      expect(c.read(portalAuthControllerProvider).autenticada, isFalse);
      expect(e.almacen.datos.containsKey('portal_ultima_actividad'), isFalse);
      await cerrar(tester);
    });

    testWidgets('un login nuevo deja la marca guardada', (tester) async {
      await abrir(tester, sinMarca: true);
      await tester.pumpAndSettle();
      expect(e.almacen.datos.containsKey('portal_ultima_actividad'), isFalse);
      e.adapter.rutas['POST /portal/auth/login'] = (_) => json(200, {
            'accessToken': 'pa-2',
            'accessExpiraEn': '2030-01-01T00:00:00.000Z',
            'debeCambiarPassword': false,
            'refreshToken': 'pr-2',
          });
      final c = ProviderScope.containerOf(tester.element(find.byType(DentApp)));
      unawaited(c
          .read(portalAuthControllerProvider.notifier)
          .iniciarSesion('55512345', 'Clave-segura-123'));
      await tester.pumpAndSettle();
      expect(marca(), e.ahora.millisecondsSinceEpoch);
      await cerrar(tester);
    });
  });

  test('las reglas del portal coinciden con la web', () {
    expect(avisoInactividadPortal, const Duration(minutes: 28));
    expect(cierreInactividadPortal, const Duration(minutes: 30));
    expect(latidoMinimoPortal, const Duration(minutes: 5));
    expect(rutaPortalEntrar, '/portal/entrar');
    expect(escrituraActividadMinima, const Duration(seconds: 30));
  });
}
