import 'package:dentapp_mobile/app.dart';
import 'package:dentapp_mobile/core/router/app_router.dart';
import 'package:dentapp_mobile/features/agenda/domain/formato.dart';
import 'package:dentapp_mobile/features/pacientes/data/expediente_providers.dart';
import 'package:dentapp_mobile/features/pagos/data/cuenta_providers.dart';
import 'package:dentapp_mobile/features/pagos/domain/estado_cuenta.dart';
import 'package:dentapp_mobile/features/pagos/presentation/acciones_pago.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fakes.dart';
import '../expediente/expediente_widgets_test.dart'
    show sembrar, perfilJson, error;
import 'plan_cuenta_widgets_test.dart' show SelectorFalso, planJson;

const _canal = MethodChannel('dentapp/pantalla_segura');
final _jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);
final _gif = Uint8List.fromList([0x47, 0x49, 0x46, 0x38, 0x39, 0x61]);

/// Estado de cuenta con filas de pago que traen `pagoId` (contrato §5). Los ids no coinciden con
/// la posición ni con el monto: si la UI deduce algo por índice, las pruebas lo delatan.
Map<String, dynamic> cuentaConPagos() => {
      'movimientos': [
        {
          'fecha': '2026-12-05T15:00:00.000Z',
          'tipo': 'CARGO',
          'cargoTipo': 'TRATAMIENTO',
          'estado': 'PENDIENTE',
          'monto': '300.00',
          'saldoAcumulado': '300.00',
        },
        {
          'fecha': '2026-12-06T15:00:00.000Z',
          'tipo': 'ABONO',
          'estado': 'VIGENTE',
          'monto': '50.00',
          'saldoAcumulado': '250.00',
          'pagoId': 'pago-aaa',
          'pagoVersion': 3,
          'tieneComprobante': false,
        },
        {
          'fecha': '2026-12-07T15:00:00.000Z',
          'tipo': 'ABONO',
          'estado': 'VIGENTE',
          'monto': '100.00',
          'saldoAcumulado': '150.00',
          'pagoId': 'pago-bbb',
          'pagoVersion': 5,
          'tieneComprobante': true,
          'comprobanteArchivoId': 'arch-bbb',
        },
        {
          'fecha': '2026-12-08T15:00:00.000Z',
          'tipo': 'ABONO',
          'estado': 'ANULADO',
          'monto': '20.00',
          'saldoAcumulado': '150.00',
          'pagoId': 'pago-ccc',
          'pagoVersion': 2,
          'tieneComprobante': false,
        },
      ],
      'saldo': '150.00',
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

  Future<void> abrir(WidgetTester tester, String rol, String ruta) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox());
    flags.clear();
    env.ahora = DateTime.utc(2026, 12, 10, 14);
    env.sesionGuardada(rol: rol);
    sembrar(env);
    env.adapter.rutas['POST /auth/refresh'] =
        (_) => json(200, sesionJson(rol: rol));
    env.adapter.rutas['GET /pacientes/pac1/perfil'] =
        (_) => json(200, perfilJson());
    env.adapter.rutas['GET /pacientes/pac1/estado-cuenta'] ??=
        (_) => json(200, cuentaConPagos());
    await tester.pumpWidget(ProviderScope(overrides: [
      ...env.overrides,
      selectorImagenProvider.overrideWithValue(selector)
    ], child: const DentApp()));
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

  final anularFila = find.widgetWithText(TextButton, 'Anular pago');

  group('acciones por fila de pago: quién ve qué', () {
    testWidgets('la ASISTENTE ve y adjunta, pero no reemplaza ni anula',
        (tester) async {
      await abrir(tester, 'ASISTENTE', '/pacientes/pac1/cuenta');
      expect(find.text('Adjuntar comprobante'),
          findsOneWidget); // solo el pago sin comprobante y vigente
      expect(find.text('Ver comprobante'), findsOneWidget);
      expect(find.text('Reemplazar comprobante'), findsNothing);
      expect(anularFila, findsNothing);
    });

    testWidgets('el gestor también reemplaza y anula (solo pagos vigentes)',
        (tester) async {
      await abrir(tester, 'ASISTENTE_ENCARGADA', '/pacientes/pac1/cuenta');
      expect(find.text('Adjuntar comprobante'), findsOneWidget);
      expect(find.text('Reemplazar comprobante'), findsOneWidget);
      expect(anularFila, findsNWidgets(2)); // el anulado no ofrece nada
      expect(find.text('Ver comprobante'), findsOneWidget);
    });

    testWidgets('los cargos no llevan acciones de pago', (tester) async {
      env.adapter.rutas['GET /pacientes/pac1/estado-cuenta'] =
          (_) => json(200, {
                'movimientos': [cuentaConPagos()['movimientos'][0]],
                'saldo': '300.00',
              });
      await abrir(tester, 'DOCTOR', '/pacientes/pac1/cuenta');
      expect(find.text('Adjuntar comprobante'), findsNothing);
      expect(anularFila, findsNothing);
    });
  });

  group('anular pago', () {
    Future<void> abrirDialogo(WidgetTester tester, {int fila = 1}) async {
      await abrir(tester, 'DOCTOR', '/pacientes/pac1/cuenta');
      await tester.tap(anularFila.at(fila));
      await tester.pumpAndSettle();
    }

    Future<void> confirmar(WidgetTester tester,
        {String motivo = 'Se registró dos veces'}) async {
      await tester.enterText(find.byType(TextField), motivo);
      await tester.tap(find.widgetWithText(FilledButton, 'Anular pago'));
      await tester.pumpAndSettle();
    }

    testWidgets(
        'envía el pagoId y la pagoVersion de LA FILA (no el índice) y recarga la cuenta',
        (tester) async {
      env.adapter.rutas['POST /pagos/pago-bbb/anular'] = (_) => json(200, {});
      await abrirDialogo(tester);
      await confirmar(tester);
      final c = cuerpo('POST /pagos/pago-bbb/anular');
      expect(c['versionEsperada'], 5);
      expect(c['motivo'], 'Se registró dos veces');
      expect(c['opId'], matches(RegExp(r'^[0-9a-f-]{36}$')));
      expect(env.adapter.contar('POST /pagos/pago-aaa/anular'), 0);
      expect(find.text('Pago anulado.'), findsOneWidget);
      expect(env.adapter.contar('GET /pacientes/pac1/estado-cuenta'), 2);
    });

    testWidgets('sin motivo no se envía nada', (tester) async {
      await abrirDialogo(tester);
      await confirmar(tester, motivo: ' ');
      expect(find.text('Escribe el motivo (mínimo 3 letras).'), findsOneWidget);
      expect(env.adapter.peticiones.where((p) => p.path.endsWith('/anular')),
          isEmpty);
    });

    for (final (status, codigo, texto) in [
      (
        403,
        'ACCION_NO_PERMITIDA',
        'Solo el doctor o la encargada pueden anular un pago.'
      ),
      (
        403,
        'ACCESO_DENEGADO',
        'Solo el doctor o la encargada pueden anular un pago.'
      ),
      (422, 'FORMULARIO_INVALIDO', 'Revisa el motivo: es obligatorio.'),
      (429, 'DEMASIADOS_INTENTOS', 'Demasiados intentos. Espera un momento.'),
      (500, 'ERROR_INTERNO', 'No se pudo anular el pago. Intenta de nuevo.'),
    ]) {
      testWidgets(
          '$status $codigo se traduce por código, nunca el mensaje crudo',
          (tester) async {
        env.adapter.rutas['POST /pagos/pago-bbb/anular'] =
            (_) => json(status, error(status, codigo));
        await abrirDialogo(tester);
        await confirmar(tester);
        expect(find.text(texto), findsOneWidget);
        expect(find.text('x'), findsNothing); // el `mensaje` crudo del servidor
        expect(
            find.text('Anular pago'), findsWidgets); // el diálogo sigue abierto
      });
    }

    for (final (status, codigo) in [
      (404, 'NO_ENCONTRADO'),
      (409, 'VERSION_DESACTUALIZADA'),
      (409, 'TRANSICION_INVALIDA'),
    ]) {
      testWidgets(
          '$status $codigo: la fila estaba vieja, cierra y recarga la lista',
          (tester) async {
        env.adapter.rutas['POST /pagos/pago-bbb/anular'] =
            (_) => json(status, error(status, codigo));
        await abrirDialogo(tester);
        await confirmar(tester);
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('Este pago ya cambió. Se actualizó la lista.'),
            findsOneWidget);
        expect(env.adapter.contar('GET /pacientes/pac1/estado-cuenta'), 2);
      });
    }

    testWidgets(
        'sin red o 429 el reintento conserva el opId; un rechazo definitivo lo cambia',
        (tester) async {
      final ids = <String>[];
      var intento = 0;
      env.adapter.rutas['POST /pagos/pago-bbb/anular'] = (o) {
        ids.add((o.data as Map)['opId'] as String);
        intento++;
        if (intento == 1) return sinRed(o);
        if (intento == 2) return json(429, error(429, 'DEMASIADOS_INTENTOS'));
        if (intento == 3) return json(422, error(422, 'FORMULARIO_INVALIDO'));
        return json(200, {});
      };
      await abrirDialogo(tester);
      await confirmar(tester); // sin red
      expect(find.textContaining('No se pudo guardar'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Anular pago'));
      await tester.pumpAndSettle(); // 429
      await tester.tap(find.widgetWithText(FilledButton, 'Anular pago'));
      await tester.pumpAndSettle(); // 422
      await tester.tap(find.widgetWithText(FilledButton, 'Anular pago'));
      await tester.pumpAndSettle(); // éxito
      expect(ids, hasLength(4));
      expect(ids[1], ids[0], reason: 'tras sin red el mismo opId');
      expect(ids[2], ids[0], reason: 'un 429 no se procesó: mismo opId');
      expect(ids[3], isNot(ids[0]),
          reason: 'tras un 422 el servidor rechazó: id nuevo');
    });
  });

  group('ver comprobante', () {
    testWidgets(
        'abre la imagen con el archivoId de la fila y la cuenta sigue protegida',
        (tester) async {
      env.adapter.rutas['GET /archivos/arch-bbb/contenido'] =
          (_) => ResponseBody.fromBytes(
                  // PNG mínimo de 1x1
                  Uint8List.fromList(const [
                    0x89,
                    0x50,
                    0x4E,
                    0x47,
                    0x0D,
                    0x0A,
                    0x1A,
                    0x0A,
                    0x00,
                    0x00,
                    0x00,
                    0x0D,
                    0x49,
                    0x48,
                    0x44,
                    0x52,
                    0x00,
                    0x00,
                    0x00,
                    0x01,
                    0x00,
                    0x00,
                    0x00,
                    0x01,
                    0x08,
                    0x06,
                    0x00,
                    0x00,
                    0x00,
                    0x1F,
                    0x15,
                    0xC4,
                    0x89,
                    0x00,
                    0x00,
                    0x00,
                    0x0D,
                    0x49,
                    0x44,
                    0x41,
                    0x54,
                    0x78,
                    0x9C,
                    0x63,
                    0xF8,
                    0xFF,
                    0xFF,
                    0x3F,
                    0x00,
                    0x05,
                    0xFE,
                    0x02,
                    0xFE,
                    0xA7,
                    0x35,
                    0x81,
                    0x84,
                    0x00,
                    0x00,
                    0x00,
                    0x00,
                    0x49,
                    0x45,
                    0x4E,
                    0x44,
                    0xAE,
                    0x42,
                    0x60,
                    0x82,
                  ]),
                  200,
                  headers: {
                    Headers.contentTypeHeader: ['image/png']
                  });
      await abrir(tester, 'ASISTENTE', '/pacientes/pac1/cuenta');
      await tester.tap(find.text('Ver comprobante'));
      await tester.pumpAndSettle();
      expect(find.text('Comprobante'), findsOneWidget);
      expect(env.adapter.contar('GET /archivos/arch-bbb/contenido'), 1);
      expect(find.bySemanticsLabel('Comprobante del pago'), findsOneWidget);
    });

    for (final (status, codigo, texto) in [
      (
        404,
        'NO_ENCONTRADO',
        'No encontramos este comprobante. Puede que ya no esté disponible.'
      ),
      (403, 'ACCESO_DENEGADO', 'Tu rol no permite ver este comprobante.'),
      (
        503,
        'ARCHIVO_NO_DISPONIBLE',
        'La imagen no está disponible por ahora. Intenta más tarde.'
      ),
      (429, 'DEMASIADOS_INTENTOS', 'Demasiados intentos. Espera un momento.'),
    ]) {
      testWidgets('$status $codigo: mensaje por código y Reintentar',
          (tester) async {
        env.adapter.rutas['GET /archivos/arch-bbb/contenido'] =
            (_) => json(status, error(status, codigo));
        await abrir(
            tester, 'ASISTENTE', '/pacientes/pac1/cuenta/comprobante/arch-bbb');
        expect(find.text(texto), findsOneWidget);
        expect(find.text('Reintentar'), findsOneWidget);
      });
    }

    testWidgets('sin red dice «Necesitas conexión» y no guarda nada',
        (tester) async {
      env.adapter.rutas['GET /archivos/arch-bbb/contenido'] = (o) => sinRed(o);
      await abrir(
          tester, 'ASISTENTE', '/pacientes/pac1/cuenta/comprobante/arch-bbb');
      expect(find.text('Necesitas conexión para ver el comprobante.'),
          findsOneWidget);
    });

    testWidgets(
        'la pantalla tiene su propio FLAG_SECURE y lo libera al cerrarse',
        (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const SizedBox());
      flags.clear(); // lo que liberó la prueba anterior al desmontarse
      await tester.pumpWidget(ProviderScope(overrides: [
        ...env.overrides,
        fotoProvider('x').overrideWith((_) => Future.value(<int>[1])),
      ], child: const MaterialApp(home: ComprobantePagoPage(archivoId: 'x'))));
      await tester.pump();
      expect(flags, ['activar']);
      await tester.pumpWidget(const SizedBox());
      expect(flags, ['activar', 'desactivar']);
    });
  });

  group('adjuntar comprobante', () {
    Future<void> abrirAdjuntar(WidgetTester tester) async {
      await abrir(tester, 'ASISTENTE', '/pacientes/pac1/cuenta');
      await tester.tap(find.text('Adjuntar comprobante'));
      await tester.pumpAndSettle();
    }

    Future<void> elegirYSubir(WidgetTester tester) async {
      selector.bytes = _jpeg;
      await tester.tap(find.text('Elegir de la galería'));
      await tester.pumpAndSettle();
      await tester
          .tap(find.widgetWithText(FilledButton, 'Adjuntar comprobante'));
      await tester.pumpAndSettle();
    }

    testWidgets(
        'sube al pagoId de la fila (el sin comprobante), vuelve y recarga la cuenta',
        (tester) async {
      env.adapter.rutas['POST /pagos/pago-aaa/comprobante'] =
          (_) => json(200, {});
      await abrirAdjuntar(tester);
      await elegirYSubir(tester);
      expect(env.adapter.contar('POST /pagos/pago-aaa/comprobante'), 1);
      expect(find.text('Comprobante adjuntado.'), findsOneWidget);
      expect(env.adapter.contar('GET /pacientes/pac1/estado-cuenta'), 2);
    });

    testWidgets(
        'el botón no se activa sin imagen y una imagen que no es JPEG/PNG no se sube',
        (tester) async {
      await abrirAdjuntar(tester);
      expect(
          tester
              .widget<FilledButton>(
                  find.widgetWithText(FilledButton, 'Adjuntar comprobante'))
              .onPressed,
          isNull);
      selector.bytes = _gif;
      await tester.tap(find.text('Elegir de la galería'));
      await tester.pumpAndSettle();
      expect(find.text('Solo se admiten imágenes JPEG o PNG.'), findsOneWidget);
      expect(env.adapter.contar('POST /pagos/pago-aaa/comprobante'), 0);
    });

    for (final (status, codigo, texto) in [
      (
        403,
        'ACCION_NO_PERMITIDA',
        'Tu rol no permite cambiar un comprobante ya adjuntado.'
      ),
      (
        404,
        'NO_ENCONTRADO',
        'No encontramos este pago. Puede que ya no esté disponible.'
      ),
      (
        409,
        'TRANSICION_INVALIDA',
        'El pago está anulado y no admite comprobante.'
      ),
      (413, 'ARCHIVO_MUY_GRANDE', 'La imagen supera los 5 MB.'),
      (
        422,
        'ARCHIVO_TIPO_NO_PERMITIDO',
        'Solo se admiten imágenes JPEG o PNG.'
      ),
      (429, 'DEMASIADOS_INTENTOS', 'Demasiados intentos. Espera un momento.'),
    ]) {
      testWidgets(
          '$status $codigo: mensaje por código y la imagen se conserva para reintentar',
          (tester) async {
        env.adapter.rutas['POST /pagos/pago-aaa/comprobante'] =
            (_) => json(status, error(status, codigo));
        await abrirAdjuntar(tester);
        await elegirYSubir(tester);
        expect(find.text(texto), findsOneWidget);
        expect(find.text('x'), findsNothing);
        expect(find.byType(Image), findsOneWidget);
      });
    }

    testWidgets(
        'la pantalla tiene su propio FLAG_SECURE y lo libera al cerrarse',
        (tester) async {
      await tester.pumpWidget(const SizedBox());
      flags.clear(); // lo que liberó la prueba anterior al desmontarse
      await tester.pumpWidget(ProviderScope(
          overrides: env.overrides,
          child: const MaterialApp(
              home: AdjuntarComprobantePage(
                  pacienteId: 'pac1', pagoId: 'pago-aaa'))));
      await tester.pump();
      expect(flags, ['activar']);
      await tester.pumpWidget(const SizedBox());
      expect(flags, ['activar', 'desactivar']);
    });
  });

  group('/planes/opciones (como la web)', () {
    Future<void> abrirDialogoRealizar(WidgetTester tester) async {
      env.adapter.rutas['GET /pacientes/pac1/planes'] =
          (_) => json(200, [planJson()]);
      await abrir(tester, 'ASISTENTE', '/pacientes/pac1/plan/p1');
      await tester.tap(find.text('Marcar como realizada'));
      await tester.pumpAndSettle();
    }

    testWidgets(
        'los doctores de «Realizada por» salen del servidor, no del caché de la agenda',
        (tester) async {
      env.adapter.rutas['GET /planes/opciones'] = (_) => json(200, {
            'doctores': [
              {'id': 'doc1', 'nombre': 'Ruiz'},
              {'id': 'doc9', 'nombre': 'Mejía'},
            ],
            'motivosRechazo': [
              {'id': 'm1', 'nombre': 'Precio', 'pideTexto': false}
            ],
          });
      await abrirDialogoRealizar(tester);
      expect(env.adapter.contar('GET /planes/opciones'), 1);
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      expect(find.text('Dr. Mejía'), findsWidgets);
      expect(find.text('Dra. López'),
          findsNothing); // el usuario sembrado en el caché local ya no cuenta
    });

    testWidgets(
        'si /planes/opciones falla, se puede marcar igual con el doctor del plan',
        (tester) async {
      env.adapter.rutas['GET /planes/opciones'] =
          (_) => json(500, error(500, 'ERROR_INTERNO'));
      await abrirDialogoRealizar(tester);
      expect(find.byType(DropdownButtonFormField<String>), findsNothing);
      expect(find.text('Marcar como realizada'), findsWidgets);
    });
  });

  test(
      'el modelo del movimiento lee pagoId, pagoVersion y comprobante; ignora lo ajeno',
      () {
    final m = MovimientoCuenta.desde({
      'fecha': '2026-12-06T15:00:00.000Z',
      'tipo': 'ABONO',
      'estado': 'VIGENTE',
      'monto': '50.00',
      'saldoAcumulado': '50.00',
      'pagoId': 'p1',
      'pagoVersion': 4,
      'tieneComprobante': true,
      'comprobanteArchivoId': 'a1',
      'claveObjeto': 'secreto',
    });
    expect(
        (m.pagoId, m.pagoVersion, m.tieneComprobante, m.comprobanteArchivoId),
        ('p1', 4, true, 'a1'));
    expect(m.esPago, isTrue);
    final cargo = MovimientoCuenta.desde({
      'fecha': '2026-12-06T15:00:00.000Z',
      'tipo': 'CARGO',
      'estado': 'PENDIENTE',
      'monto': '50.00',
      'saldoAcumulado': '50.00',
    });
    expect(cargo.esPago, isFalse);
    expect(quetzales(5000), 'Q${nbsp}50.00');
  });
}
