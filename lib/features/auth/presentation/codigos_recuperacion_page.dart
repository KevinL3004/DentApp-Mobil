import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../mfa_flow.dart';
import 'widgets/auth_widgets.dart';

/// Se muestran una sola vez. No se puede salir (ni con "atrás") hasta marcar "Los guardé".
class CodigosRecuperacionPage extends ConsumerStatefulWidget {
  const CodigosRecuperacionPage({super.key});

  @override
  ConsumerState<CodigosRecuperacionPage> createState() => _CodigosRecuperacionPageState();
}

class _CodigosRecuperacionPageState extends ConsumerState<CodigosRecuperacionPage> {
  bool _guardados = false;
  bool _enviando = false;

  Future<void> _copiar(List<String> codigos) async {
    try {
      await Clipboard.setData(ClipboardData(text: codigos.join('\n')));
      if (!mounted) return;
      anunciar(context, 'Códigos copiados');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Códigos copiados. Pégalos solo en un lugar seguro.')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo copiar. Anótalos a mano.')),
      );
    }
  }

  Future<void> _continuar() async {
    setState(() => _enviando = true);
    await ref.read(mfaFlowProvider.notifier).confirmarCodigos();
  }

  @override
  Widget build(BuildContext context) {
    final codigos = ref.watch(mfaFlowProvider.select((s) => s.activacion?.codigosRecuperacion)) ?? const [];
    return PopScope(
      canPop: false,
      child: AuthScaffold(
        children: [
          const Titulo('Guarda tus códigos de recuperación'),
          const SizedBox(height: 16),
          const BannerMensaje(
            'Solo los verás ahora. Si pierdes tu teléfono, cada código te deja entrar una vez. '
            'Guárdalos fuera del teléfono, por ejemplo impresos, en un lugar seguro. '
            'Si sales sin guardarlos, tendrás que pedir que te restablezcan la verificación.',
            tipo: TipoBanner.aviso,
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < codigos.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Semantics(
                        label: 'Código ${i + 1}',
                        child: SelectableText(
                          codigos[i],
                          style: const TextStyle(fontFamily: 'monospace', fontSize: 17),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _copiar(codigos),
            icon: const Icon(Icons.content_copy),
            label: const Text('Copiar todos'),
          ),
          const SizedBox(height: 8),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _guardados,
            onChanged: _enviando ? null : (v) => setState(() => _guardados = v ?? false),
            title: const Text('Los guardé en un lugar seguro'),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _guardados && !_enviando ? _continuar : null,
            child: const Text('Continuar'),
          ),
        ],
      ),
    );
  }
}
