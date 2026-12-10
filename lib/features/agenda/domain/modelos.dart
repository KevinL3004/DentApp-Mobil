import '../../../core/time/zona.dart';
import 'espacios.dart';
import 'formato.dart';

/// Vistas de solo lectura sobre los documentos (JSON con la forma del API,
/// montos como string "200.00"). Las claves que empiezan con `_` son locales.
typedef Doc = Map<String, dynamic>;

enum Rol { doctor, encargada, asistente }

Rol? rolDe(String? s) => switch (s) {
      'DOCTOR' => Rol.doctor,
      'ASISTENTE_ENCARGADA' => Rol.encargada,
      'ASISTENTE' => Rol.asistente,
      _ => null,
    };

extension RolX on Rol {
  /// G = gestores (DOCTOR, ASISTENTE_ENCARGADA).
  bool get esGestor => this != Rol.asistente;
}

DateTime? _fecha(Object? v) => v == null ? null : DateTime.parse(v as String).toUtc();

const estadosActivos = {'AGENDADA', 'CONFIRMADA'};
const estadosFinales = {'ATENDIDA', 'NO_ASISTIO', 'CANCELADA'};

class Cita {
  Cita(this.j);
  final Doc j;
  String get id => j['id'] as String;
  int get version => (j['version'] as int?) ?? 0;
  String get pacienteId => j['pacienteId'] as String;
  String get doctorId => j['doctorId'] as String;
  String? get sillonId => j['sillonId'] as String?;
  DateTime get inicio => _fecha(j['inicio'])!;
  DateTime get fin => _fecha(j['fin'])!;
  int get duracionMin => j['duracionMin'] as int;
  String? get motivo => j['motivo'] as String?;
  String get estado => j['estado'] as String;
  bool get activa => estadosActivos.contains(estado);
  bool get esFinal => estadosFinales.contains(estado);
  String? get conflicto => j['conflicto'] as String?;
  bool get sobrecupo => j['sobrecupo'] == true;
  String? get sobrecupoMotivo => j['sobrecupoMotivo'] as String?;
  bool get fueraDeHorario => j['fueraDeHorario'] == true;
  bool get esPrimeraCita => j['esPrimeraCita'] == true;
  int get reprogramaciones => (j['reprogramaciones'] as int?) ?? 0;
  String get confirmacionRespuesta => (j['confirmacionRespuesta'] as String?) ?? 'SIN_RESPUESTA';
  String? get confirmacionMedio => j['confirmacionMedio'] as String?;
  DateTime? get confirmacionEn => _fecha(j['confirmacionEn']);
  String get avisoEstado => (j['avisoEstado'] as String?) ?? 'NO_REQUIERE';
  String? get avisoMotivo => j['avisoMotivo'] as String?;
  String? get avisoMedio => j['avisoMedio'] as String?;
  DateTime? get avisoEn => _fecha(j['avisoEn']);
  String? get canceladaPor => j['canceladaPor'] as String?;
  String? get creadoPorId => j['creadoPorId'] as String?;
  DateTime? get creadoEn => _fecha(j['creadoEn']);
  String? get reprogramadaDesdeId => j['reprogramadaDesdeId'] as String?;
  bool get pendiente => j['_pendiente'] == true;
  bool get conflictoSync => j['_conflictoSync'] == true;
  CitaEsp get esp => CitaEsp(doctorId: doctorId, inicio: inicio, fin: fin, estado: estado);
}

class Paciente {
  Paciente(this.j);
  final Doc j;
  String get id => j['id'] as String;
  int get version => (j['version'] as int?) ?? 0;
  String get nombres => (j['nombres'] as String?) ?? '';
  String get apellidos => (j['apellidos'] as String?) ?? '';
  String get nombreCompleto => '$nombres $apellidos'.trim();
  String get telefono => (j['telefono'] as String?) ?? '';
  String? get fechaNacimiento => j['fechaNacimiento'] as String?;
  String? get origenId => j['origenId'] as String?;
  String? get origenTexto => j['origenTexto'] as String?;
  String? get campanaOrigen => j['campanaOrigen'] as String?;
  bool? get aceptaWhatsapp => j['aceptaWhatsapp'] as bool?;
  String? get nota => j['nota'] as String?;
  DateTime? get creadoEn => _fecha(j['creadoEn']);
  bool get esNuevo => j['primeraAtencionEn'] == null;
  bool get pendiente => j['_pendiente'] == true;
}

class Cargo {
  Cargo(this.j);
  final Doc j;
  String get id => j['id'] as String;
  int get version => (j['version'] as int?) ?? 0;
  String get pacienteId => j['pacienteId'] as String;
  String? get citaId => j['citaId'] as String?;
  String get tipo => j['tipo'] as String; // ANTICIPO | CANCELACION
  String get origen => (j['origen'] as String?) ?? '';
  int get monto => parseQuetzales(j['monto'] as String)!;
  int get montoSugerido => parseQuetzales((j['montoSugerido'] ?? j['monto']) as String)!;
  String get estado => j['estado'] as String;
  String? get exoneradoMotivo => j['exoneradoMotivo'] as String?;
  bool get pendiente => j['_pendiente'] == true;
}

class Pago {
  Pago(this.j);
  final Doc j;
  String get id => j['id'] as String;
  int get version => (j['version'] as int?) ?? 0;
  String get cargoId => j['cargoId'] as String;
  String get pacienteId => (j['pacienteId'] as String?) ?? '';
  int get monto => parseQuetzales(j['monto'] as String)!;
  DateTime get pagadoEn => _fecha(j['pagadoEn'])!;
  String get medio => j['medio'] as String;
  String? get referencia => j['referencia'] as String?;
  bool get anulado => j['anuladoEn'] != null;
  bool get pendiente => j['_pendiente'] == true;
}

class Bloqueo {
  Bloqueo(this.j);
  final Doc j;
  String get id => j['id'] as String;
  int get version => (j['version'] as int?) ?? 0;
  String? get doctorId => j['doctorId'] as String?;
  DateTime get inicio => _fecha(j['inicio'])!;
  DateTime get fin => _fecha(j['fin'])!;
  String get tipo => j['tipo'] as String;
  String? get motivoTexto => j['motivoTexto'] as String?;
  bool get conflicto => j['conflicto'] == true;
  bool get pendiente => j['_pendiente'] == true;
  BloqueoEsp get esp => BloqueoEsp(doctorId: doctorId, inicio: inicio, fin: fin, tipo: tipo);

  String get etiqueta {
    const nombres = {
      'FERIADO': 'Feriado', 'VACACIONES': 'Vacaciones', 'CURSO': 'Curso',
      'PERSONAL': 'Personal', 'OTRO': 'Otro', 'GOOGLE': 'Ocupado (Google)',
    };
    final base = nombres[tipo] ?? tipo;
    final m = motivoTexto;
    return m != null && m.isNotEmpty ? '$base: $m' : base;
  }
}

class Sillon {
  Sillon(this.j);
  final Doc j;
  String get id => j['id'] as String;
  String get nombre => j['nombre'] as String;
  bool get activo => j['activo'] != false;
}

class Entrada {
  Entrada(this.j);
  final Doc j;
  String get id => j['id'] as String;
  String get catalogo => j['catalogo'] as String;
  String get codigo => (j['codigo'] as String?) ?? '';
  String get nombre => j['nombre'] as String;
  int get orden => (j['orden'] as int?) ?? 0;
  bool get activo => j['activo'] != false;
  bool get pideTexto => j['pideTexto'] == true;
}

class UsuarioAgenda {
  UsuarioAgenda(this.j);
  final Doc j;
  String get id => j['id'] as String;
  String get nombre => j['nombre'] as String;
  String get rol => j['rol'] as String;
  bool get activo => j['activo'] != false;
  bool get esDoctor => rol == 'DOCTOR';
}

class ClinicaCfg {
  ClinicaCfg(this.j);
  final Doc j;
  String get nombre => (j['nombre'] as String?) ?? 'la clínica';
  String get zonaHoraria => (j['zonaHoraria'] as String?) ?? Zona.guatemala;
  int get montoAnticipo => parseQuetzales((j['montoAnticipo'] as String?) ?? '200.00') ?? 20000;
  int get montoCancelacion => parseQuetzales((j['montoCancelacion'] as String?) ?? '100.00') ?? 10000;
  bool get horarioProvisional => j['horarioProvisional'] == true;
}

List<DiaHorario> diasDe(Object? dias) =>
    (dias as List).map((e) => DiaHorario.fromJson(Map<String, dynamic>.from(e as Map))).toList();

/// Texto "9:00 a. m. a 9:30 a. m." de una cita en hora de la clínica.
String rangoCita(Zona z, Cita c) => rangoHoras(z.local(c.inicio), z.local(c.fin));
