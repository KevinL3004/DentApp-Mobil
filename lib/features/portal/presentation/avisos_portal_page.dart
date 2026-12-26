import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/estado_vista.dart';
import '../data/notificaciones_portal.dart';
import '../data/portal_providers.dart';
import '../domain/formatos_portal.dart';
import '../domain/modelos.dart';
import 'widgets_portal.dart';

/// P12. Avisos del portal (campana). Texto fijo por tipo, sin datos clínicos ni motivos. Al abrir la
/// lista se marcan como leídas. Sin push: solo dentro de la app. Los endpoints son del bloque B5.
class AvisosPortalPage extends ConsumerStatefulWidget {
  const AvisosPortalPage({super.key});

  @override
  ConsumerState<AvisosPortalPage> createState() => _AvisosPortalPageState();
}

class _AvisosPortalPageState extends ConsumerState<AvisosPortalPage> {
  bool _marcadas = false;

  void _marcar(List<NotificacionPortal> lista) {
    if (_marcadas) return;
    _marcadas = true;
    final ids = [
      for (final n in lista)
        if (!n.leida) n.id
    ];
    if (ids.isEmpty) return;
    // Un fallo al marcar es silencioso: se volverán a mostrar como nuevas.
    ref
        .read(notificacionesPortalProvider)
        .marcarLeidas(ids)
        .then((_) => ref.invalidate(avisosPortalProvider))
        .catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final zona = ref.watch(zonaPortalProvider);
    return PortalPagina(
      titulo: 'Avisos',
      conAvisos: false,
      cuerpo: vistaPortal(
        ref.watch(avisosPortalProvider),
        reintentar: () => ref.invalidate(avisosPortalProvider),
        datos: (lista) {
          if (lista.isEmpty) {
            return const EstadoVista.vacio(
                mensaje: 'No tienes avisos.',
                icono: Icons.notifications_none_outlined);
          }
          // Se marcan tras mostrar la lista, para que los «nuevos» se vean esta vez.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _marcar(lista);
          });
          return ListView(padding: const EdgeInsets.all(16), children: [
            for (final n in lista)
              TarjetaPlana(
                etiqueta:
                    '${n.leida ? '' : 'Nuevo. '}${textoNotificacion(n.tipo)} ${fechaDe(zona, n.creadoEn)}',
                child: ExcludeSemantics(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          if (!n.leida) ...[
                            Icon(Icons.fiber_manual_record,
                                size: 12, color: context.dc.primary),
                            const SizedBox(width: 6),
                            const Text('Nuevo',
                                style: TextStyle(fontWeight: FontWeight.w600)),
                            const SizedBox(width: 8),
                          ],
                          Text(fechaDe(zona, n.creadoEn),
                              style: TextStyle(color: context.dc.textMuted)),
                        ]),
                        Text(textoNotificacion(n.tipo)),
                        if (n.tipo == 'NUEVO_INICIO_SESION')
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 48),
                                  foregroundColor: context.dc.error,
                                  side: BorderSide(color: context.dc.error)),
                              onPressed: () =>
                                  context.push('/portal/mi-cuenta/password'),
                              child: const Text(
                                  '¿No fuiste tú? Cerrar otras sesiones y cambiar contraseña'),
                            ),
                          ),
                      ]),
                ),
              ),
          ]);
        },
      ),
    );
  }
}
