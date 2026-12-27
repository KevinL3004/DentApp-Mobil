import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/estado_vista.dart';
import '../../agenda/domain/formato.dart';
import '../../pacientes/presentation/widgets_expediente.dart';
import '../../pagos/domain/estado_cuenta.dart' show etiquetaSaldo;
import '../../plan_tratamiento/domain/plan.dart';
import '../data/portal_datos.dart';
import '../data/portal_providers.dart';
import '../domain/modelos.dart';
import 'widgets_portal.dart';

/// P10. Plan de tratamiento (solo lectura): lista y detalle, sin motivos de precio ni notas internas.
/// `FLAG_SECURE` en ambas. El PDF del plan **no** se ofrece: el backend no tiene la ruta
/// `/portal/enlaces/:e/planes/:p/pdf` (manda el código; ver CLAUDE.md).
class PlanesPortalPage extends ConsumerWidget {
  const PlanesPortalPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enlace = ref.watch(enlaceActivoProvider);
    return PortalPagina(
      titulo: 'Plan de tratamiento',
      seguro: true,
      conAvisos: false,
      cuerpo: enlace == null
          ? const EstadoVista.vacio(
              mensaje: 'Elige primero una clínica en el inicio.')
          : vistaPortal(
              ref.watch(planesPortalProvider(enlace.enlaceId)),
              reintentar: () =>
                  ref.invalidate(planesPortalProvider(enlace.enlaceId)),
              datos: (planes) => planes.isEmpty
                  ? const EstadoVista.vacio(
                      mensaje: 'Tu doctor aún no ha preparado un plan.',
                      icono: Icons.medical_services_outlined)
                  : ListView(padding: const EdgeInsets.all(16), children: [
                      for (final p in planes)
                        TarjetaPlana(
                          onTap: () => context.push('/portal/plan/${p.id}'),
                          etiqueta:
                              'Plan ${etiquetaEstadoPlan(p.estado)}, ${p.lineas.length} tratamientos',
                          child: ExcludeSemantics(
                            child: Row(children: [
                              Expanded(
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                    Text(etiquetaEstadoPlan(p.estado),
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium),
                                    Text('Doctor(a): ${p.doctorNombre}'),
                                    Text(
                                        '${p.lineas.length} ${p.lineas.length == 1 ? 'tratamiento' : 'tratamientos'} · ${quetzales(p.totales.total)}'),
                                  ])),
                              const Icon(Icons.chevron_right),
                            ]),
                          ),
                        ),
                    ]),
            ),
    );
  }
}

class PlanDetallePortalPage extends ConsumerWidget {
  const PlanDetallePortalPage({super.key, required this.planId});
  final String planId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enlace = ref.watch(enlaceActivoProvider);
    final c = context.dc;
    return PortalPagina(
      titulo: 'Plan de tratamiento',
      seguro: true,
      conAvisos: false,
      cuerpo: enlace == null
          ? const EstadoVista.vacio(
              mensaje: 'Elige primero una clínica en el inicio.')
          : vistaPortal(
              ref.watch(planesPortalProvider(enlace.enlaceId)),
              reintentar: () =>
                  ref.invalidate(planesPortalProvider(enlace.enlaceId)),
              datos: (planes) {
                PlanPortal? plan;
                for (final p in planes) {
                  if (p.id == planId) plan = p;
                }
                if (plan == null) {
                  return const EstadoVista.error(
                      mensaje:
                          'No encontramos esta información. Puede que ya no esté disponible.');
                }
                final t = plan.totales;
                return ListView(padding: const EdgeInsets.all(16), children: [
                  Text(etiquetaEstadoPlan(plan.estado),
                      style: Theme.of(context).textTheme.headlineSmall),
                  Text('Doctor(a): ${plan.doctorNombre}'),
                  const SizedBox(height: 12),
                  const TituloSeccion('Tratamientos'),
                  for (final l in plan.lineas)
                    TarjetaPlana(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(l.nombre,
                                style: Theme.of(context).textTheme.titleMedium),
                            if (l.piezas.isNotEmpty)
                              Text('Piezas: ${l.piezas.join(', ')}'),
                            Text(switch (l.estado) {
                              EstadoLinea.realizada => 'Realizado',
                              EstadoLinea.pendiente => 'Pendiente',
                              _ => 'Sin definir',
                            }),
                            Text(
                                l.descuento > 0
                                    ? '${quetzales(l.montoCobrar)} (precio ${quetzales(l.precio)}, descuento ${quetzales(l.descuento)})'
                                    : quetzales(l.montoCobrar),
                                style: const TextStyle(fontFeatures: [
                                  FontFeature.tabularFigures()
                                ])),
                          ]),
                    ),
                  const TituloSeccion('Totales'),
                  TarjetaPlana(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text('Total del plan: ${quetzales(t.total)}'),
                        Text('Ya realizado: ${quetzales(t.realizado)}'),
                        Text(
                            'Falta por realizar: ${quetzales(t.pendientePorRealizar)}'),
                        Text('Pagado: ${quetzales(t.pagado)}'),
                        Text(etiquetaSaldo(t.saldo, quetzales),
                            style: TextStyle(
                                fontWeight: FontWeight.w600, color: c.text)),
                      ])),
                ]);
              },
            ),
    );
  }
}
