import 'package:flutter/material.dart';

import '../../../core/widgets/estado_vista.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../auth/auth_providers.dart';
import '../data/agenda_datos.dart';
import '../data/agenda_providers.dart';
import '../data/sync_service.dart' show SyncService;
import '../data/almacen_agenda.dart';
import '../domain/alertas.dart';
import '../domain/espacios.dart' show EstadoDia;
import '../domain/formato.dart';
import '../domain/modelos.dart';
import 'widgets_agenda.dart';

/// Campana: resumen de hoy y alertas calculadas con datos locales (HU-10, S4).
class AlertasPage extends ConsumerStatefulWidget {
  const AlertasPage({super.key});

  @override
  ConsumerState<AlertasPage> createState() => _AlertasPageState();
}

class _AlertasPageState extends ConsumerState<AlertasPage> {
  late final SyncService _sync;

  @override
  void initState() {
    super.initState();
    _sync = ref.read(syncServiceProvider);
  }

  /// El aviso de cambios descartados se muestra una vez: al salir de la campana se da por visto.
  @override
  void dispose() {
    _sync.limpiarAvisoDescartes();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      const _ContenidoAlertas(grupos: _grupos);

  static const _grupos = {
    GrupoAlerta.conflictos: 'Conflictos',
    GrupoAlerta.citas: 'Citas',
    GrupoAlerta.cobros: 'Cobros',
    GrupoAlerta.avisos: 'Avisos',
    GrupoAlerta.configuracion: 'Configuración',
  };
}

class _ContenidoAlertas extends ConsumerWidget {
  const _ContenidoAlertas({required this.grupos});
  final Map<GrupoAlerta, String> grupos;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(datosAgendaProvider);
    final alertas = ref.watch(alertasProvider);
    final ahora = ref.watch(relojProvider)().toUtc();
    final citas = [for (final x in d.almacen.listar(Col.cita)) Cita(x)];
    final r = calcularResumenHoy(
      ahora: ahora,
      zona: d.zona,
      citas: citas,
      doctores: d.doctores,
      horarioClinica: d.horarioClinica,
      horariosDoctor: d.horariosDoctor,
      bloqueos: d.bloqueos,
    );
    final hoy = d.zona.local(ahora);
    final estados = [
      for (final e in const [
        'SOLICITADA',
        'AGENDADA',
        'CONFIRMADA',
        'ATENDIDA',
        'NO_ASISTIO',
        'CANCELADA'
      ])
        if ((r.porEstado[e] ?? 0) > 0)
          '${r.porEstado[e]} ${_plural(e, r.porEstado[e]!)}',
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Alertas')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TarjetaSeccion(titulo: 'Hoy, ${fechaLarga(hoy)}', children: [
          Text(r.total == 0
              ? 'No hay citas hoy.'
              : '${r.total} ${r.total == 1 ? 'cita' : 'citas'}: ${estados.join(', ')}'),
          if (r.sinConfirmarHoy > 0)
            Text('Sin confirmar hoy: ${r.sinConfirmarHoy}'),
          Text(r.estadoDia == EstadoDia.cerrado
              ? 'La clínica está cerrada hoy.'
              : r.primerLibre == null
                  ? 'No quedan espacios libres hoy.'
                  : 'Primer espacio libre: ${hora12(d.zona.local(r.primerLibre!.inicio))} (${d.nombreDoctor(r.primerLibre!.doctorId)})'),
        ]),
        if (alertas.isEmpty)
          const EstadoVista.vacio(
              mensaje: 'No tienes alertas. Todo al día.',
              icono: Icons.check_circle_outline),
        for (final g in GrupoAlerta.values)
          if (alertas.any((a) => a.grupo == g)) ...[
            Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 4),
                child: Semantics(
                    header: true,
                    child: Text(grupos[g]!,
                        style: Theme.of(context).textTheme.titleMedium))),
            for (final a in alertas.where((a) => a.grupo == g))
              Semantics(
                label:
                    '${a.titulo}. ${a.subtitulo}.${a.ruta != null ? ' Toca para abrir.' : ''}',
                button: a.ruta != null,
                excludeSemantics: true,
                child: ListTile(
                  minVerticalPadding: 12,
                  leading: Icon(_icono(a.tipo),
                      color: g == GrupoAlerta.conflictos
                          ? context.dc.warning
                          : context.dc.primary),
                  title: Text(a.titulo,
                      style: const TextStyle(fontWeight: FontWeight.w500)),
                  subtitle: Text(a.subtitulo,
                      style: TextStyle(color: context.dc.textMuted)),
                  trailing:
                      a.ruta == null ? null : const Icon(Icons.chevron_right),
                  onTap: a.ruta == null ? null : () => context.push(a.ruta!),
                ),
              ),
          ],
      ]),
    );
  }

  String _plural(String e, int n) => switch (e) {
        'SOLICITADA' => n == 1 ? 'solicitada' : 'solicitadas',
        'AGENDADA' => n == 1 ? 'agendada' : 'agendadas',
        'CONFIRMADA' => n == 1 ? 'confirmada' : 'confirmadas',
        'ATENDIDA' => n == 1 ? 'atendida' : 'atendidas',
        'NO_ASISTIO' => 'no asistió',
        _ => n == 1 ? 'cancelada' : 'canceladas',
      };

  IconData _icono(TipoAlerta t) => switch (t) {
        TipoAlerta.cambioNoAplicado => Icons.sync_problem,
        TipoAlerta.conflictoHorario ||
        TipoAlerta.bloqueoConflicto =>
          Icons.event_busy,
        TipoAlerta.sinConfirmar => Icons.schedule,
        TipoAlerta.citaFueraDeHorario ||
        TipoAlerta.doctorDesactivado ||
        TipoAlerta.sillonDesactivado =>
          Icons.warning_amber,
        TipoAlerta.anticipoPendiente ||
        TipoAlerta.cobroPendiente ||
        TipoAlerta.saldoAFavor =>
          Icons.payments_outlined,
        TipoAlerta.avisarPaciente => Icons.chat_outlined,
        TipoAlerta.posibleRepetido => Icons.people_outline,
        TipoAlerta.horarioProvisional => Icons.settings_outlined,
        TipoAlerta.cambioDescartado => Icons.report_gmailerrorred_outlined,
      };
}
