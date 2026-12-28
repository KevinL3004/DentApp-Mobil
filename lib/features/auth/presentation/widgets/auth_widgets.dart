import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_colors.dart';

/// Anuncia un resultado asíncrono a lectores de pantalla.
void anunciar(BuildContext context, String mensaje) {
  SemanticsService.announce(mensaje, Directionality.of(context));
}

/// Marco de las pantallas de acceso: marca arriba y contenido en columna (spec UI §4).
class AuthScaffold extends StatelessWidget {
  const AuthScaffold({super.key, required this.children, this.appBar});

  final List<Widget> children;
  final PreferredSizeWidget? appBar;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: appBar,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _Marca(),
                  const SizedBox(height: 24),
                  ...children
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Marca extends StatelessWidget {
  const _Marca();

  @override
  Widget build(BuildContext context) {
    final base = TextStyle(fontSize: 28, color: context.dc.text);
    return Semantics(
      label: 'DentApp',
      excludeSemantics: true,
      child: Text.rich(
        TextSpan(children: [
          TextSpan(
              text: 'Dent', style: base.copyWith(fontWeight: FontWeight.w700)),
          TextSpan(
              text: 'App', style: base.copyWith(color: context.dc.primary)),
        ]),
        textAlign: TextAlign.center,
      ),
    );
  }
}

/// Título de pantalla (el `h1` de la spec).
class Titulo extends StatelessWidget {
  const Titulo(this.texto, {super.key});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Text(texto,
          style: Theme.of(context)
              .textTheme
              .headlineSmall
              ?.copyWith(color: context.dc.text)),
    );
  }
}

enum TipoBanner { error, info, exito, aviso }

/// Mensaje con icono + texto (nunca solo color), anunciado como región viva.
class BannerMensaje extends StatelessWidget {
  const BannerMensaje(this.texto, {super.key, this.tipo = TipoBanner.info});

  final String texto;
  final TipoBanner tipo;

  @override
  Widget build(BuildContext context) {
    final (icono, color) = switch (tipo) {
      TipoBanner.error => (Icons.error_outline, context.dc.warning),
      TipoBanner.aviso => (Icons.warning_amber_rounded, context.dc.warning),
      TipoBanner.exito => (Icons.check_circle_outline, context.dc.primary),
      TipoBanner.info => (Icons.info_outline, context.dc.primary),
    };
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          border: Border.all(color: color),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icono, color: color),
            const SizedBox(width: 12),
            Expanded(
                child: Text(texto, style: TextStyle(color: context.dc.text))),
          ],
        ),
      ),
    );
  }
}

/// Campo de contraseña con mostrar/ocultar (oculta por defecto; pegar permitido).
class CampoPassword extends StatefulWidget {
  const CampoPassword({
    super.key,
    required this.controller,
    required this.etiqueta,
    this.validator,
    this.focusNode,
    this.autofillHints = const [AutofillHints.password],
    this.textInputAction = TextInputAction.next,
    this.onSubmitted,
    this.readOnly = false,
    this.ayuda,
  });

  final TextEditingController controller;
  final String etiqueta;
  final String? Function(String?)? validator;
  final FocusNode? focusNode;
  final Iterable<String> autofillHints;
  final TextInputAction textInputAction;
  final VoidCallback? onSubmitted;
  final bool readOnly;
  final String? ayuda;

  @override
  State<CampoPassword> createState() => _CampoPasswordState();
}

class _CampoPasswordState extends State<CampoPassword> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: widget.controller,
      focusNode: widget.focusNode,
      obscureText: !_visible,
      readOnly: widget.readOnly,
      enableSuggestions: false,
      autocorrect: false,
      autofillHints: widget.autofillHints,
      textInputAction: widget.textInputAction,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: widget.validator,
      onFieldSubmitted: (_) => widget.onSubmitted?.call(),
      decoration: InputDecoration(
        labelText: widget.etiqueta,
        helperText: widget.ayuda,
        helperMaxLines: 4,
        errorMaxLines: 3,
        suffixIcon: IconButton(
          tooltip: _visible ? 'Ocultar contraseña' : 'Mostrar contraseña',
          icon: Icon(_visible ? Icons.visibility_off : Icons.visibility),
          onPressed: () => setState(() => _visible = !_visible),
        ),
      ),
    );
  }
}

/// Campo de 6 dígitos (UX-13): un solo campo, sin envío automático.
class CampoCodigo6 extends StatelessWidget {
  const CampoCodigo6({
    super.key,
    required this.controller,
    required this.validator,
    this.focusNode,
    this.errorTexto,
    this.readOnly = false,
    this.onSubmitted,
    this.etiqueta = 'Código de 6 dígitos',
  });

  final TextEditingController controller;
  final String? Function(String?) validator;
  final FocusNode? focusNode;
  final String? errorTexto;
  final bool readOnly;
  final VoidCallback? onSubmitted;
  final String etiqueta;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      focusNode: focusNode,
      readOnly: readOnly,
      keyboardType: TextInputType.number,
      textAlign: TextAlign.center,
      autofillHints: const [AutofillHints.oneTimeCode],
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(6)
      ],
      style: const TextStyle(
          fontFamily: 'monospace', fontSize: 24, letterSpacing: 4),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: validator,
      textInputAction: TextInputAction.done,
      onFieldSubmitted: (_) => onSubmitted?.call(),
      decoration: InputDecoration(
          labelText: etiqueta, errorText: errorTexto, errorMaxLines: 3),
    );
  }
}

/// Botón primario que no se deshabilita por inválido: solo mientras envía.
class BotonEnvio extends StatelessWidget {
  const BotonEnvio({
    super.key,
    required this.texto,
    required this.textoEnviando,
    required this.enviando,
    required this.onPressed,
  });

  final String texto;
  final String textoEnviando;
  final bool enviando;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (enviando)
          Semantics(
            liveRegion: true,
            label: textoEnviando,
            child: const LinearProgressIndicator(),
          ),
        const SizedBox(height: 8),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: enviando ? null : onPressed,
          child: Text(enviando ? textoEnviando : texto),
        ),
      ],
    );
  }
}
