import 'package:dio/dio.dart';

import '../../../core/network/api_error.dart';

/// Resultado de una operación dentro del lote (diseño §3.4).
class ResultadoOp {
  const ResultadoOp({
    required this.opId,
    required this.resultado,
    this.codigo,
    this.detalle,
    this.entidades = const {},
    this.avisos = const [],
  });

  final String opId;

  /// APLICADA, CONFLICTO_VERSION, CONFLICTO_HORARIO, RECHAZADA o NO_PROCESADA.
  final String resultado;
  final String? codigo;
  final Map<String, dynamic>? detalle;

  /// `{citas: [], cargos: [], pagos: [], pacientes: [], bloqueos: []}` con lo vigente en el servidor.
  final Map<String, List<Map<String, dynamic>>> entidades;
  final List<String> avisos;

  bool get aplicada => resultado == 'APLICADA';

  factory ResultadoOp.fromJson(Map<String, dynamic> j) {
    final ent = <String, List<Map<String, dynamic>>>{};
    final raw = j['entidades'];
    if (raw is Map) {
      for (final e in raw.entries) {
        if (e.value is List) {
          ent[e.key as String] = [
            for (final x in e.value as List) Map<String, dynamic>.from(x as Map)
          ];
        }
      }
    }
    return ResultadoOp(
      opId: j['opId'] as String,
      resultado: j['resultado'] as String,
      codigo: (j['codigo'] ?? j['resultadoCodigo']) as String?,
      detalle: j['detalle'] is Map
          ? Map<String, dynamic>.from(j['detalle'] as Map)
          : null,
      entidades: ent,
      avisos: [for (final a in (j['avisos'] as List? ?? const [])) a as String],
    );
  }
}

class RespuestaPush {
  const RespuestaPush(this.resultados, {this.retryAfter});
  final List<ResultadoOp> resultados;
  final Duration? retryAfter;
}

/// Llamadas del módulo Agenda al API (`/sync/*`, `/agenda/*`, `/pacientes/*`).
/// Nunca se registran cuerpos de respuesta en logs (H-13).
class AgendaApi {
  AgendaApi(this._dio, {this.dispositivoId});
  final Dio _dio;

  /// UUID del teléfono; viaja en `X-Dispositivo-Id` (idempotencia y `DispositivoSync`).
  final Future<String> Function()? dispositivoId;

  Future<Options> _opciones({Duration? timeout}) async {
    final id = await dispositivoId?.call();
    return Options(
      headers: {if (id != null) 'X-Dispositivo-Id': id},
      sendTimeout: timeout,
      receiveTimeout: timeout,
    );
  }

  static Duration _tope(Duration d) => d > topeRetryAfter ? topeRetryAfter : d;

  Future<T> _llamar<T>(
      Future<Response<dynamic>> Function() f, T Function(dynamic) leer) async {
    try {
      final r = await f();
      return leer(r.data);
    } catch (e) {
      throw ApiFallo.desde(e);
    }
  }

  Future<RespuestaPush> push({
    required String dispositivoId,
    required String? cursorBase,
    required List<Map<String, dynamic>> operaciones,
    Duration? timeout,
  }) async {
    try {
      final r = await _dio.post<Map<String, dynamic>>(
        '/sync/operaciones',
        data: {
          'dispositivoId': dispositivoId,
          'cursorBase': cursorBase,
          'operaciones': operaciones
        },
        options: await _opciones(timeout: timeout),
      );
      final ra = int.tryParse(r.headers.value('retry-after') ?? '');
      return RespuestaPush(
        [
          for (final x in (r.data!['resultados'] as List))
            ResultadoOp.fromJson(Map<String, dynamic>.from(x as Map))
        ],
        retryAfter: ra == null ? null : _tope(Duration(seconds: ra)),
      );
    } catch (e) {
      throw ApiFallo.desde(e);
    }
  }

  Future<Map<String, dynamic>> cambios(String? desde,
      {int limite = 500, String? rolDatos}) async {
    final o = await _opciones();
    return _llamar(
      () => _dio.get<dynamic>('/sync/cambios',
          queryParameters: {
            'desde': desde,
            'limite': limite,
            if (rolDatos != null) 'rolDatos': rolDatos
          },
          options: o),
      (d) => Map<String, dynamic>.from(d as Map),
    );
  }

  Future<Map<String, dynamic>> inicial({String? pagina}) async {
    final o = await _opciones();
    return _llamar(
      () => _dio.get<dynamic>('/sync/inicial',
          queryParameters: {if (pagina != null) 'pagina': pagina}, options: o),
      (d) => Map<String, dynamic>.from(d as Map),
    );
  }

  Future<Map<String, dynamic>> citas(DateTime desde, DateTime hasta) async {
    final o = await _opciones();
    return _llamar(
      () => _dio.get<dynamic>('/agenda/citas',
          queryParameters: {
            'desde': desde.toUtc().toIso8601String(),
            'hasta': hasta.toUtc().toIso8601String()
          },
          options: o),
      (d) => d is List ? {'citas': d} : Map<String, dynamic>.from(d as Map),
    );
  }

  Future<List<Map<String, dynamic>>> buscarPacientes(String q) async {
    final o = await _opciones();
    return _llamar(
      () => _dio.get<dynamic>('/pacientes',
          queryParameters: {
            'q': q.length > 50 ? q.substring(0, 50) : q,
            'limite': 20
          },
          options: o),
      (d) {
        final lista = d is List
            ? d
            : (d as Map)['pacientes'] as List? ??
                (d)['items'] as List? ??
                const [];
        return [for (final x in lista) Map<String, dynamic>.from(x as Map)];
      },
    );
  }

  Future<Map<String, dynamic>> ficha(String pacienteId) async {
    final o = await _opciones();
    return _llamar(
      () => _dio.get<dynamic>('/pacientes/$pacienteId/ficha', options: o),
      (d) => Map<String, dynamic>.from(d as Map),
    );
  }

  Future<void> incidente(Map<String, dynamic> cuerpo) async {
    final o = await _opciones();
    return _llamar(
        () => _dio.post<dynamic>('/sync/incidentes', data: cuerpo, options: o),
        (_) {});
  }
}
