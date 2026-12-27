import 'package:dentapp_mobile/app.dart';
import 'package:dentapp_mobile/core/router/app_router.dart';
import 'package:dentapp_mobile/features/agenda/data/almacen_agenda.dart';

import 'package:dio/dio.dart';
import 'dart:async';

import 'package:dentapp_mobile/features/auth/auth_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsFlag;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fakes.dart';
import '../agenda/agenda_widgets_test.dart' show sembrar;
import '../expediente/expediente_widgets_test.dart' show error;

const _canal = MethodChannel('dentapp/pantalla_segura');

Map<String, dynamic> _avisos() => {
      'solicitudesPortal': [
        {
          'id': 's1',
          'tipo': 'TITULAR',
          'nombres': 'Luz',
          'apellidos': 'Gómez',
          'creadoEn': '2026-12-06T10:00:00.000Z',
          'vencida72h': true
        }
      ],
      'comprobantesPorValidar': [],
      'citasSinPago': [
        {
          'citaId': 'c2',
          'inicio': '2026-12-09T15:00:00.000Z',
          'doctorId': 'doc1',
          'paciente': {
            'id': 'pac1',
            'nombres': 'Ana María',
            'apellidos': 'Pérez López'
          },
          'comprobantePendiente': false
        },
      ],
    };

Map<String, dynamic> _comp({int version = 4}) => {
      'id': 'cmp1',
      'version': version,
      'estado': 'PENDIENTE',
      'cita': {
        'id': 'c2',
        'inicio': '2026-12-11T15:00:00.000Z',
        'doctorId': 'doc1'
      },
      'paciente': {
        'id': 'pac1',
        'nombres': 'Ana María',
        'apellidos': 'Pérez López'
      },
      'monto': '200.00',
      'pagadoEn': '2026-12-10T15:00:00.000Z',
      'medio': 'TRANSFERENCIA',
      'referencia': 'BI-123',
      'archivoId': 'arch1',
      'rechazoMotivo': null,
      'creadoEn': '2026-12-10T16:00:00.000Z',
    };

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

  Future<void> abrir(WidgetTester tester, String rol, String ruta) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox());
    flags.clear();
    env.ahora = DateTime.utc(2026, 12, 10, 14);
    env.sesionGuardada(rol: rol);
    sembrar(env);
    env.almacenAgenda.guardar(Col.cita, {
      'id': 'c2',
      'pacienteId': 'pac1',
      'doctorId': 'doc1',
      'inicio': '2026-12-09T15:00:00Z',
      'fin': '2026-12-09T15:30:00Z',
      'duracionMin': 30,
      'estado': 'SOLICITADA',
      'version': 7,
      'motivo': 'Revisión',
      'canal': 'PORTAL',
    });
    env.adapter.rutas['POST /auth/refresh'] =
        (_) => json(200, sesionJson(rol: rol));
    env.adapter.rutas['GET /avisos'] ??= (_) => json(200, _avisos());
    env.adapter.rutas['GET /admin-portal/comprobantes'] ??=
        (_) => json(200, [_comp()]);
    env.adapter.rutas['GET /archivos/arch1/contenido'] ??= (_) =>
        ResponseBody.fromBytes(
            Uint8List.fromList(const [0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]), 200,
            headers: {
              Headers.contentTypeHeader: ['image/jpeg']
            });
    await tester.pumpWidget(
        ProviderScope(overrides: env.overrides, child: const DentApp()));
    await tester.pumpAndSettle();
    ProviderScope.containerOf(tester.element(find.byType(MaterialApp)))
        .read(routerProvider)
        .go(ruta);
    await tester.pumpAndSettle();
  }

  Map<String, dynamic> cuerpo(String clave) =>
      Map<String, dynamic>.from(env.adapter.peticiones
          .lastWhere((p) => '${p.method} ${p.path}' == clave)
          .data as Map);

  group('bandeja del portal', () {
    testWidgets(
        'muestra comprobantes, citas sin pagar y solicitudes; protege la pantalla',
        (tester) async {
      await abrir(tester, 'ASISTENTE', '/agenda/portal');
      expect(find.text('Comprobantes por validar'), findsOneWidget);
      expect(find.text('Ana María Pérez López'), findsWidgets);
      expect(find.text('Revisar'), findsOneWidget);
      expect(find.textContaining('Sigue apartada y no se cancela sola'),
          findsOneWidget);
      expect(find.text('Luz Gómez'), findsOneWidget);
      expect(flags, contains('activar'));
      // Salir de la pantalla libera la protección.
      await tester.pumpWidget(const SizedBox());
      expect(flags.last, 'desactivar');
    });

    testWidgets(
        'la asistente solo lee las solicitudes de cuenta; el gestor sabe que es en la web',
        (tester) async {
      await abrir(tester, 'ASISTENTE', '/agenda/portal');
      expect(
          find.textContaining(
              'Solo el doctor o la encargada pueden aprobar o denegar'),
          findsOneWidget);
      expect(find.text('Aprobar'), findsNothing);
      expect(find.text('Denegar'), findsNothing);
    });

    testWidgets('el gestor ve el aviso de versión web y tampoco aprueba aquí',
        (tester) async {
      await abrir(tester, 'DOCTOR', '/agenda/portal');
      expect(find.textContaining('se hace en la versión web'), findsOneWidget);
      expect(find.text('Aprobar'), findsNothing);
    });

    testWidgets(
        'sin red muestra un error con reintento, sin el texto del servidor',
        (tester) async {
      env.adapter.rutas['GET /avisos'] = (o) => sinRed(o);
      await abrir(tester, 'ASISTENTE', '/agenda/portal');
      expect(find.text('Reintentar'), findsWidgets);
      expect(find.text('Ana María Pérez López'), findsNothing);
    });
  });

  group('revisar comprobante', () {
    Future<void> abrirRevisar(WidgetTester tester,
        {String rol = 'ASISTENTE'}) async {
      await abrir(tester, rol, '/agenda/portal');
      await tester.tap(find.text('Revisar'));
      await tester.pumpAndSettle();
    }

    final validar = find.text('Validar y confirmar cita');

    testWidgets('protege la pantalla y muestra la imagen', (tester) async {
      await abrirRevisar(tester);
      expect(find.text('Revisar comprobante'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
      expect(flags, contains('activar'));
    });

    testWidgets(
        'valida con versionEsperada, monto y medio; el rol asistente también puede',
        (tester) async {
      env.adapter.rutas['POST /admin-portal/comprobantes/cmp1/validar'] =
          (_) => json(200, {'ok': true});
      await abrirRevisar(tester);
      await tester.tap(validar);
      await tester.pumpAndSettle();
      final b = cuerpo('POST /admin-portal/comprobantes/cmp1/validar');
      expect((b['versionEsperada'], b['monto'], b['medio'], b['referencia']),
          (4, '200.00', 'TRANSFERENCIA', 'BI-123'));
      expect(b['opId'], isA<String>());
      expect(find.textContaining('La cita quedó confirmada'), findsOneWidget);
    });

    testWidgets('un 429 o la falta de red reintentan con el mismo opId',
        (tester) async {
      var n = 0;
      env.adapter.rutas['POST /admin-portal/comprobantes/cmp1/validar'] = (o) =>
          ++n == 1 ? json(429, error(429, 'LIMITE')) : json(200, {'ok': true});
      await abrirRevisar(tester);
      await tester.tap(validar);
      await tester.pumpAndSettle();
      expect(
          find.text('Demasiados intentos. Espera un momento.'), findsOneWidget);
      await tester.tap(validar);
      await tester.pumpAndSettle();
      final ids = env.adapter.peticiones
          .where((p) => p.path == '/admin-portal/comprobantes/cmp1/validar')
          .map((p) => (p.data as Map)['opId'])
          .toList();
      expect(ids, hasLength(2));
      expect(ids[0], ids[1]);
    });

    testWidgets(
        'REFERENCIA_DUPLICADA se explica y el siguiente intento usa un opId nuevo',
        (tester) async {
      env.adapter.rutas['POST /admin-portal/comprobantes/cmp1/validar'] =
          (_) => json(409, error(409, 'REFERENCIA_DUPLICADA'));
      await abrirRevisar(tester);
      await tester.tap(validar);
      await tester.pumpAndSettle();
      expect(find.textContaining('Ya existe un pago con esa referencia'),
          findsOneWidget);
      await tester.tap(validar);
      await tester.pumpAndSettle();
      final ids = env.adapter.peticiones
          .where((p) => p.path == '/admin-portal/comprobantes/cmp1/validar')
          .map((p) => (p.data as Map)['opId'])
          .toList();
      expect(ids[0], isNot(ids[1]));
    });

    testWidgets(
        'un 409 de versión significa que otra persona ya lo resolvió: cierra y recarga',
        (tester) async {
      env.adapter.rutas['POST /admin-portal/comprobantes/cmp1/validar'] =
          (_) => json(409, error(409, 'VERSION_DESACTUALIZADA'));
      await abrirRevisar(tester);
      final antes = env.adapter.contar('GET /avisos');
      await tester.tap(validar);
      await tester.pumpAndSettle();
      expect(find.text('Revisar comprobante'), findsNothing);
      expect(find.text('Comprobantes por validar'), findsOneWidget);
      expect(env.adapter.contar('GET /avisos'), greaterThan(antes));
    });

    testWidgets('el monto fuera de rango no sale a la red', (tester) async {
      await abrirRevisar(tester);
      await tester.enterText(find.byType(TextFormField).first, '25000');
      await tester.tap(validar);
      await tester.pumpAndSettle();
      expect(env.adapter.contar('POST /admin-portal/comprobantes/cmp1/validar'),
          0);
    });

    testWidgets('rechazar exige el motivo y envía el código, sin texto libre',
        (tester) async {
      env.adapter.rutas['POST /admin-portal/comprobantes/cmp1/rechazar'] =
          (_) => json(200, {'ok': true});
      await abrirRevisar(tester);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Rechazar'));
      await tester.pumpAndSettle();
      expect(find.text('Rechazar comprobante'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Rechazar'));
      await tester.pumpAndSettle();
      expect(
          env.adapter.contar('POST /admin-portal/comprobantes/cmp1/rechazar'),
          0);
      await tester.tap(find
          .descendant(
              of: find.byType(AlertDialog), matching: find.byType(ListTile))
          .first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Rechazar'));
      await tester.pumpAndSettle();
      final b = cuerpo('POST /admin-portal/comprobantes/cmp1/rechazar');
      expect(b['versionEsperada'], 4);
      expect(
          b['motivo'],
          anyOf('ILEGIBLE', 'MONTO_INCORRECTO', 'DEPOSITO_NO_ENCONTRADO',
              'OTRO'));
    });

    Future<void> rechazarCon(WidgetTester tester) async {
      await abrirRevisar(tester);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Rechazar'));
      await tester.pumpAndSettle();
      await tester.tap(find
          .descendant(
              of: find.byType(AlertDialog), matching: find.byType(ListTile))
          .first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Rechazar'));
      await tester.pumpAndSettle();
    }

    testWidgets(
        'rechazar con 403 muestra el mensaje por código y deja el diálogo abierto',
        (tester) async {
      env.adapter.rutas['POST /admin-portal/comprobantes/cmp1/rechazar'] =
          (_) => json(403, error(403, 'ACCESO_DENEGADO'));
      await rechazarCon(tester);
      expect(find.text('Tu rol no permite esta acción.'), findsOneWidget);
      expect(find.text('Rechazar comprobante'), findsOneWidget);
    });

    testWidgets('rechazar con 429 pide esperar y se puede reintentar',
        (tester) async {
      var n = 0;
      env.adapter.rutas['POST /admin-portal/comprobantes/cmp1/rechazar'] =
          (_) => ++n == 1
              ? json(429, error(429, 'LIMITE'))
              : json(200, {'ok': true});
      await rechazarCon(tester);
      expect(
          find.text('Demasiados intentos. Espera un momento.'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Rechazar'));
      await tester.pumpAndSettle();
      expect(
          env.adapter.contar('POST /admin-portal/comprobantes/cmp1/rechazar'),
          2);
      expect(find.text('Rechazar comprobante'), findsNothing);
    });

    testWidgets(
        'rechazar con 409 de versión: ya lo resolvió otra persona, cierra y recarga',
        (tester) async {
      env.adapter.rutas['POST /admin-portal/comprobantes/cmp1/rechazar'] =
          (_) => json(409, error(409, 'VERSION_DESACTUALIZADA'));
      await abrirRevisar(tester);
      final antes = env.adapter.contar('GET /avisos');
      await tester.tap(find.widgetWithText(OutlinedButton, 'Rechazar'));
      await tester.pumpAndSettle();
      await tester.tap(find
          .descendant(
              of: find.byType(AlertDialog), matching: find.byType(ListTile))
          .first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Rechazar'));
      await tester.pumpAndSettle();
      expect(find.text('Rechazar comprobante'), findsNothing);
      expect(find.text('Revisar comprobante'), findsNothing);
      expect(find.text('Comprobantes por validar'), findsOneWidget);
      expect(env.adapter.contar('GET /avisos'), greaterThan(antes));
    });

    testWidgets('un 403 muestra el mensaje por código', (tester) async {
      env.adapter.rutas['POST /admin-portal/comprobantes/cmp1/validar'] =
          (_) => json(403, error(403, 'ACCESO_DENEGADO'));
      await abrirRevisar(tester);
      await tester.tap(validar);
      await tester.pumpAndSettle();
      expect(find.text('Tu rol no permite esta acción.'), findsOneWidget);
    });
  });

  group('cita SOLICITADA', () {
    testWidgets('la insignia del portal se refresca al volver a primer plano',
        (tester) async {
      await abrir(tester, 'ASISTENTE', '/agenda');
      final antes = env.adapter.contar('GET /avisos');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(env.adapter.contar('GET /avisos'), antes + 1);
    });

    testWidgets(
        'el detalle protege la pantalla (FLAG_SECURE) y la libera al salir',
        (tester) async {
      await abrir(tester, 'ASISTENTE', '/agenda/citas/c2');
      expect(flags, contains('activar'));
      await tester.pumpWidget(const SizedBox());
      expect(flags.last, 'desactivar');
    });

    testWidgets(
        'al editar una SOLICITADA el paciente no se puede cambiar; en una AGENDADA sí',
        (tester) async {
      final h = tester.ensureSemantics();
      final campo = find.bySemanticsLabel(RegExp(r'^Paciente \(obligatorio\)'));
      await abrir(tester, 'ASISTENTE', '/agenda/citas/c2/editar');
      expect(
          tester.getSemantics(campo).hasFlag(SemanticsFlag.isButton), isFalse);
      ProviderScope.containerOf(tester.element(find.byType(MaterialApp)))
          .read(routerProvider)
          .go('/agenda');
      await tester.pumpAndSettle();
      ProviderScope.containerOf(tester.element(find.byType(MaterialApp)))
          .read(routerProvider)
          .go('/agenda/citas/c1/editar');
      await tester.pumpAndSettle();
      expect(
          tester.getSemantics(campo).hasFlag(SemanticsFlag.isButton), isTrue);
      h.dispose();
    });

    testWidgets(
        'solo ofrece aceptar sin pago, rechazar y el portal; nunca atender, confirmar ni cancelar',
        (tester) async {
      await abrir(tester, 'ASISTENTE', '/agenda/citas/c2');
      expect(find.text('Aceptar sin pago'), findsOneWidget);
      expect(find.text('Rechazar solicitud'), findsOneWidget);
      expect(find.text('Comprobantes y portal'), findsOneWidget);
      expect(find.text('Marcar como atendida'), findsNothing);
      expect(find.text('Confirmar cita'), findsNothing);
      expect(find.text('Cancelar cita'), findsNothing);
      expect(find.text('No asistió'), findsNothing);
      expect(find.text('Solicitada'), findsWidgets);
    });

    testWidgets('aceptar sin pago envía la versión local de la cita y su opId',
        (tester) async {
      env.adapter.rutas['POST /agenda/citas/c2/aceptar-sin-pago'] =
          (_) => json(200, {'ok': true});
      await abrir(tester, 'ASISTENTE', '/agenda/citas/c2');
      await tester.tap(find.text('Aceptar sin pago').first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Aceptar'));
      await tester.pumpAndSettle();
      final b = cuerpo('POST /agenda/citas/c2/aceptar-sin-pago');
      expect(b['versionEsperada'], 7);
      expect(b['opId'], isA<String>());
      expect(find.textContaining('Cita aceptada'), findsOneWidget);
    });

    testWidgets('COMPROBANTE_PENDIENTE se explica y no cierra el diálogo',
        (tester) async {
      env.adapter.rutas['POST /agenda/citas/c2/aceptar-sin-pago'] =
          (_) => json(409, error(409, 'COMPROBANTE_PENDIENTE'));
      await abrir(tester, 'ASISTENTE', '/agenda/citas/c2');
      await tester.tap(find.text('Aceptar sin pago').first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Aceptar'));
      await tester.pumpAndSettle();
      expect(find.textContaining('comprobante por validar'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Aceptar'), findsOneWidget);
    });

    testWidgets(
        'rechazar la solicitud exige un motivo del catálogo y lo envía por id',
        (tester) async {
      env.adapter.rutas['POST /agenda/citas/c2/rechazar-solicitud'] =
          (_) => json(200, {'ok': true});
      await abrir(tester, 'ASISTENTE', '/agenda/citas/c2');
      await tester.tap(find.text('Rechazar solicitud').first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Rechazar solicitud'));
      await tester.pumpAndSettle();
      expect(env.adapter.contar('POST /agenda/citas/c2/rechazar-solicitud'), 0);
      expect(find.text('Elige el motivo.'), findsOneWidget);
      await tester.tap(find.text('Trabajo'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Rechazar solicitud'));
      await tester.pumpAndSettle();
      final b = cuerpo('POST /agenda/citas/c2/rechazar-solicitud');
      expect((b['motivoCancelacionId'], b['versionEsperada']), ('m1', 7));
    });

    testWidgets(
        'la cita ocupa el hueco y la agenda muestra el acceso al portal',
        (tester) async {
      await abrir(tester, 'ASISTENTE', '/agenda');
      expect(find.byIcon(Icons.public), findsWidgets);
    });
  });

  testWidgets(
      'al cerrar sesión se vacía la caché de imágenes (comprobantes decodificados)',
      (tester) async {
    await abrir(tester, 'ASISTENTE', '/agenda');
    env.adapter.rutas['POST /auth/logout'] = (_) => sinCuerpo(204);
    PaintingBinding.instance.imageCache.putIfAbsent('comprobante-prueba',
        () => OneFrameImageStreamCompleter(Completer<ImageInfo>().future));
    expect(
        PaintingBinding.instance.imageCache.containsKey('comprobante-prueba'),
        isTrue);
    final c =
        ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
    c.read(authControllerProvider.notifier).cerrarSesion();
    await tester.pumpAndSettle();
    expect(
        PaintingBinding.instance.imageCache.containsKey('comprobante-prueba'),
        isFalse);
  });
}
