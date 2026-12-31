import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/env.dart';
import '../../../core/network/api_error.dart';
import '../../agenda/presentation/aviso_page.dart' show lanzadorProvider;
import '../auth_controller.dart';
import '../domain/modelos.dart';
import '../domain/textos.dart';
import '../domain/tipo_sesion.dart';
import '../mfa_flow.dart';
import 'widgets/auth_widgets.dart';
import 'widgets/selector_tipo_sesion.dart';

/// Dirección de «¿Olvidaste tu contraseña?» (`null` = no disponible). Se reemplaza en pruebas.
final urlRecuperarPasswordProvider =
    Provider<Uri?>((_) => Env.urlRecuperarPassword(depuracion: kDebugMode));

/// Abre la recuperación de contraseña de la web en el navegador externo (el correo con el enlace
/// lo envía el servidor y el restablecimiento se hace allí). Si el sistema no puede abrirla, muestra
/// la dirección para copiarla.
class EnlaceOlvideContrasena extends ConsumerWidget {
  const EnlaceOlvideContrasena({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final destino = ref.watch(urlRecuperarPasswordProvider);
    return Semantics(
      link: destino != null,
      child: TextButton(
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
        onPressed: destino == null
            ? null
            : () async {
                final mensajes = ScaffoldMessenger.maybeOf(context);
                var abierto = false;
                try {
                  abierto = await ref.read(lanzadorProvider)(destino);
                } catch (e) {
                  debugPrint('No se pudo abrir el enlace: ${e.runtimeType}');
                }
                if (!abierto) {
                  mensajes?.showSnackBar(SnackBar(
                      content: Text(
                          'No pudimos abrir el enlace. Cópialo en tu navegador: $destino')));
                }
              },
        child: Text(destino == null
            ? '¿Olvidaste tu contraseña? (no disponible)'
            : '¿Olvidaste tu contraseña?'),
      ),
    );
  }
}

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
      if (paso == null) {
        return; // dispositivo de confianza: la sesión ya está y el router sale de aquí
      }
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
        const SizedBox(height: 8),
        const EnlaceOlvideContrasena(),
        const SizedBox(height: 8),
        const Text(
          '¿No puedes entrar? Habla con el doctor o la encargada de tu clínica.',
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}
