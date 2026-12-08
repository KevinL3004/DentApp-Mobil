import '../../../core/time/zona.dart';

/// Espacios libres (diseño §4). Función pura, sin E/S, probada contra
/// `docs/agenda/espacios-casos.json` (mismo archivo que el backend, AG-43).

const tramoMinutos = 30; // P1
const pasoMinutos = 15;
const toleranciaNoAsistioMin = 15;
const horizonteSugerenciasDias = 14;

class DiaHorario {
  const DiaHorario({
    required this.dia,
    required this.abierto,
    this.apertura = 0,
    this.cierre = 0,
    this.pausaInicio,
    this.pausaFin,
  });

  final int dia; // ISO 1 = lunes … 7 = domingo
  final bool abierto;
  final int apertura;
  final int cierre;
  final int? pausaInicio;
  final int? pausaFin;

  factory DiaHorario.fromJson(Map<String, dynamic> j) => DiaHorario(
        dia: j['dia'] as int,
        abierto: j['abierto'] as bool,
        apertura: (j['apertura'] as int?) ?? 0,
        cierre: (j['cierre'] as int?) ?? 0,
        pausaInicio: j['pausaInicio'] as int?,
        pausaFin: j['pausaFin'] as int?,
      );

  Map<String, dynamic> toJson() => {
        'dia': dia,
        'abierto': abierto,
        if (abierto) ...{
          'apertura': apertura,
          'cierre': cierre,
          if (pausaInicio != null) 'pausaInicio': pausaInicio,
          if (pausaFin != null) 'pausaFin': pausaFin,
        },
      };
}

class Intervalo {
  const Intervalo(this.inicio, this.fin);
  final DateTime inicio; // UTC
  final DateTime fin; // UTC

  Duration get duracion => fin.difference(inicio);

  @override
  bool operator ==(Object other) => other is Intervalo && other.inicio == inicio && other.fin == fin;
  @override
  int get hashCode => Object.hash(inicio, fin);
  @override
  String toString() => '[${inicio.toIso8601String()} - ${fin.toIso8601String()})';
}

class BloqueoEsp {
  const BloqueoEsp({this.doctorId, required this.inicio, required this.fin});
  final String? doctorId; // null = toda la clínica
  final DateTime inicio;
  final DateTime fin;
}

class CitaEsp {
  const CitaEsp({required this.doctorId, required this.inicio, required this.fin, required this.estado});
  final String doctorId;
  final DateTime inicio;
  final DateTime fin;
  final String estado;
  bool get activa => estado == 'AGENDADA' || estado == 'CONFIRMADA';
}

enum EstadoDia { abierto, cerrado, bloqueado }

class EspaciosDoctor {
  const EspaciosDoctor({required this.huecos, required this.tramos, required this.cerrado});
  final List<Intervalo> huecos;
  final List<Intervalo> tramos;
  final bool cerrado;
}

class TramoTodos {
  const TramoTodos(this.tramo, this.doctorIds);
  final Intervalo tramo;
  final List<String> doctorIds;
}

class ResultadoEspacios {
  const ResultadoEspacios({
    required this.porDoctor,
    required this.todos,
    required this.citasActivas,
    required this.hayLibres,
    required this.estadoDia,
  });
  final Map<String, EspaciosDoctor> porDoctor;
  final List<TramoTodos> todos;
  final int citasActivas;
  final bool hayLibres;
  final EstadoDia estadoDia;
}

class EntradaEspacios {
  const EntradaEspacios({
    required this.fecha,
    required this.zona,
    required this.doctores,
    required this.horarioClinica,
    this.horariosDoctor = const {},
    this.bloqueos = const [],
    this.citas = const [],
    this.ahora,
    this.duracionMin,
  });

  /// Fecha local (solo año, mes, día).
  final DateTime fecha;
  final Zona zona;
  final List<String> doctores;
  final List<DiaHorario> horarioClinica;
  final Map<String, List<DiaHorario>> horariosDoctor;
  final List<BloqueoEsp> bloqueos;
  final List<CitaEsp> citas;
  final DateTime? ahora; // UTC
  final int? duracionMin;
}

DiaHorario? _diaDe(List<DiaHorario> h, DateTime fecha) {
  for (final d in h) {
    if (d.dia == fecha.weekday) return d;
  }
  return null;
}

/// Intervalos de atención del día para un doctor (RN-AG-05: el suyo o el de la clínica).
List<Intervalo> intervalosDeAtencion(EntradaEspacios e, String doctorId) {
  final h = e.horariosDoctor[doctorId] ?? e.horarioClinica;
  final d = _diaDe(h, e.fecha);
  if (d == null || !d.abierto) return const [];
  final z = e.zona;
  final apertura = z.aUtc(e.fecha, d.apertura);
  final cierre = z.aUtc(e.fecha, d.cierre);
  final pi = d.pausaInicio, pf = d.pausaFin;
  if (pi != null && pf != null) {
    return [Intervalo(apertura, z.aUtc(e.fecha, pi)), Intervalo(z.aUtc(e.fecha, pf), cierre)];
  }
  return [Intervalo(apertura, cierre)];
}

List<Intervalo> restar(List<Intervalo> base, DateTime ini, DateTime fin) {
  final out = <Intervalo>[];
  for (final i in base) {
    if (fin.compareTo(i.inicio) <= 0 || ini.compareTo(i.fin) >= 0) {
      out.add(i);
      continue;
    }
    if (ini.isAfter(i.inicio)) out.add(Intervalo(i.inicio, ini));
    if (fin.isBefore(i.fin)) out.add(Intervalo(fin, i.fin));
  }
  return out;
}

DateTime _redondearArriba(DateTime t, int minutos) {
  final ms = minutos * 60000;
  final e = t.millisecondsSinceEpoch;
  final r = (e + ms - 1) ~/ ms * ms;
  return DateTime.fromMillisecondsSinceEpoch(r, isUtc: true);
}

ResultadoEspacios calcularEspacios(EntradaEspacios e) {
  final porDoctor = <String, EspaciosDoctor>{};
  final bloqueosDelDia = <BloqueoEsp>[];
  final dia0 = e.zona.inicioDelDiaUtc(e.fecha);
  final dia1 = e.zona.inicioDelDiaUtc(e.fecha.add(const Duration(days: 1)));
  for (final b in e.bloqueos) {
    if (b.inicio.isBefore(dia1) && b.fin.isAfter(dia0)) bloqueosDelDia.add(b);
  }
  var todosCerrados = true;
  var algunoAbiertoPeroBloqueado = false;
  final hoy = e.ahora != null && e.zona.fechaLocal(e.ahora!) == DateTime.utc(e.fecha.year, e.fecha.month, e.fecha.day);
  final minLongitud = Duration(minutes: tramoMinutos > (e.duracionMin ?? 0) ? tramoMinutos : e.duracionMin!);

  for (final d in e.doctores) {
    var ints = intervalosDeAtencion(e, d);
    final cerrado = ints.isEmpty;
    if (!cerrado) todosCerrados = false;
    for (final b in bloqueosDelDia) {
      if (b.doctorId == null || b.doctorId == d) ints = restar(ints, b.inicio, b.fin);
    }
    if (!cerrado && ints.isEmpty) algunoAbiertoPeroBloqueado = true;
    for (final c in e.citas) {
      if (c.activa && c.doctorId == d) ints = restar(ints, c.inicio, c.fin);
    }
    if (hoy) {
      final desde = _redondearArriba(e.ahora!, pasoMinutos);
      ints = restar(ints, DateTime.fromMillisecondsSinceEpoch(0, isUtc: true), desde);
    }
    final huecos = ints.where((i) => i.duracion >= minLongitud).toList()
      ..sort((a, b) => a.inicio.compareTo(b.inicio));
    final tramos = <Intervalo>[];
    for (final h in huecos) {
      var t = h.inicio;
      while (!t.add(const Duration(minutes: tramoMinutos)).isAfter(h.fin)) {
        final fin = t.add(const Duration(minutes: tramoMinutos));
        tramos.add(Intervalo(t, fin));
        t = fin;
      }
    }
    porDoctor[d] = EspaciosDoctor(huecos: huecos, tramos: tramos, cerrado: cerrado);
  }

  // "Todos": unión por tramo con los doctores disponibles, en el orden de e.doctores.
  final mapa = <Intervalo, List<String>>{};
  for (final d in e.doctores) {
    for (final t in porDoctor[d]!.tramos) {
      mapa.putIfAbsent(t, () => []).add(d);
    }
  }
  final todos = (mapa.entries.toList()..sort((a, b) => a.key.inicio.compareTo(b.key.inicio)))
      .map((en) => TramoTodos(en.key, en.value))
      .toList();

  final conjunto = e.doctores.toSet();
  final activas = e.citas
      .where((c) => c.activa && conjunto.contains(c.doctorId) && c.inicio.isBefore(dia1) && c.fin.isAfter(dia0))
      .length;
  final EstadoDia estado;
  if (e.doctores.isNotEmpty && todosCerrados) {
    estado = EstadoDia.cerrado;
  } else if (todos.isEmpty && algunoAbiertoPeroBloqueado && activas == 0) {
    estado = EstadoDia.bloqueado;
  } else {
    estado = EstadoDia.abierto;
  }
  return ResultadoEspacios(
    porDoctor: porDoctor,
    todos: todos,
    citasActivas: activas,
    hayLibres: todos.isNotEmpty,
    estadoDia: estado,
  );
}

enum MotivoFuera { cerrado, pausa, bloqueo }

/// Por qué `[inicio, fin)` de un doctor no cabe en el horario (AG-21). Vacío = cabe.
List<MotivoFuera> motivosFueraDeHorario({
  required EntradaEspacios base, // fecha local del inicio de la cita
  required String doctorId,
  required DateTime inicio,
  required DateTime fin,
}) {
  final motivos = <MotivoFuera>[];
  final h = base.horariosDoctor[doctorId] ?? base.horarioClinica;
  final d = _diaDe(h, base.fecha);
  if (d == null || !d.abierto) return [MotivoFuera.cerrado];
  final z = base.zona;
  final apertura = z.aUtc(base.fecha, d.apertura);
  final cierre = z.aUtc(base.fecha, d.cierre);
  if (inicio.isBefore(apertura) || fin.isAfter(cierre)) motivos.add(MotivoFuera.cerrado);
  final pi = d.pausaInicio, pf = d.pausaFin;
  if (pi != null && pf != null) {
    final pIni = z.aUtc(base.fecha, pi), pFin = z.aUtc(base.fecha, pf);
    if (inicio.isBefore(pFin) && fin.isAfter(pIni)) motivos.add(MotivoFuera.pausa);
  }
  for (final b in base.bloqueos) {
    if ((b.doctorId == null || b.doctorId == doctorId) && inicio.isBefore(b.fin) && fin.isAfter(b.inicio)) {
      motivos.add(MotivoFuera.bloqueo);
      break;
    }
  }
  return motivos;
}

/// Primeros [n] huecos (en tramos de [duracionMin]) del doctor desde [desde] y hasta 14 días (AG-23).
List<Intervalo> sugerencias({
  required EntradaEspacios base,
  required String doctorId,
  required DateTime desde, // fecha local
  required int duracionMin,
  int n = 3,
}) {
  final out = <Intervalo>[];
  for (var i = 0; i <= horizonteSugerenciasDias && out.length < n; i++) {
    final f = DateTime.utc(desde.year, desde.month, desde.day + i);
    final r = calcularEspacios(EntradaEspacios(
      fecha: f,
      zona: base.zona,
      doctores: [doctorId],
      horarioClinica: base.horarioClinica,
      horariosDoctor: base.horariosDoctor,
      bloqueos: base.bloqueos,
      citas: base.citas,
      ahora: base.ahora,
      duracionMin: duracionMin,
    ));
    for (final h in r.porDoctor[doctorId]!.huecos) {
      var t = h.inicio;
      while (!t.add(Duration(minutes: duracionMin)).isAfter(h.fin) && out.length < n) {
        out.add(Intervalo(t, t.add(Duration(minutes: duracionMin))));
        t = t.add(const Duration(minutes: tramoMinutos));
      }
    }
  }
  return out;
}

/// Sillones activos sin cita activa que se cruce con `[inicio, fin)` (AG-24).
List<String> sillonesLibres({
  required List<String> sillonesActivos,
  required List<({String? sillonId, DateTime inicio, DateTime fin, bool activa, String id})> citas,
  required DateTime inicio,
  required DateTime fin,
  String? ignorarCitaId,
}) {
  return sillonesActivos.where((s) {
    return !citas.any((c) =>
        c.activa && c.sillonId == s && c.id != ignorarCitaId && c.inicio.isBefore(fin) && c.fin.isAfter(inicio));
  }).toList();
}
