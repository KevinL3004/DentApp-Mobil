import 'dart:async';
import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../../../core/db/datos_locales.dart';
import '../../../core/network/api_error.dart';
import '../../../core/storage/secure_storage.dart';
import '../../../core/time/zona.dart';
import '../domain/modelos.dart';
import 'agenda_api.dart';
import 'almacen_agenda.dart';

/// Marca (en el almacén seguro) de un incidente de datos descartados por enviar al servidor.
const claveIncidentePendiente = 'incidente_pendiente';

const maxOperacionesPorLote = 50;
const ventanaAtrasDias = 30;
const ventanaAdelanteDias = 180;
const _retenerPacienteDias = 7;

/// Espera exponencial de reintento: 2 s, 4 s, … hasta 5 min.
Duration esperaReintento(int intentos) {
  final s = 2 * (1 << (intentos - 1).clamp(0, 20));
  return Duration(seconds: s > 300 ? 300 : s);
}

class ResumenPush {
  const ResumenPush({this.resultados = const {}, this.huboFalloDeTransporte = false, this.retryAfter});
  final Map<String, ResultadoOp> resultados;
  final bool huboFalloDeTransporte;
  final Duration? retryAfter;
}

/// Motor de sincronización: **push antes de pull** (diseño §3). Las operaciones son
/// idempotentes (`opId`) y nunca se descartan por un error de red o 5xx.
class SyncService implements Sincronizacion {
  SyncService({
    required this.almacen,
    required this.api,
    required this.dispositivoId,
    required this.rolActual,
    required this.seguro,
    DateTime Function()? ahora,
    Zona? zona,
  })  : _ahora = ahora ?? DateTime.now,
        zona = zona ?? Zona.de(Zona.guatemala);

  final AlmacenAgenda almacen;
  final AgendaApi api;
  final Future<String> Function() dispositivoId;
  final String? Function() rolActual;
  final AlmacenSeguro seguro;
  final DateTime Function() _ahora;
  final Zona zona;

  /// Último resultado de red: las operaciones nuevas se marcan `sinRed` si fue un fallo.
  bool enLinea = true;
  Future<ResumenPush>? _empujando;
  Future<bool>? _completa;

  /// Se avisa a la interfaz cuando termina un ciclo (para la barra de envío).
  final estadoEnvio = StreamController<EstadoEnvio>.broadcast();

  @override
  Future<int?> cambiosPendientes() async => almacen.operaciones().length;

  // ---------------------------------------------------------------- push

  /// Envía la bandeja (en lotes de hasta 50) y aplica los resultados.
  /// [forzar] ignora la espera de reintento ("Reintentar ahora").
  Future<ResumenPush> empujar({bool forzar = false, Duration? timeout}) {
    final actual = _empujando;
    if (actual != null) {
      // Ya hay un envío en curso: se encadena otro para cubrir lo encolado mientras tanto.
      return actual.then((_) => empujar(forzar: forzar, timeout: timeout));
    }
    final f = _empujar(forzar, timeout);
    _empujando = f;
    f.whenComplete(() => _empujando = null).ignore();
    return f;
  }

  Future<ResumenPush> _empujar(bool forzar, Duration? timeout) async {
    final resultados = <String, ResultadoOp>{};
    var transporte = false;
    Duration? retry;
    while (true) {
      final ops = almacen.operaciones();
      if (ops.isEmpty) break;
      final ahora = _ahora();
      final cabeza = ops.first;
      if (!forzar && cabeza.proximoIntento != null && cabeza.proximoIntento!.isAfter(ahora)) break;
      final lote = ops.take(maxOperacionesPorLote).toList();
      estadoEnvio.add(EstadoEnvio.enviando);
      RespuestaPush resp;
      try {
        resp = await api.push(
          dispositivoId: await dispositivoId(),
          cursorBase: almacen.estado().cursor,
          operaciones: [for (final o in lote) o.paraEnviar()],
          timeout: timeout,
        );
      } on ApiFallo catch (f) {
        // 5xx, REINTENTAR, timeout o sin red: todo sigue pendiente (nunca se descarta).
        final reintentable = f.tipo == FalloTipo.sinRed ||
            f.tipo == FalloTipo.servidor ||
            f.tipo == FalloTipo.reintentar ||
            f.tipo == FalloTipo.demasiadosIntentos;
        if (f.tipo == FalloTipo.sinRed) enLinea = false;
        if (reintentable) {
          _marcarReintento(lote, f.retryAfter, ahora);
          transporte = true;
          retry = f.retryAfter;
          estadoEnvio.add(EstadoEnvio.errorAlEnviar);
          break;
        }
        // Un rechazo del lote completo (401, 403, 4xx inesperado) no es de una operación:
        // se conservan los pendientes y el llamador decide (p. ej. sesión inválida).
        estadoEnvio.add(EstadoEnvio.errorAlEnviar);
        rethrow;
      }
      enLinea = true;
      var detener = false;
      for (final r in resp.resultados) {
        resultados[r.opId] = r;
        if (r.resultado == 'NO_PROCESADA') {
          detener = true;
          continue;
        }
        _aplicarResultado(r);
      }
      if (detener || resp.retryAfter != null) {
        final noProc = almacen.operaciones().where((o) => lote.any((l) => l.opId == o.opId)).toList();
        _marcarReintento(noProc.take(1).toList(), resp.retryAfter, ahora, sumarIntento: false);
        retry = resp.retryAfter;
        break;
      }
      // Si el servidor no devolvió resultado de alguna operación del lote, no se vuelve a
      // mandar en bucle: se reintenta en el siguiente ciclo.
      if (resp.resultados.isEmpty) break;
    }
    estadoEnvio.add(almacen.operaciones().isEmpty ? EstadoEnvio.todoEnviado : EstadoEnvio.pendiente);
    return ResumenPush(resultados: resultados, huboFalloDeTransporte: transporte, retryAfter: retry);
  }

  void _marcarReintento(List<Operacion> ops, Duration? retryAfter, DateTime ahora, {bool sumarIntento = true}) {
    for (final o in ops) {
      if (sumarIntento) o.intentos++;
      o.sinRed = true;
      var espera = esperaReintento(o.intentos == 0 ? 1 : o.intentos);
      if (retryAfter != null && retryAfter > espera) espera = retryAfter;
      o.proximoIntento = ahora.add(espera);
      almacen.actualizarOperacion(o);
    }
  }

  void _aplicarResultado(ResultadoOp r) {
    final op = almacen.operaciones().where((o) => o.opId == r.opId).firstOrNull;
    if (op == null) return; // ya resuelta antes (respuesta repetida): idempotente
    switch (r.resultado) {
      case 'APLICADA':
        almacen.quitarOperacion(op.opId);
        _aplicarEntidades(r.entidades, tras: op);
        _soltarPendientes(op);
        if (r.avisos.contains('POSIBLE_DUPLICADO')) {
          final p = almacen.leer(Col.paciente, op.entidadId);
          if (p != null) {
            p['duplicadoAvisado'] = true;
            almacen.guardar(Col.paciente, p, pendiente: p['_pendiente'] == true);
          }
        }
      case 'CONFLICTO_HORARIO':
        // El servidor guardó la cita o el bloqueo marcado como conflicto (AG-68, AG-44d).
        almacen.quitarOperacion(op.opId);
        _aplicarEntidades(r.entidades, tras: op);
        _soltarPendientes(op);
      case 'CONFLICTO_VERSION':
      case 'RECHAZADA':
        _moverAConflicto(op, r);
      default:
        // Resultado desconocido: no se descarta; queda para el próximo intento.
        break;
    }
  }

  /// Quita la marca "pendiente" de los documentos que ya no tienen operaciones en la bandeja.
  void _soltarPendientes(Operacion op) {
    final restantes = almacen.operaciones();
    for (final k in (op.antes ?? {op.clave: null}).keys) {
      final (col, id) = _partirClave(k);
      if (!restantes.any((o) => o.toca(col, id))) almacen.marcarPendiente(col, id, false);
    }
  }

  void _moverAConflicto(Operacion op, ResultadoOp r) {
    final todas = almacen.operaciones();
    // La operación fallida y las siguientes sobre la misma entidad (cascada, §3.4).
    final afectadas = [
      for (final o in todas)
        if (o.opId == op.opId || (o.orden > op.orden && o.entidadId == op.entidadId && o.entidadCol == op.entidadCol)) o,
    ];
    // Se deshace lo optimista de la última a la primera: queda el estado previo a la primera.
    for (final o in afectadas.reversed) {
      for (final e in (o.antes ?? const <String, Doc?>{}).entries) {
        final (col, id) = _partirClave(e.key);
        if (e.value == null) {
          almacen.quitar(col, id);
        } else {
          almacen.guardar(col, Map<String, dynamic>.from(e.value!), pendiente: false);
        }
      }
    }
    // Lo vigente en el servidor manda sobre la copia restaurada (`entidades` o `detalle.actual`).
    _aplicarEntidades(r.entidades, tras: op, forzar: true);
    final actual = r.detalle?['actual'];
    if (actual is Map) _upsertRemoto(op.entidadCol, Map<String, dynamic>.from(actual), forzar: true);
    for (final o in afectadas) {
      almacen.quitarOperacion(o.opId);
    }
    for (final o in afectadas) {
      _soltarPendientes(o);
    }
    almacen.guardarConflicto(ConflictoSync(
      id: const Uuid().v4(),
      entidadCol: op.entidadCol,
      entidadId: op.entidadId,
      codigo: r.resultado == 'CONFLICTO_VERSION' ? 'VERSION_DESACTUALIZADA' : (r.codigo ?? 'RECHAZADA'),
      creadoEn: _ahora().toUtc(),
      tuCambio: [
        for (final o in afectadas) {'opId': o.opId, 'tipo': o.tipo, 'datos': o.datos, 'versionEsperada': o.versionEsperada},
      ],
      detalle: r.detalle,
    ));
  }

  static const _clavesEntidades = {
    'pacientes': Col.paciente,
    'citas': Col.cita,
    'cargos': Col.cargo,
    'pagos': Col.pago,
    'bloqueos': Col.bloqueo,
  };

  void _aplicarEntidades(Map<String, List<Map<String, dynamic>>> ent, {required Operacion tras, bool forzar = false}) {
    for (final e in ent.entries) {
      final col = _clavesEntidades[e.key];
      if (col == null) continue;
      for (final d in e.value) {
        _upsertRemoto(col, d, forzar: forzar);
      }
    }
  }

  static (Col, String) _partirClave(String k) {
    final i = k.indexOf(':');
    return (Col.values.byName(k.substring(0, i)), k.substring(i + 1));
  }

  // ---------------------------------------------------------------- pull

  bool _hayPendiente(Col c, String id) => almacen.operaciones().any((o) => o.toca(c, id));

  /// Aplica un documento del servidor respetando las operaciones pendientes del teléfono.
  void _upsertRemoto(Col col, Map<String, dynamic> d, {bool forzar = false}) {
    final id = d['id'] as String?;
    if (id == null) return;
    final pendiente = !forzar && _hayPendiente(col, id);
    if (d['borradoEn'] != null || d['fueraDeVentana'] == true) {
      if (!pendiente) almacen.quitar(col, id);
      return;
    }
    if (pendiente) return; // el resultado del push traerá lo vigente
    final local = almacen.leer(col, id);
    final vRemota = (d['version'] as int?) ?? 0;
    if (forzar || local == null || vRemota >= ((local['version'] as int?) ?? 0)) {
      final nuevo = Map<String, dynamic>.from(d);
      // Se conservan marcas solo locales (retención de paciente, aviso de duplicado).
      if (local != null && col == Col.paciente) {
        for (final k in ['duplicadoAvisado', 'retenidoHasta']) {
          if (local[k] != null) nuevo[k] = local[k];
        }
      }
      almacen.guardar(col, nuevo);
    }
  }

  static const _colecciones = {
    'usuarios': Col.usuario,
    'horarios': Col.horario,
    'bloqueos': Col.bloqueo,
    'sillones': Col.sillon,
    'catalogo': Col.catalogo,
    'pacientes': Col.paciente,
    'pacientesReferenciados': Col.paciente,
    'citas': Col.cita,
    'cargos': Col.cargo,
    'pagos': Col.pago,
  };

  void _aplicarPagina(Map<String, dynamic> r, Set<String>? vistos) {
    final clinica = r['clinica'];
    if (clinica is Map) {
      final c = Map<String, dynamic>.from(clinica);
      c['id'] = 'clinica';
      almacen.guardar(Col.clinica, c);
    }
    for (final e in _colecciones.entries) {
      final lista = r[e.key];
      if (lista is! List) continue;
      for (final x in lista) {
        final d = Map<String, dynamic>.from(x as Map);
        vistos?.add(claveDoc(e.value, d['id'] as String));
        _upsertRemoto(e.value, d);
      }
    }
  }

  /// Descarga los cambios. Con la base vacía, sin cursor, con otro rol o con
  /// `CURSOR_INVALIDO`, hace la carga inicial completa.
  Future<void> descargar() async {
    var est = almacen.estado();
    final rol = rolActual();
    var inicial = est.cursor == null || (est.rolDatos != null && rol != null && est.rolDatos != rol);
    while (true) {
      try {
        if (inicial) {
          await _cargaInicial();
        } else {
          await _incremental();
        }
        break;
      } on ApiFallo catch (f) {
        if (f.tipo == FalloTipo.cursorInvalido && !inicial) {
          inicial = true;
          continue;
        }
        rethrow;
      }
    }
    est = almacen.estado();
    est.rolDatos = rol ?? est.rolDatos;
    almacen.guardarEstado(est);
  }

  Future<void> _incremental() async {
    var hayMas = true;
    while (hayMas) {
      final r = await api.cambios(almacen.estado().cursor, rolDatos: almacen.estado().rolDatos);
      _aplicarPagina(r, null);
      final est = almacen.estado();
      est.cursor = (r['cursor'] as String?) ?? est.cursor;
      almacen.guardarEstado(est);
      hayMas = r['hayMas'] == true;
    }
  }

  /// Cada página trae la forma de `/sync/cambios` más `siguiente` (nulo en la última; contrato §9.1).
  /// Se quita lo que el servidor ya no envía y no tiene cambios pendientes.
  Future<void> _cargaInicial() async {
    final vistos = <String>{};
    String? pagina;
    String? cursorFinal;
    do {
      final r = await api.inicial(pagina: pagina);
      _aplicarPagina(r, vistos);
      cursorFinal = (r['cursor'] as String?) ?? cursorFinal;
      pagina = r['siguiente'] as String?;
    } while (pagina != null);
    for (final c in [Col.cita, Col.cargo, Col.pago, Col.paciente, Col.bloqueo]) {
      for (final d in almacen.listar(c)) {
        final id = d['id'] as String;
        if (!vistos.contains(claveDoc(c, id)) && d['_pendiente'] != true && !_hayPendiente(c, id)) {
          almacen.quitar(c, id);
        }
      }
    }
    final est = almacen.estado();
    est.cursor = cursorFinal;
    est.ventanaHasta = _hoyUtc().add(const Duration(days: ventanaAdelanteDias));
    est.ultimaVentana = _ahora().toUtc();
    almacen.guardarEstado(est);
  }

  DateTime _hoyUtc() => zona.inicioDelDiaUtc(zona.fechaLocal(_ahora().toUtc()));

  /// Una vez al día: trae las citas que entraron a la ventana sin cambios (diseño §3.3).
  Future<void> refrescarVentana() async {
    final est = almacen.estado();
    final hoy = _hoyUtc();
    if (est.ultimaVentana != null && est.ultimaVentana!.isAfter(hoy)) return;
    final desde = est.ventanaHasta ?? hoy.subtract(const Duration(days: ventanaAtrasDias));
    final hasta = hoy.add(const Duration(days: ventanaAdelanteDias));
    final r = await api.citas(desde, hasta);
    for (final x in (r['citas'] as List? ?? const [])) {
      _upsertRemoto(Col.cita, Map<String, dynamic>.from(x as Map));
    }
    for (final x in (r['pacientes'] as List? ?? const [])) {
      _upsertRemoto(Col.paciente, Map<String, dynamic>.from(x as Map));
    }
    est.ventanaHasta = hasta;
    est.ultimaVentana = _ahora().toUtc();
    almacen.guardarEstado(est);
  }

  /// Purga local: citas con más de 30 días, y lo que ya nada referencia (sin pendientes).
  void purgar() {
    final corte = _hoyUtc().subtract(const Duration(days: ventanaAtrasDias));
    final ops = almacen.operaciones();
    bool libre(Col c, String id) => !ops.any((o) => o.toca(c, id));
    for (final d in almacen.citasEntre(DateTime.fromMillisecondsSinceEpoch(0, isUtc: true), corte)) {
      final id = d['id'] as String;
      if (d['_pendiente'] != true && libre(Col.cita, id)) almacen.quitar(Col.cita, id);
    }
    final citas = {for (final c in almacen.listar(Col.cita)) c['id'] as String};
    final cargos = almacen.listar(Col.cargo);
    for (final c in cargos) {
      final id = c['id'] as String;
      final citaId = c['citaId'] as String?;
      if (c['estado'] != 'PENDIENTE' && citaId != null && !citas.contains(citaId) && c['_pendiente'] != true && libre(Col.cargo, id)) {
        almacen.quitar(Col.cargo, id);
      }
    }
    final cargosVivos = {for (final c in almacen.listar(Col.cargo)) c['id'] as String};
    for (final p in almacen.listar(Col.pago)) {
      if (!cargosVivos.contains(p['cargoId']) && p['_pendiente'] != true) almacen.quitar(Col.pago, p['id'] as String);
    }
    final conCita = {for (final c in almacen.listar(Col.cita)) c['pacienteId'] as String};
    final conCargo = {for (final c in almacen.listar(Col.cargo)) c['pacienteId'] as String};
    final ahoraMs = _ahora().millisecondsSinceEpoch;
    for (final p in almacen.listar(Col.paciente)) {
      final id = p['id'] as String;
      final retenido = (p['retenidoHasta'] as int?) ?? 0;
      if (!conCita.contains(id) && !conCargo.contains(id) && p['_pendiente'] != true && libre(Col.paciente, id) && retenido < ahoraMs) {
        almacen.quitar(Col.paciente, id);
      }
    }
  }

  /// "Buscados recientemente": se conserva al paciente 7 días (S3).
  void retenerPaciente(String id) {
    final p = almacen.leer(Col.paciente, id);
    if (p == null) return;
    p['retenidoHasta'] = _ahora().add(const Duration(days: _retenerPacienteDias)).millisecondsSinceEpoch;
    almacen.guardar(Col.paciente, p, pendiente: p['_pendiente'] == true);
  }

  // ---------------------------------------------------------------- ciclo completo

  Future<void> _enviarIncidente() async {
    final raw = await seguro.read(claveIncidentePendiente);
    if (raw == null) return;
    try {
      await api.incidente(Map<String, dynamic>.from(jsonDecode(raw) as Map));
      await seguro.delete(claveIncidentePendiente);
    } on ApiFallo {
      // Sin red o servidor caído: la marca queda para el próximo ciclo.
    }
  }

  /// Push y luego pull. `true` si no queda nada pendiente de enviar.
  @override
  Future<bool> sincronizar() => sincronizarForzado();

  Future<bool> sincronizarForzado({bool forzar = false}) {
    final actual = _completa;
    if (actual != null) return actual;
    final f = _sincronizar(forzar);
    _completa = f;
    f.whenComplete(() => _completa = null).ignore();
    return f;
  }

  Future<bool> _sincronizar(bool forzar) async {
    try {
      await _enviarIncidente();
      final push = await empujar(forzar: forzar);
      if (push.huboFalloDeTransporte) return false;
      if (almacen.operaciones().isNotEmpty) return false;
      await descargar();
      try {
        await refrescarVentana();
      } on ApiFallo {
        // La ventana se reintenta mañana; no bloquea lo demás.
      }
      purgar();
      enLinea = true;
      return true;
    } on ApiFallo catch (f) {
      if (f.tipo == FalloTipo.sinRed) enLinea = false;
      return false;
    }
  }

  void dispose() => estadoEnvio.close();
}

enum EstadoEnvio { pendiente, enviando, errorAlEnviar, todoEnviado }

extension OperacionX on Operacion {
  String get clave => claveDoc(entidadCol, entidadId);

  /// ¿Esta operación toca el documento (por su entidad o por los que modifica)?
  bool toca(Col c, String id) =>
      (entidadCol == c && entidadId == id) || (antes?.containsKey(claveDoc(c, id)) ?? false);
}
