import '../../../core/time/zona.dart';
import '../../agenda/domain/formato.dart';
import 'modelos.dart';

/// `10/12/2026` en la zona de la clínica.
String fechaDe(Zona zona, DateTime instante) =>
    fechaCorta(zona.local(instante));

/// `10/12/2026 · 9:00 a. m.` en la zona de la clínica.
String fechaHoraDe(Zona zona, DateTime instante) {
  final l = zona.local(instante);
  return '${fechaCorta(l)} · ${hora12(l)}';
}

/// `YYYY-MM-DD` del servidor a `dd/mm/aaaa`; el texto original si no se puede leer.
String fechaIsoAHumana(String? iso) {
  final d = DateTime.tryParse(iso ?? '');
  if (d == null) return iso ?? '';
  return fechaCorta(DateTime(d.year, d.month, d.day));
}

bool esFuturaOEnCurso(CitaPortal c, DateTime ahora) {
  if (c.estado == EstadoCita.cancelada ||
      c.estado == EstadoCita.atendida ||
      c.estado == EstadoCita.noAsistio) {
    return false;
  }
  return c.fin.isAfter(ahora);
}

/// Próximas: de la más cercana a la más lejana; anteriores: de la más reciente a la más antigua.
List<CitaPortal> proximas(List<CitaPortal> citas, DateTime ahora) => [
      for (final c in citas)
        if (esFuturaOEnCurso(c, ahora)) c
    ]..sort((a, b) => a.inicio.compareTo(b.inicio));

List<CitaPortal> anteriores(List<CitaPortal> citas, DateTime ahora) => [
      for (final c in citas)
        if (!esFuturaOEnCurso(c, ahora)) c
    ]..sort((a, b) => b.inicio.compareTo(a.inicio));

/// Texto de estado de la cita para el paciente. Una apartada cuya hora pasó sin resolverse nunca se
/// llama «vencida» ni «cancelada»: la clínica decide (decisión del CTO, 2026-12-25).
String textoEstadoCita(CitaPortal c, DateTime ahora) {
  if (c.horaPasada(ahora)) return 'Pendiente de confirmar por la clínica';
  return switch (c.estado) {
    EstadoCita.apartadaPagoPendiente => 'Apartada — pago pendiente',
    EstadoCita.apartadaEnRevision => 'Apartada — pago en revisión',
    EstadoCita.agendada => 'Agendada',
    EstadoCita.confirmada => 'Confirmada',
    EstadoCita.atendida => 'Atendida',
    EstadoCita.noAsistio => 'No asististe',
    EstadoCita.cancelada => 'Cancelada',
    EstadoCita.desconocido => 'Agendada',
  };
}
