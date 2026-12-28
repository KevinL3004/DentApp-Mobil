import 'dart:async';

import 'package:dentapp_mobile/core/time/zona.dart';
import 'package:dentapp_mobile/features/agenda/data/agenda_api.dart';
import 'package:dentapp_mobile/features/agenda/data/almacen_agenda.dart';
import 'package:dentapp_mobile/features/agenda/data/comandos.dart';
import 'package:dentapp_mobile/features/agenda/data/sync_service.dart';
import 'package:dentapp_mobile/features/agenda/domain/modelos.dart';
import 'package:dio/dio.dart';

import 'almacen_memoria.dart';
import 'fakes.dart';

/// Servidor simulado del push: responde según una función por operación.
typedef RespondeOp = Map<String, dynamic> Function(Map<String, dynamic> op);

/// Todo lo necesario para probar sincronización y comandos sin red real.
class AgendaHarness {
  AgendaHarness(
      {Rol rol = Rol.asistente,
      bool conSesion = true,
      String? rolActual = 'ASISTENTE',
      bool idsEstrictos = false})
      : _rol = rol {
    Zona.inicializar();
    dio = Dio(BaseOptions(baseUrl: 'http://prueba.local'))
      ..httpClientAdapter = adapter;
    sync = idsEstrictos
        ? SyncService(
            almacen: almacen,
            api: AgendaApi(dio, dispositivoId: () async => 'dispositivo-1'),
            dispositivoId: () async => 'dispositivo-1',
            rolActual: () => conSesion && rolActual != null ? rolTexto : null,
            seguro: seguro,
            ahora: () => ahora,
            temporizadores: temporizadores,
          )
        : SyncService.sinValidarIds(
            almacen: almacen,
            api: AgendaApi(dio, dispositivoId: () async => 'dispositivo-1'),
            dispositivoId: () async => 'dispositivo-1',
            rolActual: () => conSesion && rolActual != null ? rolTexto : null,
            seguro: seguro,
            ahora: () => ahora,
            temporizadores: temporizadores,
          );
    cmd = AgendaComandos(
      almacen: almacen,
      sync: sync,
      contexto: () =>
          ContextoComando(usuarioId: 'u1', rol: _rol, clinicaId: 'c1'),
      ahora: () => ahora,
    );
  }

  Rol _rol;
  set rol(Rol r) => _rol = r;
  String get rolTexto => switch (_rol) {
        Rol.doctor => 'DOCTOR',
        Rol.encargada => 'ASISTENTE_ENCARGADA',
        Rol.asistente => 'ASISTENTE',
      };

  DateTime ahora = DateTime.utc(2026, 12, 10, 14); // jueves 08:00 en Guatemala
  final temporizadores = TemporizadoresFalsos();
  final adapter = FakeAdapter();
  final almacen = AlmacenMemoria();
  final seguro = FakeAlmacen();
  late final Dio dio;
  late final SyncService sync;
  late final AgendaComandos cmd;

  /// Cuerpos enviados a `/sync/operaciones`, en orden.
  final List<Map<String, dynamic>> lotes = [];

  /// Respuesta del servidor por defecto: aplica todo sin devolver entidades.
  RespondeOp responde = (op) => {'opId': op['opId'], 'resultado': 'APLICADA'};

  /// Si no es null, el push falla con ese manejador (5xx, sin red…).
  FutureOr<ResponseBody> Function(RequestOptions)? falloPush;

  void instalarRutas() {
    adapter.rutas['POST /sync/operaciones'] = (o) {
      lotes.add(Map<String, dynamic>.from(o.data as Map));
      final f = falloPush;
      if (f != null) return f(o);
      final ops = (o.data as Map)['operaciones'] as List;
      return json(200, {
        'resultados': [
          for (final x in ops) responde(Map<String, dynamic>.from(x as Map))
        ],
        'servidorAhora': ahora.toIso8601String(),
      });
    };
  }

  /// Datos mínimos que el móvil necesita para trabajar.
  void sembrarBase({bool pacienteNuevo = true}) {
    almacen.guardar(Col.clinica, {
      'id': 'clinica',
      'nombre': 'Clínica Sonrisa',
      'zonaHoraria': 'America/Guatemala',
      'montoAnticipo': '200.00',
      'montoCancelacion': '100.00',
      'horarioProvisional': false,
    });
    almacen.guardar(Col.paciente, {
      'id': 'pac1',
      'clinicaId': 'c1',
      'nombres': 'Ana María',
      'apellidos': 'Pérez López',
      'telefono': '+50255551234',
      'origenId': 'o1',
      'aceptaWhatsapp': true,
      'version': 1,
      'primeraAtencionEn': pacienteNuevo ? null : '2026-01-10T15:00:00Z',
    });
    almacen.guardar(Col.usuario, {
      'id': 'doc1',
      'nombre': 'Dra. López',
      'rol': 'DOCTOR',
      'activo': true
    });
    almacen.guardar(Col.catalogo, {
      'id': 'm1',
      'catalogo': 'MOTIVO_CANCELACION',
      'codigo': 'TRABAJO',
      'nombre': 'Trabajo',
      'activo': true,
      'orden': 10
    });
  }

  String citaId = 'cita1';

  void sembrarCita(
      {String estado = 'AGENDADA',
      int version = 1,
      String inicio = '2026-12-11T15:00:00Z'}) {
    final ini = DateTime.parse(inicio);
    almacen.guardar(Col.cita, {
      'id': citaId,
      'clinicaId': 'c1',
      'pacienteId': 'pac1',
      'doctorId': 'doc1',
      'sillonId': null,
      'inicio': inicio,
      'fin': ini.add(const Duration(minutes: 30)).toIso8601String(),
      'duracionMin': 30,
      'estado': estado,
      'version': version,
      'reprogramaciones': 0,
    });
  }

  Doc cuerpoCitaServidor(
          {int version = 2, String estado = 'AGENDADA', String? conflicto}) =>
      {
        'id': citaId,
        'clinicaId': 'c1',
        'pacienteId': 'pac1',
        'doctorId': 'doc1',
        'inicio': '2026-12-11T15:00:00Z',
        'fin': '2026-12-11T15:30:00Z',
        'duracionMin': 30,
        'estado': estado,
        'version': version,
        'conflicto': conflicto,
      };
}

/// Temporizadores controlados por la prueba (sin esperar tiempo real).
class TemporizadoresFalsos implements Temporizadores {
  final List<TimerFalso> activos = [];

  @override
  Timer una(Duration espera, void Function() accion) {
    final t = TimerFalso(espera, accion, false);
    activos.add(t);
    return t;
  }

  @override
  Timer periodico(Duration cada, void Function() accion) {
    final t = TimerFalso(cada, accion, true);
    activos.add(t);
    return t;
  }

  Iterable<TimerFalso> get vivos => activos.where((t) => t.isActive);

  /// Dispara los temporizadores vivos (los de una vez se consumen).
  void disparar({bool soloPeriodicos = false, bool soloUnicos = false}) {
    for (final t in List.of(vivos)) {
      if (soloPeriodicos && !t.periodico) continue;
      if (soloUnicos && t.periodico) continue;
      t.disparar();
    }
  }
}

class TimerFalso implements Timer {
  TimerFalso(this.espera, this._accion, this.periodico);
  final Duration espera;
  final void Function() _accion;
  final bool periodico;
  bool _activo = true;

  void disparar() {
    if (!periodico) _activo = false;
    _accion();
  }

  @override
  void cancel() => _activo = false;
  @override
  bool get isActive => _activo;
  @override
  int get tick => 0;
}

/// Espera (sin depender de la velocidad de la máquina) a que se cumpla una condición asíncrona.
Future<void> esperarHasta(bool Function() condicion,
    {Duration limite = const Duration(seconds: 5)}) async {
  final fin = DateTime.now().add(limite);
  while (!condicion() && DateTime.now().isBefore(fin)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}
