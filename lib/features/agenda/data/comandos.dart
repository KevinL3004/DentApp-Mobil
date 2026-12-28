import 'dart:async';

import 'package:uuid/uuid.dart';

import '../../../core/network/api_error.dart';
import '../../../core/time/zona.dart';
import '../domain/cobros.dart';
import '../domain/formato.dart';
import '../domain/modelos.dart';
import 'agenda_api.dart';
import 'almacen_agenda.dart';
import 'sync_service.dart';

/// Quién actúa (el rol sale de la sesión; el servidor lo revalida siempre, AG-91).
class ContextoComando {
  const ContextoComando(
      {required this.usuarioId, required this.rol, required this.clinicaId});
  final String usuarioId;
  final Rol rol;
  final String clinicaId;
}

enum EstadoComando {
  /// El servidor la aplicó dentro del tiempo de espera.
  aplicada,

  /// Guardada en el teléfono y pendiente de enviar (sin red, lento o 5xx).
  guardadaLocal,

  /// Aplicada pero el servidor la marcó en conflicto de horario.
  conflictoHorario,

  /// El servidor la rechazó; el cambio local se deshizo.
  rechazada,
}

class ResultadoComando {
  const ResultadoComando(this.opId, this.estado, [this.resultadoOp]);
  final String opId;
  final EstadoComando estado;
  final ResultadoOp? resultadoOp;

  bool get ok => estado != EstadoComando.rechazada;
  String? get codigo =>
      resultadoOp?.codigo ??
      (resultadoOp?.resultado == 'CONFLICTO_VERSION'
          ? 'VERSION_DESACTUALIZADA'
          : null);
}

/// Rechazo local antes de encolar (p. ej. una asistente que manda una bandera de gestor).
class ComandoInvalido implements Exception {
  const ComandoInvalido(this.codigo);
  final String codigo;
  @override
  String toString() => 'ComandoInvalido($codigo)';
}

/// Resultado de rehacer un cambio en conflicto.
class ResultadoReaplicar {
  const ResultadoReaplicar(
      {required this.aplicadas, this.error, this.noReaplicables = const []});
  final int aplicadas;

  /// Código del primer fallo (p. ej. `ACCION_NO_PERMITIDA`, `SOLAPE_DOCTOR`); `null` si todo se rehízo.
  final String? error;

  /// Tipos que no se pueden rehacer con un toque (se hacen a mano desde su formulario).
  final List<String> noReaplicables;
  bool get completo => error == null && noReaplicables.isEmpty;
}

const tiempoEsperaEnvio = Duration(seconds: 8);

/// Escrituras de la agenda: aplican el cambio **local al instante** (optimista), lo encolan
/// como operación idempotente y, si hay red, intentan enviarlo de inmediato. En línea y sin
/// red se usa el mismo camino (diseño §3.1).
class AgendaComandos {
  AgendaComandos({
    required this.almacen,
    required this.sync,
    required this.contexto,
    DateTime Function()? ahora,
    Zona? zona,
  })  : _ahora = ahora ?? DateTime.now,
        zona = zona ?? Zona.de(Zona.guatemala);

  final AlmacenAgenda almacen;
  final SyncService sync;
  final ContextoComando Function() contexto;
  final DateTime Function() _ahora;
  final Zona zona;
  static const _uuid = Uuid();

  String nuevoId() => _uuid.v4();

  // ---------------------------------------------------------------- núcleo

  String _iso(DateTime d) => d.toUtc().toIso8601String();
  DateTime get _ahoraUtc => _ahora().toUtc();

  /// Los instantes de citas y bloqueos van con segundos y milisegundos en 0 (contrato: si no, 422).
  DateTime _redondeado(DateTime d) {
    final u = d.toUtc();
    return DateTime.utc(u.year, u.month, u.day, u.hour, u.minute);
  }

  /// Citas y bloqueos a más de 2 años: el servidor responde 422 `FECHA_FUERA_DE_RANGO`; se evita ir.
  void _validarHorizonte(DateTime d) {
    if (d.toUtc().isAfter(_ahoraUtc.add(const Duration(days: 730)))) {
      throw const ComandoInvalido('FECHA_FUERA_DE_RANGO');
    }
  }

  Doc _copia(Doc d) =>
      Map<String, dynamic>.from(d)..removeWhere((k, _) => k.startsWith('_'));

  Doc _sube(Doc d, Map<String, dynamic> cambios) =>
      {..._copia(d), ...cambios, 'version': ((d['version'] as int?) ?? 0) + 1};

  void _exigirGestor() {
    if (!contexto().rol.esGestor) {
      throw const ComandoInvalido('ACCION_NO_PERMITIDA');
    }
  }

  Future<ResultadoComando> _ejecutar({
    required String tipo,
    required Col col,
    required String entidadId,
    required int? versionEsperada,
    required Map<String, dynamic> datos,
    required Map<String, Doc?> Function(String opId) cambios,
  }) async {
    // Con los datos locales en borrado (cierre de sesión, baja) no se acepta nada: no decir "guardado".
    if (!almacen.disponible) throw const ComandoInvalido('DATOS_BORRADOS');
    final opId = nuevoId();
    final nuevos =
        cambios(opId); // clave "col:id" -> documento nuevo (null = se elimina)
    final antes = <String, Doc?>{
      for (final k in nuevos.keys)
        k: () {
          final i = k.indexOf(':');
          final d = almacen.leer(
              Col.values.byName(k.substring(0, i)), k.substring(i + 1));
          return d == null ? null : _copia(d);
        }(),
    };
    final op = Operacion(
      opId: opId,
      tipo: tipo,
      entidadId: entidadId,
      entidadCol: col,
      versionEsperada: versionEsperada,
      realizadaEn: _ahoraUtc,
      cursorBase: almacen.estado().cursor,
      datos: datos,
      antes: antes,
      sinRed: !sync.enLinea,
    );
    almacen.encolar(op);
    for (final e in nuevos.entries) {
      final i = e.key.indexOf(':');
      final c = Col.values.byName(e.key.substring(0, i));
      if (e.value == null) {
        almacen.quitar(c, e.key.substring(i + 1));
      } else {
        almacen.guardar(c, e.value!, pendiente: true);
      }
    }
    ResumenPush resumen;
    try {
      resumen = await sync.empujar(timeout: tiempoEsperaEnvio);
    } on ApiFallo {
      if (!almacen.disponible) throw const ComandoInvalido('DATOS_BORRADOS');
      return ResultadoComando(opId, EstadoComando.guardadaLocal);
    }
    if (!almacen.disponible) throw const ComandoInvalido('DATOS_BORRADOS');
    final r = resumen.resultados[opId];
    unawaited(sync.sincronizar()); // el pull y lo demás, sin esperar
    if (r == null) {
      // Pasaron 8 s o falló el transporte: queda "pendiente de enviar" con su cuerpo intacto
      // (`sinRed` se fijó al encolar y no se reescribe: cambiaría el hash).
      return ResultadoComando(opId, EstadoComando.guardadaLocal);
    }
    switch (r.resultado) {
      case 'APLICADA':
        return ResultadoComando(opId, EstadoComando.aplicada, r);
      case 'CONFLICTO_HORARIO':
        return ResultadoComando(opId, EstadoComando.conflictoHorario, r);
      case 'NO_PROCESADA':
        return ResultadoComando(opId, EstadoComando.guardadaLocal, r);
      default:
        // En línea el rechazo se muestra en el formulario: no queda alerta en la campana.
        for (final c in almacen.conflictos()) {
          if (c.tuCambio.any((t) => t['opId'] == opId)) {
            almacen.quitarConflicto(c.id);
          }
        }
        return ResultadoComando(opId, EstadoComando.rechazada, r);
    }
  }

  Doc? _ver(Col c, String id) => almacen.leer(c, id);

  Cita _cita(String id) => Cita(
      _ver(Col.cita, id) ?? (throw const ComandoInvalido('NO_ENCONTRADO')));

  List<Cargo> _cargosDeCita(String citaId) => [
        for (final c in almacen.listar(Col.cargo))
          if (c['citaId'] == citaId) Cargo(c)
      ];

  List<Pago> _pagos() => [for (final p in almacen.listar(Col.pago)) Pago(p)];

  ClinicaCfg get _clinica =>
      ClinicaCfg(almacen.leer(Col.clinica, 'clinica') ?? const {});

  Doc _cargoNuevo({
    required String id,
    required String pacienteId,
    required String citaId,
    required String tipo,
    required String origen,
    required int monto,
    String estado = 'PENDIENTE',
    String? exoneradoMotivo,
  }) =>
      {
        'id': id,
        'clinicaId': contexto().clinicaId,
        'pacienteId': pacienteId,
        'citaId': citaId,
        'tipo': tipo,
        'origen': origen,
        'montoSugerido': montoApi(monto),
        'monto': montoApi(monto),
        'estado': estado,
        if (exoneradoMotivo != null) 'exoneradoMotivo': exoneradoMotivo,
        'version': 1,
        'creadoEn': _iso(_ahoraUtc),
      };

  /// Regla única de cobro al perderse la cita (contrato §6, `cobros-casos.json`): aplica la acción al
  /// ANTICIPO o RESERVA vivo y devuelve si hay que generar el cargo CANCELACION normal.
  /// Lo anulado por perder la cita lleva `anuladoPorCita` (no el texto del motivo) para poder
  /// restaurarlo al corregir el estado.
  bool _perderReserva(
      String citaId, CausaPerdida causa, Map<String, Doc?> cambios) {
    final pagos = _pagos();
    final viva = reservaVivaDeCita(_cargosDeCita(citaId));
    final regla = reglaPerdidaCita(causa,
        tipo: viva?.tipo,
        conPagoVigente: viva != null && pagado(pagos, viva.id) > 0);
    if (viva != null) {
      final k = claveDoc(Col.cargo, viva.id);
      switch (regla.reserva) {
        case AccionReserva.anular:
          cambios[k] =
              _sube(viva.j, {'estado': 'ANULADO', 'anuladoPorCita': true});
        case AccionReserva.retener:
          cambios[k] = _sube(viva.j, {'estado': 'RETENIDO'});
        case AccionReserva.aplicarComoAbono:
          cambios[k] = _sube(viva.j, {'aplicadoComoAbonoEn': _iso(_ahoraUtc)});
        case AccionReserva.ninguna:
          break;
      }
    }
    return regla.generaCancelacion;
  }

  // ---------------------------------------------------------------- pacientes

  Future<ResultadoComando> crearPaciente({
    required String id,
    required String nombres,
    required String apellidos,
    required String telefono8,
    required String origenId,
    String? origenTexto,
    String? fechaNacimiento,
    String? campanaOrigen,
    bool? aceptaWhatsapp,
    String? nota,
    bool confirmarNoDuplicado = false,
  }) {
    // `datos` va sin `id` (campo reservado: viaja como `entidadId`).
    final datos = {
      'nombres': nombres.trim(),
      'apellidos': apellidos.trim(),
      'telefono': '+502$telefono8',
      'origenId': origenId,
      if (origenTexto != null) 'origenTexto': origenTexto.trim(),
      if (fechaNacimiento != null) 'fechaNacimiento': fechaNacimiento,
      if (campanaOrigen != null && campanaOrigen.trim().isNotEmpty)
        'campanaOrigen': campanaOrigen.trim(),
      if (aceptaWhatsapp != null) 'aceptaWhatsapp': aceptaWhatsapp,
      if (nota != null && nota.trim().isNotEmpty) 'nota': nota.trim(),
      if (confirmarNoDuplicado) 'confirmarNoDuplicado': true,
    };
    return _ejecutar(
      tipo: 'PACIENTE_CREAR',
      col: Col.paciente,
      entidadId: id,
      versionEsperada: null,
      datos: datos,
      cambios: (_) => {
        claveDoc(Col.paciente, id): {
          ...datos,
          'id': id,
          'clinicaId': contexto().clinicaId,
          'primeraAtencionEn': null,
          'version': 1,
          'creadoEn': _iso(_ahoraUtc),
        }..remove('confirmarNoDuplicado'),
      },
    );
  }

  Future<ResultadoComando> editarPaciente(
      String id, Map<String, dynamic> campos) {
    final p = _ver(Col.paciente, id) ??
        (throw const ComandoInvalido('NO_ENCONTRADO'));
    return _ejecutar(
      tipo: 'PACIENTE_EDITAR',
      col: Col.paciente,
      entidadId: id,
      versionEsperada: (p['version'] as int?) ?? 0,
      datos: campos,
      cambios: (_) => {claveDoc(Col.paciente, id): _sube(p, campos)},
    );
  }

  // ---------------------------------------------------------------- citas

  /// `anticipo`: el formulario ya decidió (paciente nuevo sin anticipo vigente).
  Future<ResultadoComando> crearCita({
    required String id,
    required String pacienteId,
    required String doctorId,
    String? sillonId,
    required DateTime inicio,
    required int duracionMin,
    String? motivo,
    bool confirmarFueraDeHorario = false,
    String? sobrecupoMotivo,
    bool registroTardio = false,
    String? reprogramadaDesdeId,
  }) {
    if (!contexto().rol.esGestor &&
        (confirmarFueraDeHorario ||
            sobrecupoMotivo != null ||
            registroTardio)) {
      throw const ComandoInvalido('ACCION_NO_PERMITIDA');
    }
    inicio = _redondeado(inicio);
    _validarHorizonte(inicio);
    final paciente = Paciente(_ver(Col.paciente, pacienteId) ??
        (throw const ComandoInvalido('NO_ENCONTRADO')));
    final cargosPaciente = [
      for (final c in almacen.listar(Col.cargo))
        if (c['pacienteId'] == pacienteId) Cargo(c)
    ];
    final pideAnticipo = requiereAnticipo(
        pacienteNuevo: paciente.esNuevo, cargosDelPaciente: cargosPaciente);
    final datos = {
      'pacienteId': pacienteId,
      'doctorId': doctorId,
      if (sillonId != null) 'sillonId': sillonId,
      'inicio': _iso(inicio),
      'duracionMin': duracionMin,
      if (motivo != null && motivo.trim().isNotEmpty) 'motivo': motivo.trim(),
      if (confirmarFueraDeHorario) 'confirmarFueraDeHorario': true,
      if (sobrecupoMotivo != null) 'sobrecupo': {'motivo': sobrecupoMotivo},
      if (registroTardio) 'registroTardio': true,
      if (reprogramadaDesdeId != null)
        'reprogramadaDesdeId': reprogramadaDesdeId,
    };
    return _ejecutar(
      tipo: 'CITA_CREAR',
      col: Col.cita,
      entidadId: id,
      versionEsperada: null,
      datos: datos,
      cambios: (opId) {
        final ahora = _ahoraUtc;
        final c = <String, Doc?>{
          claveDoc(Col.cita, id): {
            'id': id,
            'clinicaId': contexto().clinicaId,
            'pacienteId': pacienteId,
            'doctorId': doctorId,
            'sillonId': sillonId,
            'inicio': _iso(inicio),
            'fin': _iso(inicio.add(Duration(minutes: duracionMin))),
            'duracionMin': duracionMin,
            'motivo': motivo != null && motivo.trim().isNotEmpty
                ? motivo.trim()
                : null,
            'estado': registroTardio ? 'ATENDIDA' : 'AGENDADA',
            'estadoCambiadoEn': _iso(ahora),
            'canal': 'MOVIL',
            'creadoPorId': contexto().usuarioId,
            'esPrimeraCita': paciente.esNuevo,
            'registroTardio': registroTardio,
            'fueraDeHorario': confirmarFueraDeHorario,
            'sobrecupo': sobrecupoMotivo != null,
            'sobrecupoMotivo': sobrecupoMotivo,
            'conflicto': null,
            'reprogramaciones': 0,
            'reprogramadaDesdeId': reprogramadaDesdeId,
            'confirmacionRespuesta': 'SIN_RESPUESTA',
            'avisoEstado': 'NO_REQUIERE',
            'version': 1,
            'creadoEn': _iso(ahora),
          },
        };
        if (pideAnticipo) {
          final cid = cargoIdDe(opId);
          c[claveDoc(Col.cargo, cid)] = _cargoNuevo(
            id: cid,
            pacienteId: pacienteId,
            citaId: id,
            tipo: 'ANTICIPO',
            origen: 'PACIENTE_NUEVO',
            monto: _clinica.montoAnticipo,
          );
        }
        if (registroTardio) {
          c[claveDoc(Col.paciente, pacienteId)] = _sube(paciente.j, {
            if (paciente.esNuevo) 'primeraAtencionEn': _iso(ahora),
          });
        }
        return c;
      },
    );
  }

  Future<ResultadoComando> editarCita(
    String id, {
    String? pacienteId,
    String? doctorId,
    String? sillonId,
    bool quitarSillon = false,
    String? motivo,
    int? duracionMin,
    bool confirmarFueraDeHorario = false,
    String? sobrecupoMotivo,
  }) {
    if (!contexto().rol.esGestor &&
        (confirmarFueraDeHorario || sobrecupoMotivo != null)) {
      throw const ComandoInvalido('ACCION_NO_PERMITIDA');
    }
    final c = _cita(id);
    final datos = {
      if (pacienteId != null) 'pacienteId': pacienteId,
      if (doctorId != null) 'doctorId': doctorId,
      if (sillonId != null) 'sillonId': sillonId,
      if (quitarSillon) 'sillonId': null,
      if (motivo != null) 'motivo': motivo,
      if (duracionMin != null) 'duracionMin': duracionMin,
      if (confirmarFueraDeHorario) 'confirmarFueraDeHorario': true,
      if (sobrecupoMotivo != null) 'sobrecupo': {'motivo': sobrecupoMotivo},
    };
    return _ejecutar(
      tipo: 'CITA_EDITAR',
      col: Col.cita,
      entidadId: id,
      versionEsperada: c.version,
      datos: datos,
      cambios: (_) => {
        // Editar sin cambiar `inicio` conserva la confirmación (AG-31).
        claveDoc(Col.cita, id): _sube(c.j, {
          if (pacienteId != null) 'pacienteId': pacienteId,
          if (doctorId != null) 'doctorId': doctorId,
          if (sillonId != null || quitarSillon)
            'sillonId': quitarSillon ? null : sillonId,
          if (motivo != null)
            'motivo': motivo.trim().isEmpty ? null : motivo.trim(),
          if (duracionMin != null) ...{
            'duracionMin': duracionMin,
            'fin': _iso(c.inicio.add(Duration(minutes: duracionMin))),
          },
          if (confirmarFueraDeHorario) 'fueraDeHorario': true,
          if (sobrecupoMotivo != null) ...{
            'sobrecupo': true,
            'sobrecupoMotivo': sobrecupoMotivo,
            'conflicto': null
          },
        }),
      },
    );
  }

  Future<ResultadoComando> reprogramarCita(
    String id, {
    required DateTime inicio,
    int? duracionMin,
    String? doctorId,
    String? sillonId,
    bool cuentaComoCancelacion = false,
    bool confirmarFueraDeHorario = false,
    String? sobrecupoMotivo,
  }) {
    if (!contexto().rol.esGestor &&
        (confirmarFueraDeHorario || sobrecupoMotivo != null)) {
      throw const ComandoInvalido('ACCION_NO_PERMITIDA');
    }
    inicio = _redondeado(inicio);
    _validarHorizonte(inicio);
    final c = _cita(id);
    final dur = duracionMin ?? c.duracionMin;
    final datos = {
      'inicio': _iso(inicio),
      if (duracionMin != null) 'duracionMin': duracionMin,
      if (doctorId != null) 'doctorId': doctorId,
      if (sillonId != null) 'sillonId': sillonId,
      if (cuentaComoCancelacion) 'cuentaComoCancelacion': true,
      if (confirmarFueraDeHorario) 'confirmarFueraDeHorario': true,
      if (sobrecupoMotivo != null) 'sobrecupo': {'motivo': sobrecupoMotivo},
    };
    return _ejecutar(
      tipo: 'CITA_REPROGRAMAR',
      col: Col.cita,
      entidadId: id,
      versionEsperada: c.version,
      datos: datos,
      cambios: (opId) {
        final r = <String, Doc?>{
          claveDoc(Col.cita, id): _sube(c.j, {
            'inicio': _iso(inicio),
            'fin': _iso(inicio.add(Duration(minutes: dur))),
            'duracionMin': dur,
            if (doctorId != null) 'doctorId': doctorId,
            if (sillonId != null) 'sillonId': sillonId,
            'estado': 'AGENDADA', // pierde la confirmación (AG-31)
            'confirmacionRespuesta': 'SIN_RESPUESTA',
            'confirmacionMedio': null,
            'confirmacionEn': null,
            'reprogramaciones': c.reprogramaciones + 1,
            'avisoEstado': 'PENDIENTE',
            'avisoMotivo': 'REPROGRAMACION',
            'avisoMedio': null,
            'avisoEn': null,
            'conflicto': null,
            if (confirmarFueraDeHorario) 'fueraDeHorario': true,
            if (sobrecupoMotivo != null) ...{
              'sobrecupo': true,
              'sobrecupoMotivo': sobrecupoMotivo
            },
          }),
        };
        if (cuentaComoCancelacion &&
            _perderReserva(id, CausaPerdida.reprogramacionComoCancelacion, r)) {
          final cid = cargoIdDe(opId);
          r[claveDoc(Col.cargo, cid)] = _cargoNuevo(
            id: cid,
            pacienteId: c.pacienteId,
            citaId: id,
            tipo: 'CANCELACION',
            origen: 'REPROGRAMACION_COMO_CANCELACION',
            monto: _clinica.montoCancelacion,
          );
        }
        return r;
      },
    );
  }

  Future<ResultadoComando> confirmarCita(String id,
      {required bool asistira, required String medio, String? justificacion}) {
    final c = _cita(id);
    return _ejecutar(
      tipo: 'CITA_CONFIRMAR',
      col: Col.cita,
      entidadId: id,
      versionEsperada: c.version,
      datos: {
        'respuesta': asistira ? 'ASISTIRA' : 'NO_ASISTIRA',
        'medio': medio,
        if (justificacion != null && justificacion.trim().isNotEmpty)
          'justificacion': justificacion.trim(),
      },
      cambios: (_) => {
        claveDoc(Col.cita, id): _sube(c.j, {
          'estado': asistira ? 'CONFIRMADA' : c.estado,
          'confirmacionRespuesta': asistira ? 'ASISTIRA' : 'NO_ASISTIRA',
          'confirmacionMedio': medio,
          'confirmacionEn': _iso(_ahoraUtc),
          'confirmacionPorId': contexto().usuarioId,
          'confirmacionJustificacion':
              justificacion != null && justificacion.trim().isNotEmpty
                  ? justificacion.trim()
                  : null,
        }),
      },
    );
  }

  Future<ResultadoComando> atenderCita(String id) {
    final c = _cita(id);
    final p = _ver(Col.paciente, c.pacienteId);
    return _ejecutar(
      tipo: 'CITA_ATENDER',
      col: Col.cita,
      entidadId: id,
      versionEsperada: c.version,
      datos: const {},
      cambios: (_) => {
        claveDoc(Col.cita, id): _sube(c.j, {
          'estado': 'ATENDIDA',
          'estadoCambiadoEn': _iso(_ahoraUtc),
          'conflicto': null
        }),
        if (p != null && p['primeraAtencionEn'] == null)
          claveDoc(Col.paciente, c.pacienteId):
              _sube(p, {'primeraAtencionEn': _iso(_ahoraUtc)}),
      },
    );
  }

  Future<ResultadoComando> noAsistio(String id, {String? justificacion}) {
    final c = _cita(id);
    return _ejecutar(
      tipo: 'CITA_NO_ASISTIO',
      col: Col.cita,
      entidadId: id,
      versionEsperada: c.version,
      datos: {
        if (justificacion != null && justificacion.trim().isNotEmpty)
          'justificacion': justificacion.trim()
      },
      cambios: (opId) {
        final r = <String, Doc?>{
          claveDoc(Col.cita, id): _sube(c.j, {
            'estado': 'NO_ASISTIO',
            'conflicto':
                null, // cancelar, atender o no asistir resuelve el conflicto
            'estadoCambiadoEn': _iso(_ahoraUtc),
            'noAsistioJustificacion':
                justificacion != null && justificacion.trim().isNotEmpty
                    ? justificacion.trim()
                    : null,
          }),
        };
        if (_perderReserva(id, CausaPerdida.noAsistio, r)) {
          final cid = cargoIdDe(opId);
          r[claveDoc(Col.cargo, cid)] = _cargoNuevo(
            id: cid,
            pacienteId: c.pacienteId,
            citaId: id,
            tipo: 'CANCELACION',
            origen: 'NO_ASISTIO',
            monto: _clinica.montoCancelacion,
          );
        }
        return r;
      },
    );
  }

  /// `sinCobroMotivo` y `canceladaPorClinica` solo los puede usar un gestor (H-01).
  Future<ResultadoComando> cancelarCita(
    String id, {
    required bool canceladaPorClinica,
    required String motivoCancelacionId,
    String? motivoTexto,
    String? sinCobroMotivo,
  }) {
    if (!contexto().rol.esGestor &&
        (canceladaPorClinica || sinCobroMotivo != null)) {
      throw const ComandoInvalido('ACCION_NO_PERMITIDA');
    }
    final c = _cita(id);
    final ahora = _ahoraUtc;
    return _ejecutar(
      tipo: 'CITA_CANCELAR',
      col: Col.cita,
      entidadId: id,
      versionEsperada: c.version,
      datos: {
        'canceladaPor': canceladaPorClinica ? 'CLINICA' : 'PACIENTE',
        'motivoCancelacionId': motivoCancelacionId,
        if (motivoTexto != null && motivoTexto.trim().isNotEmpty)
          'motivoTexto': motivoTexto.trim(),
        if (sinCobroMotivo != null)
          'sinCobro': {'motivo': sinCobroMotivo.trim()},
      },
      cambios: (opId) {
        final r = <String, Doc?>{
          claveDoc(Col.cita, id): _sube(c.j, {
            'estado': 'CANCELADA',
            'conflicto': null,
            'estadoCambiadoEn': _iso(ahora),
            'canceladaPor': canceladaPorClinica ? 'CLINICA' : 'PACIENTE',
            'motivoCancelacionId': motivoCancelacionId,
            'motivoCancelacionTexto':
                motivoTexto != null && motivoTexto.trim().isNotEmpty
                    ? motivoTexto.trim()
                    : null,
            'canceladaEn': _iso(ahora),
            'anticipacionHoras': c.inicio.difference(ahora).inHours,
            'avisoEstado': 'PENDIENTE',
            'avisoMotivo': 'CANCELACION',
            'avisoMedio': null,
            'avisoEn': null,
          }),
        };
        // Si cancela la clínica el anticipo no cambia (sirve para la siguiente cita del paciente nuevo);
        // una RESERVA sin pagar se anula y una pagada queda como saldo a favor.
        final genera = _perderReserva(
            id,
            canceladaPorClinica ? CausaPerdida.clinica : CausaPerdida.paciente,
            r);
        if (genera) {
          final cid = cargoIdDe(opId);
          r[claveDoc(Col.cargo, cid)] = _cargoNuevo(
            id: cid,
            pacienteId: c.pacienteId,
            citaId: id,
            tipo: 'CANCELACION',
            origen: 'CANCELACION_PACIENTE',
            monto: _clinica.montoCancelacion,
            estado: sinCobroMotivo != null ? 'EXONERADO' : 'PENDIENTE',
            exoneradoMotivo: sinCobroMotivo?.trim(),
          );
        }
        return r;
      },
    );
  }

  /// Al pasar a CANCELADA hay que decir quién canceló (`canceladaPor`, contrato §5.2): si es la clínica
  /// no hay cobro y el anticipo no cambia (igual que `cancelarCita`).
  Future<ResultadoComando> corregirEstado(String id,
      {required String estadoNuevo,
      required String motivo,
      bool canceladaPorClinica = false}) {
    _exigirGestor();
    final c = _cita(id);
    return _ejecutar(
      tipo: 'CITA_CORREGIR_ESTADO',
      col: Col.cita,
      entidadId: id,
      versionEsperada: c.version,
      datos: {
        'estadoNuevo': estadoNuevo,
        'motivo': motivo.trim(),
        if (estadoNuevo == 'CANCELADA')
          'canceladaPor': canceladaPorClinica ? 'CLINICA' : 'PACIENTE',
      },
      cambios: (opId) {
        final r = <String, Doc?>{
          claveDoc(Col.cita, id): _sube(c.j, {
            'estado': estadoNuevo,
            'estadoCambiadoEn': _iso(_ahoraUtc),
            'correccionMotivo': motivo.trim(),
            if (estadoNuevo == 'CANCELADA')
              'canceladaPor': canceladaPorClinica ? 'CLINICA' : 'PACIENTE',
          }),
        };
        // Salir de NO_ASISTIO o CANCELADA anula el cobro de cancelación pendiente (S8) y devuelve la
        // reserva o el anticipo perdidos por la cita a PAGADO/PENDIENTE (contrato §6; lo anulado por
        // perder la cita se reconoce por `anuladoPorCita`, nunca por el texto del motivo).
        final vuelveActiva = estadoNuevo == 'AGENDADA' ||
            estadoNuevo == 'CONFIRMADA' ||
            estadoNuevo == 'ATENDIDA';
        if (c.estado == 'NO_ASISTIO' || c.estado == 'CANCELADA') {
          final pagos = _pagos();
          for (final g in _cargosDeCita(id)) {
            if (g.tipo == 'CANCELACION' && g.estado == 'PENDIENTE') {
              r[claveDoc(Col.cargo, g.id)] = _sube(
                  g.j, {'estado': 'ANULADO', 'anuladoMotivo': motivo.trim()});
            }
            if ((g.tipo == 'ANTICIPO' || g.tipo == 'RESERVA') && vuelveActiva) {
              if (g.estado == 'RETENIDO') {
                r[claveDoc(Col.cargo, g.id)] = _sube(g.j, {
                  'estado': estadoSegunPagos(
                      Cargo({...g.j, 'estado': 'PENDIENTE'}), pagos)
                });
              } else if (g.estado == 'ANULADO' && g.anuladoPorCita) {
                r[claveDoc(Col.cargo, g.id)] = _sube(
                    g.j, {'estado': 'PENDIENTE', 'anuladoPorCita': false});
              }
            }
          }
        }
        // Salir de ATENDIDA o de CANCELADA limpia el «aplicado como abono» (contrato §5).
        if ((c.estado == 'ATENDIDA' || c.estado == 'CANCELADA') &&
            estadoNuevo != c.estado) {
          for (final g in _cargosDeCita(id)) {
            if ((g.tipo == 'ANTICIPO' || g.tipo == 'RESERVA') &&
                g.aplicadoComoAbono) {
              r[claveDoc(Col.cargo, g.id)] =
                  _sube(g.j, {'aplicadoComoAbonoEn': null});
            }
          }
        }
        // Entrar en CANCELADA o NO_ASISTIO aplica la regla única de cobro, igual que el flujo normal.
        if (estadoNuevo == 'NO_ASISTIO' || estadoNuevo == 'CANCELADA') {
          final causa = estadoNuevo == 'NO_ASISTIO'
              ? CausaPerdida.noAsistio
              : canceladaPorClinica
                  ? CausaPerdida.clinica
                  : CausaPerdida.paciente;
          if (_perderReserva(id, causa, r)) {
            final cid = cargoIdDe(opId);
            r[claveDoc(Col.cargo, cid)] = _cargoNuevo(
              id: cid,
              pacienteId: c.pacienteId,
              citaId: id,
              tipo: 'CANCELACION',
              origen: estadoNuevo == 'NO_ASISTIO'
                  ? 'NO_ASISTIO'
                  : 'CANCELACION_PACIENTE',
              monto: _clinica.montoCancelacion,
            );
          }
        }
        return r;
      },
    );
  }

  Future<ResultadoComando> avisarCita(String id,
      {required String medio, bool sinConsentimientoWhatsapp = false}) {
    final c = _cita(id);
    return _ejecutar(
      tipo: 'CITA_AVISO',
      col: Col.cita,
      entidadId: id,
      versionEsperada: c.version,
      datos: {
        'medio': medio,
        if (sinConsentimientoWhatsapp) 'sinConsentimientoWhatsapp': true
      },
      cambios: (_) => {
        claveDoc(Col.cita, id): _sube(c.j, {
          'avisoEstado': 'NOTIFICADO',
          'avisoMedio': medio,
          'avisoEn': _iso(_ahoraUtc),
          'avisoPorId': contexto().usuarioId,
          'avisoSinConsentimientoWhatsapp': sinConsentimientoWhatsapp,
        }),
      },
    );
  }

  /// Resuelve o aprueba un conflicto guardado (S1). El servidor recalcula los choques.
  Future<ResultadoComando> revalidarCita(String id,
      {String? sobrecupoMotivo, bool confirmarFueraDeHorario = false}) {
    if (sobrecupoMotivo != null || confirmarFueraDeHorario) _exigirGestor();
    final c = _cita(id);
    return _ejecutar(
      tipo: 'CITA_REVALIDAR',
      col: Col.cita,
      entidadId: id,
      versionEsperada: c.version,
      datos: {
        if (sobrecupoMotivo != null) 'sobrecupo': {'motivo': sobrecupoMotivo},
        if (confirmarFueraDeHorario) 'confirmarFueraDeHorario': true,
      },
      cambios: (_) => {
        claveDoc(Col.cita, id): _sube(c.j, {
          if (sobrecupoMotivo != null) ...{
            'sobrecupo': true,
            'sobrecupoMotivo': sobrecupoMotivo,
            'conflicto': null
          },
          if (confirmarFueraDeHorario) ...{
            'fueraDeHorario': true,
            'conflicto': null
          },
        }),
      },
    );
  }

  // ---------------------------------------------------------------- cobros

  Future<ResultadoComando> registrarPago({
    required String cargoId,
    required int montoCentavos,
    required String medio,
    String? referencia,
    required DateTime pagadoEn,
  }) {
    final cargo = Cargo(_ver(Col.cargo, cargoId) ??
        (throw const ComandoInvalido('NO_ENCONTRADO')));
    final error = validarPago(
        monto: montoCentavos,
        medio: medio,
        referencia: referencia,
        pagadoEn: pagadoEn,
        ahora: _ahoraUtc);
    if (error != null) throw ComandoInvalido(error);
    final pagos = _pagos();
    // Una asistente no puede pagar más de lo que falta (el servidor también lo rechaza).
    if (!contexto().rol.esGestor && montoCentavos > faltaDe(cargo, pagos)) {
      throw const ComandoInvalido('MONTO_EXCEDE_SALDO');
    }
    final id = nuevoId();
    final ref = referencia == null || referencia.trim().isEmpty
        ? null
        : normalizarReferencia(referencia);
    final datos = {
      'cargoId':
          cargoId, // la ruta REST lo lleva en la URL; el push, en `datos`
      'monto': montoApi(montoCentavos),
      'pagadoEn': _iso(pagadoEn),
      'medio': medio,
      if (ref != null) 'referencia': ref,
    };
    return _ejecutar(
      tipo: 'PAGO_REGISTRAR',
      col: Col.pago,
      entidadId: id, // id del pago (el contrato lo toma como entidad principal)
      versionEsperada: null,
      datos: datos,
      cambios: (_) {
        final pago = <String, dynamic>{
          ...datos,
          'id': id,
          'clinicaId': contexto().clinicaId,
          'cargoId': cargoId,
          'pacienteId': cargo.pacienteId,
          'registradoPorId': contexto().usuarioId,
          'version': 1,
        };
        final nuevoCargo = Cargo({...cargo.j, 'estado': cargo.estado});
        final estado = estadoSegunPagos(nuevoCargo, [...pagos, Pago(pago)]);
        return {
          claveDoc(Col.pago, id): pago,
          if (estado != cargo.estado)
            claveDoc(Col.cargo, cargoId): _sube(cargo.j, {'estado': estado}),
        };
      },
    );
  }

  Future<ResultadoComando> anularPago(String pagoId, {required String motivo}) {
    _exigirGestor();
    final p = Pago(_ver(Col.pago, pagoId) ??
        (throw const ComandoInvalido('NO_ENCONTRADO')));
    final cargoDoc = _ver(Col.cargo, p.cargoId);
    return _ejecutar(
      tipo: 'PAGO_ANULAR',
      col: Col.pago,
      entidadId: pagoId,
      versionEsperada: p.version,
      datos: {'motivo': motivo.trim()},
      cambios: (_) {
        final anulado = _sube(p.j,
            {'anuladoEn': _iso(_ahoraUtc), 'anuladoMotivo': motivo.trim()});
        final r = <String, Doc?>{claveDoc(Col.pago, pagoId): anulado};
        if (cargoDoc != null) {
          final cargo = Cargo(cargoDoc);
          final otros = [
            for (final x in _pagos())
              if (x.id != pagoId) x,
            Pago(anulado)
          ];
          final estado = estadoSegunPagos(cargo, otros);
          if (estado != cargo.estado) {
            r[claveDoc(Col.cargo, cargo.id)] =
                _sube(cargo.j, {'estado': estado});
          }
        }
        return r;
      },
    );
  }

  Future<ResultadoComando> ajustarCargo(String cargoId,
      {required int montoCentavos, required String motivo}) {
    _exigirGestor();
    final c = Cargo(_ver(Col.cargo, cargoId) ??
        (throw const ComandoInvalido('NO_ENCONTRADO')));
    return _ejecutar(
      tipo: 'CARGO_AJUSTAR',
      col: Col.cargo,
      entidadId: cargoId,
      versionEsperada: c.version,
      datos: {'monto': montoApi(montoCentavos), 'motivo': motivo.trim()},
      cambios: (_) {
        final conMonto = Cargo({...c.j, 'monto': montoApi(montoCentavos)});
        return {
          claveDoc(Col.cargo, cargoId): _sube(c.j, {
            'monto': montoApi(montoCentavos),
            'ajusteMotivo': motivo.trim(),
            'estado': estadoSegunPagos(conMonto, _pagos()),
          }),
        };
      },
    );
  }

  Future<ResultadoComando> exonerarCargo(String cargoId,
      {required String motivo}) {
    _exigirGestor();
    final c = Cargo(_ver(Col.cargo, cargoId) ??
        (throw const ComandoInvalido('NO_ENCONTRADO')));
    if (pagado(_pagos(), cargoId) > 0) {
      throw const ComandoInvalido('CARGO_NO_EDITABLE');
    }
    return _ejecutar(
      tipo: 'CARGO_EXONERAR',
      col: Col.cargo,
      entidadId: cargoId,
      versionEsperada: c.version,
      datos: {'motivo': motivo.trim()},
      cambios: (_) => {
        claveDoc(Col.cargo, cargoId): _sube(c.j, {
          'estado': 'EXONERADO',
          'exoneradoMotivo': motivo.trim(),
          'exoneradoPorId': contexto().usuarioId,
          'exoneradoEn': _iso(_ahoraUtc),
        }),
      },
    );
  }

  // ---------------------------------------------------------------- bloqueos (solo gestores)

  Future<ResultadoComando> crearBloqueo({
    required String id,
    String? doctorId,
    required DateTime inicio,
    required DateTime fin,
    required String tipo,
    String? motivoTexto,
  }) {
    _exigirGestor();
    inicio = _redondeado(inicio);
    fin = _redondeado(fin);
    _validarHorizonte(fin);
    final datos = {
      if (doctorId != null) 'doctorId': doctorId,
      'inicio': _iso(inicio),
      'fin': _iso(fin),
      'tipo': tipo,
      if (motivoTexto != null && motivoTexto.trim().isNotEmpty)
        'motivoTexto': motivoTexto.trim(),
    };
    return _ejecutar(
      tipo: 'BLOQUEO_CREAR',
      col: Col.bloqueo,
      entidadId: id,
      versionEsperada: null,
      datos: datos,
      cambios: (_) => {
        claveDoc(Col.bloqueo, id): {
          ...datos,
          'id': id,
          'clinicaId': contexto().clinicaId,
          'origen': 'MOVIL',
          'conflicto': false,
          'version': 1,
        },
      },
    );
  }

  Future<ResultadoComando> editarBloqueo(
      String id, Map<String, dynamic> campos) {
    _exigirGestor();
    final b = Bloqueo(_ver(Col.bloqueo, id) ??
        (throw const ComandoInvalido('NO_ENCONTRADO')));
    campos = {...campos};
    for (final k in const ['inicio', 'fin']) {
      final v = campos[k];
      if (v is String) campos[k] = _iso(_redondeado(DateTime.parse(v)));
    }
    if (campos['fin'] is String) {
      _validarHorizonte(DateTime.parse(campos['fin'] as String));
    }
    return _ejecutar(
      tipo: 'BLOQUEO_EDITAR',
      col: Col.bloqueo,
      entidadId: id,
      versionEsperada: b.version,
      datos: campos,
      cambios: (_) => {claveDoc(Col.bloqueo, id): _sube(b.j, campos)},
    );
  }

  Future<ResultadoComando> eliminarBloqueo(String id) {
    _exigirGestor();
    final b = Bloqueo(_ver(Col.bloqueo, id) ??
        (throw const ComandoInvalido('NO_ENCONTRADO')));
    return _ejecutar(
      tipo: 'BLOQUEO_ELIMINAR',
      col: Col.bloqueo,
      entidadId: id,
      versionEsperada: b.version,
      datos: const {},
      cambios: (_) => {claveDoc(Col.bloqueo, id): null},
    );
  }

  Future<ResultadoComando> revalidarBloqueo(String id) {
    _exigirGestor();
    final b = Bloqueo(_ver(Col.bloqueo, id) ??
        (throw const ComandoInvalido('NO_ENCONTRADO')));
    return _ejecutar(
      tipo: 'BLOQUEO_REVALIDAR',
      col: Col.bloqueo,
      entidadId: id,
      versionEsperada: b.version,
      datos: const {},
      cambios: (_) => {claveDoc(Col.bloqueo, id): _sube(b.j, const {})},
    );
  }

  // ---------------------------------------------------------------- conflictos de sincronización

  static const _reaplicables = {
    'CITA_REPROGRAMAR',
    'CITA_CONFIRMAR',
    'CITA_ATENDER',
    'CITA_NO_ASISTIO',
    'CITA_EDITAR',
    'CITA_CANCELAR',
    'CITA_AVISO',
    'CITA_CORREGIR_ESTADO',
    'CITA_REVALIDAR',
  };

  /// ¿Se puede rehacer el cambio con un toque? Solo operaciones sobre una cita que sigue existiendo;
  /// crear citas, pacientes, pagos o bloqueos se vuelven a hacer a mano desde su formulario.
  bool esReaplicable(ConflictoSync c) =>
      c.entidadCol == Col.cita &&
      almacen.leer(Col.cita, c.entidadId) != null &&
      c.tuCambio.every((t) => _reaplicables.contains(t['tipo']));

  /// "Aplicar mi cambio otra vez": rehace **toda** la lista en orden con la versión actual, conserva
  /// las banderas (fuera de horario, sobrecupo, quitar sillón) y avisa de lo que no puede rehacer.
  Future<ResultadoReaplicar> reaplicar(ConflictoSync c) async {
    final no = [
      for (final t in c.tuCambio)
        if (!_reaplicables.contains(t['tipo'])) t['tipo'] as String
    ];
    if (no.isNotEmpty || !esReaplicable(c)) {
      return ResultadoReaplicar(
          aplicadas: 0,
          noReaplicables: no,
          error: no.isEmpty ? 'NO_ENCONTRADO' : null);
    }
    var aplicadas = 0;
    String? error;
    try {
      for (final t in c.tuCambio) {
        final r = await _reaplicarUna(c.entidadId, t['tipo'] as String,
            Map<String, dynamic>.from(t['datos'] as Map));
        if (r.estado == EstadoComando.rechazada) {
          error = r.codigo ?? 'RECHAZADA';
          break;
        }
        aplicadas++;
      }
    } on ComandoInvalido catch (e) {
      error = e.codigo;
    }
    if (error == null) {
      almacen.quitarConflicto(c.id);
    } else if (aplicadas > 0) {
      // Lo ya rehecho sale del conflicto; queda solo lo pendiente por resolver.
      almacen.guardarConflicto(ConflictoSync(
        id: c.id,
        entidadCol: c.entidadCol,
        entidadId: c.entidadId,
        codigo: c.codigo,
        creadoEn: c.creadoEn,
        tuCambio: c.tuCambio.sublist(aplicadas),
        detalle: c.detalle,
      ));
    }
    return ResultadoReaplicar(aplicadas: aplicadas, error: error);
  }

  Future<ResultadoComando> _reaplicarUna(
      String id, String tipo, Map<String, dynamic> d) {
    final sobrecupo = (d['sobrecupo'] as Map?)?['motivo'] as String?;
    final fuera = d['confirmarFueraDeHorario'] == true;
    switch (tipo) {
      case 'CITA_REPROGRAMAR':
        return reprogramarCita(id,
            inicio: DateTime.parse(d['inicio'] as String),
            duracionMin: d['duracionMin'] as int?,
            doctorId: d['doctorId'] as String?,
            sillonId: d['sillonId'] as String?,
            cuentaComoCancelacion: d['cuentaComoCancelacion'] == true,
            confirmarFueraDeHorario: fuera,
            sobrecupoMotivo: sobrecupo);
      case 'CITA_CONFIRMAR':
        return confirmarCita(id,
            asistira: d['respuesta'] == 'ASISTIRA',
            medio: d['medio'] as String,
            justificacion: d['justificacion'] as String?);
      case 'CITA_ATENDER':
        return atenderCita(id);
      case 'CITA_NO_ASISTIO':
        return noAsistio(id, justificacion: d['justificacion'] as String?);
      case 'CITA_EDITAR':
        return editarCita(id,
            pacienteId: d['pacienteId'] as String?,
            doctorId: d['doctorId'] as String?,
            sillonId: d['sillonId'] as String?,
            quitarSillon: d.containsKey('sillonId') && d['sillonId'] == null,
            motivo: d['motivo'] as String?,
            duracionMin: d['duracionMin'] as int?,
            confirmarFueraDeHorario: fuera,
            sobrecupoMotivo: sobrecupo);
      case 'CITA_CANCELAR':
        return cancelarCita(id,
            canceladaPorClinica: d['canceladaPor'] == 'CLINICA',
            motivoCancelacionId: d['motivoCancelacionId'] as String,
            motivoTexto: d['motivoTexto'] as String?,
            sinCobroMotivo: (d['sinCobro'] as Map?)?['motivo'] as String?);
      case 'CITA_AVISO':
        return avisarCita(id,
            medio: d['medio'] as String,
            sinConsentimientoWhatsapp: d['sinConsentimientoWhatsapp'] == true);
      case 'CITA_CORREGIR_ESTADO':
        return corregirEstado(id,
            estadoNuevo: d['estadoNuevo'] as String,
            motivo: d['motivo'] as String,
            canceladaPorClinica: d['canceladaPor'] == 'CLINICA');
      case 'CITA_REVALIDAR':
        return revalidarCita(id,
            sobrecupoMotivo: sobrecupo, confirmarFueraDeHorario: fuera);
    }
    throw const ComandoInvalido('TIPO_NO_REAPLICABLE');
  }

  void descartarConflicto(String id) => almacen.quitarConflicto(id);
}
