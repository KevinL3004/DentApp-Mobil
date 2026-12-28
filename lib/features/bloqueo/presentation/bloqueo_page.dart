import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../auth/presentation/widgets/auth_widgets.dart';
import '../../auth/auth_providers.dart' show relojProvider;
import '../bloqueo_controller.dart';

/// Pantalla de desbloqueo (§14.1-2): biometría opcional y PIN de respaldo.
class DesbloqueoPage extends ConsumerStatefulWidget {
  const DesbloqueoPage({super.key});

  @override
  ConsumerState<DesbloqueoPage> createState() => _DesbloqueoPageState();
}

class _DesbloqueoPageState extends ConsumerState<DesbloqueoPage> {
  final _pin = TextEditingController();
  Timer? _tic;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (ref.read(bloqueoControllerProvider).biometria) {
        unawaited(ref
            .read(bloqueoControllerProvider.notifier)
            .desbloquearConBiometria());
      }
    });
    _tic = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tic?.cancel();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    final texto = _pin.text;
    if (texto.length != 6) return;
    _pin.clear();
    await ref.read(bloqueoControllerProvider.notifier).desbloquearConPin(texto);
    if (!mounted) return;
    final s = ref.read(bloqueoControllerProvider);
    if (s.mensaje != null) anunciar(context, s.mensaje!);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(bloqueoControllerProvider);
    final espera = s.esperaHasta == null
        ? Duration.zero
        : s.esperaHasta!.difference(ref.read(relojProvider)());
    final enEspera = espera > Duration.zero;
    return AuthScaffold(
      children: [
        Text('Desbloquea DentApp',
            style: Theme.of(context).textTheme.headlineSmall,
            textAlign: TextAlign.center),
        const SizedBox(height: 8),
        const Text('Escribe tu PIN de 6 números.', textAlign: TextAlign.center),
        const SizedBox(height: 16),
        TextField(
          controller: _pin,
          enabled: !enEspera,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(6)
          ],
          enableSuggestions: false,
          autocorrect: false,
          textAlign: TextAlign.center,
          decoration: const InputDecoration(labelText: 'PIN'),
          onChanged: (v) {
            if (v.length == 6) unawaited(_enviar());
          },
        ),
        if (s.mensaje != null && !enEspera)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(s.mensaje!,
                  style: TextStyle(color: context.dc.warning),
                  textAlign: TextAlign.center),
            ),
          ),
        if (enEspera)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                  'Demasiados intentos. Espera ${espera.inSeconds + 1} s para volver a intentar.',
                  style: TextStyle(color: context.dc.warning),
                  textAlign: TextAlign.center),
            ),
          ),
        const SizedBox(height: 16),
        if (s.biometria)
          OutlinedButton.icon(
            icon: const Icon(Icons.fingerprint),
            label: const Text('Usar huella o rostro'),
            onPressed: () => ref
                .read(bloqueoControllerProvider.notifier)
                .desbloquearConBiometria(),
          ),
        TextButton(
          onPressed: () =>
              ref.read(bloqueoControllerProvider.notifier).olvideMiPin(),
          child: const Text('Olvidé mi PIN'),
        ),
      ],
    );
  }
}
