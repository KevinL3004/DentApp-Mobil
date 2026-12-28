import 'dart:convert';

import 'package:dentapp_mobile/app.dart';
import 'package:dentapp_mobile/core/router/app_router.dart';
import 'package:dentapp_mobile/features/agenda/data/almacen_agenda.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fakes.dart';

const textoClinico = 'Dolor en molar inferior derecho';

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
  a.guardar(Col.usuario,
      {'id': 'doc1', 'nombre': 'Dra. López', 'rol': 'DOCTOR', 'activo': true});
  a.guardar(Col.paciente, {
    'id': 'pac1',
    'nombres': 'Ana María',
    'apellidos': 'Pérez López',
    'telefono': '+50255551234',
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
  });
}

Map<String, dynamic> perfilJson(
        {String? dpi = '2345678900101', bool menor = false}) =>
    {
      'paciente': {
        'id': 'pac1',
        'nombres': 'Ana María',
        'apellidos': 'Pérez López',
        'telefono': '+50255551234',
        'fechaNacimiento': '1990-05-04',
        'version': 4,
        'dpi': dpi,
        'correo': 'ana@correo.gt',
        'ocupacion': 'Maestra',
        'estadoCivil': 'CASADO',
        'municipioCodigo': '1301',
        'fotoArchivoId': null,
        'edad': 36,
        'esMenor': menor,
        'faltaFechaNacimiento': false,
      },
      'tutores': <dynamic>[],
      'alertas': ['ALERGIA_ANTIBIOTICOS', 'DIABETES'],
      'resumen': {'saldo': '450.00', 'planesActivos': 1},
    };

Map<String, dynamic> historiaJson({int version = 2}) => {
      'formularioVersion': 1,
      'datos': {
        'alergias': {
          'penicilina': {'respuesta': 'SI', 'detalle': 'Erupción'},
        },
      },
      'alertas': [
        {
          'clave': 'ALERGIA_ANTIBIOTICOS',
          'origen': 'AUTO',
          'visiblePaciente': true
        },
      ],
      'version': version,
      'actualizadoEn': '2026-12-01T10:00:00Z',
      'actualizadoPor': {'id': 'doc1', 'nombre': 'Dra. López'},
    };

Map<String, dynamic> notaJson(
        {String id = 'n1',
        String autor = 'u1',
        String vis = 'EQUIPO',
        String hasta = '2026-12-11T14:00:00Z'}) =>
    {
      'id': id,
      'autor': {
        'id': autor,
        'nombre': autor == 'u1' ? 'Ana Pérez' : 'Dr. Ruiz'
      },
      'fechaAtencion': '2026-12-10',
      'piezas': [16],
      'presion': {'sistolica': 120, 'diastolica': 80},
      'pulso': 70,
      'comentario': textoClinico,
      'visibilidad': vis,
      'editableHasta': hasta,
      'version': 3,
    };

Map<String, dynamic> error(int s, String codigo,
        [Map<String, dynamic>? detalle]) =>
    {
      'statusCode': s,
      'codigo': codigo,
      'mensaje': 'x',
      if (detalle != null) 'detalle': detalle
    };

String instantanea(Entorno env) => jsonEncode(
    {for (final c in Col.values) c.name: env.almacenAgenda.listar(c)});

Future<void> abrir(WidgetTester tester, Entorno env,
    {required String rol, required String ruta}) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  env.ahora = DateTime.utc(2026, 12, 10, 14);
  env.sesionGuardada(rol: rol);
  sembrar(env);
  env.adapter.rutas['POST /auth/refresh'] =
      (_) => json(200, sesionJson(rol: rol));
  await tester.pumpWidget(
      ProviderScope(overrides: env.overrides, child: const DentApp()));
  await tester.pumpAndSettle();
  final c = ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
  c.read(routerProvider).go(ruta);
  await tester.pumpAndSettle();
}

void main() {
  late Entorno env;
  setUp(() => env = Entorno());

  void rutasBase(
      {Map<String, dynamic>? perfil,
      Object? historia,
      Map<String, dynamic>? notas}) {
    env.adapter.rutas['GET /pacientes/pac1/perfil'] =
        (_) => json(200, perfil ?? perfilJson());
    env.adapter.rutas['GET /pacientes/pac1/historia'] =
        (_) => json(200, historia);
    env.adapter.rutas['GET /pacientes/pac1/notas'] = (_) =>
        json(200, notas ?? {'items': <dynamic>[], 'siguienteCursor': null});
    env.adapter.rutas['GET /catalogos/municipios'] = (_) => json(200, [
          {
            'codigo': '1301',
            'nombre': 'Totonicapán',
            'departamento': 'Totonicapán',
            'departamentoCodigo': '13'
          },
        ]);
  }

  group('expediente y entradas', () {
    testWidgets(
        '«Ver expediente» desde la cita abre la ficha con sus pestañas y el saldo de agenda',
        (tester) async {
      rutasBase();
      await abrir(tester, env, rol: 'ASISTENTE', ruta: '/agenda/citas/c1');
      await tester.tap(find.text('Ver expediente'));
      await tester.pumpAndSettle();
      expect(find.text('Expediente'), findsOneWidget);
      for (final t in [
        'Datos',
        'Historia',
        'Notas',
        'Citas',
        'Plan',
        'Cuenta'
      ]) {
        expect(find.text(t), findsOneWidget);
      }
      expect(find.text('Ana María Pérez López'), findsWidgets);
      expect(
          find.textContaining(
              'Alertas médicas: Alergia a antibióticos · Diabetes'),
          findsOneWidget);
    });

    testWidgets(
        'Plan y Cuenta ya no son «Próximamente»: piden sus datos al API',
        (tester) async {
      rutasBase();
      env.adapter.rutas['GET /pacientes/pac1/planes'] = (_) => json(200, []);
      env.adapter.rutas['GET /pacientes/pac1/estado-cuenta'] =
          (_) => json(200, {'movimientos': [], 'saldo': '0.00'});
      await abrir(tester, env, rol: 'DOCTOR', ruta: '/pacientes/pac1/plan');
      expect(find.textContaining('próximamente'), findsNothing);
      expect(find.text('Este paciente no tiene plan de tratamiento.'),
          findsOneWidget);
    });

    testWidgets(
        'sin red: el perfil muestra los datos básicos del caché y avisa',
        (tester) async {
      env.adapter.rutas['GET /pacientes/pac1/perfil'] = (o) => sinRed(o);
      await abrir(tester, env, rol: 'ASISTENTE', ruta: '/pacientes/pac1/datos');
      expect(
          find.text('Sin conexión: mostrando datos básicos.'), findsOneWidget);
      expect(
          find.textContaining(
              'Necesitas conexión para ver las alertas y el resumen'),
          findsOneWidget);
      expect(find.text('Ana María Pérez López'), findsWidgets);
      expect(find.textContaining('+502 5555 1234'), findsWidgets);
      expect(find.text('Editar datos adicionales'), findsNothing);
    });

    testWidgets(
        'con red muestra DPI completo a la doctora y enmascarado a la asistente',
        (tester) async {
      rutasBase();
      await abrir(tester, env, rol: 'DOCTOR', ruta: '/pacientes/pac1/datos');
      expect(find.textContaining('2345 67890 0101'), findsOneWidget);
      expect(find.textContaining('Debe Q 450.00'), findsOneWidget);
      expect(find.text('Totonicapán, Totonicapán'),
          findsNothing); // el municipio se muestra por nombre
      expect(find.textContaining('Municipio: Totonicapán'), findsOneWidget);
    });
  });

  group('perfil: DPI por rol', () {
    testWidgets(
        'la asistente no puede cambiar un DPI existente (solo lectura enmascarado)',
        (tester) async {
      rutasBase(perfil: perfilJson(dpi: '•••• •••• •0101'));
      await abrir(tester, env,
          rol: 'ASISTENTE', ruta: '/pacientes/pac1/perfil/editar');
      expect(find.text('DPI (13 dígitos)'), findsNothing);
      expect(
          find.textContaining(
              'Solo el doctor y la encargada ven o cambian el DPI completo'),
          findsOneWidget);
      expect(find.text('•••• •••• •0101'), findsOneWidget);
    });

    testWidgets('la asistente sí puede registrarlo si el paciente no tiene DPI',
        (tester) async {
      rutasBase(perfil: perfilJson(dpi: null));
      await abrir(tester, env,
          rol: 'ASISTENTE', ruta: '/pacientes/pac1/perfil/editar');
      expect(find.text('DPI (13 dígitos)'), findsOneWidget);
    });

    testWidgets(
        'la encargada ve y edita el DPI completo; sin cambios no se envía nada',
        (tester) async {
      rutasBase();
      await abrir(tester, env,
          rol: 'ASISTENTE_ENCARGADA', ruta: '/pacientes/pac1/perfil/editar');
      expect(find.text('2345678900101'), findsOneWidget);
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(env.adapter.contar('PATCH /pacientes/pac1'), 0);
    });

    testWidgets(
        'PATCH envía solo lo que cambió, con versionEsperada y opId; 409 por DPI duplicado ofrece abrir el otro expediente',
        (tester) async {
      rutasBase();
      env.adapter.rutas['PATCH /pacientes/pac1'] = (_) => json(
          409,
          error(409, 'DPI_DUPLICADO', {
            'paciente': {'id': 'pac2', 'nombres': 'Luis', 'apellidos': 'Gómez'},
          }));
      await abrir(tester, env,
          rol: 'DOCTOR', ruta: '/pacientes/pac1/perfil/editar');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'DPI (13 dígitos)'),
          '1111 22222 3333');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      final cuerpo = env.adapter.peticiones
          .lastWhere((p) => p.method == 'PATCH')
          .data as Map;
      expect(cuerpo['dpi'], '1111222223333');
      expect(cuerpo['versionEsperada'], 4);
      expect(cuerpo['opId'], isA<String>());
      expect(cuerpo.keys.toSet(), {'dpi', 'versionEsperada', 'opId'});
      expect(
          find.textContaining(
              'Ya existe un paciente con este DPI: Luis Gómez.'),
          findsOneWidget);
      expect(find.text('Abrir ese expediente'), findsOneWidget);
    });
  });

  group('historia', () {
    testWidgets('la asistente solo lee: sin botones de edición',
        (tester) async {
      rutasBase(historia: historiaJson());
      await abrir(tester, env,
          rol: 'ASISTENTE', ruta: '/pacientes/pac1/historia');
      expect(find.text('Solo el doctor edita la historia.'), findsOneWidget);
      expect(find.text('Editar historia'), findsNothing);
      expect(find.text('Historial de versiones'), findsNothing);
      expect(
          find.textContaining(
              'Actualizada el 01/12/2026 por Dra. López · versión 2'),
          findsOneWidget);
    });

    testWidgets(
        'sin historia: la doctora ve «Crear historia»; la asistente solo el texto',
        (tester) async {
      rutasBase();
      await abrir(tester, env, rol: 'DOCTOR', ruta: '/pacientes/pac1/historia');
      expect(find.text('Todavía no hay historia clínica.'), findsOneWidget);
      expect(find.text('Crear historia'), findsOneWidget);
    });

    testWidgets('sin historia y como asistente: no hay «Crear historia»',
        (tester) async {
      rutasBase();
      await abrir(tester, env,
          rol: 'ASISTENTE', ruta: '/pacientes/pac1/historia');
      expect(find.text('Crear historia'), findsNothing);
      expect(find.text('Solo el doctor edita la historia.'), findsOneWidget);
    });

    testWidgets(
        'sin red: «Necesitas conexión para ver la historia» con Reintentar',
        (tester) async {
      env.adapter.rutas['GET /pacientes/pac1/perfil'] = (o) => sinRed(o);
      env.adapter.rutas['GET /pacientes/pac1/historia'] = (o) => sinRed(o);
      await abrir(tester, env, rol: 'DOCTOR', ruta: '/pacientes/pac1/historia');
      expect(find.text('Necesitas conexión para ver la historia.'),
          findsOneWidget);
      expect(find.text('Reintentar'), findsOneWidget);
    });

    testWidgets('403 como respaldo: «Tu rol no permite esta acción.»',
        (tester) async {
      rutasBase();
      env.adapter.rutas['GET /pacientes/pac1/historia'] =
          (_) => json(403, error(403, 'ACCESO_DENEGADO'));
      await abrir(tester, env,
          rol: 'ASISTENTE', ruta: '/pacientes/pac1/historia');
      expect(find.text('Tu rol no permite esta acción.'), findsOneWidget);
    });

    testWidgets('un rol sin permiso no puede abrir el formulario por URL',
        (tester) async {
      rutasBase(historia: historiaJson());
      await abrir(tester, env,
          rol: 'ASISTENTE_ENCARGADA', ruta: '/pacientes/pac1/historia/editar');
      expect(find.text('Solo el doctor puede editar la historia.'),
          findsOneWidget);
      expect(find.text('Guardar historia'), findsNothing);
    });

    testWidgets(
        '409 por versión: conserva el borrador, ofrece «Recargar» y reintenta con la versión nueva; nada va al teléfono',
        (tester) async {
      var versionServidor = 2;
      rutasBase();
      env.adapter.rutas['GET /pacientes/pac1/historia'] =
          (_) => json(200, historiaJson(version: versionServidor));
      var puts = 0;
      env.adapter.rutas['PUT /pacientes/pac1/historia'] = (_) {
        puts++;
        if (puts == 1) {
          return json(
              409,
              error(409, 'VERSION_DESACTUALIZADA', {
                'actual': {'version': 5}
              }));
        }
        return json(200, {'version': 6, 'alertas': <dynamic>[]});
      };
      await abrir(tester, env,
          rol: 'DOCTOR', ruta: '/pacientes/pac1/historia/editar');
      final antes = instantanea(env);

      await tester.enterText(
          find.widgetWithText(TextFormField, 'Motivo de consulta'),
          textoClinico);
      await tester.tap(find.text('Guardar historia'));
      await tester.pumpAndSettle();
      expect(
          find.textContaining(
              'Otra persona modificó esto mientras lo editabas'),
          findsOneWidget);
      expect(find.text('Recargar'), findsOneWidget);
      expect(find.text(textoClinico),
          findsOneWidget); // el borrador sigue en pantalla
      var cuerpo = env.adapter.peticiones
          .lastWhere((p) => p.method == 'PUT')
          .data as Map;
      expect(cuerpo['versionEsperada'], 2);
      expect(cuerpo['formularioVersion'], 1);
      expect(
          (cuerpo['datos'] as Map)['motivo'], {'motivoConsulta': textoClinico});

      versionServidor = 5;
      await tester.tap(find.text('Recargar'));
      await tester.pumpAndSettle();
      expect(find.text(textoClinico), findsOneWidget);
      await tester
          .pump(const Duration(seconds: 6)); // el aviso inferior ya se fue
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar historia'));
      await tester.pumpAndSettle();
      cuerpo = env.adapter.peticiones.lastWhere((p) => p.method == 'PUT').data
          as Map;
      expect(cuerpo['versionEsperada'], 5);

      // Nada clínico en el almacén local ni en el almacén seguro.
      expect(instantanea(env), antes);
      expect(instantanea(env), isNot(contains(textoClinico)));
      expect(env.almacen.datos.values.join(' '), isNot(contains(textoClinico)));
    });

    testWidgets(
        'sin red al guardar: mensaje de datos conservados y el texto sigue ahí',
        (tester) async {
      rutasBase(historia: historiaJson());
      env.adapter.rutas['PUT /pacientes/pac1/historia'] = (o) => sinRed(o);
      await abrir(tester, env,
          rol: 'DOCTOR', ruta: '/pacientes/pac1/historia/editar');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Motivo de consulta'),
          textoClinico);
      await tester.tap(find.text('Guardar historia'));
      await tester.pumpAndSettle();
      expect(
          find.text(
              'No se pudo guardar. Tus datos siguen aquí; reintenta cuando haya conexión.'),
          findsOneWidget);
      expect(find.text(textoClinico), findsOneWidget);
    });
  });

  group('notas', () {
    testWidgets('la asistente lee: sin «Nueva nota» ni acciones',
        (tester) async {
      rutasBase(notas: {
        'items': [
          {'nota': notaJson(), 'adendas': <dynamic>[]},
        ],
        'siguienteCursor': null,
      });
      await abrir(tester, env, rol: 'ASISTENTE', ruta: '/pacientes/pac1/notas');
      expect(find.text(textoClinico), findsOneWidget);
      expect(find.text('Nueva nota'), findsNothing);
      expect(find.text('Editar'), findsNothing);
      expect(find.text('Agregar adenda'), findsNothing);
      expect(find.byTooltip('Más acciones'), findsNothing);
    });

    testWidgets(
        'la doctora ve acciones solo en sus notas; la nota ajena es de lectura',
        (tester) async {
      rutasBase(notas: {
        'items': [
          {'nota': notaJson(), 'adendas': <dynamic>[]},
          {'nota': notaJson(id: 'n2', autor: 'otro'), 'adendas': <dynamic>[]},
        ],
        'siguienteCursor': null,
      });
      await abrir(tester, env, rol: 'DOCTOR', ruta: '/pacientes/pac1/notas');
      expect(find.text('Nueva nota'), findsOneWidget);
      expect(find.text('Editar'), findsOneWidget);
      expect(find.text('Agregar adenda'), findsOneWidget);
      expect(find.textContaining('Editable hasta'), findsOneWidget);
    });

    testWidgets('pasadas las 24 h no hay «Editar», solo adenda',
        (tester) async {
      rutasBase(notas: {
        'items': [
          {
            'nota': notaJson(hasta: '2026-12-09T14:00:00Z'),
            'adendas': <dynamic>[]
          },
        ],
        'siguienteCursor': null,
      });
      await abrir(tester, env, rol: 'DOCTOR', ruta: '/pacientes/pac1/notas');
      expect(find.text('Editar'), findsNothing);
      expect(find.text('Agregar adenda'), findsOneWidget);
    });

    testWidgets(
        'compartir exige confirmar: cancelar no envía; confirmar envía confirmado: true',
        (tester) async {
      rutasBase(notas: {
        'items': [
          {'nota': notaJson(), 'adendas': <dynamic>[]},
        ],
        'siguienteCursor': null,
      });
      env.adapter.rutas['POST /notas/n1/compartir'] =
          (_) => json(200, notaJson(vis: 'COMPARTIDA'));
      await abrir(tester, env, rol: 'DOCTOR', ruta: '/pacientes/pac1/notas');
      await tester.tap(find.byTooltip('Más acciones'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Compartir con el paciente').last);
      await tester.pumpAndSettle();
      expect(
          find.text(
              'Esta nota será visible para el paciente en su portal. ¿Compartirla?'),
          findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(env.adapter.contar('POST /notas/n1/compartir'), 0);
      expect(find.text('Compartida con el paciente'), findsNothing);

      await tester.tap(find.byTooltip('Más acciones'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Compartir con el paciente').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Compartir').last);
      await tester.pumpAndSettle();
      final cuerpo = env.adapter.peticiones
          .lastWhere((p) => p.path == '/notas/n1/compartir')
          .data as Map;
      expect(cuerpo, {'versionEsperada': 3, 'confirmado': true});
      expect(find.text('Compartida con el paciente'), findsOneWidget);
      // Compartida: ya no se puede editar ni cambiar visibilidad.
      expect(find.text('Editar'), findsNothing);
      expect(
          find.textContaining('Primero deja de compartirla'), findsOneWidget);
    });

    testWidgets(
        '«Nueva nota» no ofrece «Compartida» y envía el mismo id al reintentar tras un fallo de red',
        (tester) async {
      rutasBase();
      var intentos = 0;
      env.adapter.rutas['POST /pacientes/pac1/notas'] = (o) {
        intentos++;
        if (intentos == 1) return sinRed(o);
        return json(200, notaJson());
      };
      await abrir(tester, env,
          rol: 'DOCTOR', ruta: '/pacientes/pac1/notas/nueva');
      expect(find.text('Equipo'), findsOneWidget);
      expect(find.text('Solo doctores'), findsOneWidget);
      expect(find.textContaining('Compartida'), findsNothing);
      final antes = instantanea(env);
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Comentario'), textoClinico);
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Piezas (FDI)'), '16, 26');
      await tester.tap(find.text('Guardar nota'));
      await tester.pumpAndSettle();
      expect(
          find.text(
              'No se pudo guardar. Tus datos siguen aquí; reintenta cuando haya conexión.'),
          findsOneWidget);
      await tester.tap(find.text('Guardar nota'));
      await tester.pumpAndSettle();
      final posts = env.adapter.peticiones
          .where((p) => p.method == 'POST' && p.path == '/pacientes/pac1/notas')
          .toList();
      expect(posts, hasLength(2));
      expect((posts[0].data as Map)['id'], (posts[1].data as Map)['id']);
      expect((posts[1].data as Map)['piezas'], [16, 26]);
      expect((posts[1].data as Map)['visibilidad'], 'EQUIPO');
      expect(instantanea(env), antes);
      expect(env.almacen.datos.values.join(' '), isNot(contains(textoClinico)));
    });

    testWidgets('una pieza que no es FDI se marca antes de enviar',
        (tester) async {
      rutasBase();
      await abrir(tester, env,
          rol: 'DOCTOR', ruta: '/pacientes/pac1/notas/nueva');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Comentario'), 'Texto');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Piezas (FDI)'), '19');
      await tester.tap(find.text('Guardar nota'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Pieza no válida'), findsOneWidget);
      expect(env.adapter.contar('POST /pacientes/pac1/notas'), 0);
    });
  });
}
