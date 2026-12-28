import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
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
const maxOperacionesIncidente = 1000;
const ventanaAtrasDias = 30;
const ventanaAdelanteDias = 180;
const _retenerPacienteDias = 7;

/// Tope de páginas por descarga: un servidor que siempre dice `hayMas` no cuelga el teléfono.
const maxPaginasPull = 100;

/// Tras tantos rechazos del lote entero, la operación pasa a conflicto visible (no atasca la bandeja).
const maxRechazosLote = 3;

/// Pull periódico mientras la app está en primer plano y con sesión.
const intervaloPull = Duration(minutes: 2);

/// Rango máximo de `GET /agenda/citas` (contrato §5.1) y hueco a partir del cual se prefiere
/// la carga inicial en vez de muchas llamadas.
const maxDiasRango = 62;
const _maxTramosVentana = 4;

final _reUuid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');

/// Temporizadores inyectables (las pruebas los controlan sin esperar tiempo real).
class Temporizadores {
  const Temporizadores();
  Timer una(Duration espera, void Function() accion) => Timer(espera, accion);
  Timer periodico(Duration cada, void Function() accion) =>
      Timer.periodic(cada, (_) => accion());
}

/// Espera exponencial de reintento: 2 s, 4 s, … hasta 5 min.
Duration esperaReintento(int intentos) {
  final s = 2 * (1 << (intentos - 1).clamp(0, 20));
  return Duration(seconds: s > 300 ? 300 : s);
}

class ResumenPush {
  const ResumenPush(
      {this.resultados = const {},
      this.huboFalloDeTransporte = false,
      this.retryAfter});
  final Map<String, ResultadoOp> resultados;
  final bool huboFalloDeTransporte;
  final Duration? retryAfter;
}

/// Motor de sincronización: **push antes de pull** (diseño §3). Las operaciones son
/// idempotentes (`opId`) y nunca se descartan por un error de red o 5xx.
class SyncService implements Sincronizacion {
  /// Producción: los ids que llegan del servidor siempre se validan como UUID (B5).
  SyncService({
    required AlmacenAgenda almacen,
    required AgendaApi api,
    required Future<String> Function() dispositivoId,
    required String? Function() rolActual,
    required AlmacenSeguro seguro,
    DateTime Function()? ahora,
    Zona? zona,
    Temporizadores temporizadores = const Temporizadores(),
  }) : this._(
          almacen: almacen,
          api: api,
          dispositivoId: dispositivoId,
          rolActual: rolActual,
          seguro: seguro,
          ahora: ahora,
          zona: zona,
          temporizadores: temporizadores,
          idsEstrictos: true,
        );

  /// Solo pruebas con ids cortos: no valida UUID. No existe en producción.
  @visibleForTesting
  SyncService.sinValidarIds({
    required AlmacenAgenda almacen,
    required AgendaApi api,
    required Future<String> Function() dispositivoId,
    required String? Function() rolActual,
    required AlmacenSeguro seguro,
    DateTime Function()? ahora,
    Zona? zona,
    Temporizadores temporizadores = const Temporizadores(),
  }) : this._(
          almacen: almacen,
          api: api,
          dispositivoId: dispositivoId,
          rolActual: rolActual,
          seguro: seguro,
          ahora: ahora,
          zona: zona,
          temporizadores: temporizadores,
          idsEstrictos: false,
        );

  SyncService._({
    required this.almacen,
    required this.api,
    required this.dispositivoId,
    required this.rolActual,
    required this.seguro,
    DateTime Function()? ahora,
    Zona? zona,
    required this.temporizadores,
    required this.idsEstrictos,
  })  : _ahora = ahora ?? DateTime.now,
        zona = zona ?? Zona.de(Zona.guatemala);

  final AlmacenAgenda almacen;
  final AgendaApi api;
  final Future<String> Function() dispositivoId;
  final String? Function() rolActual;
  final AlmacenSeguro seguro;
  final DateTime Function() _ahora;
  final Zona zona;
  final Temporizadores temporizadores;

  /// Los ids que llegan del servidor deben ser UUID (B5).
  @visibleForTesting
  final bool idsEstrictos;

  /// Último fallo del ciclo de sincronización (para mostrarlo y para las pruebas).
  ApiFallo? ultimoFallo;

  bool _cerrado = false;

  /// Tamaño actual del lote: baja a la mitad ante un 413 y vuelve a 50 cuando un envío llega.
  int _tamanoLote = maxOperacionesPorLote;
  Timer? _timerReintento;
  Timer? _timerPeriodico;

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
    if (_cerrado) return const ResumenPush();
    final resultados = <String, ResultadoOp>{};
    var transporte = false;
    Duration? retry;
    while (true) {
      final ops = almacen.operaciones();
      if (ops.isEmpty) break;
      final ahora = _ahora();
      final cabeza = ops.first;
      if (!forzar &&
          cabeza.proximoIntento != null &&
          cabeza.proximoIntento!.isAfter(ahora)) break;
      final lote = ops.take(_tamanoLote).toList();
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
        // 5xx, REINTENTAR, timeout, sin red o una respuesta ilegible (sin código HTTP): todo
        // sigue pendiente con espera exponencial (nunca se descarta).
        final reintentable = f.tipo == FalloTipo.sinRed ||
            f.tipo == FalloTipo.servidor ||
            f.tipo == FalloTipo.reintentar ||
            f.tipo == FalloTipo.demasiadosIntentos ||
            (f.tipo == FalloTipo.desconocido && f.statusCode == null);
        if (f.tipo == FalloTipo.sinRed) enLinea = false;
        if (reintentable) {
          _marcarReintento(lote, f.retryAfter, ahora);
          transporte = true;
          retry = f.retryAfter;
          estadoEnvio.add(EstadoEnvio.errorAlEnviar);
          break;
        }
        estadoEnvio.add(EstadoEnvio.errorAlEnviar);
        // 413: el lote es demasiado grande, no la operación: se parte a la mitad (S2). Solo una
        // operación sola que aun así no cabe pasa a conflicto.
        if (f.statusCode == 413) {
          if (lote.length > 1) {
            _tamanoLote = lote.length ~/ 2;
            continue;
          }
          _moverAConflicto(
              cabeza,
              ResultadoOp(
                  opId: cabeza.opId,
                  resultado: 'RECHAZADA',
                  codigo: 'CUERPO_DEMASIADO_GRANDE'));
          continue;
        }
        // La sesión (401, baja, contraseña), un 403 por cambio de rol o el límite de dispositivos no
        // son culpa de la operación: se propagan sin contarlas (S2). El pull detecta el cambio de rol.
        const deSesion = {
          FalloTipo.sesionInvalida,
          FalloTipo.cuentaDesactivada,
          FalloTipo.refreshConcurrente,
          FalloTipo.cambioPasswordRequerido,
          FalloTipo.almacenamiento,
          FalloTipo.accesoDenegado,
        };
        if (deSesion.contains(f.tipo) ||
            f.codigo == 'DEMASIADOS_DISPOSITIVOS') {
          ultimoFallo = f;
          rethrow;
        }
        // Un 4xx del lote entero que se repite no puede atascar la bandeja: tras N rechazos
        // la operación de la cabeza pasa a conflicto visible (con su código).
        cabeza.rechazosLote++;
        if (cabeza.rechazosLote >= maxRechazosLote) {
          _moverAConflicto(
              cabeza,
              ResultadoOp(
                  opId: cabeza.opId,
                  resultado: 'RECHAZADA',
                  codigo: f.codigo ?? 'RECHAZO_DEL_LOTE',
                  detalle: f.detalle));
          continue;
        }
        almacen.actualizarOperacion(cabeza);
        rethrow;
      }
      enLinea = true;
      _tamanoLote = maxOperacionesPorLote;
      var detener = false;
      for (final r in resp.resultados) {
        resultados[r.opId] = r;
        if (r.resultado == 'NO_PROCESADA') {
          detener = true;
          continue;
        }
        // Resultado desconocido o error interno del servidor: reintento con espera, nunca conflicto.
        if (!_aplicarResultado(r)) {
          final op =
              almacen.operaciones().where((o) => o.opId == r.opId).firstOrNull;
          if (op != null) _marcarReintento([op], null, ahora);
          detener = true;
        }
      }
      if (detener || resp.retryAfter != null) {
        final noProc = almacen
            .operaciones()
            .where((o) =>
                lote.any((l) => l.opId == o.opId) && o.proximoIntento == null)
            .toList();
        if (noProc.isNotEmpty) {
          _marcarReintento(noProc.take(1).toList(), resp.retryAfter, ahora,
              sumarIntento: false);
        }
        retry = resp.retryAfter;
        break;
      }
      // Si el servidor no devolvió resultado de alguna operación del lote, no se vuelve a
      // mandar en bucle: se reintenta en el siguiente ciclo.
      if (resp.resultados.isEmpty) break;
    }
    estadoEnvio.add(almacen.operaciones().isEmpty
        ? EstadoEnvio.todoEnviado
        : EstadoEnvio.pendiente);
    return ResumenPush(
        resultados: resultados,
        huboFalloDeTransporte: transporte,
        retryAfter: retry);
  }

  void _marcarReintento(
      List<Operacion> ops, Duration? retryAfter, DateTime ahora,
      {bool sumarIntento = true}) {
    // Solo cambian `intentos` y `proximoIntento`: el cuerpo de la operación (y su hash) no se toca.
    for (final o in ops) {
      if (sumarIntento) o.intentos++;
      var espera = esperaReintento(o.intentos == 0 ? 1 : o.intentos);
      if (retryAfter != null && retryAfter > espera) espera = retryAfter;
      if (espera > topeRetryAfter) espera = topeRetryAfter;
      o.proximoIntento = ahora.add(espera);
      almacen.actualizarOperacion(o);
    }
    _programarReintento(ahora);
  }

  /// Un temporizador para cuando venza el primer `proximoIntento` (disparador de sincronización).
  void _programarReintento(DateTime ahora) {
    if (_cerrado) return;
    final fechas = [
      for (final o in almacen.operaciones())
        if (o.proximoIntento != null) o.proximoIntento!
    ];
    if (fechas.isEmpty) return;
    final primera = fechas.reduce((a, b) => a.isBefore(b) ? a : b);
    var espera = primera.difference(ahora);
    if (espera.isNegative) espera = Duration.zero;
    _timerReintento?.cancel();
    _timerReintento = temporizadores.una(espera, () {
      if (!_cerrado) unawaited(sincronizar());
    });
  }

  /// `false` = hay que reintentar la operación (resultado desconocido o error interno).
  bool _aplicarResultado(ResultadoOp r) {
    final op = almacen.operaciones().where((o) => o.opId == r.opId).firstOrNull;
    if (op == null) {
      return true; // ya resuelta antes (respuesta repetida): idempotente
    }
    switch (r.resultado) {
      case 'APLICADA':
        almacen.quitarOperacion(op.opId);
        _aplicarEntidades(r.entidades, tras: op);
        _soltarPendientes(op);
        if (r.avisos.contains('POSIBLE_DUPLICADO')) {
          final p = almacen.leer(Col.paciente, op.entidadId);
          if (p != null) {
            p['duplicadoAvisado'] = true;
            almacen.guardar(Col.paciente, p,
                pendiente: p['_pendiente'] == true);
          }
        }
      case 'CONFLICTO_HORARIO':
        // El servidor guardó la cita o el bloqueo marcado como conflicto (AG-68, AG-44d).
        almacen.quitarOperacion(op.opId);
        _aplicarEntidades(r.entidades, tras: op);
        _soltarPendientes(op);
      case 'CONFLICTO_VERSION':
        _moverAConflicto(op, r);
      case 'RECHAZADA':
        // ERROR_INTERNO / REINTENTAR no son culpa del cambio: se reintenta con espera (M6).
        if (r.codigo == 'ERROR_INTERNO' || r.codigo == 'REINTENTAR') {
          return false;
        }
        _moverAConflicto(op, r);
      default:
        return false;
    }
    return true;
  }

  /// Quita la marca "pendiente" de los documentos que ya no tienen operaciones en la bandeja.
  void _soltarPendientes(Operacion op) {
    final restantes = almacen.operaciones();
    for (final k in (op.antes ?? {op.clave: null}).keys) {
      final (col, id) = _partirClave(k);
      if (!restantes.any((o) => o.toca(col, id))) {
        almacen.marcarPendiente(col, id, false);
      }
    }
  }

  void _moverAConflicto(Operacion op, ResultadoOp r) {
    final todas = almacen.operaciones();
    // La operación fallida y las siguientes sobre la misma entidad (cascada, §3.4).
    // Además de la misma entidad, un pago o un cambio de un cargo arrastra a los posteriores del mismo cargo (M7).
    final cargoDeOp = _cargoRelacionado(op);
    final afectadas = [
      for (final o in todas)
        if (o.opId == op.opId ||
            (o.orden > op.orden &&
                ((o.entidadId == op.entidadId &&
                        o.entidadCol == op.entidadCol) ||
                    (cargoDeOp != null && _cargoRelacionado(o) == cargoDeOp))))
          o,
    ];
    // Se deshace lo optimista de la última a la primera: queda el estado previo a la primera.
    for (final o in afectadas.reversed) {
      for (final e in (o.antes ?? const <String, Doc?>{}).entries) {
        final (col, id) = _partirClave(e.key);
        if (e.value == null) {
          almacen.quitar(col, id);
        } else {
          almacen.guardar(col, Map<String, dynamic>.from(e.value!),
              pendiente: false);
        }
      }
    }
    // Lo vigente en el servidor manda sobre la copia restaurada (`entidades` o `detalle.actual`).
    _aplicarEntidades(r.entidades, tras: op, forzar: true);
    final actual = r.detalle?['actual'];
    if (actual is Map) {
      _upsertRemoto(op.entidadCol, Map<String, dynamic>.from(actual),
          forzar: true);
    }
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
      codigo: r.resultado == 'CONFLICTO_VERSION'
          ? 'VERSION_DESACTUALIZADA'
          : (r.codigo ?? 'RECHAZADA'),
      creadoEn: _ahora().toUtc(),
      tuCambio: [
        for (final o in afectadas)
          {
            'opId': o.opId,
            'tipo': o.tipo,
            'datos': o.datos,
            'versionEsperada': o.versionEsperada
          },
      ],
      detalle: r.detalle,
    ));
  }

  /// Id del cargo al que afecta una operación de cobros, si la hay.
  static String? _cargoRelacionado(Operacion o) {
    switch (o.tipo) {
      case 'PAGO_REGISTRAR':
        return o.datos['cargoId'] as String?;
      case 'CARGO_AJUSTAR':
      case 'CARGO_EXONERAR':
        return o.entidadId;
      case 'PAGO_ANULAR':
        return o.antes?[claveDoc(Col.pago, o.entidadId)]?['cargoId'] as String?;
    }
    return null;
  }

  static const _clavesEntidades = {
    'pacientes': Col.paciente,
    'citas': Col.cita,
    'cargos': Col.cargo,
    'pagos': Col.pago,
    'bloqueos': Col.bloqueo,
  };

  void _aplicarEntidades(Map<String, List<Map<String, dynamic>>> ent,
      {required Operacion tras, bool forzar = false}) {
    _pendientesCache = forzar ? null : _clavesPendientes();
    try {
      _aplicarEntidadesInterno(ent, forzar);
    } finally {
      _pendientesCache = null;
    }
  }

  void _aplicarEntidadesInterno(
      Map<String, List<Map<String, dynamic>>> ent, bool forzar) {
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

  /// Claves `col:id` con operaciones pendientes, calculadas UNA vez por página o ciclo (descifrar la
  /// bandeja por cada documento recibido era O(n·m)).
  Set<String>? _pendientesCache;

  Set<String> _clavesPendientes() {
    final r = <String>{};
    for (final o in almacen.operaciones()) {
      r.add(claveDoc(o.entidadCol, o.entidadId));
      r.addAll(o.antes?.keys ?? const <String>[]);
    }
    return r;
  }

  bool _hayPendiente(Col c, String id) =>
      (_pendientesCache ?? _clavesPendientes()).contains(claveDoc(c, id));

  /// Aplica un documento del servidor respetando las operaciones pendientes del teléfono.
  void _upsertRemoto(Col col, Map<String, dynamic> d, {bool forzar = false}) {
    final id = d['id'] as String?;
    if (id == null || (idsEstrictos && !_reUuid.hasMatch(id))) {
      return; // B5: ids ajenos se ignoran
    }
    final pendiente = !forzar && _hayPendiente(col, id);
    if (d['borradoEn'] != null || d['fueraDeVentana'] == true) {
      if (!pendiente) almacen.quitar(col, id);
      return;
    }
    if (pendiente) return; // el resultado del push traerá lo vigente
    final local = almacen.leer(col, id);
    final vRemota = (d['version'] as int?) ?? 0;
    if (forzar ||
        local == null ||
        vRemota >= ((local['version'] as int?) ?? 0)) {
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
    _pendientesCache = _clavesPendientes();
    try {
      _aplicarPaginaInterno(r, vistos);
    } finally {
      _pendientesCache = null;
    }
  }

  void _aplicarPaginaInterno(Map<String, dynamic> r, Set<String>? vistos) {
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
    var inicial = est.cursor == null ||
        (est.rolDatos != null && rol != null && est.rolDatos != rol);
    while (true) {
      try {
        if (inicial) {
          await _cargaInicial();
        } else {
          await _incremental();
        }
        break;
      } on TypeError {
        throw const ApiFallo(FalloTipo
            .desconocido); // respuesta con otra forma: fallo de sincronización
      } on FormatException {
        throw const ApiFallo(FalloTipo.desconocido);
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
    var paginas = 0;
    while (hayMas) {
      if (++paginas > maxPaginasPull) {
        throw const ApiFallo(FalloTipo.desconocido);
      }
      final r = await api.cambios(almacen.estado().cursor,
          rolDatos: almacen.estado().rolDatos);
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
    var paginas = 0;
    do {
      if (++paginas > maxPaginasPull) {
        throw const ApiFallo(FalloTipo.desconocido);
      }
      final r = await api.inicial(pagina: pagina);
      _aplicarPagina(r, vistos);
      cursorFinal = (r['cursor'] as String?) ?? cursorFinal;
      pagina = r['siguiente'] as String?;
    } while (pagina != null);
    final conPendientes = _clavesPendientes();
    for (final c in [
      Col.cita,
      Col.cargo,
      Col.pago,
      Col.paciente,
      Col.bloqueo
    ]) {
      for (final d in almacen.listar(c)) {
        final id = d['id'] as String;
        if (!vistos.contains(claveDoc(c, id)) &&
            d['_pendiente'] != true &&
            !conPendientes.contains(claveDoc(c, id))) {
          almacen.quitar(c, id);
        }
      }
    }
    // La configuración viene completa en la primera página: lo que ya no llega se elimina (M5).
    for (final c in [Col.usuario, Col.sillon, Col.catalogo, Col.horario]) {
      for (final d in almacen.listar(c)) {
        final id = d['id'] as String;
        if (!vistos.contains(claveDoc(c, id))) almacen.quitar(c, id);
      }
    }
    final est = almacen.estado();
    est.cursor = cursorFinal;
    est.ventanaHasta = _hoyUtc().add(const Duration(days: ventanaAdelanteDias));
    est.ultimaVentana = _ahora().toUtc();
    almacen.guardarEstado(est);
  }

  DateTime _hoyUtc() => zona.inicioDelDiaUtc(zona.fechaLocal(_ahora().toUtc()));

  /// Una vez al día: trae lo que entró a la ventana sin cambios (diseño §3.3). El rango se parte
  /// en tramos de <= 62 días (contrato §5.1); si el hueco es muy grande se hace la carga inicial.
  /// Trae también cargos y pagos de esas citas.
  Future<void> refrescarVentana() async {
    final est = almacen.estado();
    final hoy = _hoyUtc();
    if (est.ultimaVentana != null && est.ultimaVentana!.isAfter(hoy)) return;
    final tope = hoy.add(const Duration(days: ventanaAdelanteDias));
    var desde = est.ventanaHasta ??
        hoy.subtract(const Duration(days: ventanaAtrasDias));
    if (tope.difference(desde).inDays > maxDiasRango * _maxTramosVentana) {
      await _cargaInicial(); // hueco grande (el teléfono estuvo mucho tiempo sin abrirse)
      return;
    }
    while (desde.isBefore(tope)) {
      final fin = desde.add(const Duration(days: maxDiasRango));
      final hasta = fin.isAfter(tope) ? tope : fin;
      final r = await api.citas(desde, hasta);
      for (final e in const [
        ('pacientes', Col.paciente),
        ('citas', Col.cita),
        ('cargos', Col.cargo),
        ('pagos', Col.pago)
      ]) {
        for (final x in (r[e.$1] as List? ?? const [])) {
          _upsertRemoto(e.$2, Map<String, dynamic>.from(x as Map));
        }
      }
      desde = hasta;
      final parcial = almacen.estado();
      parcial.ventanaHasta =
          hasta; // si falla un tramo, el siguiente ciclo sigue desde aquí
      almacen.guardarEstado(parcial);
    }
    final fin = almacen.estado();
    fin.ultimaVentana = _ahora().toUtc();
    almacen.guardarEstado(fin);
  }

  /// Purga local: citas con más de 30 días, y lo que ya nada referencia (sin pendientes).
  void purgar() {
    final corte = _hoyUtc().subtract(const Duration(days: ventanaAtrasDias));
    final ops = almacen.operaciones();
    bool libre(Col c, String id) => !ops.any((o) => o.toca(c, id));
    for (final d in almacen.citasEntre(
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true), corte)) {
      final id = d['id'] as String;
      if (d['_pendiente'] != true && libre(Col.cita, id)) {
        almacen.quitar(Col.cita, id);
      }
    }
    final citas = {for (final c in almacen.listar(Col.cita)) c['id'] as String};
    final cargos = almacen.listar(Col.cargo);
    for (final c in cargos) {
      final id = c['id'] as String;
      final citaId = c['citaId'] as String?;
      if (c['estado'] != 'PENDIENTE' &&
          citaId != null &&
          !citas.contains(citaId) &&
          c['_pendiente'] != true &&
          libre(Col.cargo, id)) {
        almacen.quitar(Col.cargo, id);
      }
    }
    final cargosVivos = {
      for (final c in almacen.listar(Col.cargo)) c['id'] as String
    };
    for (final p in almacen.listar(Col.pago)) {
      if (!cargosVivos.contains(p['cargoId']) && p['_pendiente'] != true) {
        almacen.quitar(Col.pago, p['id'] as String);
      }
    }
    final conCita = {
      for (final c in almacen.listar(Col.cita)) c['pacienteId'] as String
    };
    final conCargo = {
      for (final c in almacen.listar(Col.cargo)) c['pacienteId'] as String
    };
    final ahoraMs = _ahora().millisecondsSinceEpoch;
    for (final p in almacen.listar(Col.paciente)) {
      final id = p['id'] as String;
      final retenido = (p['retenidoHasta'] as int?) ?? 0;
      if (!conCita.contains(id) &&
          !conCargo.contains(id) &&
          p['_pendiente'] != true &&
          libre(Col.paciente, id) &&
          retenido < ahoraMs) {
        almacen.quitar(Col.paciente, id);
      }
    }
  }

  /// "Buscados recientemente": se conserva al paciente 7 días (S3).
  void retenerPaciente(String id) {
    final p = almacen.leer(Col.paciente, id);
    if (p == null) return;
    p['retenidoHasta'] = _ahora()
        .add(const Duration(days: _retenerPacienteDias))
        .millisecondsSinceEpoch;
    almacen.guardar(Col.paciente, p, pendiente: p['_pendiente'] == true);
  }

  // ---------------------------------------------------------------- ciclo completo

  DateTime? _ultimoIntentoIncidente;

  Future<void> _enviarIncidente() async {
    final raw = await seguro.read(claveIncidentePendiente);
    if (raw == null) return;
    // El servidor admite 5 incidentes por hora: tras un fallo no se insiste en cada ciclo.
    final ultimo = _ultimoIntentoIncidente;
    if (ultimo != null &&
        _ahora().difference(ultimo) < const Duration(minutes: 15)) return;
    _ultimoIntentoIncidente = _ahora();
    try {
      final c = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final perdidas = (c['operacionesPerdidas'] as int?) ?? 0;
      c['operacionesPerdidas'] = perdidas > maxOperacionesIncidente
          ? maxOperacionesIncidente
          : perdidas; // contrato: <= 1000
      await api.incidente(c);
      await seguro.delete(claveIncidentePendiente);
    } on ApiFallo {
      // Sin red, servidor caído o 429: la marca queda para más tarde.
    } on FormatException {
      await seguro.delete(
          claveIncidentePendiente); // marca ilegible: no se puede enviar nunca
    }
  }

  /// Push y luego pull. `true` si no queda nada pendiente de enviar.
  @override
  Future<bool> sincronizar() => sincronizarForzado();

  Future<bool> sincronizarForzado({bool forzar = false}) {
    final actual = _completa;
    if (actual != null) {
      // "Reintentar ahora" durante un ciclo en curso no se pierde: se encadena uno forzado al terminar.
      if (!forzar) return actual;
      final encadenado = actual.then((_) => sincronizarForzado(forzar: true));
      return encadenado;
    }
    final f = _sincronizar(forzar);
    _completa = f;
    f.whenComplete(() => _completa = null).ignore();
    return f;
  }

  Future<bool> _sincronizar(bool forzar) async {
    if (_cerrado) return false;
    ultimoFallo = null;
    try {
      await _enviarIncidente();
      _repararIlegibles();
      ResumenPush push;
      try {
        push = await empujar(forzar: forzar);
      } on ApiFallo catch (f) {
        if (f.tipo != FalloTipo.accesoDenegado) rethrow;
        // Un 403 del lote suele ser un cambio de rol: el pull lo detecta (`rolDatos`) y rehace la
        // carga inicial; por eso se deja correr. Las operaciones siguen pendientes (M-A).
        try {
          await descargar();
        } on ApiFallo {
          // el 403 es lo que se informa
        }
        ultimoFallo = f;
        return false;
      }
      if (push.huboFalloDeTransporte) return false;
      if (almacen.operaciones().isNotEmpty) return false;
      await descargar();
      try {
        await refrescarVentana();
      } on ApiFallo catch (f) {
        // Red o servidor caído: se reintenta mañana. Cualquier otro fallo (p. ej. RANGO_INVALIDO)
        // no se traga: queda como último fallo y el ciclo no se da por bueno.
        if (f.tipo != FalloTipo.sinRed && f.tipo != FalloTipo.servidor) {
          ultimoFallo = f;
          return false;
        }
        ultimoFallo = f;
      }
      purgar();
      enLinea = true;
      return true;
    } on ApiFallo catch (f) {
      ultimoFallo = f;
      estadoEnvio.add(EstadoEnvio.errorAlEnviar);
      if (f.tipo == FalloTipo.sinRed) enLinea = false;
      return false;
    }
  }

  /// Documentos que no se pudieron descifrar (llave rota, dato dañado): se quitan y se fuerza la
  /// carga inicial para volver a bajarlos (M2).
  void _repararIlegibles() {
    final claves = almacen.tomarIlegibles();
    if (claves.isEmpty) return;
    var descartadas = 0;
    for (final k in claves) {
      final i = k.indexOf(':');
      if (i <= 0) continue;
      final tipo = k.substring(0, i), id = k.substring(i + 1);
      if (tipo == 'op') {
        almacen.quitarOperacion(
            id); // una operación que no se puede leer no se puede enviar
        descartadas++; // y la persona debe enterarse: era un cambio suyo (M-B)
      } else if (tipo == 'conf') {
        almacen.quitarConflicto(id);
      } else if (Col.values.any((c) => c.name == tipo)) {
        almacen.quitar(Col.values.byName(tipo), id);
      }
    }
    final est = almacen.estado();
    est.cursor = null;
    est.descartadas += descartadas;
    almacen.guardarEstado(est);
  }

  /// La persona ya vio el aviso de cambios descartados (al salir de la campana).
  void limpiarAvisoDescartes() {
    final est = almacen.estado();
    if (est.descartadas == 0) return;
    est.descartadas = 0;
    almacen.guardarEstado(est);
  }

  // ---------------------------------------------------------------- disparadores

  /// Al pasar a primer plano con sesión: pull periódico cada 2 min (además de sincronizar al volver
  /// y al vencer `proximoIntento`).
  bool _primerPlano = false;

  void iniciarPrimerPlano() {
    _primerPlano = true;
    _timerPeriodico?.cancel();
    _timerPeriodico = temporizadores.periodico(intervaloPull, () {
      if (!_cerrado && rolActual() != null) unawaited(sincronizar());
    });
  }

  void detenerPrimerPlano() {
    _primerPlano = false;
    _timerPeriodico?.cancel();
    _timerPeriodico = null;
  }

  /// Antes de borrar los datos locales: cancela temporizadores, espera lo que esté en vuelo y no
  /// deja arrancar nada nuevo hasta [reanudar] (I5).
  Future<void> detener() async {
    _cerrado = true;
    _timerReintento?.cancel();
    _timerPeriodico?.cancel(); // se conserva `_primerPlano` para reanudar()
    _timerPeriodico = null;
    for (final f in [_empujando, _completa]) {
      if (f == null) continue;
      try {
        await f;
      } catch (_) {}
    }
  }

  /// Tras borrar (cierre, otra persona) vuelve a funcionar; si estaba en primer plano reanuda el pull periódico (S1).
  void reanudar() {
    _cerrado = false;
    if (_primerPlano) iniciarPrimerPlano();
  }

  void dispose() {
    _timerReintento?.cancel();
    _timerPeriodico?.cancel();
    estadoEnvio.close();
  }
}

enum EstadoEnvio { pendiente, enviando, errorAlEnviar, todoEnviado }

extension OperacionX on Operacion {
  String get clave => claveDoc(entidadCol, entidadId);

  /// ¿Esta operación toca el documento (por su entidad o por los que modifica)?
  bool toca(Col c, String id) =>
      (entidadCol == c && entidadId == id) ||
      (antes?.containsKey(claveDoc(c, id)) ?? false);
}
