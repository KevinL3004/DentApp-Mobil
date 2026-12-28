import 'dart:typed_data';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_error.dart';
import '../../../core/platform/pantalla_segura.dart';
import '../../../core/platform/portapapeles_temporal.dart';
import '../domain/modelos.dart';
import '../domain/textos.dart';
import '../mfa_flow.dart';
import 'mfa_errores.dart';
import 'widgets/auth_widgets.dart';

/// Agrupa la clave en bloques de 4 para leerla y teclearla (`ABCD EFGH …`).
String clavePorBloques(String clave) {
  final limpia = clave.replaceAll(RegExp(r'\s'), '');
  return [
    for (var i = 0; i < limpia.length; i += 4)
      limpia.substring(i, (i + 4).clamp(0, limpia.length))
  ].join(' ');
}

Uint8List? _bytesDeDataUrl(String dataUrl) {
  final i = dataUrl.indexOf(',');
  if (i < 0) return null;
  try {
    return base64Decode(dataUrl.substring(i + 1));
  } catch (_) {
    return null;
  }
}

class MfaConfigurarPage extends ConsumerStatefulWidget {
  const MfaConfigurarPage({super.key});

  @override
  ConsumerState<MfaConfigurarPage> createState() => _MfaConfigurarPageState();
}

class _MfaConfigurarPageState extends ConsumerState<MfaConfigurarPage> {
  final _form = GlobalKey<FormState>();
  final _codigo = TextEditingController();
  final _codigoFoco = FocusNode();
  final _portapapeles = PortapapelesTemporal();

  ConfiguracionMfa? _config; // solo en memoria; se descarta al salir
  String? _errorCarga;
  String? _errorCodigo;
  bool _cargando = true;
  bool _enviando = false;

  @override
  void initState() {
    super.initState();
    PantallaSegura.activar(); // sin capturas mientras se ve la clave
    _cargar();
  }

  @override
  void dispose() {
    _config = null;
    _portapapeles.limpiar(); // no deja la clave en el portapapeles al salir
    PantallaSegura.desactivar();
    _codigo.dispose();
    _codigoFoco.dispose();
    super.dispose();
  }

  /// `POST /auth/mfa/configuracion` se llama una sola vez al abrir.
  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _errorCarga = null;
    });
    try {
      final c = await ref.read(mfaFlowProvider.notifier).cargarConfiguracion();
      if (!mounted) return;
      setState(() {
        _config = c;
        _cargando = false;
      });
    } on ApiFallo catch (f) {
      if (!mounted) return;
      final texto =
          manejarFalloMfa(ref, f, textoCodigoInvalido: Textos.generico);
      if (texto == null) return;
      setState(() {
        _cargando = false;
        _errorCarga = texto;
      });
    }
  }

  Future<void> _copiarClave() async {
    await _portapapeles.copiar(_config!.secretoBase32);
    if (!mounted) return;
    anunciar(context, 'Clave copiada');
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
          content:
              Text('Clave copiada. Se borrará del portapapeles en 1 minuto.')),
    );
  }

  Future<void> _activar() async {
    if (_enviando) return;
    _form.currentState!.validate();
    if (Validadores.codigo6(_codigo.text) != null) {
      return _codigoFoco.requestFocus();
    }
    setState(() {
      _enviando = true;
      _errorCodigo = null;
    });
    try {
      await ref
          .read(mfaFlowProvider.notifier)
          .activar(Validadores.soloDigitos(_codigo.text));
      if (!mounted) return;
      context.go('/mfa/codigos');
    } on ApiFallo catch (f) {
      if (!mounted) return;
      final texto =
          manejarFalloMfa(ref, f, textoCodigoInvalido: Textos.codigoMfa);
      if (texto == null) return;
      setState(() {
        _enviando = false;
        _errorCodigo = texto;
      });
      anunciar(context, texto);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      children: [
        const Titulo('Activa la verificación en dos pasos'),
        const SizedBox(height: 8),
        const Text(
          'Es un segundo candado (MFA) para proteger los datos de tus pacientes. Cada vez que entres, '
          'además de tu contraseña, escribirás un código de 6 dígitos que cambia cada 30 segundos.',
        ),
        const SizedBox(height: 16),
        if (_cargando)
          Semantics(
            liveRegion: true,
            label: 'Preparando tu clave…',
            child: const Column(children: [
              LinearProgressIndicator(),
              SizedBox(height: 8),
              Text('Preparando tu clave…')
            ]),
          )
        else if (_errorCarga != null) ...[
          BannerMensaje(_errorCarga!, tipo: TipoBanner.error),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: _cargar, child: const Text('Reintentar')),
        ] else
          ..._pasos(context),
        const SizedBox(height: 16),
        TextButton(
          onPressed: () => ref.read(mfaFlowProvider.notifier).volverALogin(),
          child: const Text('Volver a iniciar sesión'),
        ),
      ],
    );
  }

  List<Widget> _pasos(BuildContext context) {
    final c = _config!;
    final qr = _bytesDeDataUrl(c.qrDataUrl);
    final estiloPaso = Theme.of(context).textTheme.titleMedium;
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('1. Instala una app autenticadora', style: estiloPaso),
            const SizedBox(height: 8),
            const Text(
              'Google Authenticator o Microsoft Authenticator (gratis en Play Store y App Store). '
              'Si ya tienes una, pasa al paso 2.',
            ),
          ]),
        ),
      ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('2. Agrega DentApp a la app', style: estiloPaso),
            const SizedBox(height: 8),
            const Text(
              'Copia la clave, abre tu app autenticadora, elige "Agregar cuenta" y luego '
              '"Ingresar clave de configuración". Como nombre pon tu correo, pega la clave y deja el tipo '
              '"Basado en tiempo".',
            ),
            const SizedBox(height: 12),
            Semantics(
              label: 'Clave de configuración',
              child: Text(
                clavePorBloques(c.secretoBase32),
                style: const TextStyle(fontFamily: 'monospace', fontSize: 18),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _copiarClave,
              icon: const Icon(Icons.content_copy),
              label: const Text('Copiar clave'),
            ),
            if (qr != null)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('Tengo otro dispositivo para escanear'),
                children: [
                  // El QR es decorativo: la clave en texto es la alternativa accesible.
                  ExcludeSemantics(
                    child: Container(
                      color: Colors.white,
                      padding: const EdgeInsets.all(12),
                      child: Image.memory(qr,
                          width: 176, height: 176, gaplessPlayback: true),
                    ),
                  ),
                ],
              ),
          ]),
        ),
      ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _form,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('3. Escribe el código de 6 dígitos', style: estiloPaso),
                  const SizedBox(height: 8),
                  const Text('Es el que muestra la app ahora.'),
                  const SizedBox(height: 12),
                  CampoCodigo6(
                    controller: _codigo,
                    focusNode: _codigoFoco,
                    validator: Validadores.codigo6,
                    errorTexto: _errorCodigo,
                    readOnly: _enviando,
                    onSubmitted: _activar,
                  ),
                  const SizedBox(height: 8),
                  if (_errorCodigo != null)
                    const Text(
                      'Si sigue fallando, revisa que la fecha y hora de tu teléfono estén en automático.',
                    ),
                  const SizedBox(height: 8),
                  BotonEnvio(
                      texto: 'Activar',
                      textoEnviando: 'Verificando…',
                      enviando: _enviando,
                      onPressed: _activar),
                ]),
          ),
        ),
      ),
    ];
  }
}
