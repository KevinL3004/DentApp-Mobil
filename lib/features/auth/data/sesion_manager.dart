import 'package:dio/dio.dart';

import '../../../core/network/api_error.dart';
import '../domain/modelos.dart';
import 'token_store.dart';

/// Renueva la sesión con el refresh token. **Single-flight**: si varias llamadas
/// fallan a la vez con `SESION_INVALIDA`, solo sale un `POST /auth/refresh`
/// (el refresh rota; reutilizar uno viejo revoca toda la sesión en el servidor).
class SesionManager {
  SesionManager({required this.store, required Dio dioSinInterceptores})
      : _dio = dioSinInterceptores;

  final TokenStore store;
  final Dio _dio;

  /// Se llama cuando el servidor confirma que la sesión ya no sirve.
  void Function()? onSesionPerdida;

  Future<SesionIniciada>? _enCurso;

  Future<SesionIniciada> renovar() => _enCurso ??= _renovar().whenComplete(() => _enCurso = null);

  Future<SesionIniciada> _renovar() async {
    final refresh = await store.refreshToken();
    if (refresh == null) {
      onSesionPerdida?.call();
      throw const ApiFallo(FalloTipo.sesionInvalida);
    }
    try {
      final r = await _dio.post<Map<String, dynamic>>(
        '/auth/refresh',
        data: {'refreshToken': refresh},
      );
      final sesion = SesionIniciada.fromJson(r.data!);
      await store.guardarSesion(sesion);
      return sesion;
    } catch (e) {
      final fallo = ApiFallo.desde(e);
      if (fallo.tipo == FalloTipo.sesionInvalida) {
        // UX-3: se borran los tokens, no los datos locales.
        await store.borrarSesion();
        onSesionPerdida?.call();
      }
      throw fallo;
    }
  }
}
