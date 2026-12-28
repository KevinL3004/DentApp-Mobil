import 'dart:async';
import 'dart:convert';

import 'package:dentapp_mobile/features/agenda/data/almacen_agenda.dart';
import 'package:dentapp_mobile/features/agenda/domain/modelos.dart';

/// Almacén en memoria con el mismo contrato que el de ObjectBox (pruebas).
/// Guarda y devuelve copias profundas (como lo haría la serialización).
class AlmacenMemoria implements AlmacenAgenda {
  final Map<String, Doc> _docs = {};
  final Map<String, bool> _pend = {};
  final List<Operacion> _ops = [];
  final List<ConflictoSync> _confs = [];
  EstadoSync _estado = EstadoSync();
  int _orden = 0;
  bool disponibleFlag = true;

  @override
  bool get disponible => disponibleFlag;

  @override
  int get ilegibles => 0;

  /// Claves que `tomarIlegibles` devolverá (simula documentos o cambios que no descifran).
  final List<String> ilegiblesPendientes = [];

  @override
  List<String> tomarIlegibles() {
    final l = List.of(ilegiblesPendientes);
    ilegiblesPendientes.clear();
    return l;
  }

  final _cambios = StreamController<void>.broadcast();

  Doc _clon(Doc d) =>
      Map<String, dynamic>.from(jsonDecode(jsonEncode(d)) as Map);

  /// Borra todo, como `LocalDb.borrarTodo`, y avisa a las pantallas.
  void limpiar() {
    _docs.clear();
    _pend.clear();
    _ops.clear();
    _confs.clear();
    _estado = EstadoSync();
    _cambios.add(null);
  }

  @override
  Stream<void> get cambios => _cambios.stream;

  @override
  Doc? leer(Col c, String id) {
    final d = _docs[claveDoc(c, id)];
    if (d == null) return null;
    return _clon(d)..['_pendiente'] = _pend[claveDoc(c, id)] ?? false;
  }

  @override
  List<Doc> listar(Col c) => [
        for (final e in _docs.entries)
          if (e.key.startsWith('${c.name}:'))
            _clon(e.value)..['_pendiente'] = _pend[e.key] ?? false,
      ];

  @override
  List<Doc> citasEntre(DateTime desde, DateTime hasta) => [
        for (final d in listar(Col.cita))
          if (!DateTime.parse(d['inicio'] as String).isBefore(desde) &&
              DateTime.parse(d['inicio'] as String).isBefore(hasta))
            d,
      ];

  @override
  void guardar(Col c, Doc d, {bool pendiente = false}) {
    final limpio = _clon(d)..removeWhere((k, _) => k.startsWith('_'));
    _docs[claveDoc(c, d['id'] as String)] = limpio;
    _pend[claveDoc(c, d['id'] as String)] = pendiente;
    _cambios.add(null);
  }

  @override
  void quitar(Col c, String id) {
    _docs.remove(claveDoc(c, id));
    _pend.remove(claveDoc(c, id));
    _cambios.add(null);
  }

  @override
  void marcarPendiente(Col c, String id, bool pendiente) {
    if (_docs.containsKey(claveDoc(c, id))) _pend[claveDoc(c, id)] = pendiente;
    _cambios.add(null);
  }

  @override
  List<Operacion> operaciones() =>
      List.of(_ops)..sort((a, b) => a.orden.compareTo(b.orden));

  @override
  void encolar(Operacion op) {
    op.orden = ++_orden;
    _ops.add(op);
    _cambios.add(null);
  }

  @override
  void actualizarOperacion(Operacion op) {}

  @override
  void quitarOperacion(String opId) {
    _ops.removeWhere((o) => o.opId == opId);
    _cambios.add(null);
  }

  @override
  List<ConflictoSync> conflictos() => List.of(_confs);

  @override
  void guardarConflicto(ConflictoSync c) {
    _confs.removeWhere((x) => x.id == c.id);
    _confs.add(c);
    _cambios.add(null);
  }

  @override
  void quitarConflicto(String id) {
    _confs.removeWhere((x) => x.id == id);
    _cambios.add(null);
  }

  @override
  EstadoSync estado() => EstadoSync(
      cursor: _estado.cursor,
      ventanaHasta: _estado.ventanaHasta,
      rolDatos: _estado.rolDatos,
      ultimaVentana: _estado.ultimaVentana,
      descartadas: _estado.descartadas);

  @override
  void guardarEstado(EstadoSync e) => _estado = EstadoSync(
      cursor: e.cursor,
      ventanaHasta: e.ventanaHasta,
      rolDatos: e.rolDatos,
      ultimaVentana: e.ultimaVentana,
      descartadas: e.descartadas);

  @override
  bool hayDatos() => _docs.isNotEmpty || _ops.isNotEmpty || _confs.isNotEmpty;
}
