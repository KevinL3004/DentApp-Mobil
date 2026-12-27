import 'package:dentapp_mobile/features/auth/domain/tipo_sesion.dart';
import 'package:dentapp_mobile/features/pagos/data/cuenta_providers.dart';
import 'package:dentapp_mobile/features/pagos/data/selector_imagen.dart';
import 'package:dentapp_mobile/features/pagos/domain/abono.dart' show MedioPago;
import 'package:dentapp_mobile/features/portal/data/notificaciones_portal.dart';
import 'package:dentapp_mobile/features/portal/data/portal_auth_controller.dart';
import 'package:dentapp_mobile/features/portal/data/portal_providers.dart';
import 'package:dentapp_mobile/features/portal/domain/modelos.dart';
import 'package:dentapp_mobile/features/portal/portal_rutas.dart';
import 'package:dentapp_mobile/core/theme/app_theme.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../support/fakes.dart';
import '../plan_cuenta/plan_cuenta_widgets_test.dart' show cuentaJson;

const _canal = MethodChannel('dentapp/pantalla_segura');
final _jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);
final _png =
    Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1]);
final _gif = Uint8List.fromList([0x47, 0x49, 0x46, 0x38, 0x39, 0x61]);

class SelectorFalso implements SelectorImagen {
  Uint8List? bytes;
  @override
  Future<ImagenElegida?> elegir(OrigenImagen origen) async {
    final b = bytes;
    return b == null ? null : ImagenElegida(b);
  }
}

class AvisosFalsos implements NotificacionesPortal {
  List<NotificacionPortal> lista = [];
  Object? falla;
  @override
  Future<List<NotificacionPortal>> listar() async {
    if (falla != null) throw falla!;
    return lista;
  }

  @override
  Future<void> marcarLeidas(List<String> ids) async {}
}

Map<String, dynamic> cuentaPortalJson({int enlaces = 1}) => {
      'nombres': 'Ana María',
      'apellidos': 'López',
      'celular': '55512345',
      'correo': null,
      'solicitudes': [],
      'enlaces': [
        for (var i = 1; i <= enlaces; i++)
          {
            'enlaceId': 'e$i',
            'relacion': 'TITULAR',
            'suspendido': false,
            'clinica': {
              'nombre': 'Clínica Sonrisa $i',
              'telefono': '+50255512345'
            },
            'paciente': {'nombres': 'Ana María'},
          }
      ],
    };

Map<String, dynamic> citaJson({
  String id = 'c1',
  String estado = 'CONFIRMADA',
  String inicio = '2026-12-28T16:00:00.000Z',
  String fin = '2026-12-28T16:30:00.000Z',
  Map<String, dynamic>? cobro,
  Map<String, dynamic>? comprobante,
}) =>
    {
      'id': id,
      'inicio': inicio,
      'fin': fin,
      'doctor': {'nombre': 'Dra. Ruiz'},
      'estadoPortal': estado,
      'cobroPendiente': cobro,
      'comprobante': comprobante,
    };

void main() {
  late Entorno e;
  late AvisosFalsos avisos;
  late SelectorFalso selector;
  late List<String> flags;
  late ProviderContainer c;

  setUp(() {
    e = Entorno()..ahora = DateTime.utc(2026, 12, 25, 18);
    avisos = AvisosFalsos();
    selector = SelectorFalso();
    flags = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_canal, (call) async {
      flags.add(call.method);
      return null;
    });
  });
  tearDown(() => TestDefaultBinaryMessengerBinding
      .instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_canal, null));

  void rutasBase({int enlaces = 1}) {
    e.adapter.rutas['GET /portal/cuenta'] =
        (_) => json(200, cuentaPortalJson(enlaces: enlaces));
    e.adapter.rutas['GET /portal/enlaces/e1/citas'] =
        (_) => json(200, [citaJson()]);
    e.adapter.rutas['GET /portal/enlaces/e1/configuracion'] = (_) => json(200, {
          'montoReserva': '100.00',
          'esNuevo': false,
          'montoAnticipo': '0.00',
          'mediosPago': 'Banco Industrial 123-456',
          'telefono': '+50255512345',
          'anticipacionMinHoras': 2,
        });
  }

  Future<void> abrir(WidgetTester tester, String ruta,
      {bool conSesion = true, bool esperar = true}) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox());
    flags.clear();
    if (conSesion) {
      e.almacen.datos['portal_refresh_token'] = 'pr-1';
      e.almacen.datos['portal_access_token'] = 'pa-1';
      e.almacen.datos['portal_ultima_actividad'] =
          e.ahora.millisecondsSinceEpoch.toString();
    }
    c = ProviderContainer(overrides: [
      ...e.overrides,
      notificacionesPortalProvider.overrideWithValue(avisos),
      selectorImagenProvider.overrideWithValue(selector),
    ]);
    addTearDown(c.dispose);
    await c.read(portalAuthControllerProvider.notifier).iniciar();
    final router = GoRouter(initialLocation: ruta, routes: [
      ...rutasPortal,
      GoRoute(
          path: '/login',
          builder: (_, __) => const Scaffold(body: Text('PANTALLA PERSONAL'))),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    ));
    if (esperar) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> cerrar(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  group('acceso', () {
    testWidgets('el selector lleva de paciente a personal y vuelve',
        (tester) async {
      await abrir(tester, '/portal/entrar', conSesion: false);
      expect(find.text('Paciente'), findsWidgets);
      expect(find.text('Personal'), findsWidgets);
      await tester.tap(find.text('Personal').first);
      await tester.pumpAndSettle();
      expect(find.text('PANTALLA PERSONAL'), findsOneWidget);
      expect(c.read(tipoSesionProvider), TipoSesion.personal);
      await cerrar(tester);
    });

    testWidgets('credenciales incorrectas: texto genérico, sin sesión',
        (tester) async {
      await abrir(tester, '/portal/entrar', conSesion: false);
      e.adapter.rutas['POST /portal/auth/login'] =
          (_) => json(401, errorJson(401, 'CREDENCIALES_INVALIDAS'));
      await tester.enterText(find.byType(TextFormField).at(0), '55512345');
      await tester.enterText(find.byType(TextFormField).at(1), 'mala-clave');
      await tester.tap(find.widgetWithText(FilledButton, 'Entrar'));
      await tester.pumpAndSettle();
      expect(
          find.text('Celular, correo o contraseña incorrectos.'), findsWidgets);
      expect(c.read(portalAuthControllerProvider).autenticada, isFalse);
      await cerrar(tester);
    });

    testWidgets('429 sin Retry-After: el botón espera 30 s', (tester) async {
      await abrir(tester, '/portal/entrar', conSesion: false);
      e.adapter.rutas['POST /portal/auth/login'] =
          (_) => json(429, errorJson(429, 'THROTTLED'));
      await tester.enterText(find.byType(TextFormField).at(0), '55512345');
      await tester.enterText(
          find.byType(TextFormField).at(1), 'Clave-segura-123');
      await tester.tap(find.widgetWithText(FilledButton, 'Entrar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('30'), findsWidgets);
      final boton =
          tester.widget<FilledButton>(find.byType(FilledButton).first);
      expect(boton.onPressed, isNull);
      await tester.pump(const Duration(seconds: 31));
      expect(
          tester
              .widget<FilledButton>(find.byType(FilledButton).first)
              .onPressed,
          isNotNull);
      await cerrar(tester);
    });
  });

  group('estados', () {
    testWidgets('inicio con datos: próxima cita y nombre de la clínica',
        (tester) async {
      rutasBase();
      await abrir(tester, '/portal');
      expect(find.text('Clínica Sonrisa 1'), findsWidgets);
      expect(find.textContaining('Dra. Ruiz'), findsWidgets);
      await cerrar(tester);
    });

    testWidgets('sin red: aviso de conexión y no hay datos', (tester) async {
      e.adapter.rutas['GET /portal/cuenta'] = sinRed;
      await abrir(tester, '/portal');
      expect(find.text('Necesitas conexión a internet para ver esto.'),
          findsWidgets);
      await cerrar(tester);
    });

    testWidgets('error 5xx: mensaje y botón para reintentar', (tester) async {
      e.adapter.rutas['GET /portal/cuenta'] =
          (_) => json(500, errorJson(500, 'X'));
      await abrir(tester, '/portal');
      expect(find.text('No se pudo cargar. Inténtalo de nuevo.'), findsWidgets);
      expect(find.text('Reintentar'), findsWidgets);
      await cerrar(tester);
    });

    testWidgets('sin citas: estado vacío en Citas', (tester) async {
      rutasBase();
      e.adapter.rutas['GET /portal/enlaces/e1/citas'] = (_) => json(200, []);
      await abrir(tester, '/portal/citas');
      expect(find.textContaining('citas'), findsWidgets);
      expect(find.textContaining('Dra. Ruiz'), findsNothing);
      await cerrar(tester);
    });

    testWidgets('403 en una lectura: no tienes acceso', (tester) async {
      rutasBase();
      e.adapter.rutas['GET /portal/enlaces/e1/citas'] =
          (_) => json(403, errorJson(403, 'ACCESO_SUSPENDIDO'));
      await abrir(tester, '/portal/citas');
      expect(find.text('No tienes acceso a esta sección.'), findsWidgets);
      await cerrar(tester);
    });

    testWidgets('404 en una lectura: ya no está disponible', (tester) async {
      rutasBase();
      e.adapter.rutas['GET /portal/enlaces/e1/citas'] =
          (_) => json(404, errorJson(404, 'NO_ENCONTRADO'));
      await abrir(tester, '/portal/citas');
      expect(
          find.textContaining('No encontramos esta información'), findsWidgets);
      await cerrar(tester);
    });

    testWidgets('429 en una lectura: espera con cuenta regresiva',
        (tester) async {
      rutasBase();
      e.adapter.rutas['GET /portal/enlaces/e1/citas'] =
          (_) => json(429, errorJson(429, 'THROTTLED'));
      await abrir(tester, '/portal/citas');
      expect(find.textContaining('Demasiados intentos'), findsWidgets);
      await cerrar(tester);
    });
  });

  group('avisos (B5 aislado)', () {
    testWidgets('la campana cuenta los avisos nuevos', (tester) async {
      rutasBase();
      avisos.lista = [
        NotificacionPortal(
            id: 'n1',
            tipo: 'CITA_CONFIRMADA',
            creadoEn: DateTime.utc(2026, 12, 24),
            leida: false),
        NotificacionPortal(
            id: 'n2',
            tipo: 'CITA_APARTADA',
            creadoEn: DateTime.utc(2026, 12, 23),
            leida: true),
      ];
      await abrir(tester, '/portal');
      expect(find.byTooltip('Avisos, 1 nuevos'), findsOneWidget);
      await cerrar(tester);
    });

    testWidgets('si el servicio de avisos falla, la app sigue sin alerta',
        (tester) async {
      rutasBase();
      avisos.falla = StateError('B5 no disponible');
      await abrir(tester, '/portal');
      expect(find.byTooltip('Avisos'), findsOneWidget);
      expect(find.text('Clínica Sonrisa 1'), findsWidgets);
      await cerrar(tester);
    });

    testWidgets('pantalla de avisos con texto fijo por tipo', (tester) async {
      rutasBase();
      avisos.lista = [
        NotificacionPortal(
            id: 'n1',
            tipo: 'CITA_CONFIRMADA',
            creadoEn: DateTime.utc(2026, 12, 24, 15),
            leida: false),
      ];
      await abrir(tester, '/portal/avisos');
      expect(find.text('Tu cita fue confirmada.'), findsOneWidget);
      await cerrar(tester);
    });
  });

  group('FLAG_SECURE', () {
    testWidgets('estado de cuenta: activa al abrir y desactiva al salir',
        (tester) async {
      rutasBase();
      e.adapter.rutas['GET /portal/enlaces/e1/estado-cuenta'] =
          (_) => json(200, cuentaJson());
      await abrir(tester, '/portal/estado-de-cuenta');
      expect(flags, contains('activar'));
      expect(flags.last, 'activar');
      await cerrar(tester);
      expect(flags.last, 'desactivar');
    });

    testWidgets('mi información (historia clínica): protegida', (tester) async {
      rutasBase();
      e.adapter.rutas['GET /portal/enlaces/e1/perfil'] =
          (_) => json(200, {'nombres': 'Ana', 'apellidos': 'López'});
      e.adapter.rutas['GET /portal/enlaces/e1/historia'] =
          (_) => json(200, {'existe': false});
      e.adapter.rutas['GET /portal/enlaces/e1/notas'] =
          (_) => json(200, {'items': [], 'siguienteCursor': null});
      await abrir(tester, '/portal/mis-datos');
      expect(flags, contains('activar'));
      await cerrar(tester);
    });

    testWidgets('comprobante de pago: protegida', (tester) async {
      rutasBase();
      await abrir(tester, '/portal/citas/c1/comprobante');
      expect(flags, contains('activar'));
      await cerrar(tester);
      expect(flags.last, 'desactivar');
    });

    testWidgets('cambiar contraseña: protegida', (tester) async {
      rutasBase();
      await abrir(tester, '/portal/mi-cuenta/password');
      expect(flags, contains('activar'));
      await cerrar(tester);
    });

    testWidgets('el inicio (próxima cita y aviso de pago): protegida',
        (tester) async {
      rutasBase();
      await abrir(tester, '/portal');
      expect(flags, contains('activar'));
      await cerrar(tester);
      expect(flags.last, 'desactivar');
    });
  });

  group('apartar cita', () {
    void espacios() {
      e.adapter.rutas['GET /portal/enlaces/e1/doctores'] = (_) => json(200, [
            {'id': 'd1', 'nombre': 'Dra. Ruiz'}
          ]);
      e.adapter.rutas['GET /portal/enlaces/e1/espacios'] = (_) => json(200, {
            'dias': [
              {
                'fecha': '2026-12-28',
                'tramos': [
                  {
                    'inicio': '2026-12-28T16:00:00.000Z',
                    'doctorIds': ['d1']
                  },
                  {
                    'inicio': '2026-12-28T17:00:00.000Z',
                    'doctorIds': ['d1']
                  },
                ],
              },
            ],
          });
    }

    Future<void> hastaConfirmar(WidgetTester tester) async {
      await abrir(tester, '/portal/apartar');
      await tester.tap(find.widgetWithText(FilledButton, 'Siguiente'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byType(ListTile).first);
      await tester.pump();
      await tester.tap(find.byType(ChoiceChip).first);
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Siguiente'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    Future<void> apartar(WidgetTester tester) async {
      final b = find.widgetWithText(FilledButton, 'Apartar cita');
      await tester.ensureVisible(b);
      await tester.tap(b);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets(
        'confirmar muestra fecha y hora con a. m./p. m. y el aviso de reserva',
        (tester) async {
      rutasBase();
      espacios();
      await hastaConfirmar(tester);
      expect(find.text('Fecha: 28/12/2026'), findsOneWidget);
      expect(find.textContaining('10:00'), findsWidgets);
      expect(find.textContaining('a.\u00a0m.'), findsWidgets);
      expect(
          find.textContaining('queda apartada, no confirmada'), findsOneWidget);
      await cerrar(tester);
    });

    testWidgets('429 y reintento: mismo opId e id (no duplica la cita)',
        (tester) async {
      rutasBase();
      espacios();
      var n = 0;
      e.adapter.rutas['POST /portal/enlaces/e1/citas'] = (_) {
        n++;
        if (n == 1) return json(429, errorJson(429, 'THROTTLED'));
        return json(201, {
          'cita': citaJson(
              estado: 'APARTADA_PAGO_PENDIENTE',
              cobro: {'id': 'cb1', 'tipo': 'RESERVA', 'monto': '100.00'})
        });
      };
      await hastaConfirmar(tester);
      await apartar(tester);
      expect(find.textContaining('Demasiados intentos'), findsWidgets);
      await tester.pump(const Duration(seconds: 31));
      await apartar(tester);
      await tester.pumpAndSettle();
      final envios = e.adapter.peticiones
          .where(
              (p) => p.method == 'POST' && p.path == '/portal/enlaces/e1/citas')
          .toList();
      expect(envios, hasLength(2));
      expect((envios[1].data as Map)['opId'], (envios[0].data as Map)['opId']);
      expect((envios[1].data as Map)['id'], (envios[0].data as Map)['id']);
      expect(find.textContaining('Tu cita quedó apartada'), findsOneWidget);
      await cerrar(tester);
    });

    testWidgets('409 HORARIO_NO_DISPONIBLE: vuelve a elegir horario',
        (tester) async {
      rutasBase();
      espacios();
      e.adapter.rutas['POST /portal/enlaces/e1/citas'] =
          (_) => json(409, errorJson(409, 'HORARIO_NO_DISPONIBLE'));
      await hastaConfirmar(tester);
      await apartar(tester);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Paso 2 de 3'), findsOneWidget);
      expect(find.text('Ese horario ya no está disponible. Elige otro.'),
          findsWidgets);
      await cerrar(tester);
    });

    testWidgets('LIMITE_CITAS: explica y ofrece llamar', (tester) async {
      rutasBase();
      espacios();
      e.adapter.rutas['POST /portal/enlaces/e1/citas'] =
          (_) => json(409, errorJson(409, 'LIMITE_CITAS'));
      await hastaConfirmar(tester);
      await apartar(tester);
      expect(find.textContaining('máximo de citas apartadas'), findsWidgets);
      expect(find.text('Llamar a la clínica'), findsWidgets);
      await cerrar(tester);
    });

    testWidgets(
        'tras un rechazo definitivo (422) el siguiente envío lleva otro opId',
        (tester) async {
      rutasBase();
      espacios();
      var n = 0;
      e.adapter.rutas['POST /portal/enlaces/e1/citas'] = (_) {
        n++;
        return json(422, errorJson(422, 'VALIDACION'));
      };
      await hastaConfirmar(tester);
      await apartar(tester);
      await apartar(tester);
      final ops = e.adapter.peticiones
          .where(
              (p) => p.method == 'POST' && p.path == '/portal/enlaces/e1/citas')
          .map((p) => (p.data as Map)['opId'])
          .toList();
      expect(n, 2);
      expect(ops[0], isNot(ops[1]));
      await cerrar(tester);
    });
  });

  group('citas', () {
    testWidgets(
        'apartada con la hora ya pasada: sin acciones, pendiente de confirmar',
        (tester) async {
      rutasBase();
      e.adapter.rutas['GET /portal/enlaces/e1/citas'] = (_) => json(200, [
            citaJson(
                estado: 'APARTADA_PAGO_PENDIENTE',
                inicio: '2026-12-24T16:00:00.000Z',
                fin: '2026-12-24T16:30:00.000Z',
                cobro: {'id': 'cb1', 'tipo': 'RESERVA', 'monto': '100.00'}),
          ]);
      await abrir(tester, '/portal/citas');
      await tester.tap(find.text('Anteriores'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Pendiente de confirmar por la clínica'),
          findsWidgets);
      expect(find.textContaining('Subir comprobante'), findsNothing);
      await cerrar(tester);
    });
  });

  group('cambiar contraseña', () {
    testWidgets(
        'PASSWORD_ACTUAL_INCORRECTA: avisa, no cierra sesión ni renueva',
        (tester) async {
      rutasBase();
      e.adapter.rutas['POST /portal/auth/password'] =
          (_) => json(401, errorJson(401, 'PASSWORD_ACTUAL_INCORRECTA'));
      await abrir(tester, '/portal/mi-cuenta/password');
      final campos = find.byType(TextFormField);
      await tester.enterText(campos.at(0), 'Actual-incorrecta-1');
      await tester.enterText(campos.at(1), 'Nueva-clave-muy-segura-9');
      await tester.enterText(campos.at(2), 'Nueva-clave-muy-segura-9');
      final b = find.widgetWithText(FilledButton, 'Cambiar contraseña');
      await tester.ensureVisible(b);
      await tester.tap(b);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('La contraseña actual no es correcta.'), findsWidgets);
      expect(c.read(portalAuthControllerProvider).autenticada, isTrue);
      expect(e.adapter.contar('POST /portal/auth/refresh'), 0);
      await cerrar(tester);
    });
  });

  group('comprobante', () {
    void citaApartada({Map<String, dynamic>? comprobante}) {
      e.adapter.rutas['GET /portal/enlaces/e1/citas'] = (_) => json(200, [
            citaJson(
                estado: 'APARTADA_PAGO_PENDIENTE',
                cobro: {'id': 'cb1', 'tipo': 'RESERVA', 'monto': '100.00'},
                comprobante: comprobante),
          ]);
    }

    Future<void> llenar(WidgetTester tester) async {
      await tester.tap(find.text('Elegir de la galería'));
      await tester.pump();
      await tester.pump();
      await tester.enterText(find.byType(TextFormField).at(0), '100.00');
      await tester.pump();
      await tester.enterText(find.byType(TextFormField).at(1), 'BOL-998877');
      await tester.pump();
    }

    Future<void> enviar(WidgetTester tester) async {
      final b = find.widgetWithText(FilledButton, 'Enviar comprobante');
      await tester.ensureVisible(b);
      await tester.tap(b);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('JPEG: sube con nombre genérico, monto y medio',
        (tester) async {
      rutasBase();
      citaApartada();
      e.adapter.rutas['POST /portal/enlaces/e1/citas/c1/comprobantes'] =
          (_) => json(201, {'ok': true});
      await abrir(tester, '/portal/citas/c1/comprobante');
      selector.bytes = _jpeg;
      await llenar(tester);
      await enviar(tester);
      await tester.pumpAndSettle();
      final p = e.adapter.peticiones
          .lastWhere((p) => p.path.endsWith('/comprobantes'));
      final form = p.data as FormData;
      final campos = {for (final f in form.fields) f.key: f.value};
      expect(campos['monto'], '100.00');
      expect(campos['medio'], 'TRANSFERENCIA');
      expect(campos['referencia'], 'BOL-998877');
      final archivo = form.files.single.value;
      expect(archivo.filename, 'comprobante.jpg');
      expect(archivo.contentType.toString(), 'image/jpeg');
      await cerrar(tester);
    });

    testWidgets('PNG se acepta', (tester) async {
      rutasBase();
      citaApartada();
      e.adapter.rutas['POST /portal/enlaces/e1/citas/c1/comprobantes'] =
          (_) => json(201, {'ok': true});
      await abrir(tester, '/portal/citas/c1/comprobante');
      selector.bytes = _png;
      await llenar(tester);
      await enviar(tester);
      await tester.pumpAndSettle();
      final p = e.adapter.peticiones
          .lastWhere((p) => p.path.endsWith('/comprobantes'));
      expect(
          (p.data as FormData).files.single.value.filename, 'comprobante.png');
      await cerrar(tester);
    });

    testWidgets('un GIF se rechaza antes de enviar', (tester) async {
      rutasBase();
      citaApartada();
      await abrir(tester, '/portal/citas/c1/comprobante');
      selector.bytes = _gif;
      await tester.tap(find.text('Elegir de la galería'));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('JPG'), findsWidgets);
      expect(
          e.adapter.contar('POST /portal/enlaces/e1/citas/c1/comprobantes'), 0);
      await cerrar(tester);
    });

    testWidgets('no hay efectivo entre los medios de pago', (tester) async {
      rutasBase();
      citaApartada();
      await abrir(tester, '/portal/citas/c1/comprobante');
      await tester.ensureVisible(find.text('Medio de pago'));
      await tester.tap(find.byType(DropdownButtonFormField<MedioPago>).first,
          warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.text('Efectivo'), findsNothing);
      expect(find.text('Transferencia'), findsWidgets);
      await cerrar(tester);
    });

    testWidgets('429: conserva lo escrito y la foto, y espera 30 s',
        (tester) async {
      rutasBase();
      citaApartada();
      var intentos = 0;
      e.adapter.rutas['POST /portal/enlaces/e1/citas/c1/comprobantes'] = (_) {
        intentos++;
        return intentos == 1
            ? json(429, errorJson(429, 'THROTTLED'))
            : json(201, {'ok': true});
      };
      await abrir(tester, '/portal/citas/c1/comprobante');
      selector.bytes = _jpeg;
      await llenar(tester);
      await enviar(tester);
      expect(find.textContaining('Demasiados intentos'), findsWidgets);
      expect(find.text('100.00'), findsOneWidget); // el monto sigue ahí
      expect(find.text('BOL-998877'), findsOneWidget);
      final b = find.byType(FilledButton);
      expect(tester.widget<FilledButton>(b.first).onPressed, isNull);
      await tester.pump(const Duration(seconds: 31));
      await enviar(tester);
      await tester.pumpAndSettle();
      expect(intentos, 2);
      await cerrar(tester);
    });

    testWidgets('422: pide revisar los campos', (tester) async {
      rutasBase();
      citaApartada();
      e.adapter.rutas['POST /portal/enlaces/e1/citas/c1/comprobantes'] =
          (_) => json(422, errorJson(422, 'VALIDACION'));
      await abrir(tester, '/portal/citas/c1/comprobante');
      selector.bytes = _jpeg;
      await llenar(tester);
      await enviar(tester);
      expect(find.text('Revisa los campos marcados.'), findsWidgets);
      await cerrar(tester);
    });

    testWidgets('409 COMPROBANTE_EN_REVISION: explica que ya hay uno',
        (tester) async {
      rutasBase();
      citaApartada();
      e.adapter.rutas['POST /portal/enlaces/e1/citas/c1/comprobantes'] =
          (_) => json(409, errorJson(409, 'COMPROBANTE_EN_REVISION'));
      await abrir(tester, '/portal/citas/c1/comprobante');
      selector.bytes = _jpeg;
      await llenar(tester);
      await enviar(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining('la clínica lo está revisando'), findsWidgets);
      await cerrar(tester);
    });
  });
}
