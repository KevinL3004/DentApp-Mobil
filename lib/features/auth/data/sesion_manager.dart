import 'package:dio/dio.dart';

import '../../../core/network/api_error.dart';
import '../domain/modelos.dart';
import 'token_store.dart';

/// Renueva la sesión con el refresh token. **Single-flight**: si varias llamadas
/// fallan a la vez con `SESION_INVALIDA`, solo sale un `POST /auth/refresh`
/// (el refresh rota; reutilizar uno viejo revoca toda la sesión en el servidor).
///
/// Lleva un contador de **generación**: cada sesión nueva o borrado local lo
/// incrementa, y el resultado de un refresh iniciado en una generación anterior
/// se descarta sin guardar nada ni cambiar el estado (carrera con el cierre de sesión).
class SesionManager {
  SesionManager({required this.store, required Dio dioSinInterceptores})
      : _dio = dioSinInterceptores;

  final TokenStore store;
  final Dio _dio;

  /// Se llama cuando el servidor confirma que la sesión ya no sirve.
  void Function()? onSesionPerdida;

  /// El servidor dio de baja la cuenta (401 `CUENTA_DESACTIVADA`, H-10): borrar llave,
  /// base local y tokens, sin enviar pendientes.
  void Function()? onCuentaDesactivada;

  /// Se llama tras una renovación exitosa (ya persistida y vigente).
  void Function(SesionIniciada)? onRenovada;

  Future<SesionIniciada>? _enCurso;
  int _generacion = 0;

  int get generacion => _generacion;

  Future<SesionIniciada> renovar() {
    final actual = _enCurso;
    if (actual != null) return actual;
    final f = _renovar();
    _enCurso = f;
    // Un refresh viejo no puede borrar el registro de uno más nuevo (tras establecer/borrarLocal).
    f.whenComplete(() {
      if (identical(_enCurso, f)) _enCurso = null;
    }).ignore();
    return f;
  }

  /// Guarda una sesión recién obtenida (login). Invalida refrescos en curso.
  Future<void> establecer(SesionIniciada s) async {
    _generacion++;
    _enCurso = null;
    try {
      await store.guardarSesion(s);
    } catch (_) {
      // Guardado a medias: no se deja un refresh sin su access/usuario.
      try {
        await borrarLocal();
      } catch (_) {}
      rethrow;
    }
  }

  /// Borra la sesión local (cierre de sesión, sesión perdida). Invalida refrescos en curso.
  Future<void> borrarLocal() async {
    _generacion++;
    _enCurso = null;
    await store.borrarSesion();
  }

  Future<SesionIniciada> _renovar() async {
    final gen = _generacion;

    // `REFRESH_CONCURRENTE` (perdió una carrera con otra renovación de la misma sesión):
    // se reintenta una sola vez releyendo el refresh guardado. Nunca cierra la sesión.
    SesionIniciada? recibida;
    for (var intento = 0; recibida == null; intento++) {
      final refresh = await store.refreshToken();
      if (refresh == null) {
        if (gen == _generacion) onSesionPerdida?.call();
        throw const ApiFallo(FalloTipo.sesionInvalida);
      }
      try {
        final r = await _dio.post<Map<String, dynamic>>(
          '/auth/refresh',
          data: {'refreshToken': refresh},
        );
        recibida = SesionIniciada.fromJson(r.data!);
      } catch (e) {
        final fallo = ApiFallo.desde(e);
        if (fallo.tipo == FalloTipo.refreshConcurrente) {
          if (intento == 0 && gen == _generacion) continue;
          throw fallo; // fallo no fatal: tokens intactos
        }
        if (fallo.tipo == FalloTipo.cuentaDesactivada && gen == _generacion) {
          onCuentaDesactivada?.call();
          throw fallo;
        }
        if (fallo.tipo == FalloTipo.sesionInvalida && gen == _generacion) {
          // UX-3: se borran los tokens, no los datos locales.
          await borrarLocal();
          onSesionPerdida?.call();
        }
        throw fallo;
      }
    }
    final sesion = recibida;

    // Respuesta de una generación anterior (hubo logout o login mientras tanto): se descarta.
    if (gen != _generacion) throw const ApiFallo(FalloTipo.sesionInvalida);

    // Guardado en su propio try, con un reintento: el refresh nuevo ya está vigente en el servidor.
    try {
      await store.guardarSesion(sesion);
    } catch (_) {
      try {
        await store.guardarSesion(sesion);
      } catch (_) {
        throw const ApiFallo(FalloTipo.almacenamiento);
      }
    }
    if (gen != _generacion) throw const ApiFallo(FalloTipo.sesionInvalida);
    onRenovada?.call(sesion);
    return sesion;
  }
}
