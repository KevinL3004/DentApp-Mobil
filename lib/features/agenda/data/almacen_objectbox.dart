import 'dart:async';
import 'dart:convert';

import '../../../core/crypto/cifrado_campos.dart';
import '../../../core/crypto/codificador_documentos.dart';
import '../../../core/db/entidades.dart';
import '../../../core/db/local_db.dart';
import '../../../core/db/sync_state.dart';
import '../../../objectbox.g.dart' hide SyncState;
import '../domain/modelos.dart';
import 'almacen_agenda.dart';

/// Implementación ObjectBox del almacén. Los campos sensibles se cifran uno por uno
/// con AAD `coleccion|campo|id` (AG-94); `busqueda` nunca llega ni se guarda (H-09).
class AlmacenObjectBox implements AlmacenAgenda {
  AlmacenObjectBox(this._db) {
    // Al terminar un borrado se avisa a las pantallas (no deben conservar datos).
    _db.cambios.listen((_) => _avisar());
  }

  final LocalDb _db;
  final _cambios = StreamController<void>.broadcast();

  Box<DocumentoLocal> get _docs => _db.store.box<DocumentoLocal>();
  Box<OperacionLocal> get _ops => _db.store.box<OperacionLocal>();
  Box<ConflictoLocal> get _confs => _db.store.box<ConflictoLocal>();
  Box<SyncState> get _estado => _db.store.box<SyncState>();

  void _avisar() => _cambios.add(null);

  @override
  Stream<void> get cambios => _cambios.stream;

  // --- documentos ---

  CodificadorDocumentos get _cod => CodificadorDocumentos(_db.cifrado);

  /// Claves `col:id` de documentos que no se pudieron descifrar (M2): se omiten y se reportan.
  final Set<String> _ilegibles = {};

  @override
  int get ilegibles => _ilegibles.length;

  @override
  List<String> tomarIlegibles() {
    final l = _ilegibles.toList();
    _ilegibles.clear();
    return l;
  }

  @override
  bool get disponible => !_db.borrando;

  /// Si hubo un borrado, vacía de golpe las cachés y los ilegibles (O1/S4).
  void _alinear() {
    if (_memoGeneracion != _db.generacion) {
      _memo.clear();
      _opsCache = null;
      _ilegibles.clear();
      _memoGeneracion = _db.generacion;
    }
  }

  // Caché de documentos ya descifrados (M1): todas las escrituras pasan por esta clase, así que
  // se actualiza en `guardar` y `quitar`; `borrarTodo` la invalida con `generacion`.
  final Map<String, Doc> _memo = {};
  int _memoGeneracion = 0;

  /// Copia profunda: quien recibe un documento puede modificarlo sin tocar la caché.
  static Object? _profunda(Object? v) => v is Map
      ? {for (final e in v.entries) e.key as String: _profunda(e.value)}
      : v is List
          ? [for (final x in v) _profunda(x)]
          : v;

  /// `null` si el documento no se puede leer: un dato dañado no rompe la pantalla.
  Doc? _aDoc(DocumentoLocal e) {
    _alinear();
    final hit = _memo[e.clave];
    if (hit != null) {
      return (_profunda(hit) as Map<String, dynamic>)
        ..['_pendiente'] = e.pendiente;
    }
    try {
      final doc = _cod.decodificar(
        e.coleccion,
        e.docId,
        Map<String, dynamic>.from(jsonDecode(e.plano) as Map),
        e.cifrado == null
            ? null
            : Map<String, dynamic>.from(jsonDecode(e.cifrado!) as Map),
      );
      _memo[e.clave] = _profunda(doc) as Map<String, dynamic>;
      doc['_pendiente'] = e.pendiente;
      return doc;
    } on CifradoInvalido {
      _ilegibles.add(e.clave);
      return null;
    } on FormatException {
      _ilegibles.add(e.clave);
      return null;
    }
  }

  @override
  Doc? leer(Col c, String id) {
    if (_db.borrando) return null; // se están borrando los datos locales
    final q =
        _docs.query(DocumentoLocal_.clave.equals(claveDoc(c, id))).build();
    try {
      final e = q.findFirst();
      return e == null ? null : _aDoc(e);
    } finally {
      q.close();
    }
  }

  @override
  List<Doc> listar(Col c) {
    if (_db.borrando) {
      return const <Doc>[]; // se están borrando los datos locales
    }
    final q = _docs.query(DocumentoLocal_.coleccion.equals(c.name)).build();
    try {
      return q.find().map(_aDoc).whereType<Doc>().toList();
    } finally {
      q.close();
    }
  }

  @override
  List<Doc> citasEntre(DateTime desde, DateTime hasta) {
    if (_db.borrando) {
      return const <Doc>[]; // se están borrando los datos locales
    }
    final q = _docs
        .query(DocumentoLocal_.coleccion.equals(Col.cita.name) &
            DocumentoLocal_.inicioMs
                .greaterOrEqual(desde.millisecondsSinceEpoch) &
            DocumentoLocal_.inicioMs.lessThan(hasta.millisecondsSinceEpoch))
        .build();
    try {
      return q.find().map(_aDoc).whereType<Doc>().toList();
    } finally {
      q.close();
    }
  }

  @override
  void guardar(Col c, Doc d, {bool pendiente = false}) {
    if (_db.borrando) return; // se están borrando los datos locales
    final id = d['id'] as String;
    _memo.remove(claveDoc(c, id)); // se vuelve a llenar en la próxima lectura
    final partes = _cod.codificar(c.name, id, d, camposPlanos[c] ?? const {});
    final q =
        _docs.query(DocumentoLocal_.clave.equals(claveDoc(c, id))).build();
    final previo = q.findFirst();
    q.close();
    int? ms;
    if ((c == Col.cita || c == Col.bloqueo) && d['inicio'] is String) {
      ms = DateTime.parse(d['inicio'] as String).millisecondsSinceEpoch;
    }
    _docs.put(DocumentoLocal(
      obxId: previo?.obxId ?? 0,
      clave: claveDoc(c, id),
      coleccion: c.name,
      docId: id,
      version: (d['version'] as int?) ?? 0,
      plano: jsonEncode(partes.plano),
      cifrado: partes.cifrado.isEmpty ? null : jsonEncode(partes.cifrado),
      inicioMs: ms,
      pacienteId: d['pacienteId'] as String?,
      pendiente: pendiente,
    ));
    _avisar();
  }

  @override
  void quitar(Col c, String id) {
    if (_db.borrando) return; // se están borrando los datos locales
    _memo.remove(claveDoc(c, id));
    final q =
        _docs.query(DocumentoLocal_.clave.equals(claveDoc(c, id))).build();
    q.remove();
    q.close();
    _avisar();
  }

  @override
  void marcarPendiente(Col c, String id, bool pendiente) {
    if (_db.borrando) return; // se están borrando los datos locales
    final q =
        _docs.query(DocumentoLocal_.clave.equals(claveDoc(c, id))).build();
    final e = q.findFirst();
    q.close();
    if (e == null || e.pendiente == pendiente) return;
    e.pendiente = pendiente;
    _docs.put(e);
    _avisar();
  }

  // --- bandeja de salida ---

  /// `null` si no se puede descifrar: se reporta (`op:<id>`) y no rompe la bandeja (S4).
  Operacion? _aOperacion(OperacionLocal e) {
    final Map<String, dynamic> cuerpo;
    try {
      cuerpo = Map<String, dynamic>.from(jsonDecode(_db.cifrado
          .descifrar('operacion', 'datos', e.opId, e.datosCifrado)) as Map);
    } on CifradoInvalido {
      _ilegibles.add('op:${e.opId}');
      return null;
    } on FormatException {
      _ilegibles.add('op:${e.opId}');
      return null;
    }
    final antes = cuerpo['antes'] == null
        ? null
        : (cuerpo['antes'] as Map).map((k, v) => MapEntry(k as String,
            v == null ? null : Map<String, dynamic>.from(v as Map)));
    return Operacion(
      opId: e.opId,
      tipo: e.tipo,
      entidadId: e.entidadId,
      entidadCol: Col.values.byName(e.entidadCol),
      versionEsperada: e.versionEsperada,
      realizadaEn:
          DateTime.fromMillisecondsSinceEpoch(e.realizadaEnMs, isUtc: true),
      cursorBase: e.cursorBase,
      datos: Map<String, dynamic>.from(cuerpo['datos'] as Map),
      antes: antes,
      sinRed: e.sinRed,
      intentos: e.intentos,
      proximoIntento: e.proximoIntentoMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(e.proximoIntentoMs!,
              isUtc: true),
      orden: e.orden,
      rechazosLote: e.rechazosLote,
    );
  }

  OperacionLocal _aEntidad(Operacion o, int obxId) => OperacionLocal(
        obxId: obxId,
        opId: o.opId,
        orden: o.orden,
        tipo: o.tipo,
        entidadCol: o.entidadCol.name,
        entidadId: o.entidadId,
        versionEsperada: o.versionEsperada,
        realizadaEnMs: o.realizadaEn.millisecondsSinceEpoch,
        cursorBase: o.cursorBase,
        sinRed: o.sinRed,
        intentos: o.intentos,
        proximoIntentoMs: o.proximoIntento?.millisecondsSinceEpoch,
        rechazosLote: o.rechazosLote,
        datosCifrado: _db.cifrado.cifrar('operacion', 'datos', o.opId,
            jsonEncode({'datos': o.datos, 'antes': o.antes})),
      );

  OperacionLocal? _porOpId(String opId) {
    final q = _ops.query(OperacionLocal_.opId.equals(opId)).build();
    final e = q.findFirst();
    q.close();
    return e;
  }

  @override
  List<Operacion> operaciones() {
    if (_db.borrando) {
      return const <Operacion>[]; // se están borrando los datos locales
    }
    _alinear();
    final cache = _opsCache;
    if (cache != null) return List.of(cache);
    final q = _ops.query().order(OperacionLocal_.orden).build();
    try {
      return List.of(_opsCache =
          q.find().map(_aOperacion).whereType<Operacion>().toList());
    } finally {
      q.close();
    }
  }

  // Caché de la bandeja descifrada: se invalida en cada escritura de operaciones (M1).
  List<Operacion>? _opsCache;

  @override
  void encolar(Operacion op) {
    if (_db.borrando) return; // se están borrando los datos locales
    _opsCache = null;
    final q = _ops
        .query()
        .order(OperacionLocal_.orden, flags: Order.descending)
        .build();
    final ultima = q.findFirst();
    q.close();
    op.orden = (ultima?.orden ?? 0) + 1;
    _ops.put(_aEntidad(op, 0));
    _avisar();
  }

  @override
  void actualizarOperacion(Operacion op) {
    if (_db.borrando) return; // se están borrando los datos locales
    _opsCache = null;
    final previo = _porOpId(op.opId);
    if (previo == null) return;
    _ops.put(_aEntidad(op, previo.obxId));
  }

  @override
  void quitarOperacion(String opId) {
    if (_db.borrando) return; // se están borrando los datos locales
    _opsCache = null;
    final q = _ops.query(OperacionLocal_.opId.equals(opId)).build();
    q.remove();
    q.close();
    _avisar();
  }

  // --- conflictos ---

  @override
  List<ConflictoSync> conflictos() {
    if (_db.borrando) return const <ConflictoSync>[];
    _alinear();
    final out = <ConflictoSync>[];
    for (final e in _confs.getAll()) {
      try {
        final c = Map<String, dynamic>.from(jsonDecode(_db.cifrado.descifrar(
            'conflicto', 'tuCambio', e.id, e.tuCambioCifrado)) as Map);
        out.add(ConflictoSync(
          id: e.id,
          entidadCol: Col.values.byName(e.entidadCol),
          entidadId: e.entidadId,
          codigo: e.codigo,
          creadoEn:
              DateTime.fromMillisecondsSinceEpoch(e.creadoEnMs, isUtc: true),
          tuCambio: List<Map<String, dynamic>>.from((c['tuCambio'] as List)
              .map((x) => Map<String, dynamic>.from(x as Map))),
          detalle: c['detalle'] == null
              ? null
              : Map<String, dynamic>.from(c['detalle'] as Map),
        ));
      } on CifradoInvalido {
        _ilegibles.add(
            'conf:${e.id}'); // se omite y se reporta; no rompe la campana (S4)
      } on FormatException {
        _ilegibles.add('conf:${e.id}');
      }
    }
    return out;
  }

  @override
  void guardarConflicto(ConflictoSync c) {
    if (_db.borrando) return; // se están borrando los datos locales
    final q = _confs.query(ConflictoLocal_.id.equals(c.id)).build();
    final previo = q.findFirst();
    q.close();
    _confs.put(ConflictoLocal(
      obxId: previo?.obxId ?? 0,
      id: c.id,
      entidadCol: c.entidadCol.name,
      entidadId: c.entidadId,
      codigo: c.codigo,
      creadoEnMs: c.creadoEn.millisecondsSinceEpoch,
      tuCambioCifrado: _db.cifrado.cifrar('conflicto', 'tuCambio', c.id,
          jsonEncode({'tuCambio': c.tuCambio, 'detalle': c.detalle})),
    ));
    _avisar();
  }

  @override
  void quitarConflicto(String id) {
    if (_db.borrando) return; // se están borrando los datos locales
    final q = _confs.query(ConflictoLocal_.id.equals(id)).build();
    q.remove();
    q.close();
    _avisar();
  }

  // --- estado ---

  String? _valor(String k) {
    final q = _estado.query(SyncState_.collection.equals(k)).build();
    final e = q.findFirst();
    q.close();
    return e?.valor;
  }

  void _poner(String k, String? v) {
    final q = _estado.query(SyncState_.collection.equals(k)).build();
    final e = q.findFirst();
    q.close();
    if (v == null) {
      if (e != null) _estado.remove(e.id);
      return;
    }
    _estado.put(SyncState(
        id: e?.id ?? 0, collection: k, valor: v, lastSyncedAt: DateTime.now()));
  }

  @override
  EstadoSync estado() => _db.borrando
      ? EstadoSync()
      : EstadoSync(
          cursor: _valor('cursor'),
          ventanaHasta: _valor('ventanaHasta') == null
              ? null
              : DateTime.parse(_valor('ventanaHasta')!),
          rolDatos: _valor('rolDatos'),
          ultimaVentana: _valor('ultimaVentana') == null
              ? null
              : DateTime.parse(_valor('ultimaVentana')!),
          descartadas: int.tryParse(_valor('descartadas') ?? '') ?? 0,
        );

  @override
  void guardarEstado(EstadoSync e) {
    if (_db.borrando) return; // se están borrando los datos locales
    _poner('cursor', e.cursor);
    _poner('ventanaHasta', e.ventanaHasta?.toUtc().toIso8601String());
    _poner('rolDatos', e.rolDatos);
    _poner('ultimaVentana', e.ultimaVentana?.toUtc().toIso8601String());
    _poner('descartadas', e.descartadas > 0 ? '${e.descartadas}' : null);
  }

  @override
  bool hayDatos() => !_db.borrando && _db.hayDatos();
}
