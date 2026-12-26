import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_error.dart';
import '../../../core/platform/pantalla_segura.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/estado_vista.dart';
import '../../agenda/data/agenda_providers.dart';
import '../../agenda/domain/formato.dart';
import '../../pacientes/domain/errores_expediente.dart' show esSinRed;
import '../../pacientes/presentation/widgets_expediente.dart';
import '../../pagos/domain/estado_cuenta.dart';
import '../data/plan_providers.dart';
import '../domain/errores_plan.dart';
import '../domain/plan.dart';
import '../domain/reglas_plan.dart';

/// Pestaña Plan: planes del paciente (solo lectura y «marcar realizada» en el detalle).
/// Solo en línea; crear y editar planes, el catálogo y el PDF se hacen en la web.
class PlanTab extends ConsumerStatefulWidget {
  const PlanTab({super.key, required this.pacienteId});
  final String pacienteId;

  @override
  ConsumerState<PlanTab> createState() => _PlanTabState();
}

class _PlanTabState extends ConsumerState<PlanTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    PantallaSegura.activar();
  }

  @override
  void dispose() {
    PantallaSegura.desactivar();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final planes = ref.watch(planesProvider(widget.pacienteId));
    void reintentar() => ref.invalidate(planesProvider(widget.pacienteId));
    return planes.when(
      skipLoadingOnRefresh: false,
      loading: () => const EstadoVista.cargando(),
      error: (e, _) {
        final f = ApiFallo.desde(e);
        if (esSinRed(f)) {
          return SinConexionExpediente('el plan', alReintentar: reintentar);
        }
        return EstadoVista.error(
            mensaje: mensajeLecturaPlan(f), alAccion: reintentar);
      },
      data: (lista) => RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(planesProvider(widget.pacienteId));
          await ref
              .read(planesProvider(widget.pacienteId).future)
              .then((_) {}, onError: (_) {});
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: lista.isEmpty
              ? [
                  const SizedBox(height: 48),
                  const EstadoVista.vacio(
                      mensaje: 'Este paciente no tiene plan de tratamiento.',
                      icono: Icons.medical_services_outlined),
                  Center(
                      child: Text(
                          'Los planes se crean y se editan en la versión web.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: context.dc.textMuted))),
                ]
              : [
                  for (final p in lista)
                    _TarjetaPlan(pacienteId: widget.pacienteId, plan: p),
                ],
        ),
      ),
    );
  }
}

class _TarjetaPlan extends ConsumerWidget {
  const _TarjetaPlan({required this.pacienteId, required this.plan});
  final String pacienteId;
  final PlanTratamiento plan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dc;
    final zona = ref.watch(zonaClinicaProvider);
    final activas =
        plan.lineas.where((l) => l.estado != EstadoLinea.quitada).toList();
    final hechas =
        activas.where((l) => l.estado == EstadoLinea.realizada).length;
    final vence = plan.venceEn;
    final resumen = '${etiquetaEstadoPlan(plan.estado)}. '
        'Dr. ${plan.doctorNombre}. Total ${quetzales(plan.totales.total)}. '
        '${etiquetaSaldo(plan.totales.saldo, quetzales)}.';
    return Semantics(
      container: true,
      button: true,
      label: resumen,
      excludeSemantics: true,
      onTap: () => context.push('/pacientes/$pacienteId/plan/${plan.id}'),
      child: Card(
        margin: const EdgeInsets.only(bottom: 12),
        color: c.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: c.divider)),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => context.push('/pacientes/$pacienteId/plan/${plan.id}'),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                    child: Text('Plan · Dr. ${plan.doctorNombre}',
                        style: Theme.of(context).textTheme.titleMedium)),
                EtiquetaEstadoPlan(plan.estado),
              ]),
              const SizedBox(height: 8),
              Text('$hechas de ${activas.length} tratamientos realizados',
                  style: TextStyle(color: c.textMuted)),
              const SizedBox(height: 4),
              Text(
                  'Total ${quetzales(plan.totales.total)} · ${etiquetaSaldo(plan.totales.saldo, quetzales)}'),
              if (vence != null && planAbierto(plan))
                Text('Vence ${fechaCorta(zona.local(vence))}',
                    style: TextStyle(color: c.textMuted)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Estado del plan con icono + texto (nunca solo color).
class EtiquetaEstadoPlan extends StatelessWidget {
  const EtiquetaEstadoPlan(this.estado, {super.key});
  final EstadoPlan estado;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final (icono, color) = switch (estado) {
      EstadoPlan.propuesto => (Icons.edit_note_outlined, c.textMuted),
      EstadoPlan.aceptado => (Icons.check_circle_outline, c.primary),
      EstadoPlan.completado => (Icons.task_alt_outlined, c.success),
      EstadoPlan.vencido => (Icons.schedule_outlined, c.warning),
      EstadoPlan.rechazado => (Icons.cancel_outlined, c.textMuted),
      EstadoPlan.desconocido => (Icons.help_outline, c.textMuted),
    };
    return Row(mainAxisSize: MainAxisSize.min, children: [
      ExcludeSemantics(child: Icon(icono, size: 18, color: color)),
      const SizedBox(width: 4),
      Text(etiquetaEstadoPlan(estado), style: TextStyle(color: c.text)),
    ]);
  }
}
