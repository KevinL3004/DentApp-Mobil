import 'package:dentapp_mobile/core/config/env.dart';
import 'package:dentapp_mobile/core/theme/app_theme.dart';
import 'package:dentapp_mobile/features/agenda/presentation/aviso_page.dart'
    show lanzadorProvider;
import 'package:dentapp_mobile/features/cuenta/presentation/cuenta_page.dart';
import 'package:dentapp_mobile/features/legal/presentation/enlaces_legales.dart';
import 'package:dentapp_mobile/features/portal/data/portal_auth_controller.dart';
import 'package:dentapp_mobile/features/portal/portal_rutas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../support/fakes.dart';

const _priv = 'https://dentapp.example/privacidad';
const _term = 'https://dentapp.example/terminos';

void main() {
  group('Env.urlLegalValida (falla cerrado)', () {
    test('acepta https absoluta', () {
      expect(Env.urlLegalValida(_priv, depuracion: false), Uri.parse(_priv));
      expect(Env.urlLegalValida('  $_priv  ', depuracion: false), isNotNull);
    });

    test('rechaza vacío, http, otros esquemas y URLs sin host en release', () {
      for (final u in [
        '',
        '   ',
        'http://dentapp.example/privacidad',
        'javascript:alert(1)',
        'file:///etc/passwd',
        'intent://x#Intent;scheme=https;end',
        'dentapp.example/privacidad',
        'https://',
        'https:///solo-ruta',
        'https://[::1',
        'https://${'a' * 2100}.com',
      ]) {
        expect(Env.urlLegalValida(u, depuracion: false), isNull, reason: u);
      }
    });

    test('en depuración se admite http, pero no otros esquemas', () {
      expect(Env.urlLegalValida('http://localhost:8080/p', depuracion: true),
          isNotNull);
      expect(
          Env.urlLegalValida('javascript:alert(1)', depuracion: true), isNull);
      expect(Env.urlLegalValida('ftp://x.example/p', depuracion: true), isNull);
    });

    test('sin --dart-define las constantes de entorno están vacías', () {
      expect(Env.privacidadUrl, isEmpty);
      expect(Env.terminosUrl, isEmpty);
      final cfg = ConfigEnlacesLegales.desdeEntorno(depuracion: false);
      expect(cfg.privacidad, isNull);
      expect(cfg.terminos, isNull);
    });
  });

  group('EnlacesLegales', () {
    Future<List<Uri>> montar(WidgetTester tester, ConfigEnlacesLegales cfg,
        {bool lanza = true, bool lanzaExcepcion = false}) async {
      final abiertos = <Uri>[];
      await tester.pumpWidget(ProviderScope(
        overrides: [
          enlacesLegalesProvider.overrideWithValue(cfg),
          lanzadorProvider.overrideWithValue((u) async {
            if (lanzaExcepcion) throw StateError('sin navegador');
            abiertos.add(u);
            return lanza;
          }),
        ],
        child: const MaterialApp(
            home: Scaffold(body: Center(child: EnlacesLegales()))),
      ));
      return abiertos;
    }

    testWidgets('con URLs válidas abre cada una en el navegador externo',
        (tester) async {
      final abiertos = await montar(
          tester,
          ConfigEnlacesLegales(
              privacidad: Uri.parse(_priv), terminos: Uri.parse(_term)));
      await tester.tap(find.text('Política de privacidad'));
      await tester.pump();
      await tester.tap(find.text('Términos de uso'));
      await tester.pump();
      expect(abiertos, [Uri.parse(_priv), Uri.parse(_term)]);
    });

    testWidgets('sin URL válida los enlaces quedan deshabilitados y no abren',
        (tester) async {
      final abiertos = await montar(tester, const ConfigEnlacesLegales());
      expect(
          find.text('Política de privacidad (no disponible)'), findsOneWidget);
      expect(find.text('Términos de uso (no disponible)'), findsOneWidget);
      for (final b in tester.widgetList<TextButton>(find.byType(TextButton))) {
        expect(b.onPressed, isNull);
      }
      await tester.tap(find.text('Términos de uso (no disponible)'),
          warnIfMissed: false);
      await tester.pump();
      expect(abiertos, isEmpty);
    });

    testWidgets('si solo una URL es válida, la otra queda deshabilitada',
        (tester) async {
      await montar(tester, ConfigEnlacesLegales(privacidad: Uri.parse(_priv)));
      expect(find.text('Política de privacidad'), findsOneWidget);
      expect(find.text('Términos de uso (no disponible)'), findsOneWidget);
    });

    testWidgets('si el sistema no puede abrirla, muestra la dirección copiable',
        (tester) async {
      await montar(tester, ConfigEnlacesLegales(privacidad: Uri.parse(_priv)),
          lanza: false);
      await tester.tap(find.text('Política de privacidad'));
      await tester.pump();
      expect(find.textContaining(_priv), findsOneWidget);
    });

    testWidgets('una excepción del lanzador no rompe la pantalla',
        (tester) async {
      await montar(tester, ConfigEnlacesLegales(privacidad: Uri.parse(_priv)),
          lanzaExcepcion: true);
      await tester.tap(find.text('Política de privacidad'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('No pudimos abrir el enlace'), findsOneWidget);
    });
  });

  group('accesos en las pantallas', () {
    late Entorno e;
    setUp(() => e = Entorno()..ahora = DateTime.utc(2026, 12, 25, 18));

    Future<List<Uri>> abrir(
        WidgetTester tester, Widget Function() pantalla) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final abiertos = <Uri>[];
      final c = ProviderContainer(overrides: [
        ...e.overrides,
        enlacesLegalesProvider.overrideWithValue(ConfigEnlacesLegales(
            privacidad: Uri.parse(_priv), terminos: Uri.parse(_term))),
        lanzadorProvider.overrideWithValue((u) async {
          abiertos.add(u);
          return true;
        }),
      ]);
      addTearDown(c.dispose);
      await c.read(portalAuthControllerProvider.notifier).iniciar();
      final router = GoRouter(initialLocation: '/inicio', routes: [
        ...rutasPortal,
        GoRoute(path: '/inicio', builder: (_, __) => pantalla()),
        GoRoute(path: '/login', builder: (_, __) => const SizedBox()),
      ]);
      addTearDown(router.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: router,
          supportedLocales: const [Locale('es', 'GT'), Locale('es')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      return abiertos;
    }

    Future<void> cerrar(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('«Entrar» del portal muestra ambos enlaces y los abre',
        (tester) async {
      final abiertos = await abrir(tester, () => const SizedBox());
      final router = GoRouter.of(tester.element(find.byType(SizedBox).first));
      router.go(rutaPortalEntrar);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Política de privacidad'));
      await tester.tap(find.text('Política de privacidad'));
      await tester.tap(find.text('Términos de uso'));
      await tester.pump();
      expect(abiertos, [Uri.parse(_priv), Uri.parse(_term)]);
      await cerrar(tester);
    });

    testWidgets('el registro del portal los muestra en el paso de términos',
        (tester) async {
      e.adapter.rutas['GET /portal/clinicas/sonrisa'] =
          (_) => json(200, {'nombre': 'Clínica Sonrisa'});
      final abiertos = await abrir(tester, () => const SizedBox());
      GoRouter.of(tester.element(find.byType(SizedBox).first))
          .go(rutaPortalRegistro);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).at(0), 'sonrisa');
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();
      // Paso 1: datos.
      await tester.enterText(find.byType(TextFormField).at(0), 'Ana');
      await tester.enterText(find.byType(TextFormField).at(1), 'López');
      await tester.tap(find.text('Fecha de nacimiento'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ACEPTAR'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).at(2), '55512345');
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      // Paso 2: contraseña.
      await tester.enterText(
          find.byType(TextFormField).at(0), 'una frase muy larga 123');
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      // Paso 3: términos.
      expect(find.text('Acepto los términos y el aviso de privacidad'),
          findsOneWidget);
      await tester.tap(find.text('Política de privacidad'));
      await tester.tap(find.text('Términos de uso'));
      await tester.pump();
      expect(abiertos, [Uri.parse(_priv), Uri.parse(_term)]);
      await cerrar(tester);
    });

    testWidgets('«Cuenta» del paciente los muestra y los abre', (tester) async {
      e.almacen.datos['portal_refresh_token'] = 'pr-1';
      e.almacen.datos['portal_access_token'] = 'pa-1';
      e.almacen.datos['portal_ultima_actividad'] =
          e.ahora.millisecondsSinceEpoch.toString();
      e.adapter.rutas['GET /portal/cuenta'] = (_) => json(200, {
            'nombres': 'Ana María',
            'apellidos': 'López',
            'celular': '55512345',
            'correo': null,
            'solicitudes': [],
            'enlaces': [],
          });
      final abiertos = await abrir(tester, () => const SizedBox());
      GoRouter.of(tester.element(find.byType(SizedBox).first))
          .go('/portal/mi-cuenta');
      await tester.pumpAndSettle();
      expect(find.text('Eliminar mi cuenta'), findsOneWidget);
      await tester.ensureVisible(find.text('Términos de uso'));
      await tester.tap(find.text('Política de privacidad'));
      await tester.tap(find.text('Términos de uso'));
      await tester.pump();
      expect(abiertos, [Uri.parse(_priv), Uri.parse(_term)]);
      await cerrar(tester);
    });

    testWidgets('«Mi cuenta» del personal los muestra y los abre',
        (tester) async {
      final abiertos = await abrir(tester, () => const CuentaPage());
      await tester.ensureVisible(find.text('Términos de uso'));
      await tester.tap(find.text('Política de privacidad'));
      await tester.tap(find.text('Términos de uso'));
      await tester.pump();
      expect(abiertos, [Uri.parse(_priv), Uri.parse(_term)]);
      await cerrar(tester);
    });
  });
}
