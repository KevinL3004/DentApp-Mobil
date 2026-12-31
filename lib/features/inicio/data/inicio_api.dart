import 'package:dio/dio.dart';

import '../../../core/network/api_error.dart';
import '../domain/resumen_inicio.dart';

/// `GET /inicio/resumen`. Solo en línea: la respuesta nunca se guarda (minimización de datos).
/// Los errores se convierten en [ApiFallo] sin copiar el cuerpo.
class InicioApi {
  InicioApi(this._dio);
  final Dio _dio;

  Future<ResumenInicio> resumen() async {
    try {
      final r = await _dio.get<dynamic>('/inicio/resumen');
      if (r.data is! Map) throw const ApiFallo(FalloTipo.servidor);
      return ResumenInicio.desde(Map<String, dynamic>.from(r.data as Map));
    } on DioException catch (e) {
      throw ApiFallo.desde(e);
    } on FormatException {
      throw const ApiFallo(FalloTipo.servidor);
    } on TypeError {
      throw const ApiFallo(FalloTipo.servidor);
    }
  }
}
