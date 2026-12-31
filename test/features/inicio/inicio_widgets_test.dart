import 'dart:async';

import 'package:dentapp_mobile/app.dart';
import 'package:dentapp_mobile/features/agenda/data/almacen_agenda.dart';
import 'package:dentapp_mobile/features/agenda/presentation/agenda_page.dart';
import 'package:dentapp_mobile/features/agenda/presentation/cita_detalle_page.dart';
import 'package:dentapp_mobile/features/agenda/presentation/cita_form_page.dart';
import 'package:dentapp_mobile/features/agenda/presentation/pacientes_pages.dart';
import 'package:dentapp_mobile/features/inicio/data/inicio_api.dart';
import 'package:dentapp_mobile/features/inicio/presentation/inicio_page.dart';
import 'package:dentapp_mobile/features/portal_admin/presentation/portal_bandeja_page.dart';
import 'package:dentapp_mobile/features/inicio/data/inicio_providers.dart';
import 'package:dentapp_mobile/features/inicio/domain/resumen_inicio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fakes.dart';
import '../agenda/agenda_widgets_test.dart' show sembrar;
import 'inicio_dominio_test.dart' show resumenJson;

const _canal = MethodChannel('dentapp/pantalla_segura');

void main() {
  late Entorno env;
  late List<String> flags;

  setUp(() {
    env = Entorno();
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

  /// Abre la app con sesión guardada: el router debe dejar en `/inicio` sin navegar a mano.
  Future<void> abrir(
    WidgetTester tester, {
    String rol = 'DOCTOR',
    Manejador? resumen,
    Size tamano = const Size(800, 2400),
    double escalaTexto = 1,
    Brightness brillo = Brightness.light,
    DateTime? ahora,
  }) async {
    tester.view.physicalSize = tamano;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = escalaTexto;
    tester.platformDispatcher.platformBrightnessTestValue = brillo;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(const SizedBox());
    flags.clear();
    env.ahora = ahora ?? DateTime.utc(2026, 12, 30, 14); // 08:00 en Guatemala
    env.sesionGuardada(rol: rol);
    sembrar(env);
    env.adapter.rutas['POST /auth/refresh'] =
        (_) => json(200, sesionJson(rol: rol));
    env.adapter.rutas['GET /inicio/resumen'] =
        resumen ?? (_) => json(200, resumenJson());
    await tester.pumpWidget(
        ProviderScope(overrides: env.overrides, child: const DentApp()));
    await tester.pumpAndSettle();
  }

  group('inicio', () {
    testWidgets(
        'es la entrada tras iniciar sesión: saludo sin Dr./Dra., clínica, fecha y tarjetas',
        (tester) async {
      await abrir(tester);
      expect(find.byType(InicioPage), findsOneWidget);
      expect(find.text('Buenos días, Ana López'), findsOneWidget);
      expect(find.textContaining('Buenos días, Dra'), findsNothing,
          reason: 'el saludo no lleva título');
      expect(find.text('Clínica Sonrisas · miércoles 30 de diciembre'),
          findsOneWidget);
      expect(find.text('Citas de hoy'), findsOneWidget);
      expect(find.text('Pendientes'), findsOneWidget);
      expect(find.text('Lucía Gómez', skipOffstage: false), findsNothing,
          reason:
              'solo el nombre completo con la hora: "9:45 a. m. · Lucía Gómez"');
      expect(find.textContaining('Lucía Gómez'), findsOneWidget);
      expect(find.textContaining('Sillón 1'), findsOneWidget);
      expect(find.text('Confirmada'), findsOneWidget);
      expect(find.text('Solicitada'), findsOneWidget);
      expect(find.text('Pendientes por atender'), findsOneWidget);
      expect(find.text('Comprobantes por revisar'), findsOneWidget);
      expect(find.text('Al día'), findsOneWidget,
          reason: 'citasPorAceptar = 0');
      expect(find.text('Pacientes'), findsOneWidget);
      expect(find.text('Citas de la semana'), findsOneWidget);
      expect(env.adapter.contar('GET /inicio/resumen'), 1);
    });

    testWidgets('saludo por la hora de la clínica (tarde y noche)',
        (tester) async {
      await abrir(tester, ahora: DateTime.utc(2026, 12, 30, 20)); // 14:00
      expect(find.text('Buenas tardes, Ana López'), findsOneWidget);
      await abrir(tester, ahora: DateTime.utc(2026, 12, 31, 3)); // 21:00
      expect(find.text('Buenas noches, Ana López'), findsOneWidget);
    });

    testWidgets('con finanzas las muestra en quetzales', (tester) async {
      await abrir(tester);
      expect(find.text('Finanzas'), findsOneWidget);
      expect(find.text('Q\u00a0100.00'), findsOneWidget);
      expect(find.text('Q\u00a01,250.50'), findsOneWidget);
      expect(find.text('Q\u00a0230.00'), findsOneWidget);
    });

    testWidgets('sin la clave finanzas del servidor no hay tarjeta de finanzas',
        (tester) async {
      await abrir(tester,
          rol: 'ASISTENTE',
          resumen: (_) => json(200, resumenJson(finanzas: false)));
      expect(find.text('Citas de hoy'), findsOneWidget);
      expect(find.text('Finanzas'), findsNothing);
      expect(find.textContaining('Cobrado'), findsNothing);
      expect(find.textContaining('Saldo'), findsNothing);
    });

    testWidgets('día sin citas: mensaje vacío y acción para agendar',
        (tester) async {
      final j = resumenJson();
      j['hoy'] = {
        'fecha': '2026-12-30',
        'citasTotal': 0,
        'citasPendientes': 0,
        'citasAtendidas': 0,
        'citasNoAsistio': 0,
        'citasCanceladas': 0,
        'proximasCitas': [],
      };
      await abrir(tester, resumen: (_) => json(200, j));
      expect(find.text('No hay citas para hoy'), findsOneWidget);
      expect(find.text('Próximas citas'), findsNothing);
      await tester.tap(find.text('Agendar una cita'));
      await tester.pumpAndSettle();
      expect(find.byType(CitaFormPage), findsOneWidget);
    });

    testWidgets('pantalla protegida: FLAG_SECURE al entrar y se quita al salir',
        (tester) async {
      await abrir(tester);
      expect(flags, ['activar'],
          reason: '/inicio activa FLAG_SECURE una sola vez al abrirse');
      flags.clear();
      await tester.tap(find.byTooltip('Agenda'));
      await tester.pumpAndSettle();
      expect(find.byType(AgendaPage), findsOneWidget);
      expect(flags, ['desactivar']);
    });

    testWidgets('no guarda el resumen: ni almacén seguro ni réplica local',
        (tester) async {
      await abrir(tester);
      expect(find.textContaining('Lucía Gómez'), findsOneWidget);
      final pacientes = env.almacenAgenda.listar(Col.paciente).length;
      final citas = env.almacenAgenda.listar(Col.cita).length;
      final todo = env.almacen.datos.values.join('|');
      expect(todo.contains('Lucía'), isFalse);
      expect(todo.contains('1250'), isFalse);
      // La réplica local de la agenda queda como estaba: el resumen no se vuelca ahí.
      expect(env.almacenAgenda.listar(Col.paciente), hasLength(pacientes));
      expect(env.almacenAgenda.listar(Col.cita), hasLength(citas));
    });
  });

  group('inicio: errores y sin conexión', () {
    testWidgets('error del servidor: mensaje y Reintentar que recarga',
        (tester) async {
      var intento = 0;
      await abrir(tester, resumen: (_) {
        intento++;
        return intento == 1
            ? json(500, errorJson(500, 'ERROR_INTERNO'))
            : json(200, resumenJson());
      });
      expect(
          find.textContaining('No se pudo cargar el resumen'), findsOneWidget);
      expect(find.text('Ir a la agenda'), findsNothing);
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.text('Buenos días, Ana López'), findsOneWidget);
      expect(env.adapter.contar('GET /inicio/resumen'), 2);
    });

    testWidgets('403 y 429 tienen su texto', (tester) async {
      await abrir(tester,
          resumen: (_) => json(403, errorJson(403, 'ACCESO_DENEGADO')));
      expect(find.text('Tu rol no permite ver este resumen.'), findsOneWidget);
      await abrir(tester,
          resumen: (_) => json(429, errorJson(429, 'DEMASIADOS_INTENTOS')));
      expect(find.textContaining('Demasiados intentos'), findsOneWidget);
    });

    testWidgets('sin conexión: estado «Sin conexión» y botón a la agenda local',
        (tester) async {
      await abrir(tester, resumen: sinRed);
      expect(find.textContaining('Sin conexión'), findsOneWidget);
      expect(find.text('Buenos días, Ana López'), findsNothing);
      expect(env.almacen.datos.values.join('|').contains('Lucía'), isFalse);
      await tester.tap(find.text('Ir a la agenda'));
      await tester.pumpAndSettle();
      expect(find.byType(AgendaPage), findsOneWidget);
      expect(find.byTooltip('Inicio'), findsOneWidget);
    });

    testWidgets(
        'una recarga que falla conserva lo cargado y avisa (con y sin conexión)',
        (tester) async {
      var intento = 0;
      await abrir(tester, resumen: (o) {
        intento++;
        if (intento == 1) return json(200, resumenJson());
        if (intento == 2) return json(500, errorJson(500, 'ERROR_INTERNO'));
        return sinRed(o);
      });
      await tester.tap(find.byTooltip('Actualizar'));
      await tester.pumpAndSettle();
      expect(find.text('Buenos días, Ana López'), findsOneWidget);
      expect(
          find.text('No se pudo actualizar. Mostrando lo último que se cargó.'),
          findsOneWidget);
      await tester.tap(find.byTooltip('Actualizar'));
      await tester.pumpAndSettle();
      expect(find.text('Sin conexión. Mostrando lo último que se cargó.'),
          findsOneWidget);
      expect(find.text('Buenos días, Ana López'), findsOneWidget);
    });

    testWidgets('pull-to-refresh vuelve a pedir el resumen', (tester) async {
      await abrir(tester, tamano: const Size(400, 700));
      expect(env.adapter.contar('GET /inicio/resumen'), 1);
      await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();
      expect(env.adapter.contar('GET /inicio/resumen'), 2);
    });

    testWidgets('pull-to-refresh también funciona en el estado de error',
        (tester) async {
      await abrir(tester,
          tamano: const Size(400, 700),
          resumen: (_) => json(500, errorJson(500, 'ERROR_INTERNO')));
      expect(env.adapter.contar('GET /inicio/resumen'), 1);
      await tester.fling(
          find.byType(SingleChildScrollView), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();
      expect(env.adapter.contar('GET /inicio/resumen'), 2);
    });
  });

  group('inicio: navegación', () {
    testWidgets('los pendientes abren la bandeja del portal', (tester) async {
      await abrir(tester);
      env.adapter.rutas['GET /avisos'] = (_) => json(200, {
            'solicitudesPortal': [],
            'comprobantesPorValidar': [],
            'citasSinPago': []
          });
      env.adapter.rutas['GET /admin-portal/comprobantes'] =
          (_) => json(200, []);
      await tester.tap(find.text('Comprobantes por revisar'));
      await tester.pumpAndSettle();
      expect(find.byType(PortalBandejaPage), findsOneWidget);
      expect(find.text('Portal de pacientes'), findsOneWidget);
    });

    testWidgets('una próxima cita abre su detalle y pacientes abre el buscador',
        (tester) async {
      await abrir(tester);
      env.almacenAgenda.guardar(Col.cita, {
        'id': 'c1',
        'pacienteId': 'pac1',
        'doctorId': 'doc1',
        'inicio': '2026-12-30T15:45:00Z',
        'fin': '2026-12-30T16:15:00Z',
        'duracionMin': 30,
        'estado': 'CONFIRMADA',
        'version': 2,
        'motivo': 'Limpieza',
      });
      await tester.tap(find.textContaining('Lucía Gómez'));
      await tester.pumpAndSettle();
      expect(find.byType(CitaDetallePage), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(InicioPage), findsOneWidget);
      await tester.tap(find.text('Pacientes activos'));
      await tester.pumpAndSettle();
      expect(find.byType(BuscadorPage), findsOneWidget);
    });

    testWidgets('Ver agenda completa e Inicio en la agenda van y vienen',
        (tester) async {
      await abrir(tester);
      await tester.tap(find.text('Ver agenda completa'));
      await tester.pumpAndSettle();
      expect(find.byType(AgendaPage), findsOneWidget);
      await tester.tap(find.byTooltip('Inicio'));
      await tester.pumpAndSettle();
      expect(find.byType(InicioPage), findsOneWidget);
    });

    testWidgets('la semana se puede ver como tabla', (tester) async {
      await abrir(tester);
      await tester.ensureVisible(find.text('Ver como tabla'));
      await tester.tap(find.text('Ver como tabla'));
      await tester.pumpAndSettle();
      expect(find.text('Ver como gráfico'), findsOneWidget);
      expect(find.text('miércoles 30 de diciembre'), findsWidgets);
    });
  });

  group('inicio: accesibilidad y tema', () {
    for (final brillo in Brightness.values) {
      testWidgets('texto al 180 % en 360 dp sin desbordes (${brillo.name})',
          (tester) async {
        await abrir(tester,
            tamano: const Size(360, 800), escalaTexto: 1.8, brillo: brillo);
        expect(find.text('Buenos días, Ana López'), findsOneWidget);
        expect(tester.takeException(), isNull);
        // Recorre toda la lista para construir cada tarjeta con el texto grande.
        for (var i = 0; i < 8; i++) {
          await tester.drag(find.byType(ListView), const Offset(0, -500));
          await tester.pump();
          expect(tester.takeException(), isNull);
        }
        expect(find.text('Citas de la semana'), findsOneWidget);
        expect(Theme.of(tester.element(find.byType(Scaffold).first)).brightness,
            brillo);
      });
    }

    testWidgets('la cabecera es un encabezado semántico y hay botón Actualizar',
        (tester) async {
      final h = tester.ensureSemantics();
      await abrir(tester);
      expect(find.byTooltip('Actualizar'), findsOneWidget);
      expect(tester.getSemantics(find.text('Buenos días, Ana López')),
          matchesSemantics(label: 'Buenos días, Ana López', isHeader: true));
      h.dispose();
    });
  });

  group('InicioController', () {
    test('una respuesta que llega fuera de orden no pisa a la más nueva',
        () async {
      final primera = Completer<ResumenInicio>();
      final segunda = Completer<ResumenInicio>();
      final llamadas = [primera, segunda];
      final c = ProviderContainer(overrides: [
        ...env.overrides,
        inicioApiProvider.overrideWithValue(_ApiPorTurnos(llamadas)),
      ]);
      addTearDown(c.dispose);
      final sub = c.listen(inicioControllerProvider, (_, __) {});
      addTearDown(sub.close);
      final n = c.read(inicioControllerProvider.notifier);
      final f1 = n.cargar();
      final f2 = n.cargar();
      ResumenInicio con(int total) {
        final j = resumenJson();
        (j['hoy'] as Map)['citasTotal'] = total;
        return ResumenInicio.desde(j);
      }

      segunda.complete(con(2));
      await f2;
      primera.complete(con(1)); // la vieja llega tarde
      await f1;
      expect(c.read(inicioControllerProvider).resumen!.hoy.citasTotal, 2);
    });

    test('al cerrar el provider una carga en vuelo no repuebla', () async {
      final espera = Completer<ResumenInicio>();
      final c = ProviderContainer(overrides: [
        ...env.overrides,
        inicioApiProvider.overrideWithValue(_ApiPorTurnos([espera])),
      ]);
      final sub = c.listen(inicioControllerProvider, (_, __) {});
      final f = c.read(inicioControllerProvider.notifier).cargar();
      sub.close();
      await Future<void>.delayed(Duration.zero);
      espera.complete(ResumenInicio.desde(resumenJson()));
      await f; // no lanza ni escribe en un provider ya descartado
    });
  });
}

class _ApiPorTurnos implements InicioApi {
  _ApiPorTurnos(this._turnos);
  final List<Completer<ResumenInicio>> _turnos;
  var _i = 0;
  @override
  Future<ResumenInicio> resumen() => _turnos[_i++].future;
}
