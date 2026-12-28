import 'package:dio/dio.dart';

/// Máximo que se respeta de `Retry-After` (un servidor no puede dormir al teléfono días).
const topeRetryAfter = Duration(hours: 1);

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
  cuentaDesactivada, // baja de la cuenta: se borran los datos locales (H-10)
  cursorInvalido, // el cursor de sincronización ya no vale: carga inicial
  reintentar, // 503 REINTENTAR: el servidor pide esperar y reintentar
  refreshConcurrente, // la renovación perdió una carrera con otra de la misma sesión (no es sesión perdida)
  almacenamiento, // no se pudo guardar la sesión en el teléfono
  desconocido,
}

/// Error de la API ya clasificado. Nunca guarda el `mensaje` crudo ni datos del cuerpo.
class ApiFallo implements Exception {
  const ApiFallo(this.tipo,
      {this.statusCode, this.codigo, this.detalle, this.retryAfter});

  final FalloTipo tipo;
  final int? statusCode;

  /// Código de negocio del servidor (`SOLAPE_DOCTOR`, …), para mostrar el texto de la UI.
  final String? codigo;

  /// `detalle` del error 409/422: solo ids y horas, nunca textos libres.
  final Map<String, dynamic>? detalle;

  /// Espera pedida por el servidor (`Retry-After`).
  final Duration? retryAfter;

  factory ApiFallo.desde(Object error) {
    if (error is ApiFallo) return error;
    if (error is DioException) {
      final interno = error.error;
      if (interno is ApiFallo) return interno;
      final r = error.response;
      if (r == null) return const ApiFallo(FalloTipo.sinRed);
      final status = r.statusCode ?? 0;
      final data = r.data;
      final codigo = data is Map && data['codigo'] is String
          ? data['codigo'] as String
          : null;
      final detalle = data is Map && data['detalle'] is Map
          ? Map<String, dynamic>.from(data['detalle'] as Map)
          : null;
      final ra = int.tryParse(r.headers.value('retry-after') ?? '');
      return ApiFallo(
        _tipo(status, codigo),
        statusCode: status,
        codigo: codigo,
        detalle: detalle,
        retryAfter: ra == null
            ? null
            : Duration(seconds: ra > 3600 ? 3600 : ra), // tope de 1 h
      );
    }
    return const ApiFallo(FalloTipo.desconocido);
  }

  static FalloTipo _tipo(int status, String? codigo) {
    if (status == 429) {
      return FalloTipo.demasiadosIntentos; // con o sin DEMASIADOS_INTENTOS
    }
    switch (codigo) {
      case 'CREDENCIALES_INVALIDAS':
        return FalloTipo.credencialesInvalidas;
      case 'CODIGO_INVALIDO':
        return FalloTipo.codigoInvalido;
      case 'SESION_INVALIDA':
        return FalloTipo.sesionInvalida;
      case 'CUENTA_DESACTIVADA':
        return FalloTipo.cuentaDesactivada;
      case 'CURSOR_INVALIDO':
        return FalloTipo.cursorInvalido;
      case 'REINTENTAR':
        return FalloTipo.reintentar;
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
