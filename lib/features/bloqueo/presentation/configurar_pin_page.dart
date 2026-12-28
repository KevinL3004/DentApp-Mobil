import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/widgets/auth_widgets.dart';
import '../bloqueo_controller.dart';
import '../bloqueo_providers.dart';
import '../pin_store.dart';

/// Primer inicio de sesión en el teléfono: PIN obligatorio de 6 números; biometría opcional.
class ConfigurarPinPage extends ConsumerStatefulWidget {
  const ConfigurarPinPage({super.key});

  @override
  ConsumerState<ConfigurarPinPage> createState() => _ConfigurarPinPageState();
}

class _ConfigurarPinPageState extends ConsumerState<ConfigurarPinPage> {
  final _pin = TextEditingController();
  final _repetir = TextEditingController();
  String? _error;
  bool _biometria = false;
  bool _hayBiometria = false;
  bool _guardando = false;

  @override
  void initState() {
    super.initState();
    ref.read(biometriaProvider).disponible().then((v) {
      if (mounted) setState(() => _hayBiometria = v);
    });
  }

  @override
  void dispose() {
    _pin.dispose();
    _repetir.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    final error = PinStore.validar(_pin.text) ??
        (_pin.text != _repetir.text ? 'Los PIN no coinciden.' : null);
    if (error != null) {
      setState(() => _error = error);
      anunciar(context, error);
      return;
    }
    setState(() {
      _error = null;
      _guardando = true;
    });
    try {
      final r = await ref
          .read(bloqueoControllerProvider.notifier)
          .configurar(_pin.text, usarBiometria: _biometria && _hayBiometria);
      if (r.biometriaPedida && !r.biometriaActivada) {
        // Se queda solo con el PIN; se explica en vez de fingir que quedó activa.
        if (mounted) {
          anunciar(context,
              'No se activó la huella o el rostro: no se pudo verificar. Puedes usar tu PIN.');
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _guardando = false;
          _error = 'No pudimos guardar el PIN. Inténtalo de nuevo.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final formato = [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(6)
    ];
    return AuthScaffold(
      children: [
        Text('Crea tu PIN',
            style: Theme.of(context).textTheme.headlineSmall,
            textAlign: TextAlign.center),
        const SizedBox(height: 8),
        const Text(
          'Lo pediremos al abrir la app y después de unos minutos en segundo plano. '
          'Sin PIN no se puede entrar a los datos de los pacientes.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _pin,
          obscureText: true,
          keyboardType: TextInputType.number,
          inputFormatters: formato,
          enableSuggestions: false,
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'PIN de 6 números'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _repetir,
          obscureText: true,
          keyboardType: TextInputType.number,
          inputFormatters: formato,
          enableSuggestions: false,
          autocorrect: false,
          decoration:
              InputDecoration(labelText: 'Repite el PIN', errorText: _error),
        ),
        if (_hayBiometria)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Usar también huella o rostro'),
            subtitle: const Text('El PIN sigue siendo tu respaldo.'),
            value: _biometria,
            onChanged: (v) => setState(() => _biometria = v),
          ),
        const SizedBox(height: 16),
        FilledButton(
            style:
                FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _guardando ? null : _guardar,
            child: Text(_guardando ? 'Guardando…' : 'Guardar PIN')),
      ],
    );
  }
}
