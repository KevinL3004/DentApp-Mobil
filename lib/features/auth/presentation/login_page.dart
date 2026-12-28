import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_error.dart';
import '../auth_controller.dart';
import '../domain/modelos.dart';
import '../domain/textos.dart';
import '../domain/tipo_sesion.dart';
import '../mfa_flow.dart';
import 'widgets/auth_widgets.dart';
import 'widgets/selector_tipo_sesion.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _correo;
  final _password = TextEditingController();
  final _correoFoco = FocusNode();
  final _passwordFoco = FocusNode();
  bool _enviando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _correo = TextEditingController(text: ref.read(mfaFlowProvider).correo);
  }

  @override
  void dispose() {
    _correo.dispose();
    _password.dispose();
    _correoFoco.dispose();
    _passwordFoco.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    if (_enviando) return;
    final errCorreo = Validadores.correo(_correo.text);
    final errPass = Validadores.passwordLogin(_password.text);
    _form.currentState!.validate();
    if (errCorreo != null) return _correoFoco.requestFocus();
    if (errPass != null) return _passwordFoco.requestFocus();

    ref.read(avisoLoginProvider.notifier).state = null;
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      await ref
          .read(mfaFlowProvider.notifier)
          .iniciarSesion(_correo.text, _password.text);
      if (!mounted) return;
      final paso = ref.read(mfaFlowProvider).paso;
      context.go(
          paso == PasoMfa.configurar ? '/mfa/configurar' : '/mfa/verificar');
    } on ApiFallo catch (f) {
      if (!mounted) return;
      final texto = f.tipo == FalloTipo.credencialesInvalidas
          ? Textos.credenciales
          : Textos.fallo(f.tipo, login: true);
      setState(() {
        _enviando = false;
        _error = texto;
        _password.clear(); // se conserva el correo
      });
      anunciar(context, texto);
    }
  }

  @override
  Widget build(BuildContext context) {
    final aviso = ref.watch(avisoLoginProvider);
    return AuthScaffold(
      children: [
        const SelectorTipoSesion(actual: TipoSesion.personal),
        const SizedBox(height: 16),
        const Titulo('Iniciar sesión'),
        const SizedBox(height: 16),
        if (aviso != null) ...[
          BannerMensaje(Textos.avisoLogin(aviso)),
          const SizedBox(height: 16)
        ],
        if (_error != null) ...[
          BannerMensaje(_error!, tipo: TipoBanner.error),
          const SizedBox(height: 16)
        ],
        AutofillGroup(
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _correo,
                  focusNode: _correoFoco,
                  readOnly: _enviando,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.username],
                  textInputAction: TextInputAction.next,
                  autocorrect: false,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  validator: Validadores.correo,
                  onFieldSubmitted: (_) => _passwordFoco.requestFocus(),
                  decoration: const InputDecoration(labelText: 'Correo'),
                ),
                const SizedBox(height: 16),
                CampoPassword(
                  controller: _password,
                  focusNode: _passwordFoco,
                  etiqueta: 'Contraseña',
                  readOnly: _enviando,
                  validator: Validadores.passwordLogin,
                  textInputAction: TextInputAction.done,
                  onSubmitted: _enviar,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        BotonEnvio(
            texto: 'Iniciar sesión',
            textoEnviando: 'Entrando…',
            enviando: _enviando,
            onPressed: _enviar),
        const SizedBox(height: 16),
        const Text(
          '¿No puedes entrar? Habla con el doctor o la encargada de tu clínica.',
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}
