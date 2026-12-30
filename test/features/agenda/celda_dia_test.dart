import 'dart:io';
import 'dart:math' as math;

import 'package:dentapp_mobile/core/theme/app_theme.dart';
import 'package:dentapp_mobile/features/agenda/presentation/celda_dia.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fakes.dart';
import 'agenda_widgets_test.dart' show abrir;

/// Con Ahem (la letra de las pruebas) cada dígito mide 1 em: no sirve para comprobar si el número
/// cabe. Se carga Roboto del SDK (mismas métricas que la app); sin ella solo se exige no desbordar.
Future<bool> cargarRoboto() async {
  final raiz = Platform.environment['FLUTTER_ROOT'];
  if (raiz == null) return false;
  final f = File('$raiz/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf');
  if (!f.existsSync()) return false;
  final l = FontLoader('Roboto')
    ..addFont(Future.value(ByteData.view(f.readAsBytesSync().buffer)));
  await l.load();
  return true;
}

class _Caso {
  const _Caso(this.dia,
      {this.citas = 0,
      this.hoy = false,
      this.sel = false,
      this.fuera = false,
      this.icono = Icons.circle_outlined});
  final int dia;
  final int citas;
  final bool hoy, sel, fuera;
  final IconData icono;
}

const _casos = [
  _Caso(1),
  _Caso(2, hoy: true, citas: 1, icono: Icons.circle),
  _Caso(9, sel: true, citas: 2),
  _Caso(10, hoy: true, sel: true, citas: 1),
  _Caso(15, fuera: true),
  _Caso(28, citas: 12, icono: Icons.circle),
  _Caso(31, icono: Icons.block),
];

Widget _app(Brightness b, double escala, double altoFila) => MaterialApp(
      theme: b == Brightness.light ? AppTheme.light() : AppTheme.dark(),
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(escala)),
        child: child!,
      ),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topCenter,
          child: Row(children: [
            for (final k in _casos)
              Expanded(
                child: SizedBox(
                  height: altoFila,
                  child: CeldaDia(
                    key: ValueKey('c${k.dia}'),
                    dia: k.dia,
                    etiqueta: 'día ${k.dia}',
                    icono: k.icono,
                    citas: k.citas,
                    esHoy: k.hoy,
                    seleccionado: k.sel,
                    fuera: k.fuera,
                  ),
                ),
              ),
          ]),
        ),
      ),
    );

void main() {
  late bool roboto;
  setUpAll(() async => roboto = await cargarRoboto());

  for (final b in Brightness.values) {
    for (final (escala, mes) in [
      (1.0, true),
      (1.0, false),
      (1.3, true),
      (1.8, true),
      (1.8, false),
    ]) {
      testWidgets(
          'celda de día en 360x640, texto x$escala, ${mes ? 'mes' : 'semana'}, '
          '${b.name}: el número cabe completo y centrado en su círculo, sin desbordar',
          (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        // Misma fórmula de altura de fila que la agenda.
        final alto = (mes ? 52.0 : 56.0) * (escala > 1 ? escala : 1);
        await tester.pumpWidget(_app(b, escala, alto));
        expect(tester.takeException(), isNull);

        for (final k in _casos) {
          final celda = find.byKey(ValueKey('c${k.dia}'));
          final r = tester.getRect(celda);
          // Área táctil: toda la casilla, >= 48 dp.
          expect(r.width, greaterThanOrEqualTo(48),
              reason: 'ancho día ${k.dia}');
          expect(r.height, greaterThanOrEqualTo(48),
              reason: 'alto día ${k.dia}');

          final circulo = find.descendant(
              of: celda,
              matching: find.byWidgetPredicate((w) =>
                  w is Container &&
                  w.decoration is BoxDecoration &&
                  (w.decoration! as BoxDecoration).shape == BoxShape.circle));
          final rc = tester.getRect(circulo);
          expect(rc.width, closeTo(rc.height, 0.01), reason: 'círculo redondo');
          expect(r.contains(rc.topLeft) && r.contains(rc.bottomRight), isTrue,
              reason: 'el círculo no sale de su casilla (día ${k.dia})');

          final rt = tester.getRect(
              find.descendant(of: celda, matching: find.text('${k.dia}')));
          expect((rt.center - rc.center).dx.abs(), lessThan(1),
              reason: 'centrado horizontal día ${k.dia}');
          expect((rt.center - rc.center).dy.abs(), lessThan(1.5),
              reason: 'centrado vertical día ${k.dia}');
          if (roboto) {
            // Las cuatro esquinas del cuadro del texto caen dentro del círculo.
            final radio = rc.width / 2;
            for (final p in [
              rt.topLeft,
              rt.topRight,
              rt.bottomLeft,
              rt.bottomRight
            ]) {
              expect((p - rc.center).distance, lessThanOrEqualTo(radio + 0.5),
                  reason: 'el número ${k.dia} se sale del círculo');
            }
          }

          // El símbolo de estado queda debajo del círculo, fuera de él.
          final ri = tester
              .getRect(find.descendant(of: celda, matching: find.byType(Icon)));
          expect(ri.top, greaterThanOrEqualTo(rc.bottom - 0.01),
              reason: 'indicador bajo el círculo (día ${k.dia})');
          expect(r.contains(ri.bottomRight), isTrue);
          // El conteo (si hay) también va debajo; desde x1.6 se omite y queda el símbolo.
          final conteo =
              find.descendant(of: celda, matching: find.text('${k.citas}'));
          if (k.citas > 0 && escala < 1.6) {
            expect(conteo, findsOneWidget);
            expect(tester.getRect(conteo).top,
                greaterThanOrEqualTo(rc.bottom - 0.01));
          } else if (k.citas > 1) {
            expect(conteo, findsNothing);
          }
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('el círculo crece con la escala de texto y nunca baja de 36 dp',
      (tester) async {
    expect(CeldaDia.diametro(TextScaler.noScaling), 36);
    expect(CeldaDia.diametro(const TextScaler.linear(1.8)),
        greaterThan(CeldaDia.diametro(TextScaler.noScaling)));
    // Ancho de una casilla de 360 dp / 7: el círculo a x1.8 cabe.
    expect(CeldaDia.diametro(const TextScaler.linear(1.8)), lessThan(360 / 7));
  });

  testWidgets('hoy sin selección lleva borde; seleccionado va relleno',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(Brightness.light, 1, 52));
    BoxDecoration deco(int dia) {
      final w = tester.widget<Container>(find.descendant(
          of: find.byKey(ValueKey('c$dia')),
          matching: find.byWidgetPredicate((w) =>
              w is Container &&
              w.decoration is BoxDecoration &&
              (w.decoration! as BoxDecoration).shape == BoxShape.circle)));
      return w.decoration! as BoxDecoration;
    }

    expect(deco(2).border, isNotNull);
    expect(deco(2).color, isNull);
    expect(deco(9).color, AppTheme.light().colorScheme.primary);
    expect(deco(9).border, isNull);
    expect(deco(1).color, isNull);
    expect(deco(1).border, isNull);
  });

  for (final escala in [1.0, 1.8]) {
    testWidgets(
        'agenda en 360x640, texto x$escala, vista Mes: sin desbordes y tocar un día lo selecciona',
        (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = escala;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final env = Entorno();
      await abrir(tester, env);
      tester.view.physicalSize = const Size(360, 640);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mes'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final celdas = find.byType(CeldaDia);
      expect(celdas, findsWidgets);
      for (final e in celdas.evaluate()) {
        final s = tester.getSize(find.byElementPredicate((x) => x == e));
        expect(math.min(s.width, s.height), greaterThanOrEqualTo(48),
            reason: 'área táctil de cada día >= 48 dp');
      }
      // Tocar fuera del número, en la esquina de la casilla, también selecciona.
      final c15 = find
          .byWidgetPredicate((w) => w is CeldaDia && w.dia == 15 && !w.fuera);
      await tester.ensureVisible(c15);
      await tester.pumpAndSettle();
      final r = tester.getRect(c15);
      await tester.tapAt(r.topLeft + const Offset(3, 3));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<CeldaDia>(find.byWidgetPredicate(
                  (w) => w is CeldaDia && w.dia == 15 && !w.fuera))
              .seleccionado,
          isTrue);
      expect(tester.takeException(), isNull);
    });
  }
}
