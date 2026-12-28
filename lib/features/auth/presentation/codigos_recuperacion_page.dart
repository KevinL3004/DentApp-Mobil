import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_error.dart';
import '../../../core/platform/pantalla_segura.dart';
import '../mfa_flow.dart';
import 'widgets/auth_widgets.dart';

/// Se muestran una sola vez. No se puede salir (ni con "atrás") hasta marcar "Los guardé".
class CodigosRecuperacionPage extends ConsumerStatefulWidget {
  const CodigosRecuperacionPage({super.key});

  @override
  ConsumerState<CodigosRecuperacionPage> createState() =>
      _CodigosRecuperacionPageState();
}

class _CodigosRecuperacionPageState
    extends ConsumerState<CodigosRecuperacionPage> {
  bool _guardados = false;
  bool _enviando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    PantallaSegura.activar(); // sin capturas mientras se ven los códigos
  }

  @override
  void dispose() {
    PantallaSegura.desactivar();
    super.dispose();
  }

  Future<void> _continuar() async {
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      await ref.read(mfaFlowProvider.notifier).confirmarCodigos();
    } on ApiFallo {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = 'No se pudo guardar tu sesión. Inténtalo de nuevo.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final codigos = ref.watch(
            mfaFlowProvider.select((s) => s.activacion?.codigosRecuperacion)) ??
        const [];
    return PopScope(
      canPop: false,
      child: AuthScaffold(
        children: [
          const Titulo('Guarda tus códigos de recuperación'),
          const SizedBox(height: 16),
          const BannerMensaje(
            'Solo los verás ahora. Si pierdes tu teléfono, cada código te deja entrar una vez. '
            'Anótalos en papel y guárdalos fuera del teléfono, en un lugar seguro. '
            'Por seguridad no se pueden copiar ni capturar. '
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
                        label: 'Código ${i + 1}: ${codigos[i]}',
                        excludeSemantics: true,
                        child: Text(
                          codigos[i],
                          style: const TextStyle(
                              fontFamily: 'monospace', fontSize: 17),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _guardados,
            onChanged: _enviando
                ? null
                : (v) => setState(() => _guardados = v ?? false),
            title: const Text('Los guardé en un lugar seguro'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            BannerMensaje(_error!, tipo: TipoBanner.error),
          ],
          const SizedBox(height: 8),
          FilledButton(
            style:
                FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _guardados && !_enviando ? _continuar : null,
            child: const Text('Continuar'),
          ),
        ],
      ),
    );
  }
}
