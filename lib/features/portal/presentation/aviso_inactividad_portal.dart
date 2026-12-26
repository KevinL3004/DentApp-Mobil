import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/inactividad_portal.dart';
import '../data/portal_auth_controller.dart';

/// Aviso a los 28 min sin uso (mismo texto que la web). Se pinta sobre toda la app, sin `Navigator`,
/// con barrera que bloquea lo de abajo: «Seguir» reinicia el conteo y «Cerrar sesión» sale ya.
class AvisoInactividadPortal extends ConsumerWidget {
  const AvisoInactividadPortal({super.key});

  static String _mmss(int s) =>
      '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  /// Solo cambia a 60 s y a 10 s: el lector de pantalla anuncia dos veces, no cada segundo.
  static String _anuncio(int s) {
    if (s <= 10) return 'Quedan menos de 10 segundos para cerrar la sesión.';
    if (s <= 60) return 'Queda menos de un minuto para cerrar la sesión.';
    return '';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final segundos =
        ref.watch(inactividadPortalProvider.select((e) => e.segundos));
    return Positioned.fill(
        child: Stack(children: [
      const ModalBarrier(dismissible: false, color: Colors.black54),
      Center(
        child: Semantics(
          scopesRoute: true,
          explicitChildNodes: true,
          namesRoute: true,
          label: 'Tu sesión va a cerrarse por inactividad',
          child: AlertDialog(
            title: const Text('Tu sesión va a cerrarse por inactividad'),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(
                  '¿Seguir aquí? Por seguridad, cerraremos tu sesión en ${_mmss(segundos)}.'),
              Semantics(
                  liveRegion: true,
                  label: _anuncio(segundos),
                  child: const SizedBox.shrink()),
            ]),
            actions: [
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () => ref
                    .read(portalAuthControllerProvider.notifier)
                    .cerrarSesion(),
                child: const Text('Cerrar sesión'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () =>
                    ref.read(inactividadPortalProvider.notifier).seguir(),
                child: const Text('Seguir'),
              ),
            ],
          ),
        ),
      ),
    ]));
  }
}
