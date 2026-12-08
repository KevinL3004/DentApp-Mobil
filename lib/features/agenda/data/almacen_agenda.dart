import 'dart:async';

import '../domain/modelos.dart';

/// Colecciones locales (réplica parcial del servidor, diseño §3.5).
enum Col { paciente, cita, cargo, pago, bloqueo, horario, sillon, catalogo, usuario, clinica }

/// Campos que se cifran por colección (AG-94, H-09). El resto va en claro:
/// ids, fechas, estados, montos y ids de doctor y sillón, porque hacen falta para consultar.
const camposCifrados = <Col, List<String>>{
  Col.paciente: ['nombres', 'apellidos', 'telefono', 'fechaNacimiento', 'nota', 'origenTexto', 'campanaOrigen'],
  Col.cita: [
    'motivo', 'confirmacionJustificacion', 'noAsistioJustificacion', 'motivoCancelacionId',
    'motivoCancelacionTexto', 'sobrecupoMotivo', 'correccionMotivo',
  ],
  Col.cargo: ['ajusteMotivo', 'exoneradoMotivo', 'anuladoMotivo'],
  Col.pago: ['referencia', 'anuladoMotivo'],
};

/// Operación en la bandeja de salida (outbox). `datos` y `antes` se guardan cifrados.
class Operacion {
  Operacion({
    required this.opId,
    required this.tipo,
    required this.entidadId,
    required this.entidadCol,
    required this.versionEsperada,
    required this.realizadaEn,
    required this.cursorBase,
    required this.datos,
    this.antes,
    this.sinRed = false,
    this.intentos = 0,
    this.proximoIntento,
    this.orden = 0,
  });

  final String opId;
  final String tipo;
  final String entidadId;
  final Col entidadCol;
  final int? versionEsperada;
  final DateTime realizadaEn;
  final String? cursorBase;
  final Map<String, dynamic> datos;

  /// Documentos tal como estaban antes del cambio optimista (para deshacer si se rechaza).
  /// Clave "col:id" -> documento, o null si no existían (se crearon con la operación).
  final Map<String, Doc?>? antes;
  bool sinRed;
  int intentos;
  DateTime? proximoIntento;
  int orden;

  Map<String, dynamic> paraEnviar() => {
        'opId': opId,
        'tipo': tipo,
        'entidadId': entidadId,
        'versionEsperada': versionEsperada,
        'realizadaEn': realizadaEn.toUtc().toIso8601String(),
        'sinRed': sinRed,
        'cursorBase': cursorBase,
        'datos': datos,
      };
}

/// Cambio que el servidor no pudo aplicar (AG-67, AG-70). `tuCambio` va cifrado.
class ConflictoSync {
  ConflictoSync({
    required this.id,
    required this.entidadCol,
    required this.entidadId,
    required this.codigo,
    required this.creadoEn,
    required this.tuCambio,
    this.detalle,
  });
  final String id;
  final Col entidadCol;
  final String entidadId;
  final String codigo; // CONFLICTO_VERSION o el código de rechazo
  final DateTime creadoEn;

  /// `[{tipo, datos}]` de las operaciones movidas al conflicto (la primera es la que falló).
  final List<Map<String, dynamic>> tuCambio;
  final Map<String, dynamic>? detalle;
}

/// Estado de sincronización guardado en el teléfono.
class EstadoSync {
  EstadoSync({this.cursor, this.ventanaHasta, this.rolDatos, this.ultimaVentana});
  String? cursor; // "epoca:valor"
  DateTime? ventanaHasta;
  String? rolDatos;
  DateTime? ultimaVentana; // última vez que se refrescó la ventana (una vez al día)
}

/// Almacén local de la agenda. La implementación real usa ObjectBox con cifrado por
/// campo; las pruebas usan una versión en memoria con el mismo contrato.
abstract class AlmacenAgenda {
  Doc? leer(Col c, String id);
  List<Doc> listar(Col c);

  /// Citas con `inicio` en `[desde, hasta)` (UTC).
  List<Doc> citasEntre(DateTime desde, DateTime hasta);

  /// Guarda el documento. `pendiente` marca "cambio sin enviar".
  void guardar(Col c, Doc d, {bool pendiente = false});
  void quitar(Col c, String id);

  /// Cambia solo la marca "pendiente" de un documento existente.
  void marcarPendiente(Col c, String id, bool pendiente);

  List<Operacion> operaciones();
  void encolar(Operacion op);
  void actualizarOperacion(Operacion op);
  void quitarOperacion(String opId);

  List<ConflictoSync> conflictos();
  void guardarConflicto(ConflictoSync c);
  void quitarConflicto(String id);

  EstadoSync estado();
  void guardarEstado(EstadoSync e);

  /// Se emite cuando cambia cualquier dato (las pantallas se redibujan).
  Stream<void> get cambios;

  /// ¿Hay algún dato de trabajo local?
  bool hayDatos();
}

/// Clave "col:id" de un documento.
String claveDoc(Col c, String id) => '${c.name}:$id';
