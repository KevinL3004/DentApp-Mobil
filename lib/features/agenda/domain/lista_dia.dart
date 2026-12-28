import '../data/agenda_datos.dart';
import 'espacios.dart';
import 'modelos.dart';

sealed class ItemDia {
  const ItemDia(this.orden);
  final DateTime orden;
}

class ItemCita extends ItemDia {
  ItemCita(this.cita) : super(cita.inicio);
  final Cita cita;
}

class ItemLibre extends ItemDia {
  ItemLibre(this.tramo, this.doctorIds) : super(tramo.inicio);
  final Intervalo tramo;
  final List<String> doctorIds;
}

class ItemBloqueo extends ItemDia {
  ItemBloqueo(this.bloqueo) : super(bloqueo.inicio);
  final Bloqueo bloqueo;
}

class ItemPausa extends ItemDia {
  ItemPausa(this.tramo) : super(tramo.inicio);
  final Intervalo tramo;
}

class DiaVista {
  const DiaVista({
    required this.items,
    required this.citasActivas,
    required this.hayLibres,
    required this.estado,
    this.motivoCierre,
  });
  final List<ItemDia> items;
  final int citasActivas;
  final bool hayLibres;
  final EstadoDia estado;

  /// "Feriado", "Vacaciones"… cuando el día está bloqueado completo (AG-07).
  final String? motivoCierre;
}

/// Citas, espacios libres (tramos continuos, UA-3), bloqueos y pausa de un día, con el
/// filtro de doctor aplicado. Solo datos locales: funciona sin red (AG-08).
DiaVista construirDia(DatosAgenda d, DateTime fecha,
    {String? doctorId, required DateTime ahora, List<Cita>? citasDelDia}) {
  final z = d.zona;
  final dia0 = z.inicioDelDiaUtc(fecha);
  final dia1 = z.inicioDelDiaUtc(fecha.add(const Duration(days: 1)));
  final todos = citasDelDia ?? d.citasEntre(dia0, dia1);
  final citas = [
    for (final c in todos)
      if (doctorId == null || c.doctorId == doctorId) c
  ];
  final doctores =
      doctorId != null ? [doctorId] : [for (final u in d.doctores) u.id];
  final r = calcularEspacios(d.entradaEspacios(
      fecha: fecha, doctoresIds: doctores, citas: todos, ahora: ahora));
  final items = <ItemDia>[
    for (final c in citas) ItemCita(c),
    for (final b in d.bloqueos)
      if (b.inicio.isBefore(dia1) &&
          b.fin.isAfter(dia0) &&
          (b.doctorId == null || doctorId == null || b.doctorId == doctorId))
        ItemBloqueo(b),
  ];
  // Tramos de 30 min contiguos con los mismos doctores se juntan en un solo espacio.
  ItemLibre? actual;
  for (final t in r.todos) {
    final mismos = actual != null &&
        actual.tramo.fin == t.tramo.inicio &&
        actual.doctorIds.length == t.doctorIds.length &&
        actual.doctorIds.every(t.doctorIds.contains);
    if (mismos) {
      actual = ItemLibre(
          Intervalo(actual.tramo.inicio, t.tramo.fin), actual.doctorIds);
      items[items.length - 1] = actual;
    } else {
      actual = ItemLibre(t.tramo, t.doctorIds);
      items.add(actual);
    }
  }
  // Pausa del horario aplicable (informativa).
  final h = (doctorId != null ? d.horariosDoctor[doctorId] : null) ??
      d.horarioClinica;
  final dh = h.where((x) => x.dia == fecha.weekday).firstOrNull;
  if (dh != null &&
      dh.abierto &&
      dh.pausaInicio != null &&
      dh.pausaFin != null) {
    items.add(ItemPausa(Intervalo(
        z.aUtc(fecha, dh.pausaInicio!), z.aUtc(fecha, dh.pausaFin!))));
  }
  items.sort((a, b) => a.orden.compareTo(b.orden));
  String? motivo;
  if (r.estadoDia == EstadoDia.bloqueado) {
    final b = d.bloqueos
        .where((b) => b.inicio.isBefore(dia1) && b.fin.isAfter(dia0))
        .firstOrNull;
    motivo = b?.etiqueta;
  }
  return DiaVista(
      items: items,
      citasActivas: r.citasActivas,
      hayLibres: r.hayLibres,
      estado: r.estadoDia,
      motivoCierre: motivo);
}
