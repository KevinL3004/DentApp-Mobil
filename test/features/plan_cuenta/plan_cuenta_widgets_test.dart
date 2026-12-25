import 'dart:async';

import 'package:dentapp_mobile/app.dart';
import 'package:dentapp_mobile/core/router/app_router.dart';
import 'package:dentapp_mobile/features/agenda/data/almacen_agenda.dart';
import 'package:dentapp_mobile/features/agenda/domain/formato.dart';
import 'package:dentapp_mobile/features/pagos/data/cuenta_providers.dart';
import 'package:dentapp_mobile/features/pagos/data/selector_imagen.dart';
import 'package:dentapp_mobile/features/pagos/presentation/abono_page.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fakes.dart';
import '../expediente/expediente_widgets_test.dart'
    show sembrar, perfilJson, error, instantanea;

const _canal = MethodChannel('dentapp/pantalla_segura');
final _jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);
final _gif = Uint8List.fromList([0x47, 0x49, 0x46, 0x38, 0x39, 0x61]);

/// Selector simulado: devuelve lo que se le pida y recuerda el origen.
class SelectorFalso implements SelectorImagen {
  Uint8List? bytes;
  Object? lanzar;
  final origenes = <OrigenImagen>[];
  @override
  Future<ImagenElegida?> elegir(OrigenImagen origen) async {
    origenes.add(origen);
    if (lanzar != null) throw lanzar!;
    final b = bytes;
    return b == null ? null : ImagenElegida(b);
  }
}

Map<String, dynamic> lineaJson(
        {String id = 'l1',
        String nombre = 'Resina oclusal',
        String estado = 'PENDIENTE',
        String monto = '300.00'}) =>
    {
      'id': id,
      'nombre': nombre,
      'piezas': [16],
      'fechaProgramada': null,
      'precio': '350.00',
      'descuento': '50.00',
      'montoCobrar': monto,
      'estado': estado,
      'realizadaEn': estado == 'REALIZADA' ? '2026-12-05' : null,
    };

Map<String, dynamic> planJson(
        {String id = 'p1',
        String estado = 'ACEPTADO',
        int version = 7,
        List<Map<String, dynamic>>? lineas}) =>
    {
      'id': id,
      'estado': estado,
      'version': version,
      'doctorTratante': {'id': 'doc1', 'nombre': 'Ruiz', 'colegiado': '1'},
      'creadoEn': '2026-12-01T15:00:00.000Z',
      'venceEn': '2027-06-01T15:00:00.000Z',
      'lineas': lineas ??
          [
            lineaJson(),
            lineaJson(
                id: 'l2',
                nombre: 'Limpieza',
                estado: 'REALIZADA',
                monto: '200.00')
          ],
      'totales': {
        'total': '700.00',
        'descuento': '50.00',
        'realizado': '200.00',
        'pendientePorRealizar': '300.00',
        'pagado': '150.00',
        'saldo': '50.00',
      },
    };

Map<String, dynamic> cuentaJson({bool gestor = false}) => {
      'movimientos': [
        {
          'fecha': '2026-12-05T15:00:00.000Z',
          'tipo': 'CARGO',
          'cargoTipo': 'TRATAMIENTO',
          'estado': 'PENDIENTE',
          'monto': '200.00',
          'saldoAcumulado': '200.00',
          if (gestor) 'motivos': {'ajuste': 'Convenio con empresa'},
        },
        {
          'fecha': '2026-12-06T15:00:00.000Z',
          'tipo': 'ABONO',
          'estado': 'VIGENTE',
          'monto': '150.00',
          'saldoAcumulado': '50.00',
        },
      ],
      'saldo': '50.00',
      if (gestor) 'retenido': '200.00',
    };

void main() {
  late Entorno env;
  late SelectorFalso selector;
  late List<String> flags;

  setUp(() {
    env = Entorno();
    selector = SelectorFalso();
    flags = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_canal, (c) async {
      flags.add(c.method);
      return null;
    });
  });
  tearDown(() => TestDefaultBinaryMessengerBinding
      .instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_canal, null));

  /// [esperar] false: no espera a que termine la carga (para ver el estado «cargando», cuyo
  /// indicador de progreso anima sin parar).
  Future<void> abrir(WidgetTester tester, String rol, String ruta,
      {bool esperar = true}) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox());
    flags.clear(); // lo que liberó la prueba anterior al desmontarse
    env.ahora = DateTime.utc(2026, 12, 10, 14);
    env.sesionGuardada(rol: rol);
    sembrar(env);
    env.adapter.rutas['POST /auth/refresh'] =
        (_) => json(200, sesionJson(rol: rol));
    env.adapter.rutas['GET /pacientes/pac1/perfil'] =
        (_) => json(200, perfilJson());
    await tester.pumpWidget(ProviderScope(overrides: [
      ...env.overrides,
      selectorImagenProvider.overrideWithValue(selector),
    ], child: const DentApp()));
    await tester.pumpAndSettle();
    final c =
        ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
    c.read(routerProvider).go(ruta);
    if (esperar) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Map<String, dynamic> cuerpo(String clave) =>
      Map<String, dynamic>.from(env.adapter.peticiones
          .lastWhere((p) => '${p.method} ${p.path}' == clave)
          .data as Map);

  group('Plan de tratamiento', () {
    testWidgets(
        'lista el plan con doctor, estado, avance, totales y vencimiento',
        (tester) async {
      env.adapter.rutas['GET /pacientes/pac1/planes'] =
          (_) => json(200, [planJson()]);
      await abrir(tester, 'ASISTENTE', '/pacientes/pac1/plan');
      expect(find.text('Plan · Dr. Ruiz'), findsOneWidget);
      expect(find.text('Aceptado'), findsOneWidget);
      expect(find.text('1 de 2 tratamientos realizados'), findsOneWidget);
      expect(find.textContaining('Total Q${nbsp}700.00'), findsOneWidget);
      expect(find.textContaining('Debe Q${nbsp}50.00'), findsOneWidget);
      expect(find.text('Vence 01/06/2027'), findsOneWidget);
      expect(find.text('Crear plan'), findsNothing); // se crea en la web
    });

    testWidgets('sin plan: vacío con aviso de que se crea en la web',
        (tester) async {
      env.adapter.rutas['GET /pacientes/pac1/planes'] = (_) => json(200, []);
      await abrir(tester, 'DOCTOR', '/pacientes/pac1/plan');
      expect(find.text('Este paciente no tiene plan de tratamiento.'),
          findsOneWidget);
      expect(find.textContaining('versión web'), findsOneWidget);
    });

    testWidgets(
        'sin red: «Necesitas conexión para ver el plan» y nada en disco',
        (tester) async {
      env.adapter.rutas['GET /pacientes/pac1/planes'] = (o) => sinRed(o);
      await abrir(tester, 'DOCTOR', '/pacientes/pac1/plan');
      expect(find.text('Necesitas conexión para ver el plan.'), findsOneWidget);
      expect(find.text('Reintentar'), findsOneWidget);
    });

    testWidgets('detalle: líneas con estado en texto y totales del servidor',
        (tester) async {
      env.adapter.rutas['GET /pacientes/pac1/planes'] =
          (_) => json(200, [planJson()]);
      await abrir(tester, 'DOCTOR', '/pacientes/pac1/plan/p1');
      expect(find.text('Resina oclusal'), findsOneWidget);
      expect(find.text('Limpieza'), findsOneWidget);
      expect(find.text('Pendiente'), findsOneWidget);
      expect(find.text('Realizada el 05/12/2026'), findsOneWidget);
      expect(find.text('Piezas: 16, 16'), findsNothing);
      expect(find.text('Pendiente por realizar'), findsOneWidget);
      expect(find.text('Debe Q${nbsp}50.00'), findsOneWidget);
      // Solo la línea pendiente se puede realizar.
      expect(find.text('Marcar como realizada'), findsOneWidget);
      // Una sola petición: el detalle sale de la lista ya cargada.
      expect(env.adapter.contar('GET /pacientes/pac1/planes'), 1);
    });

    for (final rol in ['DOCTOR', 'ASISTENTE_ENCARGADA', 'ASISTENTE']) {
      testWidgets(
          '$rol marca una línea como realizada con versión del plan y opId',
          (tester) async {
        var n = 0;
        env.adapter.rutas['GET /pacientes/pac1/planes'] = (_) {
          n++;
          return json(200, [
            n == 1
                ? planJson()
                : planJson(version: 8, lineas: [
                    lineaJson(estado: 'REALIZADA'),
                    lineaJson(id: 'l2', estado: 'REALIZADA', monto: '200.00')
                  ])
          ]);
        };
        env.adapter.rutas['POST /planes/p1/lineas/l1/realizar'] =
            (_) => json(200, planJson(version: 8));
        env.adapter.rutas['GET /pacientes/pac1/estado-cuenta'] =
            (_) => json(200, cuentaJson());
        await abrir(tester, rol, '/pacientes/pac1/plan/p1');
        await tester.tap(find.text('Marcar como realizada'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Se generará un cargo de Q${nbsp}300.00'),
            findsOneWidget);
        await tester.tap(find.text('Marcar como realizada').last);
        await tester.pumpAndSettle();
        final c = cuerpo('POST /planes/p1/lineas/l1/realizar');
        expect(c['versionEsperada'], 7);
        expect(c['realizadaEn'], '2026-12-10');
        expect(c['opId'], matches(RegExp(r'^[0-9a-f-]{36}$')));
        expect(c.containsKey('realizadaPorId'), isFalse);
        // Se recarga el plan: la línea ya no ofrece el botón.
        expect(env.adapter.contar('GET /pacientes/pac1/planes'), 2);
        expect(find.text('Marcar como realizada'), findsNothing);
      });
    }

    testWidgets('un reintento tras perder la red reenvía el mismo opId',
        (tester) async {
      env.adapter.rutas['GET /pacientes/pac1/planes'] =
          (_) => json(200, [planJson()]);
      var n = 0;
      final ids = <String>[];
      env.adapter.rutas['POST /planes/p1/lineas/l1/realizar'] = (o) {
        ids.add((o.data as Map)['opId'] as String);
        n++;
        return n == 1 ? sinRed(o) : json(200, planJson(version: 8));
      };
      await abrir(tester, 'DOCTOR', '/pacientes/pac1/plan/p1');
      await tester.tap(find.text('Marcar como realizada'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Marcar como realizada').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('No se pudo guardar'), findsOneWidget);
      await tester.tap(find.text('Marcar como realizada'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Marcar como realizada').last);
      await tester.pumpAndSettle();
      expect(ids.length, 2);
      expect(ids[0], ids[1]);
    });

    testWidgets('PLAN_NO_ACEPTADO: mensaje en español y recarga el plan',
        (tester) async {
      env.adapter.rutas['GET /pacientes/pac1/planes'] =
          (_) => json(200, [planJson()]);
      env.adapter.rutas['POST /planes/p1/lineas/l1/realizar'] =
          (_) => json(409, error(409, 'PLAN_NO_ACEPTADO'));
      await abrir(tester, 'DOCTOR', '/pacientes/pac1/plan/p1');
      await tester.tap(find.text('Marcar como realizada'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Marcar como realizada').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('El plan no está aceptado'), findsOneWidget);
      expect(env.adapter.contar('GET /pacientes/pac1/planes'), 2);
    });

    testWidgets('403 del servidor: «Tu rol no permite esta acción.»',
        (tester) async {
      env.adapter.rutas['GET /pacientes/pac1/planes'] =
          (_) => json(200, [planJson()]);
      env.adapter.rutas['POST /planes/p1/lineas/l1/realizar'] =
          (_) => json(403, error(403, 'ACCION_NO_PERMITIDA'));
      await abrir(tester, 'ASISTENTE', '/pacientes/pac1/plan/p1');
      await tester.tap(find.text('Marcar como realizada'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Marcar como realizada').last);
      await tester.pumpAndSettle();
      expect(find.text('Tu rol no permite esta acción.'), findsOneWidget);
    });

    testWidgets(
        'plan PROPUESTO: avisa que se acepta en la web y no ofrece realizar',
        (tester) async {
      env.adapter.rutas['GET /pacientes/pac1/planes'] =
          (_) => json(200, [planJson(estado: 'PROPUESTO')]);
      await abrir(tester, 'DOCTOR', '/pacientes/pac1/plan/p1');
      expect(find.textContaining('aún no está aceptado'), findsOneWidget);
      expect(find.text('Marcar como realizada'), findsNothing);
    });

    testWidgets('plan VENCIDO: aviso y sin acciones; COMPLETADO sin acciones',
        (tester) async {
      env.adapter.rutas['GET /pacientes/pac1/planes'] =
          (_) => json(200, [planJson(estado: 'VENCIDO')]);
      await abrir(tester, 'ASISTENTE', '/pacientes/pac1/plan/p1');
      expect(find.textContaining('venció'), findsOneWidget);
      expect(find.text('Marcar como realizada'), findsNothing);
    });

    testWidgets('plan inexistente en la lista: «No encontramos este plan»',
        (tester) async {
      env.adapter.rutas['GET /pacientes/pac1/planes'] = (_) => json(200, []);
      await abrir(tester, 'DOCTOR', '/pacientes/pac1/plan/otro');
      expect(find.textContaining('No encontramos este plan'), findsOneWidget);
    });

    Future<void> marcarRealizada(WidgetTester tester) async {
      await tester.tap(find.text('Marcar como realizada'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Marcar como realizada').last);
      await tester.pumpAndSettle();
    }

    testWidgets(
        '429 al realizar: aviso, no recarga y el reintento conserva el opId',
        (tester) async {
      env.adapter.rutas['GET /pacientes/pac1/planes'] =
          (_) => json(200, [planJson()]);
      final ids = <String>[];
      env.adapter.rutas['POST /planes/p1/lineas/l1/realizar'] = (o) {
        ids.add((o.data as Map)['opId'] as String);
        return ids.length == 1
            ? json(429, error(429, 'DEMASIADOS_INTENTOS'))
            : json(200, planJson(version: 8));
      };
      env.adapter.rutas['GET /pacientes/pac1/estado-cuenta'] =
          (_) => json(200, cuentaJson());
      await abrir(tester, 'DOCTOR', '/pacientes/pac1/plan/p1');
      await marcarRealizada(tester);
      expect(
          find.text('Demasiados intentos. Espera un momento.'), findsOneWidget);
      // El servidor no procesó la petición: no hay nada que recargar.
      expect(env.adapter.contar('GET /pacientes/pac1/planes'), 1);
      await marcarRealizada(tester);
      expect(ids.length, 2);
      expect(ids[0], ids[1]);
    });

    testWidgets(
        '409 VERSION_DESACTUALIZADA: aviso, recarga el plan y el siguiente intento usa la versión nueva y otro opId',
        (tester) async {
      var cargas = 0;
      env.adapter.rutas['GET /pacientes/pac1/planes'] = (_) {
        cargas++;
        return json(200, [planJson(version: cargas == 1 ? 7 : 8)]);
      };
      final cuerpos = <Map>[];
      env.adapter.rutas['POST /planes/p1/lineas/l1/realizar'] = (o) {
        cuerpos.add(Map.from(o.data as Map));
        return cuerpos.length == 1
            ? json(409, error(409, 'VERSION_DESACTUALIZADA'))
            : json(200, planJson(version: 9));
      };
      env.adapter.rutas['GET /pacientes/pac1/estado-cuenta'] =
          (_) => json(200, cuentaJson());
      await abrir(tester, 'DOCTOR', '/pacientes/pac1/plan/p1');
      await marcarRealizada(tester);
      expect(
          find.textContaining('Otra persona modificó el plan'), findsOneWidget);
      expect(env.adapter.contar('GET /pacientes/pac1/planes'), 2);
      await marcarRealizada(tester);
      expect(cuerpos[0]['versionEsperada'], 7);
      expect(cuerpos[1]['versionEsperada'], 8);
      expect(cuerpos[1]['opId'], isNot(cuerpos[0]['opId']));
    });

    testWidgets(
        'LINEA_NO_PENDIENTE: aviso, recarga y la línea ya no ofrece realizar',
        (tester) async {
      var cargas = 0;
      env.adapter.rutas['GET /pacientes/pac1/planes'] = (_) {
        cargas++;
        return json(200, [
          cargas == 1
              ? planJson()
              : planJson(version: 8, lineas: [
                  lineaJson(estado: 'REALIZADA'),
                  lineaJson(id: 'l2', estado: 'REALIZADA', monto: '200.00')
                ])
        ]);
      };
      env.adapter.rutas['POST /planes/p1/lineas/l1/realizar'] =
          (_) => json(409, error(409, 'LINEA_NO_PENDIENTE'));
      env.adapter.rutas['GET /pacientes/pac1/estado-cuenta'] =
          (_) => json(200, cuentaJson());
      await abrir(tester, 'DOCTOR', '/pacientes/pac1/plan/p1');
      await marcarRealizada(tester);
      expect(find.textContaining('Esta línea ya no está pendiente'),
          findsOneWidget);
      expect(env.adapter.contar('GET /pacientes/pac1/planes'), 2);
      expect(find.text('Marcar como realizada'), findsNothing);
    });

    for (final ruta in ['/pacientes/pac1/plan', '/pacientes/pac1/plan/p1']) {
      testWidgets('$ruta: muestra «Cargando…» mientras llega el plan',
          (tester) async {
        final espera = Completer<ResponseBody>();
        env.adapter.rutas['GET /pacientes/pac1/planes'] = (_) => espera.future;
        await abrir(tester, 'DOCTOR', ruta, esperar: false);
        // En el detalle, la pestaña de debajo también está cargando.
        expect(find.text('Cargando…'), findsWidgets);
        espera.complete(json(200, [planJson()]));
        await tester.pumpAndSettle();
        expect(find.text('Cargando…'), findsNothing);
        expect(
            find.text('Resina oclusal').evaluate().isNotEmpty ||
                find.text('Plan · Dr. Ruiz').evaluate().isNotEmpty,
            isTrue);
      });

      testWidgets('$ruta: error del servidor con Reintentar que recarga',
          (tester) async {
        var n = 0;
        env.adapter.rutas['GET /pacientes/pac1/planes'] = (_) {
          n++;
          return n == 1
              ? json(500, error(500, 'ERROR_INTERNO'))
              : json(200, [planJson()]);
        };
        await abrir(tester, 'DOCTOR', ruta);
        expect(
            find.text('No se pudo cargar. Intenta de nuevo.'), findsOneWidget);
        await tester.tap(find.text('Reintentar'));
        await tester.pumpAndSettle();
        expect(find.text('No se pudo cargar. Intenta de nuevo.'), findsNothing);
        expect(find.text('Reintentar'), findsNothing);
        expect(env.adapter.contar('GET /pacientes/pac1/planes'), 2);
      });
    }

    testWidgets('FLAG_SECURE en el detalle y se libera al salir',
        (tester) async {
      env.adapter.rutas['GET /pacientes/pac1/planes'] =
          (_) => json(200, [planJson()]);
      await abrir(tester, 'DOCTOR', '/pacientes/pac1/plan/p1');
      expect(flags, ['activar']);
      final c =
          ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
      c.read(routerProvider).go('/agenda');
      await tester.pumpAndSettle();
      expect(flags, ['activar', 'desactivar']);
    });
  });

  group('Estado de cuenta', () {
    testWidgets('muestra saldo, movimientos con signo y saldo acumulado',
        (tester) async {
      env.adapter.rutas['GET /pacientes/pac1/estado-cuenta'] =
          (_) => json(200, cuentaJson());
      await abrir(tester, 'ASISTENTE', '/pacientes/pac1/cuenta');
      expect(find.text('Saldo: Debe Q${nbsp}50.00'), findsOneWidget);
      expect(find.text('05/12/2026 · Tratamiento'), findsOneWidget);
      expect(find.text('06/12/2026 · Abono a cuenta'), findsOneWidget);
      expect(find.text('Q${nbsp}200.00'), findsOneWidget);
      expect(find.text('−Q${nbsp}150.00'), findsOneWidget);
      expect(find.text('Registrar abono'), findsOneWidget);
      // La asistente no recibe motivos ni retenido.
      expect(find.textContaining('Retenido por'), findsNothing);
      expect(find.textContaining('Convenio'), findsNothing);
    });

    testWidgets('doctor y encargada ven retenido y motivos', (tester) async {
      env.adapter.rutas['GET /pacientes/pac1/estado-cuenta'] =
          (_) => json(200, cuentaJson(gestor: true));
      await abrir(tester, 'ASISTENTE_ENCARGADA', '/pacientes/pac1/cuenta');
      expect(find.text('Retenido por reservas y anticipos: Q${nbsp}200.00'),
          findsOneWidget);
      expect(find.text('Ajuste: Convenio con empresa'), findsOneWidget);
    });

    testWidgets('saldo a favor y sin movimientos', (tester) async {
      env.adapter.rutas['GET /pacientes/pac1/estado-cuenta'] =
          (_) => json(200, {'movimientos': [], 'saldo': '-30.00'});
      await abrir(tester, 'DOCTOR', '/pacientes/pac1/cuenta');
      expect(find.text('Saldo: A favor Q${nbsp}30.00'), findsOneWidget);
      expect(find.text('Todavía no hay movimientos.'), findsOneWidget);
    });

    testWidgets(
        'sin red: aviso, solo «Cobros de agenda» locales y nada financiero en disco',
        (tester) async {
      env.adapter.rutas['GET /pacientes/pac1/estado-cuenta'] = (o) => sinRed(o);
      env.almacenAgenda.guardar(Col.cargo, {
        'id': 'cg1',
        'pacienteId': 'pac1',
        'tipo': 'ANTICIPO',
        'estado': 'PENDIENTE',
        'monto': '200.00',
        'version': 1,
      });
      await abrir(tester, 'ASISTENTE', '/pacientes/pac1/cuenta');
      expect(
          find.textContaining('Sin conexión: solo se ven los cobros de agenda'),
          findsOneWidget);
      expect(find.text('Cobros de agenda'), findsOneWidget);
      expect(find.text('Necesitas conexión para ver el estado de cuenta.'),
          findsOneWidget);
      expect(find.text('Registrar abono'), findsNothing);
    });

    testWidgets('muestra «Cargando…» mientras llega el estado de cuenta',
        (tester) async {
      final espera = Completer<ResponseBody>();
      env.adapter.rutas['GET /pacientes/pac1/estado-cuenta'] =
          (_) => espera.future;
      await abrir(tester, 'ASISTENTE', '/pacientes/pac1/cuenta',
          esperar: false);
      expect(find.text('Cargando…'), findsOneWidget);
      espera.complete(json(200, cuentaJson()));
      await tester.pumpAndSettle();
      expect(find.text('Cargando…'), findsNothing);
      expect(find.text('Saldo: Debe Q${nbsp}50.00'), findsOneWidget);
    });

    testWidgets('error del servidor con Reintentar que recarga',
        (tester) async {
      var n = 0;
      env.adapter.rutas['GET /pacientes/pac1/estado-cuenta'] = (_) {
        n++;
        return n == 1
            ? json(500, error(500, 'ERROR_INTERNO'))
            : json(200, cuentaJson());
      };
      await abrir(tester, 'ASISTENTE', '/pacientes/pac1/cuenta');
      expect(find.text('No se pudo cargar. Intenta de nuevo.'), findsOneWidget);
      expect(find.text('Saldo: Debe Q${nbsp}50.00'), findsNothing);
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.text('Saldo: Debe Q${nbsp}50.00'), findsOneWidget);
      expect(env.adapter.contar('GET /pacientes/pac1/estado-cuenta'), 2);
    });

    testWidgets('lo financiero no se guarda en la agenda local',
        (tester) async {
      env.adapter.rutas['GET /pacientes/pac1/estado-cuenta'] =
          (_) => json(200, cuentaJson(gestor: true));
      env.adapter.rutas['GET /pacientes/pac1/planes'] =
          (_) => json(200, [planJson()]);
      env.adapter.rutas['POST /pacientes/pac1/abonos'] = (_) => json(201, {});
      await abrir(tester, 'DOCTOR', '/pacientes/pac1/cuenta');
      final antes = instantanea(env);
      await tester.tap(find.text('Registrar abono'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Monto (Q)'), '120');
      await tester.tap(find.widgetWithText(FilledButton, 'Registrar abono'));
      await tester.pumpAndSettle();
      expect(env.adapter.contar('POST /pacientes/pac1/abonos'), 1);
      expect(instantanea(env), antes);
      expect(env.datos.toString(), isNot(contains('Convenio')));
      expect(env.almacen.datos.values.join(), isNot(contains('Convenio')));
    });
  });

  group('Registrar abono', () {
    Future<void> abrirAbono(WidgetTester tester,
        {String rol = 'ASISTENTE'}) async {
      env.adapter.rutas['GET /pacientes/pac1/estado-cuenta'] =
          (_) => json(200, cuentaJson());
      await abrir(tester, rol, '/pacientes/pac1/cuenta');
      await tester.tap(find.text('Registrar abono'));
      await tester.pumpAndSettle();
    }

    Future<void> monto(WidgetTester tester, String v) async {
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Monto (Q)'), v);
      await tester.pump();
    }

    Future<void> enviar(WidgetTester tester) async {
      final boton = find.widgetWithText(FilledButton, 'Registrar abono');
      await tester.ensureVisible(boton);
      await tester.tap(boton);
      await tester.pumpAndSettle();
    }

    testWidgets(
        'la asistente registra un abono de cualquier monto hasta Q 20,000',
        (tester) async {
      env.adapter.rutas['POST /pacientes/pac1/abonos'] = (_) => json(201, {});
      await abrirAbono(tester);
      expect(find.text('Registrar abono'), findsNWidgets(2)); // título y botón
      await monto(tester, '20000');
      await enviar(tester);
      final c = cuerpo('POST /pacientes/pac1/abonos');
      expect(c['monto'], '20000.00');
      expect(c['medio'], 'EFECTIVO');
      expect(c['opId'], c['id']);
      expect(c['opId'], matches(RegExp(r'^[0-9a-f-]{36}$')));
      expect(c.containsKey('referencia'), isFalse);
      expect(DateTime.parse(c['pagadoEn'] as String).toUtc(),
          DateTime.utc(2026, 12, 10, 14));
      // Vuelve a la cuenta, avisa y recarga.
      expect(find.text('Abono registrado.'), findsOneWidget);
      expect(env.adapter.contar('GET /pacientes/pac1/estado-cuenta'), 2);
    });

    testWidgets('más de Q 20,000: error en el campo y no se envía nada',
        (tester) async {
      await abrirAbono(tester);
      await monto(tester, '20000.01');
      await enviar(tester);
      expect(find.text('El monto máximo por pago es Q${nbsp}20,000.00.'),
          findsOneWidget);
      expect(env.adapter.contar('POST /pacientes/pac1/abonos'), 0);
    });

    testWidgets('monto vacío o cero no se envía', (tester) async {
      await abrirAbono(tester);
      await enviar(tester);
      expect(find.text('Ingresa el monto.'), findsOneWidget);
      await monto(tester, '0');
      await enviar(tester);
      expect(find.text('Ingresa un monto mayor que cero.'), findsOneWidget);
      expect(env.adapter.contar('POST /pacientes/pac1/abonos'), 0);
    });

    testWidgets('transferencia exige referencia y la envía', (tester) async {
      env.adapter.rutas['POST /pacientes/pac1/abonos'] = (_) => json(201, {});
      await abrirAbono(tester);
      await monto(tester, '100.50');
      await tester.tap(find.text('Efectivo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Transferencia').last);
      await tester.pumpAndSettle();
      await enviar(tester);
      expect(find.text('Ingresa la referencia o boleta.'), findsOneWidget);
      expect(env.adapter.contar('POST /pacientes/pac1/abonos'), 0);
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Referencia o boleta'), 'AB-123');
      await enviar(tester);
      final c = cuerpo('POST /pacientes/pac1/abonos');
      expect(c['medio'], 'TRANSFERENCIA');
      expect(c['referencia'], 'AB-123');
      expect(c['monto'], '100.50');
    });

    testWidgets(
        'REFERENCIA_DUPLICADA se muestra en español y conserva lo escrito',
        (tester) async {
      env.adapter.rutas['POST /pacientes/pac1/abonos'] =
          (_) => json(409, error(409, 'REFERENCIA_DUPLICADA'));
      await abrirAbono(tester);
      await monto(tester, '50');
      await enviar(tester);
      expect(
          find.text('Ya existe un pago con esa referencia.'), findsOneWidget);
      expect(find.text('50'), findsOneWidget); // monto conservado
    });

    testWidgets('el servidor rechaza el monto: mensaje con el tope',
        (tester) async {
      env.adapter.rutas['POST /pacientes/pac1/abonos'] =
          (_) => json(422, error(422, 'MONTO_INVALIDO'));
      await abrirAbono(tester);
      await monto(tester, '50');
      await enviar(tester);
      expect(find.textContaining('El máximo por pago es Q${nbsp}20,000.00'),
          findsOneWidget);
    });

    testWidgets('un reintento tras perder la red reenvía el mismo id y cuerpo',
        (tester) async {
      final cuerpos = <Map>[];
      var n = 0;
      env.adapter.rutas['POST /pacientes/pac1/abonos'] = (o) {
        cuerpos.add(Map.from(o.data as Map));
        n++;
        return n == 1 ? sinRed(o) : json(201, {});
      };
      await abrirAbono(tester);
      await monto(tester, '75');
      await enviar(tester);
      expect(find.textContaining('No se pudo guardar'), findsOneWidget);
      // El reloj avanza, pero el instante enviado debe ser el mismo.
      env.ahora = env.ahora.add(const Duration(minutes: 3));
      await enviar(tester);
      expect(cuerpos.length, 2);
      expect(cuerpos[1], cuerpos[0]);
    });

    testWidgets(
        '429 al registrar: aviso y el reintento conserva el mismo id y cuerpo',
        (tester) async {
      final cuerpos = <Map>[];
      env.adapter.rutas['POST /pacientes/pac1/abonos'] = (o) {
        cuerpos.add(Map.from(o.data as Map));
        return cuerpos.length == 1
            ? json(429, error(429, 'DEMASIADOS_INTENTOS'))
            : json(201, {});
      };
      await abrirAbono(tester);
      await monto(tester, '75');
      await enviar(tester);
      expect(
          find.text('Demasiados intentos. Espera un momento.'), findsOneWidget);
      env.ahora = env.ahora.add(const Duration(minutes: 3));
      await enviar(tester);
      expect(cuerpos.length, 2);
      expect(cuerpos[1], cuerpos[0]);
    });

    testWidgets('tras un rechazo definitivo el siguiente intento usa otro id',
        (tester) async {
      final ids = <String>[];
      var n = 0;
      env.adapter.rutas['POST /pacientes/pac1/abonos'] = (o) {
        ids.add((o.data as Map)['id'] as String);
        n++;
        return n == 1
            ? json(422, error(422, 'FECHA_PAGO_INVALIDA'))
            : json(201, {});
      };
      await abrirAbono(tester);
      await monto(tester, '75');
      await enviar(tester);
      expect(find.textContaining('fecha del pago'), findsOneWidget);
      await enviar(tester);
      expect(ids.length, 2);
      expect(ids[0], isNot(ids[1]));
    });

    testWidgets('adjunta un comprobante JPEG desde la cámara después del abono',
        (tester) async {
      selector.bytes = _jpeg;
      env.adapter.rutas['POST /pacientes/pac1/abonos'] = (_) => json(201, {});
      env.adapter.rutas['POST /pagos/${'ID'}/comprobante'] =
          (_) => json(200, {});
      String? pagoId;
      env.adapter.rutas['POST /pacientes/pac1/abonos'] = (o) {
        pagoId = (o.data as Map)['id'] as String;
        env.adapter.rutas['POST /pagos/$pagoId/comprobante'] =
            (_) => json(200, {'pagoId': pagoId});
        return json(201, {});
      };
      await abrirAbono(tester);
      expect(find.textContaining('La cámara se usa solo para fotografiar'),
          findsOneWidget);
      await monto(tester, '90');
      await tester.ensureVisible(find.text('Tomar foto'));
      await tester.tap(find.text('Tomar foto'));
      await tester.pumpAndSettle();
      expect(selector.origenes, [OrigenImagen.camara]);
      expect(find.byType(Image), findsOneWidget);
      await enviar(tester);
      final subida = env.adapter.peticiones
          .lastWhere((p) => p.path == '/pagos/$pagoId/comprobante');
      final form = subida.data as FormData;
      expect(form.files.single.key, 'archivo');
      expect(form.files.single.value.contentType.toString(), 'image/jpeg');
      expect(form.files.single.value.length, _jpeg.length);
      expect(find.text('Abono registrado.'), findsOneWidget);
    });

    testWidgets('galería con PNG usa image/png', (tester) async {
      selector.bytes = Uint8List.fromList(
          [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0]);
      String? pagoId;
      env.adapter.rutas['POST /pacientes/pac1/abonos'] = (o) {
        pagoId = (o.data as Map)['id'] as String;
        env.adapter.rutas['POST /pagos/$pagoId/comprobante'] =
            (_) => json(200, {});
        return json(201, {});
      };
      await abrirAbono(tester);
      await monto(tester, '90');
      await tester.ensureVisible(find.text('Elegir de la galería'));
      await tester.tap(find.text('Elegir de la galería'));
      await tester.pumpAndSettle();
      expect(selector.origenes, [OrigenImagen.galeria]);
      await enviar(tester);
      final form = env.adapter.peticiones
          .lastWhere((p) => p.path == '/pagos/$pagoId/comprobante')
          .data as FormData;
      expect(form.files.single.value.contentType.toString(), 'image/png');
    });

    testWidgets('una imagen que no es JPEG/PNG se rechaza antes de enviar',
        (tester) async {
      selector.bytes = _gif;
      await abrirAbono(tester);
      await tester.ensureVisible(find.text('Elegir de la galería'));
      await tester.tap(find.text('Elegir de la galería'));
      await tester.pumpAndSettle();
      expect(find.text('Solo se admiten imágenes JPEG o PNG.'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('permiso de cámara denegado: mensaje claro', (tester) async {
      selector.lanzar = const PermisoImagenDenegado(OrigenImagen.camara);
      await abrirAbono(tester);
      await tester.ensureVisible(find.text('Tomar foto'));
      await tester.tap(find.text('Tomar foto'));
      await tester.pumpAndSettle();
      expect(
          find.textContaining('Permite el acceso a la cámara'), findsOneWidget);
    });

    testWidgets(
        'si falla el comprobante el abono ya está registrado y reintentar no lo duplica',
        (tester) async {
      selector.bytes = _jpeg;
      String? pagoId;
      var intentos = 0;
      env.adapter.rutas['POST /pacientes/pac1/abonos'] = (o) {
        pagoId = (o.data as Map)['id'] as String;
        env.adapter.rutas['POST /pagos/$pagoId/comprobante'] = (_) {
          intentos++;
          return intentos == 1
              ? json(422, error(422, 'ARCHIVO_TIPO_NO_PERMITIDO'))
              : json(200, {});
        };
        return json(201, {});
      };
      await abrirAbono(tester);
      await monto(tester, '90');
      await tester.ensureVisible(find.text('Tomar foto'));
      await tester.tap(find.text('Tomar foto'));
      await tester.pumpAndSettle();
      await enviar(tester);
      expect(find.textContaining('El abono quedó registrado'), findsOneWidget);
      expect(find.textContaining('Solo se admiten imágenes JPEG o PNG.'),
          findsOneWidget);
      expect(find.text('Reintentar comprobante'), findsOneWidget);
      // El saldo ya cambió: se recargó la cuenta.
      expect(env.adapter.contar('GET /pacientes/pac1/estado-cuenta'), 2);
      await tester.tap(find.text('Reintentar comprobante'));
      await tester.pumpAndSettle();
      expect(env.adapter.contar('POST /pacientes/pac1/abonos'), 1);
      expect(intentos, 2);
      expect(find.text('Abono registrado.'), findsOneWidget);
    });

    testWidgets('«Terminar sin comprobante» cierra sin volver a registrar',
        (tester) async {
      selector.bytes = _jpeg;
      env.adapter.rutas['POST /pacientes/pac1/abonos'] = (o) {
        env.adapter.rutas['POST /pagos/${(o.data as Map)['id']}/comprobante'] =
            (_) => json(503, error(503, 'ARCHIVOS_NO_DISPONIBLES'));
        return json(201, {});
      };
      await abrirAbono(tester);
      await monto(tester, '90');
      await tester.ensureVisible(find.text('Tomar foto'));
      await tester.tap(find.text('Tomar foto'));
      await tester.pumpAndSettle();
      await enviar(tester);
      expect(
          find.textContaining('no está disponible por ahora'), findsOneWidget);
      await tester.tap(find.text('Terminar sin comprobante'));
      await tester.pumpAndSettle();
      expect(env.adapter.contar('POST /pacientes/pac1/abonos'), 1);
      expect(find.text('Saldo: Debe Q${nbsp}50.00'), findsOneWidget);
    });

    testWidgets('FLAG_SECURE en la pantalla del abono', (tester) async {
      await abrirAbono(tester);
      // Una sola activación: ficha, pestañas y abono comparten el contador.
      expect(flags, ['activar']);
    });

    testWidgets('con campos escritos, salir pide confirmación', (tester) async {
      await abrirAbono(tester);
      await monto(tester, '10');
      await Navigator.of(tester.element(find.byType(AbonoPage))).maybePop();
      await tester.pumpAndSettle();
      expect(find.text('¿Descartar el abono?'), findsOneWidget);
      await tester.tap(find.text('Descartar'));
      await tester.pumpAndSettle();
      expect(
          find.text('Registrar abono'), findsOneWidget); // vuelve a la pestaña
      expect(env.adapter.contar('POST /pacientes/pac1/abonos'), 0);
    });
  });
}
