import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_error.dart';
import '../auth_controller.dart';
import '../auth_providers.dart';
import '../domain/textos.dart';
import 'dialogo_cerrar_sesion.dart';
import 'widgets/auth_widgets.dart';

/// Cambio de contraseña. [obligatorio] = contraseña temporal (única ruta permitida);
/// si no, es el cambio voluntario desde "Mi cuenta".
class CambiarPasswordPage extends ConsumerStatefulWidget {
  const CambiarPasswordPage({super.key, required this.obligatorio});

  final bool obligatorio;

  @override
  ConsumerState<CambiarPasswordPage> createState() =>
      _CambiarPasswordPageState();
}

class _CambiarPasswordPageState extends ConsumerState<CambiarPasswordPage> {
  final _form = GlobalKey<FormState>();
  final _actual = TextEditingController();
  final _nueva = TextEditingController();
  final _repetir = TextEditingController();
  final _focoActual = FocusNode();
  final _focoNueva = FocusNode();
  final _focoRepetir = FocusNode();
  bool _enviando = false;
  String? _errorActual;
  String? _errorGeneral;
  bool _exito = false;
  int _fallosActual = 0;

  @override
  void initState() {
    super.initState();
    _nueva.addListener(() => setState(() {})); // contador de longitud
  }

  @override
  void dispose() {
    for (final c in [_actual, _nueva, _repetir]) {
      c.dispose();
    }
    for (final f in [_focoActual, _focoNueva, _focoRepetir]) {
      f.dispose();
    }
    super.dispose();
  }

  String get _etiquetaActual =>
      widget.obligatorio ? 'Contraseña temporal' : 'Contraseña actual';

  String? _validarActual(String? v) => (v == null || v.isEmpty)
      ? 'Escribe tu ${_etiquetaActual.toLowerCase()}.'
      : null;

  String? _validarNueva(String? v) {
    final base = Validadores.passwordNueva(v);
    if (base != null) return base;
    if (v == _actual.text) {
      return widget.obligatorio
          ? 'La contraseña nueva debe ser distinta de la temporal.'
          : Textos.passwordIgual;
    }
    return null;
  }

  String? _validarRepetir(String? v) =>
      v != _nueva.text ? 'Las contraseñas no coinciden.' : null;

  Future<void> _guardar() async {
    if (_enviando) return;
    _form.currentState!.validate();
    if (_validarActual(_actual.text) != null) return _focoActual.requestFocus();
    if (_validarNueva(_nueva.text) != null) return _focoNueva.requestFocus();
    if (_validarRepetir(_repetir.text) != null) {
      return _focoRepetir.requestFocus();
    }

    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _enviando = true;
      _errorActual = null;
      _errorGeneral = null;
      _exito = false;
    });
    try {
      await ref
          .read(authRepositoryProvider)
          .cambiarPassword(actual: _actual.text, nueva: _nueva.text);
      if (widget.obligatorio) {
        messenger.showSnackBar(
            const SnackBar(content: Text('Contraseña guardada.')));
        await ref.read(authControllerProvider.notifier).contrasenaCambiada();
        return; // el router lleva a la agenda
      }
      if (!mounted) return;
      _actual.clear();
      _nueva.clear();
      _repetir.clear();
      _form.currentState?.reset();
      setState(() {
        _enviando = false;
        _exito = true;
        _fallosActual = 0;
      });
      anunciar(context, 'Contraseña actualizada');
    } on ApiFallo catch (f) {
      if (!mounted) return;
      String? errActual;
      String? errGeneral;
      switch (f.tipo) {
        case FalloTipo.passwordActualIncorrecta:
          _fallosActual++;
          errActual = widget.obligatorio
              ? 'La contraseña temporal no es correcta. Escríbela tal como te la entregaron; distingue mayúsculas.'
              : 'La contraseña actual no es correcta.'
                  '${_fallosActual >= 2 ? ' Varios intentos fallidos bloquean la cuenta por 15 minutos.' : ''}';
        case FalloTipo.passwordIgual:
          errGeneral = widget.obligatorio
              ? 'La contraseña nueva debe ser distinta de la temporal.'
              : Textos.passwordIgual;
        default:
          errGeneral = Textos.fallo(f.tipo);
      }
      setState(() {
        _enviando = false;
        _errorActual = errActual;
        _errorGeneral = errGeneral;
      });
      anunciar(context, errActual ?? errGeneral ?? '');
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _errorGeneral = Textos.generico;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final largo = _nueva.text.length;
    final contenido = AuthScaffold(
      appBar: widget.obligatorio ? null : AppBar(),
      children: [
        Titulo(
            widget.obligatorio ? 'Crea tu contraseña' : 'Cambiar contraseña'),
        const SizedBox(height: 8),
        Text(widget.obligatorio
            ? 'Entraste con una contraseña temporal. Crea una propia para continuar.'
            : 'Al cambiarla, cerraremos tus sesiones en otros dispositivos.'),
        const SizedBox(height: 16),
        if (_exito) ...[
          const BannerMensaje(
              'Contraseña actualizada. Cerramos tus otras sesiones por seguridad.',
              tipo: TipoBanner.exito),
          const SizedBox(height: 16),
        ],
        if (_errorGeneral != null) ...[
          BannerMensaje(_errorGeneral!, tipo: TipoBanner.error),
          const SizedBox(height: 16),
        ],
        AutofillGroup(
          child: Form(
            key: _form,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _campoConError(
                    CampoPassword(
                      controller: _actual,
                      focusNode: _focoActual,
                      etiqueta: _etiquetaActual,
                      readOnly: _enviando,
                      validator: _validarActual,
                      onSubmitted: () => _focoNueva.requestFocus(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  CampoPassword(
                    controller: _nueva,
                    focusNode: _focoNueva,
                    etiqueta: 'Contraseña nueva',
                    readOnly: _enviando,
                    autofillHints: const [AutofillHints.newPassword],
                    validator: _validarNueva,
                    ayuda:
                        'Mínimo 12 caracteres. Una frase larga es mejor: por ejemplo, cuatro palabras que '
                        'solo tú conozcas. No uses tu nombre ni tu correo.',
                    onSubmitted: () => _focoRepetir.requestFocus(),
                  ),
                  Semantics(
                    liveRegion: true,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 4, left: 12),
                      child: Text(largo >= 12
                          ? '$largo caracteres: largo suficiente.'
                          : '$largo de 12 caracteres.'),
                    ),
                  ),
                  const SizedBox(height: 16),
                  CampoPassword(
                    controller: _repetir,
                    focusNode: _focoRepetir,
                    etiqueta: 'Repite la contraseña nueva',
                    readOnly: _enviando,
                    autofillHints: const [AutofillHints.newPassword],
                    validator: _validarRepetir,
                    textInputAction: TextInputAction.done,
                    onSubmitted: _guardar,
                  ),
                ]),
          ),
        ),
        const SizedBox(height: 16),
        BotonEnvio(
          texto: 'Guardar contraseña',
          textoEnviando: 'Guardando…',
          enviando: _enviando,
          onPressed: _guardar,
        ),
        if (widget.obligatorio)
          TextButton(
            onPressed:
                _enviando ? null : () => confirmarYCerrarSesion(context, ref),
            child: const Text('Cerrar sesión'),
          ),
      ],
    );
    return widget.obligatorio
        ? PopScope(canPop: false, child: contenido)
        : contenido;
  }

  /// Muestra el error del servidor sobre el campo "actual".
  Widget _campoConError(Widget campo) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          campo,
          if (_errorActual != null)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.only(top: 6, left: 12),
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.error_outline,
                          size: 18, color: Theme.of(context).colorScheme.error),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(_errorActual!,
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error)),
                      ),
                    ]),
              ),
            ),
        ],
      );
}
