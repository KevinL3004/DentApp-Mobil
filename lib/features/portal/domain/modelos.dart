/// Modelos del portal del paciente (contrato `docs/api/lanzamiento.md` §8). Solo viven en memoria:
/// nada de esto se guarda en el teléfono (portal 100 % en línea, PP-16b).
library;

import '../../pagos/domain/dinero.dart';
import '../../plan_tratamiento/domain/plan.dart';

typedef Json = Map<String, dynamic>;

/// Tokens del portal. El refresh viaja en el cuerpo (cliente MOVIL).
class TokensPortal {
  const TokensPortal({
    required this.accessToken,
    required this.refreshToken,
    required this.debeCambiarPassword,
  });

  factory TokensPortal.desde(Json j) {
    final a = j['accessToken'];
    final r = j['refreshToken'];
    if (a is! String || r is! String) throw const FormatException('tokens');
    return TokensPortal(
        accessToken: a,
        refreshToken: r,
        debeCambiarPassword: j['debeCambiarPassword'] == true);
  }

  final String accessToken;
  final String refreshToken;
  final bool debeCambiarPassword;
}

int _centavos(Object? v) {
  final c = centavosDeApi(v);
  if (c == null) throw const FormatException('monto');
  return c;
}

String _texto(Object? v) {
  if (v is! String) throw const FormatException('texto');
  return v;
}

DateTime _instante(Object? v) {
  final d = v is String ? DateTime.tryParse(v) : null;
  if (d == null) throw const FormatException('fecha');
  return d.toUtc();
}

List<Json> _lista(Object? v) => [
      for (final e in (v as List? ?? const []))
        if (e is Map) Map<String, dynamic>.from(e)
    ];

class EnlacePortal {
  const EnlacePortal({
    required this.enlaceId,
    required this.clinicaNombre,
    required this.clinicaTelefono,
    required this.relacion,
    required this.pacienteNombres,
    required this.suspendido,
  });

  factory EnlacePortal.desde(Json j) {
    final c = j['clinica'] is Map
        ? Map<String, dynamic>.from(j['clinica'] as Map)
        : <String, dynamic>{};
    final p = j['paciente'] is Map
        ? Map<String, dynamic>.from(j['paciente'] as Map)
        : <String, dynamic>{};
    return EnlacePortal(
      enlaceId: _texto(j['enlaceId']),
      clinicaNombre: (c['nombre'] as String?) ?? 'Tu clínica',
      clinicaTelefono: c['telefono'] as String?,
      relacion: (j['relacion'] as String?) ?? 'TITULAR',
      pacienteNombres: (p['nombres'] as String?) ?? '',
      suspendido: j['suspendido'] == true,
    );
  }

  final String enlaceId;
  final String clinicaNombre;
  final String? clinicaTelefono;

  /// `TITULAR` o `TUTOR`.
  final String relacion;
  final String pacienteNombres;
  final bool suspendido;

  bool get esTutor => relacion == 'TUTOR';
}

class SolicitudCuenta {
  const SolicitudCuenta({required this.clinicaNombre, required this.estado});
  final String clinicaNombre;

  /// `PENDIENTE`, `DENEGADA` o `VENCIDA`.
  final String estado;
}

class CuentaPortal {
  const CuentaPortal({
    required this.nombres,
    required this.apellidos,
    required this.celular,
    required this.correo,
    required this.enlaces,
    required this.solicitudes,
  });

  factory CuentaPortal.desde(Json j) => CuentaPortal(
        nombres: (j['nombres'] as String?) ?? '',
        apellidos: (j['apellidos'] as String?) ?? '',
        celular: j['celular'] as String?,
        correo: j['correo'] as String?,
        enlaces: [for (final e in _lista(j['enlaces'])) EnlacePortal.desde(e)],
        solicitudes: [
          for (final s in _lista(j['solicitudes']))
            SolicitudCuenta(
                clinicaNombre: (s['clinicaNombre'] as String?) ?? '',
                estado: (s['estado'] as String?) ?? 'PENDIENTE')
        ],
      );

  final String nombres;
  final String apellidos;
  final String? celular;
  final String? correo;
  final List<EnlacePortal> enlaces;
  final List<SolicitudCuenta> solicitudes;

  List<EnlacePortal> get vigentes => [
        for (final e in enlaces)
          if (!e.suspendido) e
      ];
}

/// `GET /portal/enlaces/:e/configuracion`.
class ConfiguracionPortal {
  const ConfiguracionPortal({
    required this.montoReserva,
    required this.esNuevo,
    required this.montoAnticipo,
    required this.mediosPago,
    required this.telefono,
    required this.anticipacionMinHoras,
  });

  factory ConfiguracionPortal.desde(Json j) => ConfiguracionPortal(
        montoReserva: _centavos(j['montoReserva']),
        esNuevo: j['esNuevo'] == true,
        montoAnticipo: _centavos(j['montoAnticipo'] ?? '0.00'),
        mediosPago: j['mediosPago'] as String?,
        telefono: j['telefono'] as String?,
        anticipacionMinHoras: (j['anticipacionMinHoras'] as int?) ?? 0,
      );

  final int montoReserva;
  final bool esNuevo;
  final int montoAnticipo;

  /// Texto libre de la clínica (≤ 500); se muestra tal cual, sin enlaces.
  final String? mediosPago;
  final String? telefono;
  final int anticipacionMinHoras;

  /// Lo que el paciente paga al apartar: anticipo si es nuevo, si no la reserva.
  int get montoAPagar => esNuevo ? montoAnticipo : montoReserva;
}

class DoctorPortal {
  const DoctorPortal(this.id, this.nombre);
  final String id;
  final String nombre;
}

class TramoPortal {
  const TramoPortal(this.inicio, this.doctorIds);
  final DateTime inicio;
  final List<String> doctorIds;
}

class DiaEspacios {
  const DiaEspacios(this.fecha, this.tramos);

  /// `YYYY-MM-DD` (día de la clínica).
  final String fecha;
  final List<TramoPortal> tramos;
}

DiaEspacios diaEspaciosDe(Json j) => DiaEspacios(_texto(j['fecha']), [
      for (final t in _lista(j['tramos']))
        TramoPortal(_instante(t['inicio']), [
          for (final d in (t['doctorIds'] as List? ?? const []))
            if (d is String) d
        ])
    ]);

enum EstadoCita {
  apartadaPagoPendiente,
  apartadaEnRevision,
  agendada,
  confirmada,
  atendida,
  noAsistio,
  cancelada,
  desconocido,
}

EstadoCita estadoCitaDe(Object? v) => switch (v) {
      'APARTADA_PAGO_PENDIENTE' => EstadoCita.apartadaPagoPendiente,
      'APARTADA_EN_REVISION' => EstadoCita.apartadaEnRevision,
      'AGENDADA' => EstadoCita.agendada,
      'CONFIRMADA' => EstadoCita.confirmada,
      'ATENDIDA' => EstadoCita.atendida,
      'NO_ASISTIO' => EstadoCita.noAsistio,
      'CANCELADA' => EstadoCita.cancelada,
      _ => EstadoCita.desconocido,
    };

class CobroPendiente {
  const CobroPendiente(
      {required this.id, required this.tipo, required this.monto});
  final String id;

  /// `RESERVA` o `ANTICIPO`.
  final String tipo;
  final int monto;
}

class ComprobanteCita {
  const ComprobanteCita({required this.estado, this.motivoRechazo});

  /// `PENDIENTE` o `RECHAZADO` (el validado no se envía).
  final String estado;
  final String? motivoRechazo;
  bool get rechazado => estado == 'RECHAZADO';
}

class CitaPortal {
  const CitaPortal({
    required this.id,
    required this.inicio,
    required this.fin,
    required this.doctorNombre,
    required this.estado,
    required this.cobro,
    required this.comprobante,
  });

  factory CitaPortal.desde(Json j) {
    final d = j['doctor'] is Map
        ? Map<String, dynamic>.from(j['doctor'] as Map)
        : <String, dynamic>{};
    final c = j['cobroPendiente'];
    final k = j['comprobante'];
    return CitaPortal(
      id: _texto(j['id']),
      inicio: _instante(j['inicio']),
      fin: _instante(j['fin']),
      doctorNombre: d['nombre'] as String?,
      estado: estadoCitaDe(j['estadoPortal']),
      cobro: c is Map
          ? CobroPendiente(
              id: _texto(c['id']),
              tipo: _texto(c['tipo']),
              monto: _centavos(c['monto']))
          : null,
      comprobante: k is Map
          ? ComprobanteCita(
              estado: _texto(k['estado']),
              motivoRechazo: k['motivoRechazo'] as String?)
          : null,
    );
  }

  final String id;
  final DateTime inicio;
  final DateTime fin;
  final String? doctorNombre;
  final EstadoCita estado;
  final CobroPendiente? cobro;
  final ComprobanteCita? comprobante;

  bool get esApartada =>
      estado == EstadoCita.apartadaPagoPendiente ||
      estado == EstadoCita.apartadaEnRevision;

  /// Apartada cuya hora ya pasó sin que la clínica la resolviera: el paciente solo puede verla.
  bool horaPasada(DateTime ahora) => esApartada && !fin.isAfter(ahora);

  /// Puede subir (otro) comprobante: apartada, sin uno en revisión y con la hora por venir.
  bool puedeSubirComprobante(DateTime ahora) =>
      estado == EstadoCita.apartadaPagoPendiente && !horaPasada(ahora);
}

class PerfilPortal {
  const PerfilPortal({
    required this.nombres,
    required this.apellidos,
    required this.telefono,
    required this.correo,
    required this.fechaNacimiento,
    required this.ocupacion,
    required this.dpiParcial,
  });

  factory PerfilPortal.desde(Json j) => PerfilPortal(
        nombres: _texto(j['nombres']),
        apellidos: (j['apellidos'] as String?) ?? '',
        telefono: j['telefono'] as String?,
        correo: j['correo'] as String?,
        fechaNacimiento: j['fechaNacimiento'] as String?,
        ocupacion: j['ocupacion'] as String?,
        dpiParcial: j['dpiParcial'] as String?,
      );

  final String nombres;
  final String apellidos;
  final String? telefono;
  final String? correo;

  /// `YYYY-MM-DD`.
  final String? fechaNacimiento;
  final String? ocupacion;

  /// Ya viene enmascarado del servidor; no se reconstruye.
  final String? dpiParcial;
}

class HistoriaPortal {
  const HistoriaPortal(
      {required this.existe, required this.datos, required this.alertas});

  factory HistoriaPortal.desde(Json j) => HistoriaPortal(
        existe: j['existe'] == true,
        datos: {
          for (final k in const [
            'antecedentesMedicos',
            'alergias',
            'medicamentos'
          ])
            if (j[k] != null) k: j[k]
        },
        alertas: [
          for (final a in (j['alertas'] as List? ?? const []))
            if (a is String) a
        ],
      );

  final bool existe;

  /// Solo los bloques que el servidor permite al paciente.
  final Json datos;

  /// Claves de las alertas con `visiblePaciente`.
  final List<String> alertas;
}

class AdendaPortal {
  const AdendaPortal(this.texto, this.creadoEn);
  final String texto;
  final DateTime? creadoEn;
}

class NotaPortal {
  const NotaPortal({
    required this.id,
    required this.fechaAtencion,
    required this.doctor,
    required this.piezas,
    required this.comentario,
    required this.adendas,
  });

  factory NotaPortal.desde(Json j) => NotaPortal(
        id: _texto(j['id']),
        fechaAtencion: _texto(j['fechaAtencion']),
        doctor: j['doctor'] as String?,
        piezas: [
          for (final p in (j['piezas'] as List? ?? const []))
            if (p is int) p
        ],
        comentario: (j['comentario'] as String?) ?? '',
        adendas: [
          for (final a in _lista(j['adendas']))
            AdendaPortal((a['texto'] as String?) ?? '',
                DateTime.tryParse((a['creadoEn'] as String?) ?? '')?.toUtc())
        ],
      );

  final String id;

  /// `YYYY-MM-DD`.
  final String fechaAtencion;
  final String? doctor;
  final List<int> piezas;
  final String comentario;
  final List<AdendaPortal> adendas;
}

class PaginaNotas {
  const PaginaNotas(this.items, this.siguienteCursor);
  final List<NotaPortal> items;
  final String? siguienteCursor;
}

/// Plan de tratamiento tal como lo ve el paciente (sin motivos internos ni versión).
class PlanPortal {
  const PlanPortal({
    required this.id,
    required this.estado,
    required this.doctorNombre,
    required this.lineas,
    required this.totales,
  });

  factory PlanPortal.desde(Json j) {
    final d = j['doctorTratante'] is Map
        ? Map<String, dynamic>.from(j['doctorTratante'] as Map)
        : <String, dynamic>{};
    return PlanPortal(
      id: _texto(j['id']),
      estado: estadoPlanDe(j['estado']),
      doctorNombre: (d['nombre'] as String?) ?? 'Doctor',
      lineas: [for (final l in _lista(j['lineas'])) LineaPlan.desde(l)],
      totales:
          TotalesPlan.desde(Map<String, dynamic>.from(j['totales'] as Map)),
    );
  }

  final String id;
  final EstadoPlan estado;
  final String doctorNombre;
  final List<LineaPlan> lineas;
  final TotalesPlan totales;
}

class SesionPortalInfo {
  const SesionPortalInfo({
    required this.id,
    required this.cliente,
    required this.dispositivo,
    required this.creadoEn,
    required this.actual,
  });

  factory SesionPortalInfo.desde(Json j) => SesionPortalInfo(
        id: _texto(j['id']),
        cliente: (j['cliente'] as String?) ?? 'MOVIL',
        dispositivo: j['dispositivoNombre'] as String?,
        creadoEn: DateTime.tryParse((j['creadoEn'] as String?) ?? '')?.toUtc(),
        actual: j['actual'] == true,
      );

  final String id;
  final String cliente;
  final String? dispositivo;
  final DateTime? creadoEn;
  final bool actual;
}

/// Aviso del portal (`GET /portal/notificaciones`, bloque B5). Sin texto: el cliente lo compone.
class NotificacionPortal {
  const NotificacionPortal({
    required this.id,
    required this.tipo,
    required this.creadoEn,
    required this.leida,
  });

  factory NotificacionPortal.desde(Json j) => NotificacionPortal(
        id: _texto(j['id']),
        tipo: _texto(j['tipo']),
        creadoEn: _instante(j['creadoEn']),
        leida: j['leidaEn'] != null,
      );

  final String id;
  final String tipo;
  final DateTime creadoEn;
  final bool leida;
}
