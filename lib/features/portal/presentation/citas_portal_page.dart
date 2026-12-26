import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/time/zona.dart';
import '../../../core/widgets/estado_vista.dart';
import '../../auth/auth_providers.dart' show relojProvider;
import '../../pacientes/presentation/widgets_expediente.dart';
import '../data/portal_datos.dart';
import '../data/portal_providers.dart';
import '../domain/formatos_portal.dart';
import '../domain/modelos.dart';
import 'citas_widgets.dart';
import 'widgets_portal.dart';

/// P7. Mis citas: «Próximas» y «Anteriores», con su estado en texto + icono y el cobro pendiente.
/// Cambiar o cancelar no existe en el portal: texto fijo + «Llamar» (PP-24). Solo en línea.
class CitasPortalPage extends ConsumerWidget {
  const CitasPortalPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enlace = ref.watch(enlaceActivoProvider);
    return PortalPagina(
      titulo: 'Mis citas',
      indice: 1,
      seguro: true,
      cuerpo: enlace == null
          ? const EstadoVista.vacio(
              mensaje: 'Elige primero una clínica en el inicio.')
          : _Citas(enlaceId: enlace.enlaceId),
    );
  }
}

class _Citas extends ConsumerWidget {
  const _Citas({required this.enlaceId});
  final String enlaceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final zona = ref.watch(zonaPortalProvider);
    final ahora = ref.watch(relojProvider)();
    return vistaPortal(
      ref.watch(citasPortalProvider(enlaceId)),
      reintentar: () => ref.invalidate(citasPortalProvider(enlaceId)),
      datos: (citas) {
        final prox = proximas(citas, ahora);
        final ant = anteriores(citas, ahora);
        return DefaultTabController(
          length: 2,
          child: Column(children: [
            const TabBar(
                tabs: [Tab(text: 'Próximas'), Tab(text: 'Anteriores')]),
            Expanded(
              child: TabBarView(children: [
                _Lista(
                    citas: prox,
                    vacio: 'Todavía no tienes citas.',
                    conApartar: true,
                    zona: zona,
                    ahora: ahora,
                    enlaceId: enlaceId),
                _Lista(
                    citas: ant,
                    vacio: 'No tienes citas anteriores.',
                    conApartar: false,
                    zona: zona,
                    ahora: ahora,
                    enlaceId: enlaceId),
              ]),
            ),
          ]),
        );
      },
    );
  }
}

class _Lista extends ConsumerWidget {
  const _Lista({
    required this.citas,
    required this.vacio,
    required this.conApartar,
    required this.zona,
    required this.ahora,
    required this.enlaceId,
  });
  final List<CitaPortal> citas;
  final String vacio;
  final bool conApartar;
  final Zona zona;
  final DateTime ahora;
  final String enlaceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(citasPortalProvider(enlaceId)),
      child: ListView(padding: const EdgeInsets.all(16), children: [
        if (citas.isEmpty) ...[
          EstadoVista.vacio(mensaje: vacio, icono: Icons.event_busy_outlined),
          if (conApartar)
            Center(
                child: BotonOutline('Apartar una cita',
                    alPulsar: () => context.push('/portal/apartar'))),
        ],
        for (final c in citas)
          FilaCita(
            cita: c,
            zona: zona,
            ahora: ahora,
            acciones: [
              if (c.puedeSubirComprobante(ahora))
                BotonOutline(
                    c.comprobante?.rechazado == true
                        ? 'Subir otro comprobante'
                        : 'Subir comprobante',
                    alPulsar: () =>
                        context.push('/portal/citas/${c.id}/comprobante')),
            ],
          ),
        if (citas.isNotEmpty) ...[
          const SizedBox(height: 8),
          const Text('Para cambiar o cancelar, llama a la clínica.'),
          const Align(alignment: Alignment.centerLeft, child: BotonLlamar()),
        ],
      ]),
    );
  }
}
