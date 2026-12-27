import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_error.dart';
import '../../auth/domain/tipo_sesion.dart';
import '../../auth/presentation/widgets/auth_widgets.dart';
import '../../auth/presentation/widgets/selector_tipo_sesion.dart';
import '../../legal/presentation/enlaces_legales.dart';
import '../data/portal_auth_controller.dart';
import '../domain/errores_portal.dart';
import 'widgets_portal.dart';

/// P2. Inicio de sesión del paciente (`/portal/entrar`): celular o correo + contraseña.
/// Todo fallo de credenciales dice lo mismo (nunca «cuenta bloqueada»); tras un 429 el botón espera.
class LoginPortalPage extends ConsumerStatefulWidget {
  const LoginPortalPage({super.key});

  @override
  ConsumerState<LoginPortalPage> createState() => _LoginPortalPageState();
}

class _LoginPortalPageState extends ConsumerState<LoginPortalPage>
    with EsperaFormulario {
  final _form = GlobalKey<FormState>();
  final _identificador = TextEditingController();
  final _password = TextEditingController();
  bool _enviando = false;
  bool _ayudaOlvide = false;
  String? _error;

  @override
  void dispose() {
    cancelarEspera();
    _identificador.dispose();
    _password.dispose();
    super.dispose();
  }

  String? _validarId(String? v) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return 'Escribe tu celular o tu correo.';
    if (t.length > 254) return 'Es demasiado largo.';
    return null;
  }

  String? _validarPassword(String? v) {
    if (v == null || v.isEmpty) return 'Escribe tu contraseña.';
    if (v.length > 128) return 'Máximo 128 caracteres.';
    return null;
  }

  Future<void> _entrar() async {
    if (_enviando || enEspera) return;
    if (!(_form.currentState?.validate() ?? false)) return;
    ref.read(avisoPortalProvider.notifier).state = null;
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      await ref
          .read(portalAuthControllerProvider.notifier)
          .iniciarSesion(_identificador.text, _password.text);
      // El router lleva al portal (o al cambio de contraseña temporal) al cambiar la sesión.
    } on ApiFallo catch (f) {
      if (!mounted) return;
      final texto = f.tipo == FalloTipo.almacenamiento
          ? 'No pudimos guardar tu sesión en este teléfono. Inténtalo de nuevo.'
          : mensajePortal(f, lectura: false);
      setState(() {
        _enviando = false;
        _error = texto;
        _password.clear(); // se conserva el identificador
      });
      if (es429(f)) iniciarEspera(esperaDe(f));
      anunciar(context, texto);
    }
  }

  static String _aviso(AvisoPortal a) => switch (a) {
        AvisoPortal.sesionTerminada => textoSesionTerminada,
        AvisoPortal.sesionPorInactividad =>
          'Cerramos tu sesión por inactividad. Entra de nuevo.',
        AvisoPortal.cerroSesion => 'Cerraste sesión.',
        AvisoPortal.cerroSesionSoloAqui =>
          'Cerraste sesión solo en este teléfono, porque no había internet.',
        AvisoPortal.cuentaEliminada => 'Tu cuenta fue eliminada.',
      };

  @override
  Widget build(BuildContext context) {
    final aviso = ref.watch(avisoPortalProvider);
    return AuthScaffold(
      children: [
        const SelectorTipoSesion(actual: TipoSesion.paciente),
        const SizedBox(height: 16),
        const Titulo('Entrar como paciente'),
        const SizedBox(height: 16),
        if (aviso != null) ...[
          BannerMensaje(_aviso(aviso)),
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
                  controller: _identificador,
                  readOnly: _enviando,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.username],
                  textInputAction: TextInputAction.next,
                  autocorrect: false,
                  enableSuggestions: false,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  validator: _validarId,
                  decoration:
                      const InputDecoration(labelText: 'Celular o correo'),
                ),
                const SizedBox(height: 16),
                CampoPassword(
                  controller: _password,
                  etiqueta: 'Contraseña',
                  readOnly: _enviando,
                  validator: _validarPassword,
                  textInputAction: TextInputAction.done,
                  onSubmitted: _entrar,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        BotonEnvio(
          texto: 'Entrar',
          textoEnviando: enEspera ? textoEspera('Entrar') : 'Entrando…',
          enviando: _enviando || enEspera,
          onPressed: _entrar,
        ),
        const SizedBox(height: 8),
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: () => setState(() => _ayudaOlvide = !_ayudaOlvide),
          child: const Text('¿Olvidaste tu contraseña?'),
        ),
        if (_ayudaOlvide)
          const BannerMensaje(
              'Llama o visita a tu clínica. El personal verificará tu identidad y te dará una contraseña temporal.'),
        const SizedBox(height: 8),
        OutlinedButton(
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed: () => context.go('/portal/registro'),
          child: const Text('Crear cuenta'),
        ),
        const SizedBox(height: 8),
        const EnlacesLegales(),
      ],
    );
  }
}
