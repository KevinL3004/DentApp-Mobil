import '../../../core/time/zona.dart';
import 'cobros.dart';
import 'espacios.dart';
import 'formato.dart';
import 'modelos.dart';

enum GrupoAlerta { conflictos, citas, cobros, avisos, configuracion }

enum TipoAlerta {
  cambioNoAplicado,
  conflictoHorario,
  bloqueoConflicto,
  sinConfirmar,
  citaFueraDeHorario,
  doctorDesactivado,
  sillonDesactivado,
  anticipoPendiente,
  cobroPendiente,
  saldoAFavor,
  avisarPaciente,
  posibleRepetido,
  horarioProvisional,
  cambioDescartado,
}

class Alerta {
  const Alerta(this.tipo, this.grupo, this.titulo, this.subtitulo, this.ruta,
      {this.orden});
  final TipoAlerta tipo;
  final GrupoAlerta grupo;
  final String titulo;
  final String subtitulo;

  /// `null` = sin destino (solo texto).
  final String? ruta;
  final DateTime? orden;
}

class ResumenHoy {
  const ResumenHoy({
    required this.total,
    required this.porEstado,
    required this.sinConfirmarHoy,
    required this.primerLibre,
    required this.estadoDia,
  });
  final int total;
  final Map<String, int> porEstado;
  final int sinConfirmarHoy;
  final ({DateTime inicio, String doctorId})? primerLibre;
  final EstadoDia estadoDia;
}

/// Las alertas se calculan siempre desde los datos locales: existen mientras su condición
/// se cumple (S4). No muestran motivo de la cita ni justificaciones, solo nombre, hora y tipo.
List<Alerta> calcularAlertas({
  required DateTime ahora,
  required Zona zona,
  required Rol rol,
  required List<Cita> citas,
  required List<Paciente> pacientes,
  required List<Cargo> cargos,
  required List<Pago> pagos,
  required List<Bloqueo> bloqueos,
  required List<UsuarioAgenda> usuarios,
  required List<Sillon> sillones,
  required List<DiaHorario> horarioClinica,
  required Map<String, List<DiaHorario>> horariosDoctor,
  required int conflictosSync,
  required List<({String id, String cita})> conflictosSyncDetalle,
  required ClinicaCfg clinica,
  int cambiosDescartados = 0,
}) {
  final nombres = {for (final p in pacientes) p.id: p.nombreCompleto};
  String quien(String id) => nombres[id] ?? 'Paciente';
  final hoy = zona.fechaLocal(ahora);
  String cuando(DateTime inicioUtc) {
    final l = zona.local(inicioUtc);
    final dif = DateTime.utc(l.year, l.month, l.day).difference(hoy).inDays;
    final dia = dif == 0
        ? 'Hoy'
        : dif == 1
            ? 'Mañana'
            : dif == 2
                ? 'Pasado mañana'
                : diaLista(l);
    return '$dia, ${hora12(l)}';
  }

  final out = <Alerta>[];
  final futuras = citas.where((c) => c.activa && c.fin.isAfter(ahora)).toList();

  if (cambiosDescartados > 0) {
    out.add(const Alerta(
        TipoAlerta.cambioDescartado,
        GrupoAlerta.avisos,
        'Un cambio guardado en este teléfono no se pudo leer y se descartó',
        'Revisa que lo último que hiciste esté en la agenda y repítelo si falta.',
        null));
  }
  for (final k in conflictosSyncDetalle) {
    out.add(Alerta(
        TipoAlerta.cambioNoAplicado,
        GrupoAlerta.conflictos,
        'Tu cambio no se pudo aplicar',
        '${k.cita}. Revisa qué hacer.',
        '/agenda/cambios/${k.id}'));
  }
  for (final c in citas.where((c) => c.conflicto != null && c.activa)) {
    out.add(Alerta(
        TipoAlerta.conflictoHorario,
        GrupoAlerta.conflictos,
        'Conflicto de horario: ${quien(c.pacienteId)}',
        c.conflicto == 'FUERA_DE_HORARIO'
            ? 'Quedó fuera del horario.'
            : 'Se cruza con otra cita. Reprograma una de las dos.',
        '/agenda/citas/${c.id}/conflicto',
        orden: c.inicio));
  }
  if (rol.esGestor) {
    for (final b in bloqueos.where((b) => b.conflicto)) {
      final l = zona.local(b.inicio);
      out.add(Alerta(
          TipoAlerta.bloqueoConflicto,
          GrupoAlerta.conflictos,
          'Bloqueo en conflicto',
          '${fechaCorta(l)}, ${rangoHoras(l, zona.local(b.fin))}: hay citas en ese horario.',
          '/agenda/bloqueos/${b.id}',
          orden: b.inicio));
    }
  }

  final manana = hoy.add(const Duration(days: 1)),
      pasado = hoy.add(const Duration(days: 2));
  for (final c in futuras.where((c) => c.estado == 'AGENDADA')) {
    final f = zona.fechaLocal(c.inicio);
    if (f == manana || f == pasado) {
      final d = usuarios.where((u) => u.id == c.doctorId).firstOrNull;
      out.add(Alerta(
          TipoAlerta.sinConfirmar,
          GrupoAlerta.citas,
          'Sin confirmar: ${quien(c.pacienteId)}',
          '${cuando(c.inicio)}${d == null ? '' : ', con ${d.nombre}'}',
          '/agenda/citas/${c.id}',
          orden: c.inicio));
    }
  }
  final base = EntradaEspacios(
    fecha: hoy,
    zona: zona,
    doctores: const [],
    horarioClinica: horarioClinica,
    horariosDoctor: horariosDoctor,
    bloqueos: [for (final b in bloqueos) b.esp],
  );
  for (final c in futuras
      .where((c) => c.conflicto == null && !c.fueraDeHorario && !c.sobrecupo)) {
    final fecha = zona.fechaLocal(c.inicio);
    final m = motivosFueraDeHorario(
        base: EntradaEspacios(
            fecha: fecha,
            zona: zona,
            doctores: const [],
            horarioClinica: horarioClinica,
            horariosDoctor: horariosDoctor,
            bloqueos: base.bloqueos),
        doctorId: c.doctorId,
        inicio: c.inicio,
        fin: c.fin);
    if (m.isNotEmpty && horarioClinica.isNotEmpty) {
      out.add(Alerta(
          TipoAlerta.citaFueraDeHorario,
          GrupoAlerta.citas,
          'Cita fuera de horario: ${quien(c.pacienteId)}',
          '${cuando(c.inicio)}. El horario cambió. Reprógramala.',
          '/agenda/citas/${c.id}',
          orden: c.inicio));
    }
  }
  for (final c in futuras) {
    final d = usuarios.where((u) => u.id == c.doctorId).firstOrNull;
    if (d != null && !d.activo) {
      out.add(Alerta(
          TipoAlerta.doctorDesactivado,
          GrupoAlerta.citas,
          'Cita de un doctor desactivado',
          '${quien(c.pacienteId)} · ${cuando(c.inicio)}. Asígnala a otro doctor.',
          '/agenda/citas/${c.id}',
          orden: c.inicio));
    }
    final s = c.sillonId == null
        ? null
        : sillones.where((x) => x.id == c.sillonId).firstOrNull;
    if (s != null && !s.activo) {
      out.add(Alerta(
          TipoAlerta.sillonDesactivado,
          GrupoAlerta.citas,
          'Cita con sillón desactivado',
          '${quien(c.pacienteId)} · ${cuando(c.inicio)}. Elige otro sillón.',
          '/agenda/citas/${c.id}',
          orden: c.inicio));
    }
  }

  final citaPorId = {for (final c in citas) c.id: c};
  for (final g in cargos) {
    final cita = g.citaId == null ? null : citaPorId[g.citaId];
    if ((g.tipo == 'ANTICIPO' || g.tipo == 'RESERVA') &&
        g.estado == 'PENDIENTE' &&
        !g.aplicadoComoAbono &&
        cita != null &&
        cita.activa) {
      final f = zona.fechaLocal(cita.inicio);
      if (f.difference(hoy).inDays <= 2 && !f.isBefore(hoy)) {
        out.add(Alerta(
            TipoAlerta.anticipoPendiente,
            GrupoAlerta.cobros,
            '${g.tipo == 'RESERVA' ? 'Reserva' : 'Anticipo'} pendiente: ${quien(g.pacienteId)}',
            'Cita ${cuando(cita.inicio).toLowerCase()} · ${quetzales(g.monto)}',
            '/agenda/citas/${cita.id}',
            orden: cita.inicio));
      }
    }
    if (g.tipo == 'CANCELACION' && g.estado == 'PENDIENTE') {
      out.add(Alerta(
          TipoAlerta.cobroPendiente,
          GrupoAlerta.cobros,
          'Cobro pendiente: ${quien(g.pacienteId)}',
          '${quetzales(g.monto)} por ${g.origen == 'NO_ASISTIO' ? 'no asistir' : 'cancelación'}',
          '/pacientes/${g.pacienteId}'));
    }
  }
  for (final p in pacientes) {
    final cs = cargos.where((c) => c.pacienteId == p.id).toList();
    if (saldoPaciente(cs, pagos) < 0) {
      out.add(Alerta(
          TipoAlerta.saldoAFavor,
          GrupoAlerta.cobros,
          'Saldo a favor: ${p.nombreCompleto}',
          'Pagó de más. Revisa su cuenta.',
          '/pacientes/${p.id}'));
    }
    if (p.j['duplicadoAvisado'] == true) {
      out.add(Alerta(
          TipoAlerta.posibleRepetido,
          GrupoAlerta.avisos,
          'Posible paciente repetido',
          '${p.nombreCompleto} se parece a otro paciente.',
          '/pacientes/${p.id}'));
    }
  }
  for (final c in citas.where((c) => c.avisoEstado == 'PENDIENTE')) {
    out.add(Alerta(
        TipoAlerta.avisarPaciente,
        GrupoAlerta.avisos,
        'Avisar a ${quien(c.pacienteId)}',
        c.avisoMotivo == 'REPROGRAMACION'
            ? 'Se movió su cita.'
            : 'Se canceló su cita del ${diaLista(zona.local(c.inicio))}.',
        '/agenda/citas/${c.id}',
        orden: c.inicio));
  }
  if (rol.esGestor && clinica.horarioProvisional) {
    out.add(const Alerta(
        TipoAlerta.horarioProvisional,
        GrupoAlerta.configuracion,
        'Horario provisional: revísalo',
        'Ajusta el horario de la clínica en la web de administración.',
        null));
  }
  out.sort((a, b) {
    final g = a.grupo.index.compareTo(b.grupo.index);
    if (g != 0) return g;
    final x = a.orden, y = b.orden;
    return x == null || y == null ? 0 : x.compareTo(y);
  });
  return out;
}

/// Resumen del día para la campana (no cuenta como alerta).
ResumenHoy calcularResumenHoy({
  required DateTime ahora,
  required Zona zona,
  required List<Cita> citas,
  required List<UsuarioAgenda> doctores,
  required List<DiaHorario> horarioClinica,
  required Map<String, List<DiaHorario>> horariosDoctor,
  required List<Bloqueo> bloqueos,
}) {
  final hoy = zona.fechaLocal(ahora);
  final deHoy = citas.where((c) => zona.fechaLocal(c.inicio) == hoy).toList();
  final porEstado = <String, int>{};
  for (final c in deHoy) {
    porEstado[c.estado] = (porEstado[c.estado] ?? 0) + 1;
  }
  final r = calcularEspacios(EntradaEspacios(
    fecha: hoy,
    zona: zona,
    doctores: [for (final d in doctores) d.id],
    horarioClinica: horarioClinica,
    horariosDoctor: horariosDoctor,
    bloqueos: [for (final b in bloqueos) b.esp],
    citas: [for (final c in citas) c.esp],
    ahora: ahora,
  ));
  final primero = r.todos.firstOrNull;
  return ResumenHoy(
    total: deHoy.length,
    porEstado: porEstado,
    sinConfirmarHoy: deHoy.where((c) => c.estado == 'AGENDADA').length,
    primerLibre: primero == null
        ? null
        : (inicio: primero.tramo.inicio, doctorId: primero.doctorIds.first),
    estadoDia: r.estadoDia,
  );
}
