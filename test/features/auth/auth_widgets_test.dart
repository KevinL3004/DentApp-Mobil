import 'package:dentapp_mobile/app.dart';
import 'package:dentapp_mobile/core/router/app_router.dart';
import 'package:dentapp_mobile/features/inicio/presentation/inicio_page.dart';
import 'package:dentapp_mobile/features/auth/auth_controller.dart';
import 'package:dentapp_mobile/features/auth/domain/textos.dart';
import 'package:dentapp_mobile/features/auth/mfa_flow.dart';
import 'package:dentapp_mobile/features/auth/domain/modelos.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fakes.dart';
import '../inicio/inicio_dominio_test.dart' show resumenJson;

class _PortapapelesFalso {
  String? texto;

  void instalar(WidgetTester tester) {
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        texto = (call.arguments as Map)['text'] as String?;
      } else if (call.method == 'Clipboard.getData') {
        return <String, dynamic>{'text': texto};
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
  }
}

const _pngPixel =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

Future<void> abrir(WidgetTester tester, Entorno env) async {
  tester.view.physicalSize = const Size(900, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
      ProviderScope(overrides: env.overrides, child: const DentApp()));
  await tester.pumpAndSettle();
}

Finder campo(String etiqueta) => find.widgetWithText(TextFormField, etiqueta);
Finder boton(String texto) => find.widgetWithText(FilledButton, texto);

void main() {
  late Entorno env;
  setUp(() => env = Entorno());

  group('login', () {
    testWidgets('sin sesión abre login con un solo texto y campos con etiqueta',
        (tester) async {
      await abrir(tester, env);
      expect(find.text('Iniciar sesión'), findsWidgets);
      expect(campo('Correo'), findsOneWidget);
      expect(campo('Contraseña'), findsOneWidget);
      expect(find.textContaining('Habla con el doctor o la encargada'),
          findsOneWidget);
    });

    testWidgets(
        'valida campos vacíos sin llamar a la API y el botón no se deshabilita',
        (tester) async {
      await abrir(tester, env);
      await tester.tap(boton('Iniciar sesión'));
      await tester.pumpAndSettle();
      expect(find.text('Escribe tu correo.'), findsOneWidget);
      expect(find.text('Escribe tu contraseña.'), findsOneWidget);
      expect(env.adapter.contar('POST /auth/login'), 0);
    });

    testWidgets(
        'credenciales inválidas: mismo banner, conserva correo y vacía contraseña',
        (tester) async {
      env.adapter.rutas['POST /auth/login'] =
          (_) => json(401, errorJson(401, 'CREDENCIALES_INVALIDAS'));
      await abrir(tester, env);
      await tester.enterText(campo('Correo'), 'ana@clinica.gt');
      await tester.enterText(campo('Contraseña'), 'mala');
      await tester.tap(boton('Iniciar sesión'));
      await tester.pumpAndSettle();

      expect(find.text(Textos.credenciales), findsOneWidget);
      expect(tester.widget<TextFormField>(campo('Correo')).controller!.text,
          'ana@clinica.gt');
      expect(tester.widget<TextFormField>(campo('Contraseña')).controller!.text,
          isEmpty);
    });

    testWidgets('sin red muestra el texto de login', (tester) async {
      env.adapter.rutas['POST /auth/login'] = (o) => sinRed(o);
      await abrir(tester, env);
      await tester.enterText(campo('Correo'), 'ana@clinica.gt');
      await tester.enterText(campo('Contraseña'), 'x');
      await tester.tap(boton('Iniciar sesión'));
      await tester.pumpAndSettle();
      expect(
          find.text('Necesitas internet para iniciar sesión.'), findsOneWidget);
    });

    testWidgets('429 muestra el aviso de demasiados intentos', (tester) async {
      env.adapter.rutas['POST /auth/login'] =
          (_) => json(429, {'statusCode': 429});
      await abrir(tester, env);
      await tester.enterText(campo('Correo'), 'ana@clinica.gt');
      await tester.enterText(campo('Contraseña'), 'x');
      await tester.tap(boton('Iniciar sesión'));
      await tester.pumpAndSettle();
      expect(find.text(Textos.demasiados), findsOneWidget);
    });

    testWidgets(
        'la contraseña va oculta y se puede mostrar con un botón con etiqueta',
        (tester) async {
      await abrir(tester, env);
      final texto = find.descendant(
          of: campo('Contraseña'), matching: find.byType(EditableText));
      expect(tester.widget<EditableText>(texto).obscureText, isTrue);
      await tester.tap(find.byTooltip('Mostrar contraseña'));
      await tester.pump();
      expect(tester.widget<EditableText>(texto).obscureText, isFalse);
      expect(find.byTooltip('Ocultar contraseña'), findsOneWidget);
    });

    testWidgets('login correcto con MFA ya activo lleva a verificar',
        (tester) async {
      env.adapter.rutas['POST /auth/login'] =
          (_) => json(200, {'mfaToken': 'm', 'siguientePaso': 'VERIFICAR'});
      await abrir(tester, env);
      await tester.enterText(campo('Correo'), 'ana@clinica.gt');
      await tester.enterText(campo('Contraseña'), 'x');
      await tester.tap(boton('Iniciar sesión'));
      await tester.pumpAndSettle();
      expect(find.text('Verifica que eres tú'), findsOneWidget);
    });
  });

  group('verificar MFA', () {
    Future<void> llegarAVerificar(WidgetTester tester) async {
      env.adapter.rutas['POST /auth/login'] =
          (_) => json(200, {'mfaToken': 'm', 'siguientePaso': 'VERIFICAR'});
      await abrir(tester, env);
      await tester.enterText(campo('Correo'), 'ana@clinica.gt');
      await tester.enterText(campo('Contraseña'), 'x');
      await tester.tap(boton('Iniciar sesión'));
      await tester.pumpAndSettle();
    }

    testWidgets('no envía solo al completar 6 dígitos y valida el largo',
        (tester) async {
      await llegarAVerificar(tester);
      await tester.enterText(campo('Código de 6 dígitos'), '123456');
      await tester.pumpAndSettle();
      expect(env.adapter.contar('POST /auth/mfa/verificacion'),
          0); // UX-13: sin envío automático

      await tester.enterText(campo('Código de 6 dígitos'), '12 34');
      await tester.tap(boton('Verificar'));
      await tester.pumpAndSettle();
      expect(find.text('Escribe los 6 dígitos que muestra tu app.'),
          findsOneWidget);
      expect(env.adapter.contar('POST /auth/mfa/verificacion'), 0);
    });

    testWidgets('CODIGO_INVALIDO se muestra bajo el campo y no cierra el paso',
        (tester) async {
      env.adapter.rutas['POST /auth/mfa/verificacion'] =
          (_) => json(401, errorJson(401, 'CODIGO_INVALIDO'));
      await llegarAVerificar(tester);
      await tester.enterText(campo('Código de 6 dígitos'), '123456');
      await tester.tap(boton('Verificar'));
      await tester.pumpAndSettle();
      expect(find.text(Textos.codigoMfaVerificar), findsOneWidget);
      expect(find.text('Verifica que eres tú'), findsOneWidget);
    });

    testWidgets(
        'código de recuperación: cambia de modo, valida y envía solo ese campo',
        (tester) async {
      env.adapter.rutas['POST /auth/mfa/verificacion'] =
          (_) => json(401, errorJson(401, 'CODIGO_INVALIDO'));
      await llegarAVerificar(tester);
      await tester.tap(find.text('Usar un código de recuperación'));
      await tester.pumpAndSettle();
      expect(find.text('Usa un código de recuperación'), findsOneWidget);

      await tester.enterText(campo('Código de recuperación'), 'ABC');
      await tester.tap(boton('Verificar'));
      await tester.pumpAndSettle();
      expect(find.text('Escribe el código de recuperación completo.'),
          findsOneWidget);

      await tester.enterText(
          campo('Código de recuperación'), '7k2m-9qxd-4ptr-8vwb');
      await tester.tap(boton('Verificar'));
      await tester.pumpAndSettle();
      expect(env.adapter.peticiones.last.data,
          {'mfaToken': 'm', 'codigoRecuperacion': '7k2m-9qxd-4ptr-8vwb'});
      expect(find.text(Textos.codigoRecuperacion), findsOneWidget);
    });

    testWidgets(
        'mfaToken vencido (MFA_TOKEN_INVALIDO) vuelve a login conservando el correo',
        (tester) async {
      env.adapter.rutas['POST /auth/mfa/verificacion'] =
          (_) => json(401, errorJson(401, 'MFA_TOKEN_INVALIDO'));
      await llegarAVerificar(tester);
      await tester.enterText(campo('Código de 6 dígitos'), '123456');
      await tester.tap(boton('Verificar'));
      await tester.pumpAndSettle();
      expect(find.text('Iniciar sesión'), findsWidgets);
      expect(find.text(Textos.avisoLogin(AvisoLogin.pasoDemasiadoTiempo)),
          findsOneWidget);
      expect(tester.widget<TextFormField>(campo('Correo')).controller!.text,
          'ana@clinica.gt');
    });

    testWidgets('verificación correcta lleva a la agenda', (tester) async {
      env.adapter.rutas['POST /auth/mfa/verificacion'] =
          (_) => json(200, sesionJson());
      await llegarAVerificar(tester);
      await tester.enterText(campo('Código de 6 dígitos'), '123456');
      await tester.tap(boton('Verificar'));
      await tester.pumpAndSettle();
      expect(find.text('Inicio'), findsOneWidget);
      expect(find.byTooltip('Mi cuenta'), findsOneWidget);
    });

    testWidgets(
        'con contraseña temporal pasa por el cambio obligatorio antes de la agenda',
        (tester) async {
      env.adapter.rutas['POST /auth/mfa/verificacion'] =
          (_) => json(200, sesionJson(debeCambiar: true));
      env.adapter.rutas['POST /auth/password'] = (_) => sinCuerpo(204);
      await llegarAVerificar(tester);
      await tester.enterText(campo('Código de 6 dígitos'), '123456');
      await tester.tap(boton('Verificar'));
      await tester.pumpAndSettle();
      expect(find.text('Crea tu contraseña'), findsOneWidget);

      // Validaciones: corta, distinta, igual a la temporal.
      await tester.enterText(campo('Contraseña temporal'), 'Temporal-12345');
      await tester.enterText(campo('Contraseña nueva'), 'corta');
      await tester.enterText(campo('Repite la contraseña nueva'), 'otra');
      await tester.tap(boton('Guardar contraseña'));
      await tester.pumpAndSettle();
      expect(find.text('Usa al menos 12 caracteres.'), findsOneWidget);
      expect(find.text('Las contraseñas no coinciden.'), findsOneWidget);
      expect(env.adapter.contar('POST /auth/password'), 0);

      await tester.enterText(campo('Contraseña nueva'), 'Temporal-12345');
      await tester.enterText(
          campo('Repite la contraseña nueva'), 'Temporal-12345');
      await tester.tap(boton('Guardar contraseña'));
      await tester.pumpAndSettle();
      expect(find.text('La contraseña nueva debe ser distinta de la temporal.'),
          findsWidgets);

      await tester.enterText(
          campo('Contraseña nueva'), 'una frase muy larga y propia');
      await tester.enterText(
          campo('Repite la contraseña nueva'), 'una frase muy larga y propia');
      await tester.tap(boton('Guardar contraseña'));
      await tester.pumpAndSettle();
      // Al abrir la agenda arranca la sincronización: se busca la última petición de contraseña.
      expect(
          env.adapter.peticiones
              .lastWhere((p) => p.path == '/auth/password')
              .data,
          {
            'actual': 'Temporal-12345',
            'nueva': 'una frase muy larga y propia'
          });
      expect(find.text('Inicio'), findsOneWidget);
    });
  });

  group('configurar MFA y códigos de recuperación', () {
    Future<void> llegarAConfigurar(WidgetTester tester) async {
      env.adapter.rutas['POST /auth/login'] =
          (_) => json(200, {'mfaToken': 'm', 'siguientePaso': 'CONFIGURAR'});
      env.adapter.rutas['POST /auth/mfa/configuracion'] = (_) => json(200, {
            'otpauthUrl': 'otpauth://totp/DentApp:ana?secret=ABCDEFGHIJKLMNOP',
            'qrDataUrl': _pngPixel,
            'secretoBase32': 'ABCDEFGHIJKLMNOP',
          });
      env.adapter.rutas['POST /auth/mfa/activacion'] = (_) => json(200, {
            ...sesionJson(),
            'codigosRecuperacion':
                List.generate(10, (i) => 'AAAA-BBBB-CCCC-000$i'),
          });
      await abrir(tester, env);
      await tester.enterText(campo('Correo'), 'ana@clinica.gt');
      await tester.enterText(campo('Contraseña'), 'x');
      await tester.tap(boton('Iniciar sesión'));
      await tester.pumpAndSettle();
    }

    testWidgets(
        'muestra la clave manual por bloques primero y el QR plegado (UX-1)',
        (tester) async {
      await llegarAConfigurar(tester);
      expect(find.text('Activa la verificación en dos pasos'), findsOneWidget);
      expect(find.text('ABCD EFGH IJKL MNOP'), findsOneWidget);
      expect(find.text('Copiar clave'), findsOneWidget);
      expect(find.text('Tengo otro dispositivo para escanear'), findsOneWidget);
      expect(find.byType(Image), findsNothing); // QR plegado
      await tester.tap(find.text('Tengo otro dispositivo para escanear'));
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsOneWidget);
      expect(env.adapter.contar('POST /auth/mfa/configuracion'),
          1); // una sola vez
    });

    testWidgets(
        'los códigos no se cierran hasta "Los guardé" y entonces entra a la agenda',
        (tester) async {
      await llegarAConfigurar(tester);
      await tester.enterText(campo('Código de 6 dígitos'), '123456');
      await tester.tap(boton('Activar'));
      await tester.pumpAndSettle();

      expect(find.text('Guarda tus códigos de recuperación'), findsOneWidget);
      expect(find.text('AAAA-BBBB-CCCC-0000'), findsOneWidget);
      expect(find.text('AAAA-BBBB-CCCC-0009'), findsOneWidget);
      expect(env.almacen.datos.containsKey('refresh_token'), isFalse);

      // Sin "atrás": PopScope(canPop:false).
      final pop = tester.widget<PopScope>(find.byType(PopScope));
      expect(pop.canPop, isFalse);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Guarda tus códigos de recuperación'), findsOneWidget);

      // "Continuar" bloqueado hasta marcar la casilla.
      expect(tester.widget<FilledButton>(boton('Continuar')).onPressed, isNull);
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      expect(
          tester.widget<FilledButton>(boton('Continuar')).onPressed, isNotNull);
      await tester.tap(boton('Continuar'));
      await tester.pumpAndSettle();
      expect(find.text('Inicio'), findsOneWidget);
      expect(env.almacen.datos['refresh_token'], 'refresh-1');
    });

    testWidgets(
        'accesibilidad: cada código y la casilla tienen semántica propia',
        (tester) async {
      final handle = tester.ensureSemantics();
      await llegarAConfigurar(tester);
      await tester.enterText(campo('Código de 6 dígitos'), '123456');
      await tester.tap(boton('Activar'));
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel(RegExp(r'Código 1: AAAA')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'Código 10: AAAA')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Los guardé en un lugar seguro')),
          findsOneWidget);
      expect(find.bySemanticsLabel('Copiar todos'), findsNothing);
      final encabezado =
          tester.getSemantics(find.text('Guarda tus códigos de recuperación'));
      expect(encabezado.hasFlag(SemanticsFlag.isHeader), isTrue);
      handle.dispose();
    });

    testWidgets('seg-M6: los códigos no se pueden copiar ni seleccionar',
        (tester) async {
      await llegarAConfigurar(tester);
      await tester.enterText(campo('Código de 6 dígitos'), '123456');
      await tester.tap(boton('Activar'));
      await tester.pumpAndSettle();
      expect(find.text('Copiar todos'), findsNothing);
      expect(find.byType(SelectableText), findsNothing);
      expect(find.byIcon(Icons.content_copy), findsNothing);
    });

    testWidgets(
        'seg-M6: el portapapeles se limpia a los 60 s si sigue con la clave',
        (tester) async {
      final portapapeles = _PortapapelesFalso();
      portapapeles.instalar(tester);
      await llegarAConfigurar(tester);
      await tester.tap(find.text('Copiar clave'));
      await tester.pump();
      expect(portapapeles.texto, 'ABCDEFGHIJKLMNOP');
      await tester.pump(const Duration(seconds: 61));
      expect(portapapeles.texto, '');
    });

    testWidgets('seg-M6: no borra el portapapeles si ya tiene otra cosa',
        (tester) async {
      final portapapeles = _PortapapelesFalso();
      portapapeles.instalar(tester);
      await llegarAConfigurar(tester);
      await tester.tap(find.text('Copiar clave'));
      await tester.pump();
      portapapeles.texto = 'otra cosa';
      await tester.pump(const Duration(seconds: 61));
      expect(portapapeles.texto, 'otra cosa');
    });

    testWidgets('seg-M6: al salir de la pantalla se limpia el portapapeles',
        (tester) async {
      final portapapeles = _PortapapelesFalso();
      portapapeles.instalar(tester);
      await llegarAConfigurar(tester);
      await tester.tap(find.text('Copiar clave'));
      await tester.pump();
      await tester.tap(find.text('Volver a iniciar sesión'));
      await tester.pumpAndSettle();
      expect(portapapeles.texto, '');
    });

    testWidgets(
        'seg-B1: bloquea capturas en clave y códigos y las libera al salir',
        (tester) async {
      final llamadas = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('dentapp/pantalla_segura'), (call) async {
        llamadas.add(call.method);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(
              const MethodChannel('dentapp/pantalla_segura'), null));
      await llegarAConfigurar(tester);
      expect(llamadas, ['activar']);
      await tester.enterText(campo('Código de 6 dígitos'), '123456');
      await tester.tap(boton('Activar'));
      await tester.pumpAndSettle();
      expect(llamadas,
          ['activar']); // el paso entre pantallas seguras no deja hueco
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.tap(boton('Continuar'));
      await tester.pumpAndSettle();
      // Entra al inicio, que también es pantalla protegida: sin hueco entre ambas.
      expect(llamadas, ['activar']);
      await tester.tap(find.byTooltip('Agenda'));
      await tester.pumpAndSettle();
      expect(llamadas, ['activar', 'desactivar']);
    });

    testWidgets('M1: si no se puede guardar la sesión, avisa y libera el botón',
        (tester) async {
      await llegarAConfigurar(tester);
      await tester.enterText(campo('Código de 6 dígitos'), '123456');
      await tester.tap(boton('Activar'));
      await tester.pumpAndSettle();
      env.datos
        ..hay = true
        ..falla = true;
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.tap(boton('Continuar'));
      await tester.pumpAndSettle();
      expect(
          find.textContaining('No se pudo guardar tu sesión'), findsOneWidget);
      expect(
          tester.widget<FilledButton>(boton('Continuar')).onPressed, isNotNull);
    });

    testWidgets(
        'código de activación incorrecto muestra la ayuda de fecha y hora',
        (tester) async {
      await llegarAConfigurar(tester);
      env.adapter.rutas['POST /auth/mfa/activacion'] =
          (_) => json(401, errorJson(401, 'CODIGO_INVALIDO'));
      await tester.enterText(campo('Código de 6 dígitos'), '000000');
      await tester.tap(boton('Activar'));
      await tester.pumpAndSettle();
      expect(find.text(Textos.codigoMfa), findsOneWidget);
      expect(
          find.textContaining('fecha y hora de tu teléfono'), findsOneWidget);
    });
  });

  group('sesión guardada al abrir', () {
    testWidgets('sin red abre el inicio con aviso de modo sin conexión (UX-2)',
        (tester) async {
      env.sesionGuardada();
      env.adapter.rutas['POST /auth/refresh'] = (o) => sinRed(o);
      env.adapter.rutas['GET /inicio/resumen'] = (o) => sinRed(o);
      await abrir(tester, env);
      expect(find.byType(InicioPage), findsOneWidget);
      expect(find.textContaining('Sin conexión'), findsOneWidget);
    });

    testWidgets('SESION_INVALIDA lleva a login con el aviso', (tester) async {
      env.sesionGuardada();
      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(401, errorJson(401, 'SESION_INVALIDA'));
      await abrir(tester, env);
      expect(find.text(Textos.avisoLogin(AvisoLogin.sesionExpirada)),
          findsOneWidget);
      expect(env.datos.borrados, 0);
    });

    testWidgets(
        'M5: con el tope vencido no se pinta la agenda mientras se decide',
        (tester) async {
      env.sesionGuardada(hace: const Duration(hours: 49));
      env.adapter.rutas['POST /auth/refresh'] = (_) async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        return json(200, sesionJson(access: 'a2', refresh: 'r2'));
      };
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
          ProviderScope(overrides: env.overrides, child: const DentApp()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      // Mientras se decide: spinner y texto de estado, nada de agenda ni de login.
      expect(find.text('Comprobando la conexión…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(InicioPage), findsNothing);
      expect(find.text('Inicio'), findsNothing);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.byType(InicioPage), findsOneWidget);
    });

    testWidgets(
        'M5: con el tope vigente la agenda se abre sin pantalla de comprobación',
        (tester) async {
      env.sesionGuardada(hace: const Duration(hours: 1));
      env.adapter.rutas['POST /auth/refresh'] = (o) => sinRed(o);
      await abrir(tester, env);
      expect(find.text('Comprobando la conexión…'), findsNothing);
      expect(find.byType(InicioPage), findsOneWidget);
    });

    testWidgets(
        'tope: 49 h sin red muestra login con el aviso; 47 h abre la agenda',
        (tester) async {
      env.sesionGuardada(hace: const Duration(hours: 49));
      env.adapter.rutas['POST /auth/refresh'] = (o) => sinRed(o);
      await abrir(tester, env);
      expect(find.text(Textos.avisoLogin(AvisoLogin.sinRedVencido)),
          findsOneWidget);
      expect(find.textContaining('Han pasado más de 2 días sin conexión'),
          findsOneWidget);
      expect(env.datos.borrados, 0);
    });

    testWidgets('tope: 47 h sin red abre el inicio con aviso', (tester) async {
      env.sesionGuardada(hace: const Duration(hours: 47));
      env.adapter.rutas['POST /auth/refresh'] = (o) => sinRed(o);
      env.adapter.rutas['GET /inicio/resumen'] = (o) => sinRed(o);
      await abrir(tester, env);
      expect(find.byType(InicioPage), findsOneWidget);
      expect(find.textContaining('Sin conexión'), findsOneWidget);
    });

    testWidgets('tope: al volver a primer plano tras >48 h sin red va a login',
        (tester) async {
      env.sesionGuardada(hace: const Duration(hours: 1));
      env.adapter.rutas['POST /auth/refresh'] = (o) => sinRed(o);
      await abrir(tester, env);
      expect(find.byType(InicioPage), findsOneWidget);
      env.ahora = env.ahora.add(const Duration(hours: 49));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.textContaining('Han pasado más de 2 días sin conexión'),
          findsOneWidget);
    });

    testWidgets(
        'I5: al volver a primer plano renueva y quita el aviso sin conexión',
        (tester) async {
      env.sesionGuardada();
      env.adapter.rutas['POST /auth/refresh'] = (o) => sinRed(o);
      env.adapter.rutas['GET /inicio/resumen'] = (o) => sinRed(o);
      await abrir(tester, env);
      expect(find.textContaining('Sin conexión'), findsOneWidget);

      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(200, sesionJson(access: 'a2', refresh: 'r2'));
      env.adapter.rutas['GET /inicio/resumen'] =
          (_) => json(200, resumenJson());
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(env.adapter.contar('POST /auth/refresh'), 2);
      expect(find.textContaining('Sin conexión'), findsNothing);
      expect(find.text('Buenos días, Ana López'), findsOneWidget,
          reason: 'al volver la red el inicio se recarga solo');
    });

    testWidgets('el cambio obligatorio de contraseña ofrece cerrar sesión',
        (tester) async {
      env.almacen.datos['usuario'] =
          '{"id":"u1","nombre":"Ana","correo":"a@b.co","rol":"ASISTENTE","clinicaId":"c1","debeCambiarPassword":true}';
      env.almacen.datos['refresh_token'] = 'r';
      env.almacen.datos['access_token'] = 'a';
      env.almacen.datos['ultima_renovacion'] = env.ahora.toIso8601String();
      env.adapter.rutas['POST /auth/refresh'] = (o) => sinRed(o);
      await abrir(tester, env);
      expect(find.text('Crea tu contraseña'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Cerrar sesión'), findsOneWidget);
    });
  });

  group('cerrar sesión (P9)', () {
    Future<void> irACerrar(WidgetTester tester) async {
      env.sesionGuardada();
      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(200, sesionJson(access: 'a', refresh: 'r'));
      env.adapter.rutas['POST /auth/logout'] = (_) => sinCuerpo(204);
      await abrir(tester, env);
      await tester.tap(find.byTooltip('Mi cuenta'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cerrar sesión'));
      await tester.pumpAndSettle();
    }

    testWidgets('sin pendientes: confirma y cierra', (tester) async {
      await irACerrar(tester);
      expect(find.text('¿Cerrar sesión?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Cerrar sesión'));
      await tester.pumpAndSettle();
      expect(find.text('Cerraste sesión.'), findsOneWidget);
      expect(env.datos.borrados, 1);
    });

    testWidgets(
        'con pendientes: bloquea hasta marcar la casilla y avisa cuántos',
        (tester) async {
      env.sync.pendientes = 3;
      await irACerrar(tester);
      expect(find.text('Tienes cambios sin enviar'), findsOneWidget);
      expect(find.textContaining('Hay 3 cambios'), findsOneWidget);
      final perder =
          find.widgetWithText(TextButton, 'Cerrar sesión y perder los cambios');
      expect(tester.widget<TextButton>(perder).onPressed, isNull);

      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      expect(tester.widget<TextButton>(perder).onPressed, isNotNull);
      await tester.tap(perder);
      await tester.pumpAndSettle();
      expect(env.datos.borrados, 1);
      expect(find.text('Cerraste sesión.'), findsOneWidget);
    });

    testWidgets('"Esperar y sincronizar" envía los cambios y ofrece cerrar',
        (tester) async {
      env.sync.pendientes = 2;
      await irACerrar(tester);
      await tester.tap(find.text('Esperar y sincronizar'));
      await tester.pumpAndSettle();
      expect(env.sync.sincronizaciones, 1);
      expect(find.text('¿Cerrar sesión?'), findsOneWidget);
      expect(env.datos.borrados, 0);
    });

    testWidgets('si no se puede sincronizar, avisa y no cierra',
        (tester) async {
      env.sync
        ..pendientes = 2
        ..sincronizaOk = false;
      await irACerrar(tester);
      await tester.tap(find.text('Esperar y sincronizar'));
      await tester.pumpAndSettle();
      expect(find.textContaining('No se pudieron enviar los cambios'),
          findsOneWidget);
      expect(env.datos.borrados, 0);
    });

    testWidgets(
        'S4: si solo falló el pull y ya no quedan cambios sin enviar, deja cerrar',
        (tester) async {
      env.sync
        ..pendientes = 2
        ..sincronizaOk = false
        ..alSincronizar = () =>
            env.sync.pendientes = 0; // el push sí salió; falló solo la descarga
      await irACerrar(tester);
      await tester.tap(find.text('Esperar y sincronizar'));
      await tester.pumpAndSettle();
      expect(find.textContaining('No se pudieron enviar los cambios'),
          findsNothing);
      expect(find.text('¿Cerrar sesión?'), findsOneWidget);
    });

    testWidgets('cancelar no cierra la sesión', (tester) async {
      await irACerrar(tester);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(env.adapter.contar('POST /auth/logout'), 0);
      expect(find.text('Mi cuenta'), findsWidgets);
    });
  });

  group('cambiar mi contraseña y mis sesiones', () {
    Future<void> irACuenta(WidgetTester tester) async {
      env.sesionGuardada();
      env.adapter.rutas['POST /auth/refresh'] =
          (_) => json(200, sesionJson(access: 'a', refresh: 'r'));
      await abrir(tester, env);
      await tester.tap(find.byTooltip('Mi cuenta'));
      await tester.pumpAndSettle();
    }

    testWidgets(
        'contraseña actual incorrecta: mensaje y, desde el 2.º fallo, aviso de bloqueo',
        (tester) async {
      env.adapter.rutas['POST /auth/password'] =
          (_) => json(401, errorJson(401, 'PASSWORD_ACTUAL_INCORRECTA'));
      await irACuenta(tester);
      await tester.tap(find.text('Cambiar contraseña'));
      await tester.pumpAndSettle();
      Future<void> intentar() async {
        await tester.enterText(campo('Contraseña actual'), 'mala');
        await tester.enterText(
            campo('Contraseña nueva'), 'una frase muy larga y propia');
        await tester.enterText(campo('Repite la contraseña nueva'),
            'una frase muy larga y propia');
        await tester.tap(boton('Guardar contraseña'));
        await tester.pumpAndSettle();
      }

      await intentar();
      expect(find.text('La contraseña actual no es correcta.'), findsOneWidget);
      await intentar();
      expect(find.textContaining('bloquean la cuenta por 15 minutos'),
          findsOneWidget);
      expect(env.adapter.contar('POST /auth/refresh'),
          1); // solo el del arranque, nunca por este 401
    });

    testWidgets('mis sesiones lista y marca la actual', (tester) async {
      env.adapter.rutas['GET /auth/sesiones'] = (_) => json(200, [
            {
              'id': 's1',
              'cliente': 'MOVIL',
              'dispositivoNombre': 'Pixel',
              'ip': '10.0.0.2',
              'creadoEn': '2026-12-01T10:00:00.000Z',
              'ultimaActividadEn': '2026-12-01T10:05:00.000Z',
              'actual': true,
            },
            {
              'id': 's2',
              'cliente': 'WEB',
              'dispositivoNombre': null,
              'ip': null,
              'creadoEn': '2026-12-01T09:00:00.000Z',
              'ultimaActividadEn': null,
              'actual': false,
            },
          ]);
      await irACuenta(tester);
      await tester.tap(find.text('Mis sesiones'));
      await tester.pumpAndSettle();
      expect(find.text('Esta sesión'), findsOneWidget);
      expect(find.text('Dispositivo sin nombre'), findsOneWidget);
      expect(find.text('Cerrar'),
          findsOneWidget); // solo en la que no es la actual
      expect(
          find.text('Cerrar sesión en todos los dispositivos'), findsOneWidget);
    });
  });

  group('redirecciones', () {
    const sin = AuthState(estado: EstadoSesion.sinSesion);
    final ok = AuthState(
        estado: EstadoSesion.autenticada,
        usuario: Usuario.fromJson(usuarioJson()));
    final temporal = AuthState(
        estado: EstadoSesion.autenticada,
        usuario: Usuario.fromJson(usuarioJson(debeCambiar: true)));
    const flujoVacio = MfaFlowState();

    test('sin sesión solo se puede estar en login o en un paso MFA válido', () {
      expect(decidirRedireccion('/agenda', sin, flujoVacio), '/login');
      expect(decidirRedireccion('/cuenta', sin, flujoVacio), '/login');
      expect(decidirRedireccion('/mfa/verificar', sin, flujoVacio), '/login');
      expect(decidirRedireccion('/mfa/codigos', sin, flujoVacio), '/login');
      expect(decidirRedireccion('/login', sin, flujoVacio), isNull);
      expect(
        decidirRedireccion('/mfa/verificar', sin,
            const MfaFlowState(mfaToken: 't', paso: PasoMfa.verificar)),
        isNull,
      );
    });

    test('con contraseña temporal solo se permite el cambio obligatorio', () {
      expect(decidirRedireccion('/agenda', temporal, flujoVacio),
          rutaCambiarPassword);
      expect(decidirRedireccion('/cuenta', temporal, flujoVacio),
          rutaCambiarPassword);
      expect(decidirRedireccion(rutaCambiarPassword, temporal, flujoVacio),
          isNull);
    });

    test('con sesión no se vuelve a login ni a los pasos MFA', () {
      expect(decidirRedireccion('/login', ok, flujoVacio), '/inicio');
      expect(decidirRedireccion('/mfa/codigos', ok, flujoVacio), '/inicio');
      expect(
          decidirRedireccion(rutaCambiarPassword, ok, flujoVacio), '/inicio');
      expect(decidirRedireccion('/agenda', ok, flujoVacio), isNull);
    });

    test('mientras arranca todo va a /cargando', () {
      expect(
          decidirRedireccion('/agenda',
              const AuthState(estado: EstadoSesion.iniciando), flujoVacio),
          '/cargando');
    });
  });
}
