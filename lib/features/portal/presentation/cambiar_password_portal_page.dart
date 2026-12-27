import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_error.dart';
import '../../auth/presentation/widgets/auth_widgets.dart';
import '../data/portal_auth_controller.dart';
import '../data/portal_providers.dart';
import '../domain/errores_portal.dart';
import 'widgets_portal.dart';

/// P3. Cambio de contraseña. [obligatorio] = contraseña temporal de la clínica: es la única pantalla
/// accesible (con «Cerrar sesión»). Si no, es el cambio voluntario desde «Cuenta». Se teclean
/// credenciales: `FLAG_SECURE`. Un 401 `PASSWORD_ACTUAL_INCORRECTA` se muestra en el campo y **no**
/// cierra la sesión ni renueva.
class CambiarPasswordPortalPage extends ConsumerStatefulWidget {
  const CambiarPasswordPortalPage({super.key, required this.obligatorio});
  final bool obligatorio;

  @override
  ConsumerState<CambiarPasswordPortalPage> createState() =>
      _CambiarPasswordPortalPageState();
}

class _CambiarPasswordPortalPageState
    extends ConsumerState<CambiarPasswordPortalPage> with EsperaFormulario {
  final _form = GlobalKey<FormState>();
  final _actual = TextEditingController();
  final _nueva = TextEditingController();
  final _repetir = TextEditingController();
  bool _enviando = false;
  String? _errorActual;
  String? _error;

  @override
  void dispose() {
    cancelarEspera();
    _actual.dispose();
    _nueva.dispose();
    _repetir.dispose();
    super.dispose();
  }

  String? _vNueva(String? v) {
    if (v == null || v.length < 12) return 'Usa al menos 12 caracteres.';
    if (v.length > 128) return 'Máximo 128 caracteres.';
    return null;
  }

  Future<void> _cambiar() async {
    if (_enviando || enEspera) return;
    setState(() {
      _errorActual = null;
      _error = null;
    });
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() => _enviando = true);
    try {
      await ref
          .read(portalApiProvider)
          .cambiarPassword(_actual.text, _nueva.text);
    } on ApiFallo catch (f) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        if (f.tipo == FalloTipo.passwordActualIncorrecta) {
          _errorActual = widget.obligatorio
              ? 'La contraseña temporal no es correcta.'
              : mensajePortal(f, lectura: false);
        } else {
          _error = mensajePortal(f, lectura: false);
        }
      });
      if (es429(f)) iniciarEspera(esperaDe(f));
      anunciar(context, _errorActual ?? _error ?? '');
      return;
    }
    await ref.read(portalAuthControllerProvider.notifier).contrasenaCambiada();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        duration: Duration(seconds: 5),
        content: Text('Contraseña cambiada. Se cerraron tus otras sesiones.')));
    // Obligatorio: el router lleva al inicio al bajar la bandera.
    if (!widget.obligatorio) {
      context.pop();
    }
  }

  Future<void> _cerrarSesion() async {
    await ref.read(portalAuthControllerProvider.notifier).cerrarSesion();
  }

  @override
  Widget build(BuildContext context) {
    final obligatorio = widget.obligatorio;
    return PantallaProtegida(
      child: AuthScaffold(
        appBar: obligatorio
            ? null
            : AppBar(title: const Text('Cambiar contraseña')),
        children: [
          const Titulo('Cambiar contraseña'),
          const SizedBox(height: 8),
          if (obligatorio)
            const Text(
                'Tu clínica te dio una contraseña temporal. Crea una nueva para continuar.'),
          const SizedBox(height: 16),
          if (_error != null) ...[
            BannerMensaje(_error!, tipo: TipoBanner.error),
            const SizedBox(height: 16)
          ],
          Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CampoPassword(
                  controller: _actual,
                  etiqueta:
                      obligatorio ? 'Contraseña temporal' : 'Contraseña actual',
                  readOnly: _enviando,
                  // La temporal solo se escribe: sin autocompletar ni gestor.
                  autofillHints: const [],
                  validator: (v) => (v == null || v.isEmpty)
                      ? 'Escribe tu contraseña actual.'
                      : _errorActual,
                ),
                const SizedBox(height: 16),
                CampoPassword(
                  controller: _nueva,
                  etiqueta: 'Nueva contraseña',
                  readOnly: _enviando,
                  autofillHints: const [AutofillHints.newPassword],
                  ayuda: 'Usa una frase larga que solo tú conozcas.',
                  validator: _vNueva,
                ),
                const SizedBox(height: 16),
                CampoPassword(
                  controller: _repetir,
                  etiqueta: 'Repetir nueva contraseña',
                  readOnly: _enviando,
                  autofillHints: const [AutofillHints.newPassword],
                  textInputAction: TextInputAction.done,
                  onSubmitted: _cambiar,
                  validator: (v) =>
                      v == _nueva.text ? null : 'Las contraseñas no coinciden.',
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          BotonEnvio(
            texto: 'Cambiar contraseña',
            textoEnviando:
                enEspera ? textoEspera('Cambiar contraseña') : 'Guardando…',
            enviando: _enviando || enEspera,
            onPressed: _cambiar,
          ),
          if (obligatorio)
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: _enviando ? null : _cerrarSesion,
              child: const Text('Cerrar sesión'),
            ),
        ],
      ),
    );
  }
}
