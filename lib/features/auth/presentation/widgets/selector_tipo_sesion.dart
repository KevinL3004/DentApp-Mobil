import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../domain/tipo_sesion.dart';

/// Selector «Personal / Paciente» de las pantallas de acceso. Cambia de pantalla de login sin
/// iniciar nada: cada tipo tiene sesión, tokens y almacenamiento propios.
class SelectorTipoSesion extends ConsumerWidget {
  const SelectorTipoSesion({super.key, required this.actual});

  /// Tipo al que pertenece la pantalla donde se muestra.
  final TipoSesion actual;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Semantics(
      container: true,
      label: 'Tipo de acceso',
      child: SizedBox(
        width: double.infinity,
        child: SegmentedButton<TipoSesion>(
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(minimumSize: const Size(0, 48)),
          segments: const [
            ButtonSegment(
                value: TipoSesion.personal,
                icon: Icon(Icons.badge_outlined),
                label: Text('Personal')),
            ButtonSegment(
                value: TipoSesion.paciente,
                icon: Icon(Icons.person_outline),
                label: Text('Paciente')),
          ],
          selected: {actual},
          onSelectionChanged: (s) {
            final nuevo = s.first;
            if (nuevo == actual) return;
            ref.read(tipoSesionProvider.notifier).state = nuevo;
            context
                .go(nuevo == TipoSesion.paciente ? '/portal/entrar' : '/login');
          },
        ),
      ),
    );
  }
}
