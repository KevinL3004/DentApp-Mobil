import 'package:dio/dio.dart';

/// Tipos de fallo de la API que la interfaz sabe explicar (spec UI §7).
enum FalloTipo {
  credencialesInvalidas,
  codigoInvalido,
  sesionInvalida,
  mfaTokenInvalido,
  passwordActualIncorrecta,
  passwordDebil,
  passwordComun,
  passwordIgual,
  cambioPasswordRequerido,
  accesoDenegado,
  noEncontrado,
  solicitudInvalida,
  demasiadosIntentos,
  sinRed,
  servidor,
  refreshConcurrente, // la renovación perdió una carrera con otra de la misma sesión (no es sesión perdida)
  almacenamiento, // no se pudo guardar la sesión en el teléfono
  desconocido,
}

/// Error de la API ya clasificado. Nunca guarda el `mensaje` crudo ni datos del cuerpo.
class ApiFallo implements Exception {
  const ApiFallo(this.tipo, {this.statusCode});

  final FalloTipo tipo;
  final int? statusCode;

  factory ApiFallo.desde(Object error) {
    if (error is ApiFallo) return error;
    if (error is DioException) {
      final interno = error.error;
      if (interno is ApiFallo) return interno;
      final r = error.response;
      if (r == null) return const ApiFallo(FalloTipo.sinRed);
      final status = r.statusCode ?? 0;
      final data = r.data;
      final codigo = data is Map ? data['codigo'] : null;
      return ApiFallo(_tipo(status, codigo is String ? codigo : null), statusCode: status);
    }
    return const ApiFallo(FalloTipo.desconocido);
  }

  static FalloTipo _tipo(int status, String? codigo) {
    if (status == 429) return FalloTipo.demasiadosIntentos; // con o sin DEMASIADOS_INTENTOS
    switch (codigo) {
      case 'CREDENCIALES_INVALIDAS':
        return FalloTipo.credencialesInvalidas;
      case 'CODIGO_INVALIDO':
        return FalloTipo.codigoInvalido;
      case 'SESION_INVALIDA':
        return FalloTipo.sesionInvalida;
      case 'REFRESH_CONCURRENTE':
        return FalloTipo.refreshConcurrente;
      case 'MFA_TOKEN_INVALIDO':
        return FalloTipo.mfaTokenInvalido;
      case 'PASSWORD_ACTUAL_INCORRECTA':
        return FalloTipo.passwordActualIncorrecta;
      case 'PASSWORD_DEBIL':
        return FalloTipo.passwordDebil;
      case 'PASSWORD_COMUN':
        return FalloTipo.passwordComun;
      case 'PASSWORD_IGUAL':
        return FalloTipo.passwordIgual;
      case 'CAMBIO_PASSWORD_REQUERIDO':
        return FalloTipo.cambioPasswordRequerido;
      case 'ACCESO_DENEGADO':
        return FalloTipo.accesoDenegado;
      case 'NO_ENCONTRADO':
        return FalloTipo.noEncontrado;
      case 'SOLICITUD_INVALIDA':
        return FalloTipo.solicitudInvalida;
    }
    if (status >= 500) return FalloTipo.servidor;
    if (status == 400) return FalloTipo.solicitudInvalida;
    if (status == 403) return FalloTipo.accesoDenegado;
    if (status == 404) return FalloTipo.noEncontrado;
    return FalloTipo.desconocido;
  }

  @override
  String toString() => 'ApiFallo($tipo, $statusCode)';
}
