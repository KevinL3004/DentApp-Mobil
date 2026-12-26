import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../agenda/domain/formato.dart';
import '../../../core/time/zona.dart';
import '../domain/errores_portal.dart';
import '../domain/formatos_portal.dart';
import '../domain/modelos.dart';
import 'widgets_portal.dart';

/// Icono del estado: junto al texto, nunca el color solo.
IconData iconoEstadoCita(CitaPortal c, DateTime ahora) {
  if (c.horaPasada(ahora)) return Icons.schedule;
  return switch (c.estado) {
    EstadoCita.apartadaPagoPendiente ||
    EstadoCita.apartadaEnRevision =>
      Icons.schedule,
    EstadoCita.agendada || EstadoCita.desconocido => Icons.event_outlined,
    EstadoCita.confirmada || EstadoCita.atendida => Icons.check_circle_outline,
    EstadoCita.noAsistio => Icons.person_off_outlined,
    EstadoCita.cancelada => Icons.cancel_outlined,
  };
}

/// Fila de una cita: fecha y hora, doctor, estado en texto + icono y, si aplica, el cobro pendiente.
/// El estado forma parte del nombre accesible de la fila.
class FilaCita extends StatelessWidget {
  const FilaCita({
    super.key,
    required this.cita,
    required this.zona,
    required this.ahora,
    this.acciones = const [],
  });

  final CitaPortal cita;
  final Zona zona;
  final DateTime ahora;
  final List<Widget> acciones;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final estado = textoEstadoCita(cita, ahora);
    final fecha = fechaHoraDe(zona, cita.inicio);
    final doctor =
        cita.doctorNombre == null ? '' : 'Dr(a). ${cita.doctorNombre}';
    final rechazo = cita.comprobante?.rechazado == true &&
        cita.estado == EstadoCita.apartadaPagoPendiente &&
        !cita.horaPasada(ahora);
    return TarjetaPlana(
      etiqueta: '$fecha. $estado',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ExcludeSemantics(
          child: Text(fecha, style: Theme.of(context).textTheme.titleMedium),
        ),
        if (doctor.isNotEmpty) ExcludeSemantics(child: Text(doctor)),
        const SizedBox(height: 4),
        ExcludeSemantics(
          child: Row(children: [
            Icon(iconoEstadoCita(cita, ahora), size: 20, color: c.textMuted),
            const SizedBox(width: 8),
            Expanded(child: Text(estado)),
          ]),
        ),
        if (cita.cobro != null && !cita.horaPasada(ahora))
          ExcludeSemantics(
            child: Text(
                '${cita.cobro!.tipo == 'ANTICIPO' ? 'Anticipo' : 'Reserva'} pendiente: ${quetzales(cita.cobro!.monto)}',
                style: TextStyle(color: c.textMuted)),
          ),
        if (cita.estado == EstadoCita.apartadaEnRevision &&
            !cita.horaPasada(ahora))
          const ExcludeSemantics(
              child: Text('La clínica está revisando tu comprobante.')),
        if (rechazo)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
                color: c.errorBg,
                border: Border.all(color: c.error),
                borderRadius: BorderRadius.circular(12)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.error_outline, size: 20, color: c.error),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(
                      'Tu comprobante no fue aceptado: ${textoRechazoComprobante(cita.comprobante!.motivoRechazo)}. Sube otro.')),
            ]),
          ),
        if (cita.horaPasada(ahora))
          const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('Tu cita sigue apartada. La clínica te contactará.')),
        if (acciones.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: acciones),
        ],
      ]),
    );
  }
}
