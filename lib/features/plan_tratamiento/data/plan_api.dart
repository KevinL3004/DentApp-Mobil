import 'package:dio/dio.dart';

import '../../../core/network/api_error.dart';
import '../domain/opciones_plan.dart';
import '../domain/plan.dart';

/// Plan de tratamiento (contrato §5). Solo en línea: nada se guarda en disco ni en ObjectBox.
/// Los errores se convierten en [ApiFallo] sin copiar el cuerpo.
class PlanApi {
  PlanApi(this._dio, {this.dispositivoId});
  final Dio _dio;
  final Future<String?> Function()? dispositivoId;

  Future<Options> _opts() async {
    final d = await dispositivoId?.call();
    return Options(headers: {if (d != null) 'X-Dispositivo-Id': d});
  }

  Future<T> _llamar<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on DioException catch (e) {
      throw ApiFallo.desde(e);
    } on FormatException {
      throw const ApiFallo(FalloTipo.servidor);
    } on TypeError {
      throw const ApiFallo(FalloTipo.servidor);
    }
  }

  /// `GET /planes/opciones` (cualquier rol del personal, `no-store`): doctores activos y motivos de rechazo.
  Future<OpcionesPlan> opciones() => _llamar(() async {
        final r = await _dio.get<dynamic>('/planes/opciones',
            options: await _opts());
        if (r.data is! Map) throw const ApiFallo(FalloTipo.servidor);
        return OpcionesPlan.desde(Map<String, dynamic>.from(r.data as Map));
      });

  /// `GET /pacientes/:id/planes`: los planes del paciente con líneas y totales (más reciente primero).
  Future<List<PlanTratamiento>> planes(String pacienteId) => _llamar(() async {
        final r = await _dio.get<dynamic>('/pacientes/$pacienteId/planes',
            options: await _opts());
        if (r.data is! List) throw const ApiFallo(FalloTipo.servidor);
        return [
          for (final p in r.data as List)
            PlanTratamiento.desde(Map<String, dynamic>.from(p as Map))
        ];
      });

  /// `POST /planes/:id/lineas/:lineaId/realizar`. [versionEsperada] es la versión del **plan**.
  /// El mismo [opId] en un reintento devuelve el resultado original (no duplica el cargo).
  Future<void> realizarLinea(String planId, String lineaId,
          {required String opId,
          required int versionEsperada,
          required String realizadaEn,
          String? realizadaPorId}) =>
      _llamar(() async {
        await _dio.post<dynamic>('/planes/$planId/lineas/$lineaId/realizar',
            data: {
              'opId': opId,
              'versionEsperada': versionEsperada,
              'realizadaEn': realizadaEn,
              if (realizadaPorId != null) 'realizadaPorId': realizadaPorId,
            },
            options: await _opts());
      });
}
