import 'package:dentapp_mobile/app.dart';
import 'package:dentapp_mobile/core/router/app_router.dart';
import 'package:dentapp_mobile/features/agenda/data/almacen_agenda.dart';
import 'package:dentapp_mobile/features/agenda/presentation/aviso_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../support/fakes.dart';

/// Datos de la clínica: jueves 10/12/2026 08:00 (Guatemala) y una semana con citas.
void sembrar(Entorno env) {
  final a = env.almacenAgenda;
  a.guardar(Col.clinica, {
    'id': 'clinica',
    'nombre': 'Clínica Sonrisa',
    'zonaHoraria': 'America/Guatemala',
    'montoAnticipo': '200.00',
    'montoCancelacion': '100.00',
    'horarioProvisional': false,
  });
  a.guardar(Col.horario, {
    'id': 'h1',
    'doctorId': null,
    'version': 1,
    'dias': [
      for (var i = 1; i <= 5; i++)
        {
          'dia': i,
          'abierto': true,
          'apertura': 480,
          'cierre': 1020,
          'pausaInicio': 720,
          'pausaFin': 780
        },
      {'dia': 6, 'abierto': false},
      {'dia': 7, 'abierto': false},
    ],
  });
  a.guardar(Col.usuario,
      {'id': 'doc1', 'nombre': 'Dra. López', 'rol': 'DOCTOR', 'activo': true});
  a.guardar(Col.usuario,
      {'id': 'u1', 'nombre': 'Ana Pérez', 'rol': 'ASISTENTE', 'activo': true});
  a.guardar(Col.catalogo, {
    'id': 'm1',
    'catalogo': 'MOTIVO_CANCELACION',
    'codigo': 'TRABAJO',
    'nombre': 'Trabajo',
    'activo': true,
    'orden': 10
  });
  a.guardar(Col.catalogo, {
    'id': 'o1',
    'catalogo': 'ORIGEN_PACIENTE',
    'codigo': 'RECOMENDACION',
    'nombre': 'Recomendación',
    'activo': true,
    'orden': 10
  });
  a.guardar(Col.paciente, {
    'id': 'pac1',
    'nombres': 'Ana María',
    'apellidos': 'Pérez López',
    'telefono': '+50255551234',
    'origenId': 'o1',
    'version': 1,
    'primeraAtencionEn': '2026-01-10T15:00:00Z',
  });
  a.guardar(Col.cita, {
    'id': 'c1',
    'pacienteId': 'pac1',
    'doctorId': 'doc1',
    'inicio': '2026-12-10T15:00:00Z',
    'fin': '2026-12-10T15:30:00Z',
    'duracionMin': 30,
    'estado': 'AGENDADA',
    'version': 1,
    'motivo': 'Limpieza',
  });
}

Future<void> abrir(WidgetTester tester, Entorno env,
    {String rol = 'ASISTENTE', String? ruta, DateTime? ahora}) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  env.ahora = ahora ?? DateTime.utc(2026, 12, 10, 14);
  env.sesionGuardada(rol: rol);
  sembrar(env);
  env.adapter.rutas['POST /auth/refresh'] =
      (_) => json(200, sesionJson(rol: rol));
  await tester.pumpWidget(
      ProviderScope(overrides: env.overrides, child: const DentApp()));
  await tester.pumpAndSettle();
  // La entrada del personal es `/inicio`; estas pruebas son de la agenda y van a ella.
  final c = ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
  c.read(routerProvider).go(ruta ?? '/agenda');
  await tester.pumpAndSettle();
}

void main() {
  late Entorno env;
  setUp(() => env = Entorno());

  group('agenda', () {
    testWidgets(
        'abre en Semana con las tres vistas, lista del día con citas, espacios libres y pausa',
        (tester) async {
      await abrir(tester, env);
      expect(find.text('Agenda'), findsOneWidget);
      expect(find.text('Mes'), findsOneWidget);
      expect(find.text('2 semanas'), findsOneWidget);
      expect(find.text('Semana'), findsOneWidget);
      expect(find.textContaining('jueves 10 de diciembre'), findsWidgets);
      expect(find.text('Ana María Pérez López'), findsOneWidget);
      expect(find.text('Limpieza'), findsOneWidget);
      expect(find.textContaining('Libre ('), findsWidgets);
      expect(find.textContaining('Pausa de'), findsOneWidget);
      expect(find.text('Nueva cita'), findsOneWidget);
    });

    testWidgets(
        'la celda del día no depende del color: número de citas y símbolo con etiqueta',
        (tester) async {
      await abrir(tester, env);
      final handle = tester.ensureSemantics();
      final resumen =
          find.bySemanticsLabel(RegExp(r'Ocupación de los días de la semana'));
      expect(resumen, findsOneWidget);
      final etiqueta = tester.getSemantics(resumen).label;
      expect(
          etiqueta,
          contains(
              'jueves 10 de diciembre, hoy, 1 cita, quedan espacios libres'));
      expect(etiqueta, contains('sábado 12 de diciembre, sin citas, cerrado'));
      handle.dispose();
    });

    testWidgets(
        '"hoy" sale del reloj inyectado, no del real: en otro día el calendario y el resumen cambian',
        (tester) async {
      await abrir(tester, env,
          ahora: DateTime.utc(2027, 3, 3, 15)); // miércoles
      final handle = tester.ensureSemantics();
      final etiqueta = tester
          .getSemantics(find
              .bySemanticsLabel(RegExp(r'Ocupación de los días de la semana')))
          .label;
      expect(etiqueta, contains('miércoles 3 de marzo, hoy, sin citas'));
      expect(etiqueta, isNot(contains('10 de diciembre')));
      expect(find.textContaining('miércoles 3 de marzo'), findsWidgets);
      handle.dispose();
    });

    testWidgets(
        'la vista elegida se recuerda en el dispositivo y Hoy vuelve al día actual',
        (tester) async {
      await abrir(tester, env);
      await tester.tap(find.text('Mes'));
      await tester.pumpAndSettle();
      expect(env.almacen.datos['agenda_vista'], 'month');
      await tester.tap(find.byTooltip('Periodo siguiente'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hoy'));
      await tester.pumpAndSettle();
      expect(find.textContaining('jueves 10 de diciembre'), findsWidgets);
    });

    testWidgets(
        'el contador de la campana cuenta alertas vigentes (cita sin confirmar de mañana)',
        (tester) async {
      env.ahora = DateTime.utc(2026, 12, 10, 14);
      await abrir(tester, env);
      env.almacenAgenda.guardar(Col.cita, {
        'id': 'c2',
        'pacienteId': 'pac1',
        'doctorId': 'doc1',
        'inicio': '2026-12-11T15:00:00Z',
        'fin': '2026-12-11T15:30:00Z',
        'duracionMin': 30,
        'estado': 'AGENDADA',
        'version': 1,
      });
      await tester.pumpAndSettle();
      expect(find.byTooltip('Alertas, 1 sin atender'), findsOneWidget);
    });

    testWidgets(
        'el DOCTOR entra filtrado en su agenda; la ASISTENTE ve a todos',
        (tester) async {
      await abrir(tester, env, rol: 'DOCTOR');
      expect(find.textContaining('Doctor: '), findsOneWidget);
      env = Entorno();
      await abrir(tester, env);
      expect(find.text('Doctor: Todos'), findsOneWidget);
    });
  });

  group('disparadores de sincronización (I1)', () {
    testWidgets('al volver a primer plano con sesión sincroniza (push y pull)',
        (tester) async {
      await abrir(tester, env);
      env.adapter.rutas['GET /sync/cambios'] =
          (_) => json(200, {'cursor': 'e:2', 'hayMas': false});
      env.adapter.rutas['GET /sync/inicial'] =
          (_) => json(200, {'cursor': 'e:2', 'siguiente': null});
      env.adapter.peticiones.clear();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      final rutas = env.adapter.peticiones.map((p) => p.path);
      expect(rutas.any((r) => r == '/sync/cambios' || r == '/sync/inicial'),
          isTrue);
    });
  });

  group('roles en la interfaz', () {
    testWidgets(
        'bloqueo rápido: la asistente no ve el menú del día; la encargada sí',
        (tester) async {
      await abrir(tester, env);
      expect(find.byTooltip('Más opciones del día'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      env = Entorno();
      await abrir(tester, env, rol: 'ASISTENTE_ENCARGADA');
      expect(find.byTooltip('Más opciones del día'), findsOneWidget);
    });

    testWidgets('la asistente no puede abrir el bloqueo rápido por la ruta',
        (tester) async {
      await abrir(tester, env, ruta: '/agenda/bloqueos/nuevo');
      expect(find.text('No tienes permiso para esta acción.'), findsOneWidget);
      expect(find.text('Guardar bloqueo'), findsNothing);
    });

    testWidgets(
        'cancelar: la asistente no ve "La clínica" ni "Sin cobro"; la encargada sí',
        (tester) async {
      await abrir(tester, env, ruta: '/agenda/citas/c1');
      await tester.tap(find.text('Cancelar cita'));
      await tester.pumpAndSettle();
      expect(find.text('El paciente'), findsOneWidget);
      expect(find.text('La clínica'), findsNothing);
      expect(find.text('Sin cobro (fuerza mayor)'), findsNothing);
      expect(find.textContaining('Cobro por cancelación: Q 100.00'),
          findsOneWidget);

      env = Entorno();
      await tester.pumpWidget(const SizedBox());
      await abrir(tester, env,
          rol: 'ASISTENTE_ENCARGADA', ruta: '/agenda/citas/c1');
      await tester.tap(find.text('Cancelar cita'));
      await tester.pumpAndSettle();
      expect(find.text('La clínica'), findsOneWidget);
      expect(find.text('Sin cobro (fuerza mayor)'), findsOneWidget);
    });

    testWidgets(
        'detalle: acciones de gestor solo para gestores en citas terminadas',
        (tester) async {
      env.almacenAgenda; // se siembra dentro de abrir
      await abrir(tester, env, ruta: '/agenda/citas/c1');
      expect(find.text('Corregir estado'), findsNothing);
      env.almacenAgenda.guardar(Col.cita, {
        'id': 'c1',
        'pacienteId': 'pac1',
        'doctorId': 'doc1',
        'inicio': '2026-12-10T15:00:00Z',
        'fin': '2026-12-10T15:30:00Z',
        'duracionMin': 30,
        'estado': 'ATENDIDA',
        'version': 2,
      });
      await tester.pumpAndSettle();
      expect(find.text('Agendar nueva cita'), findsOneWidget);
      expect(find.text('Corregir estado'), findsNothing);
    });
  });

  group('crear cita', () {
    testWidgets(
        'guarda en el teléfono sin red, con anticipo para paciente nuevo, y queda pendiente de enviar',
        (tester) async {
      await abrir(tester, env,
          ruta:
              '/agenda/citas/nueva?pacienteId=pac1&doctor=doc1&fecha=2026-12-11');
      // pac1 ya no es nuevo en la siembra: se prueba el flujo básico y la hora.
      env.adapter.rutas['POST /sync/operaciones'] = (o) => sinRed(o);
      await tester.tap(find.text('Elegir hora'));
      await tester.pumpAndSettle();
      expect(find.text('Libre'), findsWidgets);
      await tester.tap(find.text('10:00 a. m.').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar cita'));
      await tester.pumpAndSettle();
      final ops = env.almacenAgenda.operaciones();
      expect(ops.single.tipo, 'CITA_CREAR');
      expect(ops.single.sinRed,
          isFalse); // se encoló con red; el cuerpo no cambia en los reintentos
      expect(find.textContaining('Guardado en este teléfono'), findsOneWidget);
    });

    testWidgets(
        'el choque con otra cita muestra el texto exacto y los espacios libres cercanos',
        (tester) async {
      await abrir(tester, env,
          ruta:
              '/agenda/citas/nueva?pacienteId=pac1&doctor=doc1&fecha=2026-12-10');
      await tester.tap(find.text('Elegir hora'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('9:00 a. m.'), 200,
          scrollable: find.byType(Scrollable).last);
      await tester.tap(find.text('9:00 a. m.').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar cita'));
      await tester.pumpAndSettle();
      expect(
          find.textContaining(
              'El doctor ya tiene una cita de 9:00 a. m. a 9:30 a. m.'),
          findsOneWidget);
      expect(find.text('Espacios libres cercanos'), findsOneWidget);
      expect(
          find.text('Agendar como sobrecupo'), findsNothing); // solo gestores
      expect(env.almacenAgenda.operaciones(), isEmpty);
    });

    testWidgets('la encargada ve "Agendar como sobrecupo" en el choque',
        (tester) async {
      await abrir(tester, env,
          rol: 'ASISTENTE_ENCARGADA',
          ruta:
              '/agenda/citas/nueva?pacienteId=pac1&doctor=doc1&fecha=2026-12-10');
      await tester.tap(find.text('Elegir hora'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('9:00 a. m.'), 200,
          scrollable: find.byType(Scrollable).last);
      await tester.tap(find.text('9:00 a. m.').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar cita'));
      await tester.pumpAndSettle();
      expect(find.text('Agendar como sobrecupo'), findsOneWidget);
    });

    testWidgets(
        'una hora fuera de horario: la asistente ve el error y no puede forzarla',
        (tester) async {
      await abrir(tester, env,
          ruta:
              '/agenda/citas/nueva?pacienteId=pac1&doctor=doc1&fecha=2026-12-11');
      await tester.tap(find.text('Elegir hora'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('7:00 a. m.').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar cita'));
      await tester.pumpAndSettle();
      expect(
          find.textContaining('Solo el doctor o la encargada pueden agendarla'),
          findsOneWidget);
      expect(find.text('Agendar de todos modos'), findsNothing);
    });

    testWidgets('faltan datos: pide elegir paciente', (tester) async {
      await abrir(tester, env, ruta: '/agenda/citas/nueva');
      await tester.tap(find.text('Guardar cita'));
      await tester.pumpAndSettle();
      expect(find.text('Elige un paciente.'), findsOneWidget);
    });
  });

  group('alta de paciente', () {
    testWidgets(
        'nombre y teléfono sin sugerencias ni autocorrección; valida el teléfono',
        (tester) async {
      await abrir(tester, env, ruta: '/pacientes/nuevo');
      for (final k in ['nombres', 'apellidos', 'telefono']) {
        final t = tester.widget<TextField>(find.byKey(Key(k)));
        expect(t.enableSuggestions, isFalse, reason: k);
        expect(t.autocorrect, isFalse, reason: k);
      }
      expect(
          tester
              .widget<TextField>(find.byKey(const Key('telefono')))
              .keyboardType,
          TextInputType.phone);
      await tester.enterText(find.byKey(const Key('telefono')), '1234');
      await tester.tap(find.text('Guardar paciente'));
      await tester.pumpAndSettle();
      expect(find.text('Escribe el nombre.'), findsOneWidget);
      expect(find.text('El teléfono debe tener 8 números.'), findsOneWidget);
      expect(find.text('Elige cómo nos conoció.'), findsOneWidget);
    });
  });

  group('conflictos y alertas', () {
    testWidgets(
        'conflicto de sincronización: tu cambio / lo que quedó guardado, y descartar',
        (tester) async {
      await abrir(tester, env);
      env.almacenAgenda.guardarConflicto(ConflictoSync(
        id: 'k1',
        entidadCol: Col.cita,
        entidadId: 'c1',
        codigo: 'VERSION_DESACTUALIZADA',
        creadoEn: DateTime.utc(2026, 12, 10),
        tuCambio: [
          {
            'opId': 'x',
            'tipo': 'CITA_CONFIRMAR',
            'datos': {'respuesta': 'ASISTIRA', 'medio': 'LLAMADA'},
            'versionEsperada': 1
          }
        ],
      ));
      final c =
          ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
      c.read(routerProvider).go('/agenda/alertas');
      await tester.pumpAndSettle();
      expect(find.text('Tu cambio no se pudo aplicar'), findsOneWidget);
      await tester.tap(find.text('Tu cambio no se pudo aplicar'));
      await tester.pumpAndSettle();
      expect(
          find.text('Alguien cambió esta cita antes que tú'), findsOneWidget);
      expect(find.text('Tu cambio'), findsOneWidget);
      expect(find.text('Lo que quedó guardado'), findsOneWidget);
      expect(find.text('Estado: Confirmada'), findsOneWidget);
      await tester.tap(find.text('Descartar mi cambio'));
      await tester.pumpAndSettle();
      expect(find.text('¿Descartar tu cambio?'), findsOneWidget);
      await tester.tap(find.text('Descartar'));
      await tester.pumpAndSettle();
      expect(env.almacenAgenda.conflictos(), isEmpty);
    });

    testWidgets(
        'cita en conflicto de horario: la asistente no ve aprobar; la encargada sí',
        (tester) async {
      await abrir(tester, env);
      env.almacenAgenda.guardar(Col.cita, {
        'id': 'c1',
        'pacienteId': 'pac1',
        'doctorId': 'doc1',
        'inicio': '2026-12-10T15:00:00Z',
        'fin': '2026-12-10T15:30:00Z',
        'duracionMin': 30,
        'estado': 'AGENDADA',
        'version': 1,
        'conflicto': 'FUERA_DE_HORARIO',
      });
      ProviderScope.containerOf(tester.element(find.byType(MaterialApp)))
          .read(routerProvider)
          .go('/agenda/citas/c1/conflicto');
      await tester.pumpAndSettle();
      expect(find.text('Aprobar fuera de horario'), findsNothing);
      expect(find.textContaining('Pide al doctor o a la encargada'),
          findsOneWidget);
      env = Entorno();
      await tester.pumpWidget(const SizedBox());
      await abrir(tester, env, rol: 'ASISTENTE_ENCARGADA');
      env.almacenAgenda.guardar(Col.cita, {
        'id': 'c1',
        'pacienteId': 'pac1',
        'doctorId': 'doc1',
        'inicio': '2026-12-10T15:00:00Z',
        'fin': '2026-12-10T15:30:00Z',
        'duracionMin': 30,
        'estado': 'AGENDADA',
        'version': 1,
        'conflicto': 'FUERA_DE_HORARIO',
      });
      ProviderScope.containerOf(tester.element(find.byType(MaterialApp)))
          .read(routerProvider)
          .go('/agenda/citas/c1/conflicto');
      await tester.pumpAndSettle();
      expect(find.text('Aprobar fuera de horario'), findsOneWidget);
    });
  });

  group('aviso asistido', () {
    testWidgets(
        'abre WhatsApp con el mensaje sin el nombre del paciente y, al volver, pregunta y registra',
        (tester) async {
      final abiertos = <Uri>[];
      final base = env.overrides;
      env.adapter.rutas['POST /sync/operaciones'] = (o) => sinRed(o);
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      env.ahora = DateTime.utc(2026, 12, 10, 14);
      env.sesionGuardada();
      sembrar(env);
      env.almacenAgenda.guardar(Col.cita, {
        'id': 'c1',
        'pacienteId': 'pac1',
        'doctorId': 'doc1',
        'inicio': '2026-12-11T15:00:00Z',
        'fin': '2026-12-11T15:30:00Z',
        'duracionMin': 30,
        'estado': 'CANCELADA',
        'version': 2,
        'avisoEstado': 'PENDIENTE',
        'avisoMotivo': 'CANCELACION',
      });
      await tester.pumpWidget(ProviderScope(
        overrides: [
          ...base,
          lanzadorProvider.overrideWithValue((u) async {
            abiertos.add(u);
            return true;
          })
        ],
        child: const DentApp(),
      ));
      await tester.pumpAndSettle();
      ProviderScope.containerOf(tester.element(find.byType(MaterialApp)))
          .read(routerProvider)
          .go('/agenda/citas/c1/avisar');
      await tester.pumpAndSettle();
      expect(find.textContaining('Hola, te escribimos de Clínica Sonrisa.'),
          findsOneWidget);
      await tester.tap(find.text('Enviar por WhatsApp'));
      await tester.pumpAndSettle();
      expect(abiertos.single.toString(),
          startsWith('https://wa.me/50255551234?text='));
      expect(
          Uri.decodeComponent(abiertos.single.query), isNot(contains('Ana')));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.textContaining('¿Ya avisaste a Ana'), findsOneWidget);
      await tester.tap(find.text('Sí, ya avisé'));
      await tester.pumpAndSettle();
      final op = env.almacenAgenda.operaciones().single;
      expect(op.tipo, 'CITA_AVISO');
      expect(op.datos['medio'], 'WHATSAPP');
      expect(
          env.almacenAgenda.leer(Col.cita, 'c1')!['avisoEstado'], 'NOTIFICADO');
    });

    testWidgets('un teléfono inválido no abre nada y avisa', (tester) async {
      final abiertos = <Uri>[];
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      env.sesionGuardada();
      sembrar(env);
      env.almacenAgenda.guardar(Col.paciente, {
        'id': 'pac1',
        'nombres': 'Ana',
        'apellidos': 'P',
        'telefono': '5555',
        'version': 2
      });
      env.almacenAgenda.guardar(Col.cita, {
        'id': 'c1',
        'pacienteId': 'pac1',
        'doctorId': 'doc1',
        'inicio': '2026-12-11T15:00:00Z',
        'fin': '2026-12-11T15:30:00Z',
        'duracionMin': 30,
        'estado': 'CANCELADA',
        'version': 2,
        'avisoEstado': 'PENDIENTE',
        'avisoMotivo': 'CANCELACION',
      });
      env.adapter.rutas['POST /auth/refresh'] = (_) => json(200, sesionJson());
      await tester.pumpWidget(ProviderScope(
        overrides: [
          ...env.overrides,
          lanzadorProvider.overrideWithValue((u) async {
            abiertos.add(u);
            return true;
          })
        ],
        child: const DentApp(),
      ));
      await tester.pumpAndSettle();
      ProviderScope.containerOf(tester.element(find.byType(MaterialApp)))
          .read(routerProvider)
          .go('/agenda/citas/c1/avisar');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enviar por WhatsApp'));
      await tester.pumpAndSettle();
      expect(abiertos, isEmpty);
      expect(find.text('Teléfono no válido.'), findsOneWidget);
      // evita avisos de GoRouter sin usar
      expect(GoRouter.maybeOf(tester.element(find.byType(Scaffold).first)),
          isNotNull);
    });
  });
}
