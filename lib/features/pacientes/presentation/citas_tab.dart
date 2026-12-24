import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../agenda/data/agenda_datos.dart';
import '../../agenda/data/agenda_providers.dart';
import '../../agenda/domain/cobros.dart';
import '../../agenda/domain/formato.dart';
import '../../agenda/domain/modelos.dart';
import '../../agenda/presentation/hojas_cita.dart';
import '../../agenda/presentation/widgets_agenda.dart';
import '../../auth/auth_providers.dart';

/// Citas del paciente y cobros de agenda. Todo sale del caché local de la agenda (funciona sin red).
class CitasTab extends ConsumerStatefulWidget {
  const CitasTab({super.key, required this.pacienteId});
  final String pacienteId;

  @override
  ConsumerState<CitasTab> createState() => _CitasTabState();
}

class _CitasTabState extends ConsumerState<CitasTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final d = ref.watch(datosAgendaProvider);
    final rol = ref.watch(rolActualProvider) ?? Rol.asistente;
    final ahora = ref.watch(relojProvider)().toUtc();
    final p = d.paciente(widget.pacienteId);
    if (p == null) {
      return const Center(
          child: Text(
              'No encontramos las citas de este paciente en el teléfono.'));
    }
    final cargos = d.cargosDePaciente(p.id);
    final pagos = d.pagos();
    final saldo = saldoPaciente(cargos, pagos);
    final citas = d.citasDePaciente(p.id);
    final proximas =
        citas.where((c) => c.inicio.isAfter(ahora) && c.activa).toList();
    final anteriores = (citas.where((c) => !proximas.contains(c)).toList()
          ..sort((a, b) => b.inicio.compareTo(a.inicio)))
        .take(50)
        .toList();
    return ListView(padding: const EdgeInsets.all(16), children: [
      if (cargos.any(
          (c) => c.estado == 'PENDIENTE' || c.estado == 'PAGADO' && saldo != 0))
        TarjetaSeccion(titulo: 'Cobros de agenda', children: [
          Text(textoSaldo(saldo, quetzales),
              style: const TextStyle(fontWeight: FontWeight.w600)),
          for (final c in cargos.where((c) => c.estado == 'PENDIENTE'))
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tituloCargo(c)),
              subtitle: Text(
                  '${quetzales(c.monto)} · Falta ${quetzales(faltaDe(c, pagos))}'),
              trailing: TextButton(
                  onPressed: () => hojaRegistrarPago(context, ref, c, d, rol),
                  child: const Text('Registrar pago')),
            ),
        ]),
      TarjetaSeccion(titulo: 'Citas', children: [
        if (citas.isEmpty) const Text('Todavía no tiene citas.'),
        if (proximas.isNotEmpty)
          const Text('Próximas', style: TextStyle(fontWeight: FontWeight.w600)),
        for (final c in proximas) _FilaCita(c, d),
        if (anteriores.isNotEmpty)
          const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Anteriores',
                  style: TextStyle(fontWeight: FontWeight.w600))),
        for (final c in anteriores) _FilaCita(c, d),
      ]),
      FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: () => context.push('/agenda/citas/nueva?pacienteId=${p.id}'),
        child: const Text('Agendar cita'),
      ),
    ]);
  }
}

class _FilaCita extends StatelessWidget {
  const _FilaCita(this.c, this.d);
  final Cita c;
  final DatosAgenda d;
  @override
  Widget build(BuildContext context) {
    final l = d.zona.local(c.inicio);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      minVerticalPadding: 12,
      title: Text(
          '${diaLista(l)} · ${hora12(l)} · ${d.nombreDoctor(c.doctorId)} · ${estadoVisual(c.estado).$2}'),
      onTap: () => context.push('/agenda/citas/${c.id}'),
    );
  }
}
