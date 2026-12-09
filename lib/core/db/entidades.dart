import 'package:objectbox/objectbox.dart';

/// Documento de la réplica local (paciente, cita, cargo, pago, bloqueo, horario,
/// sillón, catálogo, usuario o clínica). Una sola entidad con discriminador `coleccion`.
///
/// `plano` es el JSON sin los campos sensibles; `cifrado` es un JSON `{campo: texto cifrado}`
/// con AES-256-GCM y AAD `coleccion|campo|id` (AG-94). Los campos de consulta se duplican en
/// columnas indexadas.
@Entity()
class DocumentoLocal {
  DocumentoLocal({
    this.obxId = 0,
    required this.clave,
    required this.coleccion,
    required this.docId,
    required this.version,
    required this.plano,
    this.cifrado,
    this.inicioMs,
    this.pacienteId,
    this.pendiente = false,
  });

  @Id()
  int obxId;

  @Unique()
  String clave; // "coleccion:id"

  @Index()
  String coleccion;

  String docId;
  int version;

  @Index()
  int? inicioMs; // citas y bloqueos

  @Index()
  String? pacienteId;

  bool pendiente;
  String plano;
  String? cifrado;
}

/// Bandeja de salida. `datosCifrado` guarda `{datos, antes}` entero cifrado.
@Entity()
class OperacionLocal {
  OperacionLocal({
    this.obxId = 0,
    required this.opId,
    required this.orden,
    required this.tipo,
    required this.entidadCol,
    required this.entidadId,
    this.versionEsperada,
    required this.realizadaEnMs,
    this.cursorBase,
    this.sinRed = false,
    this.intentos = 0,
    this.proximoIntentoMs,
    this.rechazosLote = 0,
    required this.datosCifrado,
  });

  @Id()
  int obxId;

  @Unique()
  String opId;

  @Index()
  int orden;

  String tipo;
  String entidadCol;
  String entidadId;
  int? versionEsperada;
  int realizadaEnMs;
  String? cursorBase;
  bool sinRed;
  int intentos;
  int? proximoIntentoMs;
  int rechazosLote;
  String datosCifrado;
}

/// Conflicto de sincronización. `tuCambioCifrado` guarda `{tuCambio, detalle}` cifrado.
@Entity()
class ConflictoLocal {
  ConflictoLocal({
    this.obxId = 0,
    required this.id,
    required this.entidadCol,
    required this.entidadId,
    required this.codigo,
    required this.creadoEnMs,
    required this.tuCambioCifrado,
  });

  @Id()
  int obxId;

  @Unique()
  String id;

  String entidadCol;
  String entidadId;
  String codigo;
  int creadoEnMs;
  String tuCambioCifrado;
}

/// Una sola fila: una constante cifrada para detectar llave perdida o cambiada (H-09).
@Entity()
class CanarioCifrado {
  CanarioCifrado({this.obxId = 0, required this.valor});

  @Id()
  int obxId;
  String valor;
}
