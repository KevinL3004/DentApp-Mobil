import 'dart:async';
import 'dart:convert';

import '../../../core/db/entidades.dart';
import '../../../core/db/local_db.dart';
import '../../../core/db/sync_state.dart';
import '../../../objectbox.g.dart' hide SyncState;
import '../domain/modelos.dart';
import 'almacen_agenda.dart';

/// Implementación ObjectBox del almacén. Los campos sensibles se cifran uno por uno
/// con AAD `coleccion|campo|id` (AG-94); `busqueda` nunca llega ni se guarda (H-09).
class AlmacenObjectBox implements AlmacenAgenda {
  AlmacenObjectBox(this._db);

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

  Doc _aDoc(DocumentoLocal e) {
    final doc = Map<String, dynamic>.from(jsonDecode(e.plano) as Map);
    final col = Col.values.byName(e.coleccion);
    if (e.cifrado != null) {
      final cif = Map<String, dynamic>.from(jsonDecode(e.cifrado!) as Map);
      for (final en in cif.entries) {
        doc[en.key] = _db.cifrado.descifrar(e.coleccion, en.key, e.docId, en.value as String);
      }
    }
    doc['_pendiente'] = e.pendiente;
    assert(col == col);
    return doc;
  }

  @override
  Doc? leer(Col c, String id) {
    final q = _docs.query(DocumentoLocal_.clave.equals(claveDoc(c, id))).build();
    try {
      final e = q.findFirst();
      return e == null ? null : _aDoc(e);
    } finally {
      q.close();
    }
  }

  @override
  List<Doc> listar(Col c) {
    final q = _docs.query(DocumentoLocal_.coleccion.equals(c.name)).build();
    try {
      return q.find().map(_aDoc).toList();
    } finally {
      q.close();
    }
  }

  @override
  List<Doc> citasEntre(DateTime desde, DateTime hasta) {
    final q = _docs
        .query(DocumentoLocal_.coleccion.equals(Col.cita.name) &
            DocumentoLocal_.inicioMs.greaterOrEqual(desde.millisecondsSinceEpoch) &
            DocumentoLocal_.inicioMs.lessThan(hasta.millisecondsSinceEpoch))
        .build();
    try {
      return q.find().map(_aDoc).toList();
    } finally {
      q.close();
    }
  }

  @override
  void guardar(Col c, Doc d, {bool pendiente = false}) {
    final id = d['id'] as String;
    final claves = camposCifrados[c] ?? const <String>[];
    final plano = <String, dynamic>{};
    final cif = <String, String>{};
    for (final en in d.entries) {
      if (en.key.startsWith('_') || en.key == 'busqueda') continue;
      if (claves.contains(en.key) && en.value is String) {
        cif[en.key] = _db.cifrado.cifrar(c.name, en.key, id, en.value as String);
      } else {
        plano[en.key] = en.value;
      }
    }
    final q = _docs.query(DocumentoLocal_.clave.equals(claveDoc(c, id))).build();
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
      plano: jsonEncode(plano),
      cifrado: cif.isEmpty ? null : jsonEncode(cif),
      inicioMs: ms,
      pacienteId: d['pacienteId'] as String?,
      pendiente: pendiente,
    ));
    _avisar();
  }

  @override
  void quitar(Col c, String id) {
    final q = _docs.query(DocumentoLocal_.clave.equals(claveDoc(c, id))).build();
    q.remove();
    q.close();
    _avisar();
  }

  @override
  void marcarPendiente(Col c, String id, bool pendiente) {
    final q = _docs.query(DocumentoLocal_.clave.equals(claveDoc(c, id))).build();
    final e = q.findFirst();
    q.close();
    if (e == null || e.pendiente == pendiente) return;
    e.pendiente = pendiente;
    _docs.put(e);
    _avisar();
  }

  // --- bandeja de salida ---

  Operacion _aOperacion(OperacionLocal e) {
    final cuerpo = Map<String, dynamic>.from(
        jsonDecode(_db.cifrado.descifrar('operacion', 'datos', e.opId, e.datosCifrado)) as Map);
    final antes = cuerpo['antes'] == null
        ? null
        : (cuerpo['antes'] as Map).map((k, v) => MapEntry(k as String, v == null ? null : Map<String, dynamic>.from(v as Map)));
    return Operacion(
      opId: e.opId,
      tipo: e.tipo,
      entidadId: e.entidadId,
      entidadCol: Col.values.byName(e.entidadCol),
      versionEsperada: e.versionEsperada,
      realizadaEn: DateTime.fromMillisecondsSinceEpoch(e.realizadaEnMs, isUtc: true),
      cursorBase: e.cursorBase,
      datos: Map<String, dynamic>.from(cuerpo['datos'] as Map),
      antes: antes,
      sinRed: e.sinRed,
      intentos: e.intentos,
      proximoIntento:
          e.proximoIntentoMs == null ? null : DateTime.fromMillisecondsSinceEpoch(e.proximoIntentoMs!, isUtc: true),
      orden: e.orden,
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
        datosCifrado: _db.cifrado.cifrar('operacion', 'datos', o.opId, jsonEncode({'datos': o.datos, 'antes': o.antes})),
      );

  OperacionLocal? _porOpId(String opId) {
    final q = _ops.query(OperacionLocal_.opId.equals(opId)).build();
    final e = q.findFirst();
    q.close();
    return e;
  }

  @override
  List<Operacion> operaciones() {
    final q = _ops.query().order(OperacionLocal_.orden).build();
    try {
      return q.find().map(_aOperacion).toList();
    } finally {
      q.close();
    }
  }

  @override
  void encolar(Operacion op) {
    final q = _ops.query().order(OperacionLocal_.orden, flags: Order.descending).build();
    final ultima = q.findFirst();
    q.close();
    op.orden = (ultima?.orden ?? 0) + 1;
    _ops.put(_aEntidad(op, 0));
    _avisar();
  }

  @override
  void actualizarOperacion(Operacion op) {
    final previo = _porOpId(op.opId);
    if (previo == null) return;
    _ops.put(_aEntidad(op, previo.obxId));
  }

  @override
  void quitarOperacion(String opId) {
    final q = _ops.query(OperacionLocal_.opId.equals(opId)).build();
    q.remove();
    q.close();
    _avisar();
  }

  // --- conflictos ---

  @override
  List<ConflictoSync> conflictos() => _confs.getAll().map((e) {
        final c = Map<String, dynamic>.from(
            jsonDecode(_db.cifrado.descifrar('conflicto', 'tuCambio', e.id, e.tuCambioCifrado)) as Map);
        return ConflictoSync(
          id: e.id,
          entidadCol: Col.values.byName(e.entidadCol),
          entidadId: e.entidadId,
          codigo: e.codigo,
          creadoEn: DateTime.fromMillisecondsSinceEpoch(e.creadoEnMs, isUtc: true),
          tuCambio: List<Map<String, dynamic>>.from((c['tuCambio'] as List).map((x) => Map<String, dynamic>.from(x as Map))),
          detalle: c['detalle'] == null ? null : Map<String, dynamic>.from(c['detalle'] as Map),
        );
      }).toList();

  @override
  void guardarConflicto(ConflictoSync c) {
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
      tuCambioCifrado:
          _db.cifrado.cifrar('conflicto', 'tuCambio', c.id, jsonEncode({'tuCambio': c.tuCambio, 'detalle': c.detalle})),
    ));
    _avisar();
  }

  @override
  void quitarConflicto(String id) {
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
    _estado.put(SyncState(id: e?.id ?? 0, collection: k, valor: v, lastSyncedAt: DateTime.now()));
  }

  @override
  EstadoSync estado() => EstadoSync(
        cursor: _valor('cursor'),
        ventanaHasta: _valor('ventanaHasta') == null ? null : DateTime.parse(_valor('ventanaHasta')!),
        rolDatos: _valor('rolDatos'),
        ultimaVentana: _valor('ultimaVentana') == null ? null : DateTime.parse(_valor('ultimaVentana')!),
      );

  @override
  void guardarEstado(EstadoSync e) {
    _poner('cursor', e.cursor);
    _poner('ventanaHasta', e.ventanaHasta?.toUtc().toIso8601String());
    _poner('rolDatos', e.rolDatos);
    _poner('ultimaVentana', e.ultimaVentana?.toUtc().toIso8601String());
  }

  @override
  bool hayDatos() => _db.hayDatos();
}
