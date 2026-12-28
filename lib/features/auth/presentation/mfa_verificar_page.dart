import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_error.dart';
import '../domain/textos.dart';
import '../mfa_flow.dart';
import 'mfa_errores.dart';
import 'widgets/auth_widgets.dart';

class MfaVerificarPage extends ConsumerStatefulWidget {
  const MfaVerificarPage({super.key});

  @override
  ConsumerState<MfaVerificarPage> createState() => _MfaVerificarPageState();
}

class _MfaVerificarPageState extends ConsumerState<MfaVerificarPage> {
  final _form = GlobalKey<FormState>();
  final _codigo = TextEditingController();
  final _recuperacion = TextEditingController();
  final _foco = FocusNode();
  bool _modoRecuperacion = false;
  bool _enviando = false;
  String? _error;

  @override
  void dispose() {
    _codigo.dispose();
    _recuperacion.dispose();
    _foco.dispose();
    super.dispose();
  }

  void _cambiarModo() {
    setState(() {
      _modoRecuperacion = !_modoRecuperacion;
      _error = null;
      _codigo.clear();
      _recuperacion.clear();
    });
    _foco.requestFocus();
  }

  Future<void> _verificar() async {
    if (_enviando) return;
    _form.currentState!.validate();
    final invalido = _modoRecuperacion
        ? Validadores.codigoRecuperacion(_recuperacion.text)
        : Validadores.codigo6(_codigo.text);
    if (invalido != null) return _foco.requestFocus();
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final flujo = ref.read(mfaFlowProvider.notifier);
      if (_modoRecuperacion) {
        await flujo.verificar(codigoRecuperacion: _recuperacion.text.trim());
      } else {
        await flujo.verificar(codigo: Validadores.soloDigitos(_codigo.text));
      }
    } on ApiFallo catch (f) {
      if (!mounted) return;
      final texto = manejarFalloMfa(
        ref,
        f,
        textoCodigoInvalido: _modoRecuperacion
            ? Textos.codigoRecuperacion
            : Textos.codigoMfaVerificar,
      );
      if (texto == null) return;
      setState(() {
        _enviando = false;
        _error = texto;
      });
      anunciar(context, texto);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      children: [
        Titulo(_modoRecuperacion
            ? 'Usa un código de recuperación'
            : 'Verifica que eres tú'),
        const SizedBox(height: 8),
        Text(_modoRecuperacion
            ? 'Escribe uno de los códigos de recuperación que guardaste.'
            : 'Abre tu app autenticadora y escribe el código de 6 dígitos de DentApp.'),
        const SizedBox(height: 16),
        Form(
          key: _form,
          child: _modoRecuperacion
              ? TextFormField(
                  controller: _recuperacion,
                  focusNode: _foco,
                  autofocus: true,
                  readOnly: _enviando,
                  autocorrect: false,
                  enableSuggestions: false,
                  textCapitalization: TextCapitalization.characters,
                  maxLength: 40,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  validator: Validadores.codigoRecuperacion,
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) => _verificar(),
                  decoration: InputDecoration(
                    labelText: 'Código de recuperación',
                    helperText:
                        'Ejemplo: 7K2M-9QXD-4PTR-8VWB. Sirve con o sin guiones.',
                    helperMaxLines: 3,
                    errorText: _error,
                    errorMaxLines: 3,
                  ),
                )
              : CampoCodigo6(
                  controller: _codigo,
                  focusNode: _foco,
                  validator: Validadores.codigo6,
                  errorTexto: _error,
                  readOnly: _enviando,
                  onSubmitted: _verificar,
                ),
        ),
        const SizedBox(height: 8),
        BotonEnvio(
            texto: 'Verificar',
            textoEnviando: 'Verificando…',
            enviando: _enviando,
            onPressed: _verificar),
        const SizedBox(height: 8),
        TextButton(
          onPressed: _enviando ? null : _cambiarModo,
          child: Text(_modoRecuperacion
              ? 'Volver al código de 6 dígitos'
              : 'Usar un código de recuperación'),
        ),
        if (_modoRecuperacion)
          const Text(
            'Cada código sirve una sola vez. Después de entrar, pide que te restablezcan la verificación.',
            textAlign: TextAlign.center,
          ),
        TextButton(
          onPressed: _enviando
              ? null
              : () => ref.read(mfaFlowProvider.notifier).volverALogin(),
          child: const Text('Volver a iniciar sesión'),
        ),
      ],
    );
  }
}
