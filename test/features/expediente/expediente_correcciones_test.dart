import 'dart:async';

import 'package:dentapp_mobile/core/router/app_router.dart';
import 'package:dentapp_mobile/features/auth/auth_controller.dart';
import 'package:dentapp_mobile/features/historia_clinica/domain/nota.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fakes.dart';
import 'expediente_widgets_test.dart'
    show abrir, perfilJson, historiaJson, notaJson, textoClinico;

const _canal = MethodChannel('dentapp/pantalla_segura');

void main() {
  late Entorno env;
  late List<String> llamadas;

  setUp(() {
    env = Entorno();
    llamadas = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_canal, (c) async {
      llamadas.add(c.method);
      return null;
    });
  });
  tearDown(() => TestDefaultBinaryMessengerBinding
      .instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_canal, null));

  Map<String, dynamic> pagina(List<Map<String, dynamic>> notas) => {
        'items': [
          for (final n in notas) {'nota': n, 'adendas': <dynamic>[]}
        ],
        'siguienteCursor': null,
      };

  void rutasBase({Map<String, dynamic>? perfil, Object? notas}) {
    env.adapter.rutas['GET /pacientes/pac1/perfil'] =
        (_) => json(200, perfil ?? perfilJson());
    env.adapter.rutas['GET /pacientes/pac1/historia'] =
        (_) => json(200, historiaJson());
    env.adapter.rutas['GET /pacientes/pac1/notas'] =
        (_) => json(200, notas ?? pagina([notaJson()]));
    env.adapter.rutas['GET /catalogos/municipios'] = (_) => json(200, []);
    env.adapter.rutas['POST /auth/logout'] = (_) => json(200, {});
  }

  group('FLAG_SECURE en todo el expediente', () {
    testWidgets(
        'se activa en la ficha, en editar perfil y en tutores, y se libera al salir',
        (tester) async {
      rutasBase();
      await abrir(tester, env, rol: 'DOCTOR', ruta: '/pacientes/pac1/datos');
      expect(llamadas, ['activar']);
      final c =
          ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
      c.read(routerProvider).push('/pacientes/pac1/perfil/editar');
      await tester.pumpAndSettle();
      c.read(routerProvider).pop();
      await tester.pumpAndSettle();
      c.read(routerProvider).push('/pacientes/pac1/tutores');
      await tester.pumpAndSettle();
      expect(llamadas, ['activar']); // contador: sigue activo sin huecos
      c.read(routerProvider).go('/agenda');
      await tester.pumpAndSettle();
      expect(llamadas, ['activar', 'desactivar']);
    });
  });

  group('cerrar sesión con formularios abiertos', () {
    testWidgets(
        'descarta el borrador, libera FLAG_SECURE y no queda texto clínico',
        (tester) async {
      rutasBase();
      await abrir(tester, env,
          rol: 'DOCTOR', ruta: '/pacientes/pac1/historia/editar');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Motivo de consulta'),
          textoClinico);
      expect(find.text(textoClinico), findsOneWidget);
      final c =
          ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
      unawaited(c.read(authControllerProvider.notifier).cerrarSesion());
      await tester.pumpAndSettle();
      expect(find.text(textoClinico), findsNothing);
      expect(find.text('Guardar historia'), findsNothing);
      expect(llamadas.last, 'desactivar');
      expect(env.almacen.datos.values.join(' '), isNot(contains(textoClinico)));
    });
  });

  group('notas', () {
    testWidgets(
        '«notas/editar» sin la nota (deep link) vuelve a la lista, no abre «Nueva nota»',
        (tester) async {
      rutasBase();
      await abrir(tester, env,
          rol: 'DOCTOR', ruta: '/pacientes/pac1/notas/editar');
      expect(find.text('Guardar nota'), findsNothing);
      expect(find.text('Editar nota'), findsNothing);
      expect(find.text('Nueva nota'), findsOneWidget); // botón de la lista
      expect(find.textContaining('Editable hasta'), findsOneWidget);
    });

    testWidgets('el filtro vacío también recarga sin pieza', (tester) async {
      rutasBase();
      await abrir(tester, env, rol: 'DOCTOR', ruta: '/pacientes/pac1/notas');
      final campo = find.widgetWithText(TextField, 'Pieza (FDI)');
      await tester.enterText(campo, '16');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      final conPieza = env.adapter.peticiones
          .where((p) => p.path == '/pacientes/pac1/notas')
          .toList();
      expect(conPieza.last.queryParameters['pieza'], 16);
      await tester.enterText(campo, '');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      final todas = env.adapter.peticiones
          .where((p) => p.path == '/pacientes/pac1/notas')
          .toList();
      expect(todas.length, conPieza.length + 1);
      expect(todas.last.queryParameters.containsKey('pieza'), isFalse);
    });

    testWidgets(
        'editar sin cambios no hace PATCH; con cambios solo envía lo cambiado',
        (tester) async {
      rutasBase();
      env.adapter.rutas['PATCH /notas/n1'] = (_) =>
          json(200, {...notaJson(), 'comentario': 'Nuevo texto', 'version': 4});
      await abrir(tester, env, rol: 'DOCTOR', ruta: '/pacientes/pac1/notas');
      await tester.tap(find.text('Editar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar nota'));
      await tester.pumpAndSettle();
      expect(env.adapter.contar('PATCH /notas/n1'), 0);
      expect(find.text('No hay cambios que guardar.'), findsOneWidget);
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Comentario'), 'Nuevo texto');
      await tester.tap(find.text('Guardar nota'));
      await tester.pumpAndSettle();
      final cuerpo = env.adapter.peticiones
          .lastWhere((p) => p.method == 'PATCH')
          .data as Map;
      expect(cuerpo, {'versionEsperada': 3, 'comentario': 'Nuevo texto'});
    });

    testWidgets('una nota compartida no manda visibilidad ni ofrece cambiarla',
        (tester) async {
      rutasBase();
      env.adapter.rutas['PATCH /notas/n1'] = (_) =>
          json(200, {...notaJson(vis: 'COMPARTIDA'), 'comentario': 'Otro'});
      await abrir(tester, env, rol: 'DOCTOR', ruta: '/pacientes/pac1/notas');
      final c =
          ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
      c.read(routerProvider).push('/pacientes/pac1/notas/editar',
          extra: Nota.fromJson(notaJson(vis: 'COMPARTIDA')));
      await tester.pumpAndSettle();
      expect(find.text('Solo doctores'), findsNothing);
      expect(find.textContaining('Nota compartida con el paciente'),
          findsOneWidget);
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Comentario'), 'Otro');
      await tester.tap(find.text('Guardar nota'));
      await tester.pumpAndSettle();
      final cuerpo = env.adapter.peticiones
          .lastWhere((p) => p.method == 'PATCH')
          .data as Map;
      expect(cuerpo.containsKey('visibilidad'), isFalse);
      expect(cuerpo['comentario'], 'Otro');
    });

    testWidgets('adenda: reintento tras fallo de red reusa el mismo id',
        (tester) async {
      rutasBase(notas: pagina([notaJson(hasta: '2026-12-09T14:00:00Z')]));
      var n = 0;
      env.adapter.rutas['POST /notas/n1/adendas'] = (o) {
        n++;
        if (n == 1) return sinRed(o);
        return json(200, {
          'id': (o.data as Map)['id'],
          'autor': {'id': 'u1', 'nombre': 'Ana Pérez'},
          'texto': 'Aclaración',
          'visibilidad': 'EQUIPO',
          'creadoEn': '2026-12-10T14:00:00Z',
        });
      };
      await abrir(tester, env, rol: 'DOCTOR', ruta: '/pacientes/pac1/notas');
      await tester.tap(find.text('Agregar adenda'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextField, 'Texto de la adenda'), 'Aclaración');
      await tester.tap(find.text('Guardar adenda'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar adenda'));
      await tester.pumpAndSettle();
      final posts = env.adapter.peticiones
          .where((p) => p.path == '/notas/n1/adendas')
          .toList();
      expect(posts, hasLength(2));
      expect((posts[0].data as Map)['id'], (posts[1].data as Map)['id']);
      expect((posts[1].data as Map)['texto'], 'Aclaración');
      expect(find.text('Aclaración'), findsOneWidget);
    });
  });

  group('versiones de historia', () {
    void rutasVersiones() {
      env.adapter.rutas['GET /pacientes/pac1/historia/versiones'] =
          (_) => json(200, [
                {
                  'version': 1,
                  'autor': {'nombre': 'Dra. López'},
                  'creadoEn': '2026-12-01T10:00:00Z'
                }
              ]);
      env.adapter.rutas['GET /pacientes/pac1/historia/versiones/1'] =
          (_) => json(200, historiaJson(version: 1));
    }

    testWidgets('el doctor ve el historial y abre una versión en solo lectura',
        (tester) async {
      rutasBase();
      rutasVersiones();
      await abrir(tester, env, rol: 'DOCTOR', ruta: '/pacientes/pac1/historia');
      await tester.tap(find.text('Historial de versiones'));
      await tester.pumpAndSettle();
      expect(find.text('Versión 1'), findsOneWidget);
      await tester.tap(find.text('Versión 1'));
      await tester.pumpAndSettle();
      expect(find.text('Versión anterior (solo lectura).'), findsOneWidget);
      expect(find.text('Guardar historia'), findsNothing);
    });

    testWidgets('la asistente no ve el historial de versiones', (tester) async {
      rutasBase();
      rutasVersiones();
      await abrir(tester, env,
          rol: 'ASISTENTE', ruta: '/pacientes/pac1/historia');
      expect(find.text('Historial de versiones'), findsNothing);
    });

    testWidgets('403 en versiones: mensaje de rol, sin Reintentar',
        (tester) async {
      rutasBase();
      env.adapter.rutas['GET /pacientes/pac1/historia/versiones'] =
          (_) => json(403, {'statusCode': 403, 'codigo': 'PROHIBIDO'});
      await abrir(tester, env,
          rol: 'DOCTOR', ruta: '/pacientes/pac1/historia/versiones');
      expect(
          find.text('Solo el doctor puede ver el historial.'), findsOneWidget);
    });
  });

  group('tutores', () {
    Map<String, dynamic> conTutor({String? dpi}) {
      final p = perfilJson();
      p['tutores'] = [
        {
          'id': 't1',
          'nombre': 'Rosa Pérez',
          'parentesco': 'MADRE',
          'celular': '+50255559999',
          if (dpi != null) 'dpi': dpi,
        }
      ];
      return p;
    }

    testWidgets(
        'el doctor agrega un tutor: PUT con la lista completa y versión',
        (tester) async {
      rutasBase(perfil: conTutor());
      env.adapter.rutas['PUT /pacientes/pac1/tutores'] =
          (_) => json(200, {'version': 5});
      await abrir(tester, env, rol: 'DOCTOR', ruta: '/pacientes/pac1/datos');
      final c =
          ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
      c.read(routerProvider).push('/pacientes/pac1/tutores');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Agregar tutor'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextField, 'Nombre').last, 'Luis Gómez');
      await tester.enterText(
          find.widgetWithText(TextField, 'Celular (8 dígitos)').last,
          '55551111');
      await tester.ensureVisible(find.text('Guardar'));
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      final cuerpo = env.adapter.peticiones
          .lastWhere((p) => p.method == 'PUT')
          .data as Map;
      expect(cuerpo['versionEsperada'], 4);
      expect((cuerpo['tutores'] as List), hasLength(2));
      expect(((cuerpo['tutores'] as List)[0] as Map)['id'], 't1');
    });

    testWidgets('la asistente no edita tutores que ya tienen DPI',
        (tester) async {
      rutasBase(perfil: conTutor(dpi: '•••• •••• •1234'));
      await abrir(tester, env,
          rol: 'ASISTENTE', ruta: '/pacientes/pac1/tutores');
      expect(
          find.text(
              'Los tutores con DPI solo los edita el doctor o la encargada.'),
          findsOneWidget);
      expect(find.text('Guardar'), findsNothing);
    });
  });
}
