import '../../agenda/domain/formato.dart';
import '../../pagos/domain/abono.dart';

/// Datos del portal que ve el **personal** (contrato §7). Todo vive solo en memoria y en línea:
/// ni ObjectBox, ni el almacén seguro, ni disco. Los nombres son datos de pacientes: nunca van a logs.

String _texto(Object? v) => v is String ? v : '';

DateTime _fecha(Object? v) {
  final f = DateTime.tryParse(_texto(v));
  if (f == null) throw const FormatException('fecha');
  return f.toUtc();
}

/// `{ id, nombres, apellidos }`: nunca celular, correo ni id de cuenta (lo garantiza el servidor).
class PacienteRef {
  const PacienteRef(this.id, this.nombres, this.apellidos);
  factory PacienteRef.desde(Object? j) {
    if (j is! Map) throw const FormatException('paciente');
    return PacienteRef(
        _texto(j['id']), _texto(j['nombres']), _texto(j['apellidos']));
  }
  final String id;
  final String nombres;
  final String apellidos;
  String get nombreCompleto => '$nombres $apellidos'.trim();
}

/// Solicitud de cuenta del portal pendiente (aviso `solicitudesPortal`). El móvil solo la **lee**:
/// aprobar o denegar (con verificación de identidad) se hace en la web.
class SolicitudCuentaAviso {
  const SolicitudCuentaAviso(
      {required this.id,
      required this.tipo,
      required this.nombres,
      required this.apellidos,
      required this.creadoEn,
      required this.vencida72h});
  factory SolicitudCuentaAviso.desde(Map<String, dynamic> j) =>
      SolicitudCuentaAviso(
        id: _texto(j['id']),
        tipo: _texto(j['tipo']),
        nombres: _texto(j['nombres']),
        apellidos: _texto(j['apellidos']),
        creadoEn: _fecha(j['creadoEn']),
        vencida72h: j['vencida72h'] == true,
      );
  final String id;

  /// `TITULAR` o `TUTOR`.
  final String tipo;
  final String nombres;
  final String apellidos;
  final DateTime creadoEn;

  /// Sin atender hace más de 72 h.
  final bool vencida72h;
  String get nombreCompleto => '$nombres $apellidos'.trim();
  String get etiquetaTipo => tipo == 'TUTOR' ? 'Tutor de un menor' : 'Titular';
}

/// Cita `SOLICITADA` con inicio en las próximas 24 h o ya pasada (aviso `citasSinPago`).
/// Sigue apartada y **nunca** se cancela sola.
class CitaSinPagoAviso {
  const CitaSinPagoAviso(
      {required this.citaId,
      required this.inicio,
      required this.doctorId,
      required this.paciente,
      required this.comprobantePendiente});
  factory CitaSinPagoAviso.desde(Map<String, dynamic> j) => CitaSinPagoAviso(
        citaId: _texto(j['citaId']),
        inicio: _fecha(j['inicio']),
        doctorId: _texto(j['doctorId']),
        paciente: PacienteRef.desde(j['paciente']),
        comprobantePendiente: j['comprobantePendiente'] == true,
      );
  final String citaId;
  final DateTime inicio;
  final String doctorId;
  final PacienteRef paciente;

  /// «Comprobante por validar» (true) o «Reserva sin pagar» (false).
  final bool comprobantePendiente;
}

/// Lo que el móvil usa de `GET /avisos` (las demás secciones son de la web o de otros roles).
class AvisosPortal {
  const AvisosPortal({required this.solicitudes, required this.citasSinPago});
  factory AvisosPortal.desde(Map<String, dynamic> j) {
    List<T> lista<T>(String clave, T Function(Map<String, dynamic>) f) => [
          for (final x in (j[clave] as List?) ?? const [])
            if (x is Map) f(Map<String, dynamic>.from(x))
        ];
    return AvisosPortal(
      solicitudes: lista('solicitudesPortal', SolicitudCuentaAviso.desde),
      citasSinPago: lista('citasSinPago', CitaSinPagoAviso.desde),
    );
  }
  final List<SolicitudCuentaAviso> solicitudes;
  final List<CitaSinPagoAviso> citasSinPago;
}

/// Motivos de rechazo de un comprobante (enum cerrado del servidor).
enum MotivoRechazoComprobante {
  ilegible,
  montoIncorrecto,
  depositoNoEncontrado,
  otro
}

extension MotivoRechazoComprobanteX on MotivoRechazoComprobante {
  String get api => switch (this) {
        MotivoRechazoComprobante.ilegible => 'ILEGIBLE',
        MotivoRechazoComprobante.montoIncorrecto => 'MONTO_INCORRECTO',
        MotivoRechazoComprobante.depositoNoEncontrado =>
          'DEPOSITO_NO_ENCONTRADO',
        MotivoRechazoComprobante.otro => 'OTRO',
      };
  String get etiqueta => switch (this) {
        MotivoRechazoComprobante.ilegible => 'Ilegible',
        MotivoRechazoComprobante.montoIncorrecto => 'Monto incorrecto',
        MotivoRechazoComprobante.depositoNoEncontrado =>
          'No encontré el depósito',
        MotivoRechazoComprobante.otro => 'Otro',
      };
}

/// Comprobante que subió el paciente (`GET /admin-portal/comprobantes`). Ante diferencias con el
/// contrato manda el código del backend: la lista también trae `version` (la `versionEsperada`).
class ComprobantePendiente {
  const ComprobantePendiente({
    required this.id,
    required this.version,
    required this.citaId,
    required this.citaInicio,
    required this.doctorId,
    required this.paciente,
    required this.monto,
    required this.pagadoEn,
    required this.medio,
    required this.referencia,
    required this.archivoId,
  });

  factory ComprobantePendiente.desde(Map<String, dynamic> j) {
    final cita = j['cita'];
    if (cita is! Map) throw const FormatException('cita');
    final monto = parseQuetzales(_texto(j['monto']));
    final version = j['version'];
    if (monto == null || version is! int) {
      throw const FormatException('comprobante');
    }
    return ComprobantePendiente(
      id: _texto(j['id']),
      version: version,
      citaId: _texto(cita['id']),
      citaInicio: _fecha(cita['inicio']),
      doctorId: _texto(cita['doctorId']),
      paciente: PacienteRef.desde(j['paciente']),
      monto: monto,
      pagadoEn: _fecha(j['pagadoEn']),
      medio: _texto(j['medio']),
      referencia: _texto(j['referencia']),
      archivoId: _texto(j['archivoId']),
    );
  }

  final String id;
  final int version;
  final String citaId;
  final DateTime citaInicio;
  final String doctorId;
  final PacienteRef paciente;
  final int monto;
  final DateTime pagadoEn;
  final String medio;
  final String referencia;
  final String archivoId;
}

/// Medios que admite un comprobante: nunca efectivo (hay una imagen de un depósito o transferencia).
List<MedioPago> get mediosDeComprobante => [
      for (final m in MedioPago.values)
        if (m != MedioPago.efectivo) m
    ];

MedioPago medioDe(String api) => MedioPago.values
    .firstWhere((m) => m.api == api, orElse: () => MedioPago.transferencia);
