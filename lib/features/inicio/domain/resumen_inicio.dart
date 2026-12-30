import '../../agenda/domain/formato.dart';

/// Resumen de la pantalla de inicio del personal (`GET /inicio/resumen`, contrato
/// `DentApp-BackEnd/docs/api/inicio.md`). Solo vive en memoria: nunca se guarda en disco.
///
/// Un campo obligatorio ausente o de tipo distinto lanza `TypeError`/`FormatException`; la capa de datos
/// lo convierte en un fallo de servidor. `finanzas` es opcional: el servidor la omite para quien no puede verla.
class ResumenInicio {
  const ResumenInicio({
    required this.generadoEn,
    required this.nombreUsuario,
    required this.rol,
    required this.nombreClinica,
    required this.hoy,
    required this.pendientes,
    required this.finanzas,
    required this.pacientes,
    required this.semana,
  });

  final DateTime generadoEn;
  final String nombreUsuario;
  final String rol;
  final String nombreClinica;
  final HoyInicio hoy;
  final PendientesInicio pendientes;
  final FinanzasInicio? finanzas;
  final PacientesInicio pacientes;
  final List<DiaSemanaInicio> semana;

  factory ResumenInicio.desde(Map<String, dynamic> j) {
    final usuario = _mapa(j['usuario']);
    final semana = j['semana'] as List;
    return ResumenInicio(
      generadoEn: DateTime.parse(j['generadoEn'] as String),
      nombreUsuario: usuario['nombre'] as String,
      rol: usuario['rol'] as String,
      nombreClinica: _mapa(j['clinica'])['nombre'] as String,
      hoy: HoyInicio.desde(_mapa(j['hoy'])),
      pendientes: PendientesInicio.desde(_mapa(j['pendientes'])),
      finanzas: j['finanzas'] == null
          ? null
          : FinanzasInicio.desde(_mapa(j['finanzas'])),
      pacientes: PacientesInicio.desde(_mapa(j['pacientes'])),
      semana: [for (final d in semana) DiaSemanaInicio.desde(_mapa(d))],
    );
  }
}

Map<String, dynamic> _mapa(Object? x) => Map<String, dynamic>.from(x as Map);

class HoyInicio {
  const HoyInicio({
    required this.fecha,
    required this.citasTotal,
    required this.citasPendientes,
    required this.citasAtendidas,
    required this.citasNoAsistio,
    required this.citasCanceladas,
    required this.proximasCitas,
  });

  /// Fecha local de la clínica (sin hora, en UTC para no depender de la zona del teléfono).
  final DateTime fecha;
  final int citasTotal;
  final int citasPendientes;
  final int citasAtendidas;
  final int citasNoAsistio;
  final int citasCanceladas;
  final List<ProximaCitaInicio> proximasCitas;

  factory HoyInicio.desde(Map<String, dynamic> j) => HoyInicio(
        fecha: fechaDe(j['fecha'] as String),
        citasTotal: j['citasTotal'] as int,
        citasPendientes: j['citasPendientes'] as int,
        citasAtendidas: j['citasAtendidas'] as int,
        citasNoAsistio: j['citasNoAsistio'] as int,
        citasCanceladas: j['citasCanceladas'] as int,
        proximasCitas: [
          for (final c in j['proximasCitas'] as List)
            ProximaCitaInicio.desde(_mapa(c))
        ],
      );
}

class ProximaCitaInicio {
  const ProximaCitaInicio({
    required this.id,
    required this.hora,
    required this.pacienteNombre,
    required this.motivo,
    required this.estado,
    required this.sillon,
    required this.doctorNombre,
  });

  final String id;

  /// Hora local de la clínica, ya en formato de pantalla ("9:45 a. m.").
  final String hora;
  final String pacienteNombre;
  final String? motivo;
  final String estado;
  final String? sillon;
  final String doctorNombre;

  factory ProximaCitaInicio.desde(Map<String, dynamic> j) => ProximaCitaInicio(
        id: j['id'] as String,
        hora: horaDe(j['hora'] as String),
        pacienteNombre: j['pacienteNombre'] as String,
        motivo: j['motivo'] as String?,
        estado: j['estado'] as String,
        sillon: j['sillon'] as String?,
        doctorNombre: j['doctorNombre'] as String,
      );
}

class PendientesInicio {
  const PendientesInicio({
    required this.comprobantesPorRevisar,
    required this.solicitudesAccesoPortal,
    required this.citasPorAceptar,
  });
  final int comprobantesPorRevisar;
  final int solicitudesAccesoPortal;
  final int citasPorAceptar;

  factory PendientesInicio.desde(Map<String, dynamic> j) => PendientesInicio(
        comprobantesPorRevisar: j['comprobantesPorRevisar'] as int,
        solicitudesAccesoPortal: j['solicitudesAccesoPortal'] as int,
        citasPorAceptar: j['citasPorAceptar'] as int,
      );
}

class FinanzasInicio {
  const FinanzasInicio({
    required this.cobradoHoyCentavos,
    required this.cobradoMesCentavos,
    required this.saldoPendienteCentavos,
    required this.moneda,
  });
  final int cobradoHoyCentavos;
  final int cobradoMesCentavos;
  final int saldoPendienteCentavos;
  final String moneda;

  factory FinanzasInicio.desde(Map<String, dynamic> j) => FinanzasInicio(
        cobradoHoyCentavos: centavosDe(j['cobradoHoy'] as String),
        cobradoMesCentavos: centavosDe(j['cobradoMes'] as String),
        saldoPendienteCentavos: centavosDe(j['saldoPendienteTotal'] as String),
        moneda: j['moneda'] as String,
      );
}

class PacientesInicio {
  const PacientesInicio({required this.nuevosMes, required this.totalActivos});
  final int nuevosMes;
  final int totalActivos;

  factory PacientesInicio.desde(Map<String, dynamic> j) => PacientesInicio(
        nuevosMes: j['nuevosMes'] as int,
        totalActivos: j['totalActivos'] as int,
      );
}

class DiaSemanaInicio {
  const DiaSemanaInicio({required this.fecha, required this.citas});
  final DateTime fecha;
  final int citas;

  factory DiaSemanaInicio.desde(Map<String, dynamic> j) => DiaSemanaInicio(
        fecha: fechaDe(j['fecha'] as String),
        citas: j['citas'] as int,
      );
}

/// `aaaa-mm-dd` -> fecha sin hora (UTC). Otro formato lanza `FormatException`.
DateTime fechaDe(String s) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s)) {
    throw FormatException('fecha', s);
  }
  return DateTime.parse('${s}T00:00:00Z');
}

/// `HH:mm` local -> "9:45 a. m.".
String horaDe(String s) {
  final m = RegExp(r'^(\d{2}):(\d{2})$').firstMatch(s);
  if (m == null) throw FormatException('hora', s);
  return hora12(DateTime(2000, 1, 1, int.parse(m[1]!), int.parse(m[2]!)));
}

/// "230.00" -> 23000. Montos del API: string decimal con hasta 2 decimales (el saldo puede no ser negativo).
int centavosDe(String s) {
  final c = parseQuetzales(s);
  if (c == null) throw FormatException('monto', s);
  return c;
}

/// Texto de saludo según la hora local de la clínica (0-23).
String saludoPorHora(int hora) {
  if (hora < 12) return 'Buenos días';
  if (hora < 19) return 'Buenas tardes';
  return 'Buenas noches';
}

final _titulo = RegExp(r'^\s*(dra?|doctora?)\.?(\s+|$)', caseSensitive: false);

/// Nombre para el saludo, sin «Dr./Dra.» (decisión del CTO). Vacío si no queda nombre.
String nombreParaSaludo(String nombre) {
  var n = nombre.trim();
  while (_titulo.hasMatch(n)) {
    n = n.replaceFirst(_titulo, '');
  }
  return n.trim();
}

/// Saludo completo: "Buenos días, Ana López" o "Buenos días" si no hay nombre.
String saludo(String nombre, int hora) {
  final n = nombreParaSaludo(nombre);
  return n.isEmpty ? saludoPorHora(hora) : '${saludoPorHora(hora)}, $n';
}
