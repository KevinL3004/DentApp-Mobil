import 'dart:async';

import 'package:dentapp_mobile/core/theme/app_theme.dart';
import 'package:dentapp_mobile/features/pagos/data/cuenta_providers.dart';
import 'package:dentapp_mobile/features/pagos/data/selector_imagen.dart';
import 'package:dentapp_mobile/features/portal/data/notificaciones_portal.dart';
import 'package:dentapp_mobile/features/portal/data/portal_auth_controller.dart';
import 'package:dentapp_mobile/features/portal/data/portal_providers.dart';
import 'package:dentapp_mobile/features/portal/domain/modelos.dart';
import 'package:dentapp_mobile/features/portal/portal_rutas.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../support/fakes.dart';
import 'portal_ui_test.dart' show cuentaPortalJson, citaJson;

const _canal = MethodChannel('dentapp/pantalla_segura');
const _textoSinRetry =
    'Demasiados intentos. Espera un momento e inténtalo otra vez.';

class _Avisos implements NotificacionesPortal {
  @override
  Future<List<NotificacionPortal>> listar() async => [];
  @override
  Future<void> marcarLeidas(List<String> ids) async {}
}

class _Selector implements SelectorImagen {
  @override
  Future<ImagenElegida?> elegir(OrigenImagen origen) async =>
      ImagenElegida(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]));
}

void main() {
  late Entorno e;
  late List<String> flags;
  late ProviderContainer c;

  setUp(() {
    e = Entorno()..ahora = DateTime.utc(2026, 12, 25, 18);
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

  void rutasBase() {
    e.adapter.rutas['GET /portal/cuenta'] =
        (_) => json(200, cuentaPortalJson());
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
      {bool conSesion = true}) async {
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
      notificacionesPortalProvider.overrideWithValue(_Avisos()),
      selectorImagenProvider.overrideWithValue(_Selector()),
    ]);
    addTearDown(c.dispose);
    await c.read(portalAuthControllerProvider.notifier).iniciar();
    final router = GoRouter(initialLocation: ruta, routes: [
      ...rutasPortal,
      GoRoute(
          path: '/login',
          builder: (_, __) => const Scaffold(body: Text('PERSONAL'))),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp.router(
        theme: AppTheme.light(),
        routerConfig: router,
        supportedLocales: const [Locale('es', 'GT'), Locale('es')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> cerrar(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> pulsar(WidgetTester tester, Finder f, {int ms = 100}) async {
    await tester.ensureVisible(f);
    await tester.tap(f);
    await tester.pump();
    await tester.pump(Duration(milliseconds: ms));
  }

  group('FLAG_SECURE por pantalla', () {
    testWidgets('Mis citas: activa al abrir y libera al salir', (tester) async {
      rutasBase();
      await abrir(tester, '/portal/citas');
      expect(flags, ['activar']);
      await cerrar(tester);
      expect(flags.last, 'desactivar');
    });

    testWidgets('Apartar cita: activa al abrir y libera al salir',
        (tester) async {
      rutasBase();
      e.adapter.rutas['GET /portal/enlaces/e1/doctores'] = (_) => json(200, []);
      await abrir(tester, '/portal/apartar');
      expect(flags, ['activar']);
      await cerrar(tester);
      expect(flags.last, 'desactivar');
    });

    testWidgets('Plan de tratamiento (lista): protegida', (tester) async {
      rutasBase();
      e.adapter.rutas['GET /portal/enlaces/e1/planes'] = (_) => json(200, []);
      await abrir(tester, '/portal/plan');
      expect(flags, ['activar']);
      await cerrar(tester);
      expect(flags.last, 'desactivar');
    });

    testWidgets('Plan de tratamiento (detalle): protegida', (tester) async {
      rutasBase();
      e.adapter.rutas['GET /portal/enlaces/e1/planes'] = (_) => json(200, []);
      await abrir(tester, '/portal/plan/p1');
      expect(flags, ['activar']);
      expect(
          find.text(
              'No encontramos esta información. Puede que ya no esté disponible.'),
          findsOneWidget);
      await cerrar(tester);
      expect(flags.last, 'desactivar');
    });

    testWidgets('Cuenta: protegida', (tester) async {
      rutasBase();
      await abrir(tester, '/portal/mi-cuenta');
      expect(flags, ['activar']);
      await cerrar(tester);
      expect(flags.last, 'desactivar');
    });

    testWidgets('Sesiones: protegida', (tester) async {
      rutasBase();
      e.adapter.rutas['GET /portal/auth/sesiones'] = (_) => json(200, []);
      await abrir(tester, '/portal/mi-cuenta/sesiones');
      expect(flags, ['activar']);
      await cerrar(tester);
    });

    testWidgets('el registro no lleva FLAG_SECURE', (tester) async {
      await abrir(tester, '/portal/registro', conSesion: false);
      expect(flags, isNot(contains('activar')));
      await cerrar(tester);
    });
  });

  group('registro', () {
    void clinica() => e.adapter.rutas['GET /portal/clinicas/sonrisa'] =
        (_) => json(200, {'nombre': 'Clínica Sonrisa'});

    Future<void> paso0(WidgetTester tester) async {
      await tester.enterText(find.byType(TextFormField).first, 'sonrisa');
      await pulsar(tester, find.widgetWithText(FilledButton, 'Continuar'));
    }

    Future<void> hastaTerminos(WidgetTester tester) async {
      clinica();
      await abrir(tester, '/portal/registro', conSesion: false);
      await paso0(tester);
      expect(find.text('Paso 1 de 3 · Clínica Sonrisa'), findsOneWidget);
      final campos = find.byType(TextFormField);
      await tester.enterText(campos.at(0), 'Ana');
      await tester.enterText(campos.at(1), 'López');
      await tester.enterText(campos.at(2), '55512345');
      await pulsar(tester, find.text('Fecha de nacimiento'));
      await tester.tap(find.text('ACEPTAR'));
      await tester.pumpAndSettle();
      await pulsar(tester, find.widgetWithText(FilledButton, 'Siguiente'));
      expect(find.text('Paso 2 de 3 · Clínica Sonrisa'), findsOneWidget);
      await tester.enterText(
          find.byType(TextFormField).first, 'Clave-muy-segura-2026');
      await pulsar(tester, find.widgetWithText(FilledButton, 'Siguiente'));
      expect(find.text('Paso 3 de 3 · Clínica Sonrisa'), findsOneWidget);
      await pulsar(tester, find.byType(CheckboxListTile));
    }

    Future<void> enviar(WidgetTester tester) =>
        pulsar(tester, find.widgetWithText(FilledButton, 'Enviar solicitud'),
            ms: 200);

    testWidgets('404 al buscar la clínica: enlace no disponible',
        (tester) async {
      await abrir(tester, '/portal/registro', conSesion: false);
      e.adapter.rutas['GET /portal/clinicas/sonrisa'] =
          (_) => json(404, errorJson(404, 'NO_ENCONTRADO'));
      await paso0(tester);
      expect(
          find.text(
              'Este enlace no está disponible. Revisa el código o llama a la clínica.'),
          findsOneWidget);
      await cerrar(tester);
    });

    testWidgets('429 al buscar la clínica: texto y espera de 30 s',
        (tester) async {
      await abrir(tester, '/portal/registro', conSesion: false);
      e.adapter.rutas['GET /portal/clinicas/sonrisa'] =
          (_) => json(429, errorJson(429, 'THROTTLED'));
      await paso0(tester);
      expect(find.text(_textoSinRetry), findsOneWidget);
      expect(find.textContaining('30'), findsWidgets);
      await tester.pump(const Duration(seconds: 31));
      await cerrar(tester);
    });

    testWidgets('422 MENOR_DE_EDAD: vuelve al paso 1 con el texto exacto',
        (tester) async {
      await hastaTerminos(tester);
      e.adapter.rutas['POST /portal/registro'] =
          (_) => json(422, errorJson(422, 'MENOR_DE_EDAD'));
      await enviar(tester);
      expect(
          find.text(
              'Para menores de 18 años la solicitud la hace su madre, padre o tutor.'),
          findsOneWidget);
      expect(find.text('Paso 1 de 3 · Clínica Sonrisa'), findsOneWidget);
      await cerrar(tester);
    });

    testWidgets('422 PASSWORD_DEBIL: vuelve al paso 2 con el texto exacto',
        (tester) async {
      await hastaTerminos(tester);
      e.adapter.rutas['POST /portal/registro'] =
          (_) => json(422, errorJson(422, 'PASSWORD_DEBIL'));
      await enviar(tester);
      expect(
          find.text(
              'Elige otra contraseña: al menos 12 caracteres, que no sea común ni contenga tu nombre, celular o correo.'),
          findsOneWidget);
      expect(find.text('Paso 2 de 3 · Clínica Sonrisa'), findsOneWidget);
      await cerrar(tester);
    });

    testWidgets('TERMINOS_DESACTUALIZADOS: pide leer y aceptar de nuevo',
        (tester) async {
      await hastaTerminos(tester);
      e.adapter.rutas['POST /portal/registro'] =
          (_) => json(409, errorJson(409, 'TERMINOS_DESACTUALIZADOS'));
      await enviar(tester);
      expect(find.text('Los términos cambiaron. Léelos y acéptalos de nuevo.'),
          findsOneWidget);
      await cerrar(tester);
    });

    testWidgets(
        '429 al enviar: texto y botón en espera, con los datos intactos',
        (tester) async {
      await hastaTerminos(tester);
      e.adapter.rutas['POST /portal/registro'] =
          (_) => json(429, errorJson(429, 'THROTTLED'));
      await enviar(tester);
      expect(find.text(_textoSinRetry), findsOneWidget);
      expect(find.text('Paso 3 de 3 · Clínica Sonrisa'), findsOneWidget);
      expect(find.textContaining('espera 30 s'), findsWidgets);
      await tester.pump(const Duration(seconds: 31));
      await cerrar(tester);
    });

    testWidgets('éxito: mismo resultado, sin mostrar el celular',
        (tester) async {
      await hastaTerminos(tester);
      e.adapter.rutas['POST /portal/registro'] =
          (_) => json(202, {'estado': 'EN_REVISION'});
      await enviar(tester);
      expect(
          find.text(
              'Tu solicitud está en revisión. La clínica te avisará cuando puedas entrar.'),
          findsOneWidget);
      expect(find.textContaining('55512345'), findsNothing);
      await cerrar(tester);
    });
  });

  group('solicitar acceso', () {
    Future<void> escribirCodigo(WidgetTester tester) async {
      await tester.enterText(find.byType(TextFormField).first, 'sonrisa');
    }

    testWidgets('sin código: pide escribirlo y no envía', (tester) async {
      rutasBase();
      await abrir(tester, '/portal/solicitar');
      await pulsar(
          tester, find.widgetWithText(FilledButton, 'Enviar solicitud'));
      expect(find.text('Escribe el código de la clínica.'), findsOneWidget);
      expect(e.adapter.contar('POST /portal/solicitudes'), 0);
      await cerrar(tester);
    });

    testWidgets('carga y éxito: botón «Enviando…» y luego el aviso de revisión',
        (tester) async {
      rutasBase();
      final respuesta = Completer<void>();
      e.adapter.rutas['POST /portal/solicitudes'] = (_) async {
        await respuesta.future;
        return json(202, {'estado': 'EN_REVISION'});
      };
      await abrir(tester, '/portal/solicitar');
      await escribirCodigo(tester);
      await pulsar(
          tester, find.widgetWithText(FilledButton, 'Enviar solicitud'));
      final enviando = find.widgetWithText(FilledButton, 'Enviando…');
      expect(enviando, findsOneWidget);
      expect(tester.widget<FilledButton>(enviando).onPressed, isNull);
      respuesta.complete();
      await tester.pumpAndSettle();
      expect(
          find.text(
              'Tu solicitud está en revisión. La clínica te avisará cuando puedas entrar.'),
          findsOneWidget);
      final p = e.adapter.peticiones
          .lastWhere((p) => p.path == '/portal/solicitudes');
      expect(p.data, {'clinicaSlug': 'sonrisa', 'tipo': 'TITULAR'});
      await cerrar(tester);
    });

    testWidgets('error 422: texto exacto y el formulario se conserva',
        (tester) async {
      rutasBase();
      e.adapter.rutas['POST /portal/solicitudes'] =
          (_) => json(422, errorJson(422, 'VALIDACION'));
      await abrir(tester, '/portal/solicitar');
      await escribirCodigo(tester);
      await pulsar(
          tester, find.widgetWithText(FilledButton, 'Enviar solicitud'));
      expect(find.text('Revisa los campos marcados.'), findsOneWidget);
      expect(find.text('sonrisa'), findsOneWidget);
      await cerrar(tester);
    });

    testWidgets('sin red: texto de envío sin conexión', (tester) async {
      rutasBase();
      e.adapter.rutas['POST /portal/solicitudes'] = sinRed;
      await abrir(tester, '/portal/solicitar');
      await escribirCodigo(tester);
      await pulsar(
          tester, find.widgetWithText(FilledButton, 'Enviar solicitud'));
      expect(
          find.text(
              'Sin conexión a internet. Revisa tu red e inténtalo de nuevo.'),
          findsOneWidget);
      await cerrar(tester);
    });

    testWidgets('429: texto exacto y botón en espera 30 s', (tester) async {
      rutasBase();
      e.adapter.rutas['POST /portal/solicitudes'] =
          (_) => json(429, errorJson(429, 'THROTTLED'));
      await abrir(tester, '/portal/solicitar');
      await escribirCodigo(tester);
      await pulsar(
          tester, find.widgetWithText(FilledButton, 'Enviar solicitud'));
      expect(find.text(_textoSinRetry), findsOneWidget);
      final b =
          find.widgetWithText(FilledButton, 'Enviar solicitud (espera 30 s)');
      expect(b, findsOneWidget);
      expect(tester.widget<FilledButton>(b).onPressed, isNull);
      await tester.pump(const Duration(seconds: 31));
      expect(
          tester
              .widget<FilledButton>(find.byType(FilledButton).first)
              .onPressed,
          isNotNull);
      await cerrar(tester);
    });
  });

  group('mi cuenta', () {
    Future<void> abrirAcceso(WidgetTester tester) async {
      rutasBase();
      await abrir(tester, '/portal/mi-cuenta');
      await pulsar(tester, find.text('Mis datos de acceso'));
      final campos = find.descendant(
          of: find.byType(AlertDialog), matching: find.byType(TextFormField));
      await tester.enterText(campos.at(1), 'ana@correo.gt');
      await tester.enterText(campos.at(2), 'Clave-segura-123');
    }

    Future<void> guardar(WidgetTester tester) async {
      await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
    }

    testWidgets(
        'IDENTIFICADOR_NO_DISPONIBLE: texto exacto, el diálogo sigue abierto',
        (tester) async {
      e.adapter.rutas['PATCH /portal/cuenta'] =
          (_) => json(409, errorJson(409, 'IDENTIFICADOR_NO_DISPONIBLE'));
      await abrirAcceso(tester);
      await guardar(tester);
      expect(find.text('Ese celular o correo no está disponible.'),
          findsOneWidget);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(c.read(portalAuthControllerProvider).autenticada, isTrue);
      await cerrar(tester);
    });

    testWidgets('429: texto exacto y «Guardar» en espera 30 s', (tester) async {
      e.adapter.rutas['PATCH /portal/cuenta'] =
          (_) => json(429, errorJson(429, 'THROTTLED'));
      await abrirAcceso(tester);
      await guardar(tester);
      expect(find.text(_textoSinRetry), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Guardar (espera 30 s)'),
          findsOneWidget);
      await tester.pump(const Duration(seconds: 31));
      await cerrar(tester);
    });

    testWidgets(
        'eliminar con contraseña incorrecta: texto exacto y la sesión sigue',
        (tester) async {
      rutasBase();
      e.adapter.rutas['DELETE /portal/cuenta'] =
          (_) => json(401, errorJson(401, 'PASSWORD_ACTUAL_INCORRECTA'));
      await abrir(tester, '/portal/mi-cuenta');
      await pulsar(
          tester, find.widgetWithText(OutlinedButton, 'Eliminar mi cuenta'));
      await tester.enterText(
          find.descendant(
              of: find.byType(AlertDialog), matching: find.byType(TextField)),
          'Mala-clave-1');
      await tester.tap(find.widgetWithText(FilledButton, 'Eliminar mi cuenta'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('La contraseña no es correcta.'), findsOneWidget);
      expect(c.read(portalAuthControllerProvider).autenticada, isTrue);
      expect(e.adapter.contar('POST /portal/auth/refresh'), 0);
      expect(e.almacen.datos['portal_refresh_token'], 'pr-1');
      await cerrar(tester);
    });

    testWidgets('eliminar sin escribir la contraseña: pide escribirla',
        (tester) async {
      rutasBase();
      await abrir(tester, '/portal/mi-cuenta');
      await pulsar(
          tester, find.widgetWithText(OutlinedButton, 'Eliminar mi cuenta'));
      await tester.tap(find.widgetWithText(FilledButton, 'Eliminar mi cuenta'));
      await tester.pump();
      expect(find.text('Escribe tu contraseña.'), findsOneWidget);
      expect(e.adapter.contar('DELETE /portal/cuenta'), 0);
      await cerrar(tester);
    });

    testWidgets('eliminar con 429: texto exacto y espera 30 s', (tester) async {
      rutasBase();
      e.adapter.rutas['DELETE /portal/cuenta'] =
          (_) => json(429, errorJson(429, 'THROTTLED'));
      await abrir(tester, '/portal/mi-cuenta');
      await pulsar(
          tester, find.widgetWithText(OutlinedButton, 'Eliminar mi cuenta'));
      await tester.enterText(
          find.descendant(
              of: find.byType(AlertDialog), matching: find.byType(TextField)),
          'Clave-segura-123');
      await tester.tap(find.widgetWithText(FilledButton, 'Eliminar mi cuenta'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text(_textoSinRetry), findsOneWidget);
      expect(
          find.widgetWithText(FilledButton, 'Eliminar mi cuenta (espera 30 s)'),
          findsOneWidget);
      await tester.pump(const Duration(seconds: 31));
      await cerrar(tester);
    });
  });

  group('comprobante: cita que ya no lo admite', () {
    testWidgets('409 CITA_NO_ADMITE_COMPROBANTE: texto exacto', (tester) async {
      rutasBase();
      e.adapter.rutas['GET /portal/enlaces/e1/citas'] = (_) => json(200, [
            citaJson(
                estado: 'APARTADA_PAGO_PENDIENTE',
                cobro: {'id': 'cb1', 'tipo': 'RESERVA', 'monto': '100.00'}),
          ]);
      e.adapter.rutas['POST /portal/enlaces/e1/citas/c1/comprobantes'] =
          (_) => json(409, errorJson(409, 'CITA_NO_ADMITE_COMPROBANTE'));
      await abrir(tester, '/portal/citas/c1/comprobante');
      await tester.tap(find.text('Elegir de la galería'));
      await tester.pump();
      await tester.pump();
      final campos = find.byType(TextFormField);
      await tester.enterText(campos.at(1), 'BOL-1');
      await pulsar(
          tester, find.widgetWithText(FilledButton, 'Enviar comprobante'),
          ms: 200);
      await tester.pumpAndSettle();
      expect(find.text('Esta cita ya no necesita comprobante.'), findsWidgets);
      await cerrar(tester);
    });
  });
}
