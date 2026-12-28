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
  bool operator ==(Object other) =>
      other is Intervalo && other.inicio == inicio && other.fin == fin;
  @override
  int get hashCode => Object.hash(inicio, fin);
  @override
  String toString() =>
      '[${inicio.toIso8601String()} - ${fin.toIso8601String()})';
}

class BloqueoEsp {
  const BloqueoEsp(
      {this.doctorId, required this.inicio, required this.fin, this.tipo});
  final String? doctorId; // null = toda la clínica
  final String? tipo; // FERIADO, CURSO… (para mostrar el motivo del día, AG-07)
  final DateTime inicio;
  final DateTime fin;
}

class CitaEsp {
  const CitaEsp(
      {required this.doctorId,
      required this.inicio,
      required this.fin,
      required this.estado});
  final String doctorId;
  final DateTime inicio;
  final DateTime fin;
  final String estado;

  /// `SOLICITADA` ocupa el horario igual que AGENDADA (contrato §6, caso P compartido).
  bool get activa =>
      estado == 'AGENDADA' || estado == 'CONFIRMADA' || estado == 'SOLICITADA';
}

enum EstadoDia { abierto, cerrado, bloqueado }

class EspaciosDoctor {
  const EspaciosDoctor(
      {required this.huecos, required this.tramos, required this.cerrado});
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
    this.bloqueos = const [],
  });
  final Map<String, EspaciosDoctor> porDoctor;

  /// Tipos de los bloqueos que tocan el día para los doctores pedidos.
  final List<String> bloqueos;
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
    return [
      Intervalo(apertura, z.aUtc(e.fecha, pi)),
      Intervalo(z.aUtc(e.fecha, pf), cierre)
    ];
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
  final hoy = e.ahora != null &&
      e.zona.fechaLocal(e.ahora!) ==
          DateTime.utc(e.fecha.year, e.fecha.month, e.fecha.day);
  final largo =
      tramoMinutos > (e.duracionMin ?? 0) ? tramoMinutos : e.duracionMin!;
  final minLongitud = Duration(minutes: largo);
  // Un día anterior a hoy nunca tiene espacios libres.
  final pasado =
      e.ahora != null && e.fecha.isBefore(e.zona.fechaLocal(e.ahora!));

  for (final d in e.doctores) {
    var ints = intervalosDeAtencion(e, d);
    final cerrado = ints.isEmpty;
    if (!cerrado) todosCerrados = false;
    for (final b in bloqueosDelDia) {
      if (b.doctorId == null || b.doctorId == d) {
        ints = restar(ints, b.inicio, b.fin);
      }
    }
    if (!cerrado && ints.isEmpty) algunoAbiertoPeroBloqueado = true;
    for (final c in e.citas) {
      if (c.activa && c.doctorId == d) ints = restar(ints, c.inicio, c.fin);
    }
    if (hoy) {
      final desde = _redondearArriba(e.ahora!, pasoMinutos);
      ints = restar(
          ints, DateTime.fromMillisecondsSinceEpoch(0, isUtc: true), desde);
    }
    if (pasado) ints = const [];
    final huecos = ints.where((i) => i.duracion >= minLongitud).toList()
      ..sort((a, b) => a.inicio.compareTo(b.inicio));
    final tramos = <Intervalo>[];
    for (final h in huecos) {
      var t = h.inicio;
      // Horas de inicio válidas para una cita de [largo] minutos, cada 30 min (§8.1).
      while (!t.add(Duration(minutes: largo)).isAfter(h.fin)) {
        tramos.add(Intervalo(t, t.add(Duration(minutes: largo))));
        t = t.add(const Duration(minutes: tramoMinutos));
      }
    }
    porDoctor[d] =
        EspaciosDoctor(huecos: huecos, tramos: tramos, cerrado: cerrado);
  }

  // "Todos": unión por tramo con los doctores disponibles, en el orden de e.doctores.
  final mapa =
      <Intervalo, List<String>>{}; // clave: tramo (inicio y fin = inicio + L)
  for (final d in e.doctores) {
    for (final t in porDoctor[d]!.tramos) {
      mapa.putIfAbsent(t, () => []).add(d);
    }
  }
  final todos = (mapa.entries.toList()
        ..sort((a, b) => a.key.inicio.compareTo(b.key.inicio)))
      .map((en) => TramoTodos(en.key, en.value))
      .toList();

  final conjunto = e.doctores.toSet();
  final activas = e.citas
      .where((c) =>
          c.activa &&
          conjunto.contains(c.doctorId) &&
          !c.inicio.isBefore(dia0) &&
          c.inicio.isBefore(dia1))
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
    bloqueos: {
      for (final b in bloqueosDelDia)
        if (b.tipo != null &&
            (b.doctorId == null || conjunto.contains(b.doctorId)))
          b.tipo!,
    }.toList(),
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
  final z = base.zona;
  if (d == null || !d.abierto) {
    motivos.add(MotivoFuera.cerrado);
  } else if (inicio.isBefore(z.aUtc(base.fecha, d.apertura)) ||
      fin.isAfter(z.aUtc(base.fecha, d.cierre))) {
    motivos.add(MotivoFuera.cerrado);
  }
  final pi = d?.pausaInicio, pf = d?.pausaFin;
  if (d != null && d.abierto && pi != null && pf != null) {
    final pIni = z.aUtc(base.fecha, pi), pFin = z.aUtc(base.fecha, pf);
    if (inicio.isBefore(pFin) && fin.isAfter(pIni)) {
      motivos.add(MotivoFuera.pausa);
    }
  }
  for (final b in base.bloqueos) {
    if ((b.doctorId == null || b.doctorId == doctorId) &&
        inicio.isBefore(b.fin) &&
        fin.isAfter(b.inicio)) {
      motivos.add(MotivoFuera.bloqueo);
      break;
    }
  }
  return motivos;
}

/// Sugerencias (§8.3): recorre el día local de [desde] y 14 más, toma las horas de inicio válidas
/// para [duracionMin], las ordena por cercanía a [instante] (empate: la más temprana), toma [n]
/// y las devuelve ordenadas por hora como `[inicio, inicio + L)`.
List<Intervalo> sugerencias({
  required EntradaEspacios base,
  required String doctorId,
  required DateTime desde, // fecha local
  required int duracionMin,
  DateTime? instante, // hora pedida (UTC); por defecto, el inicio del día
  int n = 3,
}) {
  final candidatos = <Intervalo>[];
  for (var i = 0; i <= horizonteSugerenciasDias; i++) {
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
    candidatos.addAll(r.porDoctor[doctorId]!.tramos);
  }
  final ref = instante ?? base.zona.inicioDelDiaUtc(desde);
  int dist(Intervalo t) => t.inicio.difference(ref).inMilliseconds.abs();
  candidatos.sort((a, b) {
    final c = dist(a).compareTo(dist(b));
    return c != 0 ? c : a.inicio.compareTo(b.inicio);
  });
  return (candidatos.take(n).toList())
    ..sort((a, b) => a.inicio.compareTo(b.inicio));
}

/// Sillones activos sin cita activa que se cruce con `[inicio, fin)` (AG-24).
List<String> sillonesLibres({
  required List<String> sillonesActivos,
  required List<
          ({
            String? sillonId,
            DateTime inicio,
            DateTime fin,
            bool activa,
            String id
          })>
      citas,
  required DateTime inicio,
  required DateTime fin,
  String? ignorarCitaId,
}) {
  return sillonesActivos.where((s) {
    return !citas.any((c) =>
        c.activa &&
        c.sillonId == s &&
        c.id != ignorarCitaId &&
        c.inicio.isBefore(fin) &&
        c.fin.isAfter(inicio));
  }).toList();
}
