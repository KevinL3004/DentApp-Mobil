import 'package:dio/dio.dart';

import '../../features/auth/data/sesion_manager.dart';
import '../../features/auth/data/token_store.dart';
import 'api_error.dart';

/// Añade el Bearer y, ante 401 `SESION_INVALIDA`, renueva la sesión una vez
/// (single-flight) y reintenta la petición original una sola vez.
/// Los 401 `PASSWORD_ACTUAL_INCORRECTA`, `CODIGO_INVALIDO`, etc. NO disparan refresh.
class AuthInterceptor extends Interceptor {
  AuthInterceptor(
      {required this.dio, required this.store, required this.sesiones});

  final Dio dio;
  final TokenStore store;
  final SesionManager sesiones;

  static const _rutasPublicas = ['/auth/login', '/auth/mfa/', '/auth/refresh'];
  static const _extraReintentado = 'reintentado';
  static const _extraGeneracion = 'generacionSesion';

  bool _esPublica(String path) => _rutasPublicas.any(path.startsWith);

  @override
  Future<void> onRequest(
      RequestOptions options, RequestInterceptorHandler handler) async {
    // Generación de la sesión con la que sale la petición: una respuesta tardía de otra sesión no actúa.
    options.extra.putIfAbsent(_extraGeneracion, () => sesiones.generacion);
    if (!_esPublica(options.path)) {
      final token = await store.accessToken();
      if (token != null) options.headers['Authorization'] = 'Bearer $token';
    }
    handler.next(options);
  }

  @override
  Future<void> onError(
      DioException err, ErrorInterceptorHandler handler) async {
    final req = err.requestOptions;
    if (err.response?.statusCode == 401 &&
        ApiFallo.desde(err).tipo == FalloTipo.cuentaDesactivada) {
      // Baja de la cuenta: borrado local inmediato, sin renovar ni reintentar (H-10). Solo si la
      // petición salió con la sesión vigente (B4): si entre tanto cambió la sesión, se ignora.
      if (req.extra[_extraGeneracion] == sesiones.generacion) {
        sesiones.onCuentaDesactivada?.call();
      }
      return handler.next(err);
    }
    final esSesionInvalida = err.response?.statusCode == 401 &&
        ApiFallo.desde(err).tipo == FalloTipo.sesionInvalida;
    if (!esSesionInvalida ||
        _esPublica(req.path) ||
        req.extra[_extraReintentado] == true) {
      return handler.next(err);
    }
    try {
      // 401 tardío: si el access ya cambió mientras la petición volaba, se reintenta
      // con el actual sin renovar (un refresh de más rotaría el token para nada).
      final actual = await store.accessToken();
      final enviado = req.headers['Authorization'];
      final String vigente;
      if (actual != null && enviado != 'Bearer $actual') {
        vigente = actual;
      } else {
        vigente = (await sesiones.renovar()).accessToken;
      }
      req.extra[_extraReintentado] = true;
      req.headers['Authorization'] = 'Bearer $vigente';
      final respuesta = await dio.fetch<dynamic>(req);
      return handler.resolve(respuesta);
    } on ApiFallo catch (fallo) {
      // Sin red o 5xx al renovar: no es "sesión inválida"; el error original engañaría.
      if (fallo.tipo == FalloTipo.sesionInvalida) return handler.next(err);
      return handler.reject(DioException(
          requestOptions: req, error: fallo, type: DioExceptionType.unknown));
    } on DioException catch (e) {
      return handler.next(e);
    }
  }
}
