import 'package:dentapp_mobile/app.dart';
import 'package:dentapp_mobile/core/theme/app_colors.dart';
import 'package:dentapp_mobile/core/theme/app_theme.dart';
import 'package:dentapp_mobile/core/theme/tema_provider.dart';
import 'package:dentapp_mobile/core/widgets/estado_vista.dart';
import 'package:dentapp_mobile/features/cuenta/presentation/apariencia_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fakes.dart';

/// Luminancia relativa WCAG 2.x y razón de contraste.
double _lum(Color c) {
  double f(double v) => v <= 0.03928 ? v / 12.92 : _pow((v + 0.055) / 1.055);
  return 0.2126 * f(c.red / 255) +
      0.7152 * f(c.green / 255) +
      0.0722 * f(c.blue / 255);
}

double _pow(double b) => b <= 0 ? 0 : _exp(2.4 * _ln(b));
double _ln(double x) => x == 1 ? 0 : _lnImpl(x);
double _lnImpl(double x) {
  // ln por serie de atanh: suficiente para contrastes (error < 1e-9).
  final y = (x - 1) / (x + 1);
  var suma = 0.0, t = y;
  for (var i = 1; i < 200; i += 2) {
    suma += t / i;
    t *= y * y;
  }
  return 2 * suma;
}

double _exp(double x) {
  var suma = 1.0, t = 1.0;
  for (var i = 1; i < 60; i++) {
    t *= x / i;
    suma += t;
  }
  return suma;
}

double _contraste(Color a, Color b) {
  final l1 = _lum(a), l2 = _lum(b);
  return (l1 > l2 ? l1 + 0.05 : l2 + 0.05) / (l1 > l2 ? l2 + 0.05 : l1 + 0.05);
}

void main() {
  group('proveedor de tema', () {
    test('por defecto es Sistema', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(c.read(temaProvider), ThemeMode.system);
    });

    test('elegir cambia el estado y lo guarda solo en el dispositivo',
        () async {
      final env = Entorno();
      final c = env.contenedor();
      addTearDown(c.dispose);
      await c.read(temaProvider.notifier).elegir(ThemeMode.dark);
      expect(c.read(temaProvider), ThemeMode.dark);
      expect(env.almacen.datos[claveTema], 'oscuro');
      await c.read(temaProvider.notifier).elegir(ThemeMode.light);
      expect(env.almacen.datos[claveTema], 'claro');
    });

    test('leerTema: valores válidos, ausente y basura caen en Sistema',
        () async {
      final a = FakeAlmacen();
      expect(await leerTema(a), ThemeMode.system);
      a.datos[claveTema] = 'oscuro';
      expect(await leerTema(a), ThemeMode.dark);
      a.datos[claveTema] = 'claro';
      expect(await leerTema(a), ThemeMode.light);
      a.datos[claveTema] = 'otro';
      expect(await leerTema(a), ThemeMode.system);
    });
  });

  group('tokens', () {
    test('contrastes AA de los pares principales en claro y oscuro', () {
      for (final c in [DentappColors.light, DentappColors.dark]) {
        expect(_contraste(c.text, c.bg), greaterThanOrEqualTo(4.5));
        expect(_contraste(c.text, c.surface), greaterThanOrEqualTo(4.5));
        expect(_contraste(c.textMuted, c.surface), greaterThanOrEqualTo(4.5));
        expect(_contraste(c.primary, c.surface), greaterThanOrEqualTo(4.5));
        expect(_contraste(c.onPrimary, c.primary), greaterThanOrEqualTo(4.5));
        expect(_contraste(c.border, c.surface), greaterThanOrEqualTo(3));
        expect(_contraste(c.error, c.surface), greaterThanOrEqualTo(4.5));
        expect(_contraste(c.warning, c.surface), greaterThanOrEqualTo(4.5));
      }
      expect(DentappColors.dark.primary, const Color(0xFF5CC0CD));
    });

    test('AppTheme lleva la extensión y botones outline por defecto', () {
      for (final t in [AppTheme.light(), AppTheme.dark()]) {
        expect(t.extension<DentappColors>(), isNotNull);
        expect(t.useMaterial3, isTrue);
        expect(t.outlinedButtonTheme.style, isNotNull);
      }
      expect(AppTheme.light().brightness, Brightness.light);
      expect(AppTheme.dark().brightness, Brightness.dark);
    });
  });

  group('la app arranca en cada tema', () {
    Future<Brightness> arrancar(WidgetTester tester, ThemeMode modo,
        {Brightness sistema = Brightness.light}) async {
      tester.platformDispatcher.platformBrightnessTestValue = sistema;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final env = Entorno()..sesionGuardada();
      env.adapter.rutas['POST /auth/refresh'] = (o) => sinRed(o);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          ...env.overrides,
          temaInicialProvider.overrideWithValue(modo)
        ],
        child: const DentApp(),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Agenda'), findsOneWidget);
      return Theme.of(tester.element(find.text('Agenda'))).brightness;
    }

    testWidgets(
        'claro',
        (t) async => expect(
            await arrancar(t, ThemeMode.light, sistema: Brightness.dark),
            Brightness.light));
    testWidgets(
        'oscuro',
        (t) async =>
            expect(await arrancar(t, ThemeMode.dark), Brightness.dark));
    testWidgets('sistema sigue al dispositivo', (t) async {
      expect(await arrancar(t, ThemeMode.system, sistema: Brightness.dark),
          Brightness.dark);
    });
  });

  testWidgets(
      'Apariencia: elegir Oscuro cambia el tema al instante y se guarda',
      (tester) async {
    final env = Entorno();
    await tester.pumpWidget(ProviderScope(
      overrides: env.overrides,
      child: Consumer(
        builder: (c, ref, _) => MaterialApp(
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: ref.watch(temaProvider),
          home: const AparienciaPage(),
        ),
      ),
    ));
    expect(find.text('Igual que el dispositivo'), findsOneWidget);
    expect(find.text('Claro'), findsOneWidget);
    await tester.tap(find.text('Oscuro'));
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(find.byType(AparienciaPage))).brightness,
        Brightness.dark);
    expect(env.almacen.datos[claveTema], 'oscuro');
  });

  group('EstadoVista', () {
    Future<void> montar(WidgetTester t, Widget w) => t.pumpWidget(
        MaterialApp(theme: AppTheme.dark(), home: Scaffold(body: w)));

    testWidgets('vacío', (t) async {
      await montar(t, const EstadoVista.vacio(mensaje: 'Nada por aquí'));
      expect(find.text('Nada por aquí'), findsOneWidget);
    });

    testWidgets('carga', (t) async {
      await montar(t, const EstadoVista.cargando());
      expect(find.text('Cargando…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('error con acción outline', (t) async {
      var reintentos = 0;
      await montar(
          t, EstadoVista.error(mensaje: 'Falló', alAccion: () => reintentos++));
      expect(find.widgetWithText(OutlinedButton, 'Reintentar'), findsOneWidget);
      await t.tap(find.text('Reintentar'));
      expect(reintentos, 1);
    });
  });
}
