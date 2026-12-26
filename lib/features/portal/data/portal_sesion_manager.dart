import 'package:dio/dio.dart';

import '../../../core/network/api_error.dart';
import '../domain/modelos.dart';
import 'portal_token_store.dart';

/// Renueva la sesión del paciente con el refresh token. **Single-flight**: varias llamadas que
/// fallan a la vez con `SESION_INVALIDA` generan un solo `POST /portal/auth/refresh` (el refresh
/// rota; reutilizar uno viejo revoca la sesión en el servidor). Un contador de generación descarta
/// el resultado de un refresh iniciado antes de un cierre de sesión o un inicio nuevo.
class PortalSesionManager {
  PortalSesionManager({required this.store, required Dio dioSinInterceptores})
      : _dio = dioSinInterceptores;

  final PortalTokenStore store;
  final Dio _dio;

  /// El servidor confirmó que la sesión ya no sirve (solo `SESION_INVALIDA`).
  void Function()? onSesionPerdida;

  /// Tras una renovación exitosa y ya guardada.
  void Function(TokensPortal)? onRenovada;

  /// 403 `CAMBIO_PASSWORD_REQUERIDO` en cualquier llamada: hay que ir a cambiar la contraseña.
  void Function()? onCambioPasswordRequerido;

  Future<TokensPortal>? _enCurso;
  int _generacion = 0;

  int get generacion => _generacion;

  Future<TokensPortal> renovar() {
    final actual = _enCurso;
    if (actual != null) return actual;
    final f = _renovar();
    _enCurso = f;
    f.whenComplete(() {
      if (identical(_enCurso, f)) _enCurso = null;
    }).ignore();
    return f;
  }

  /// Guarda una sesión recién obtenida (login). Invalida refrescos en curso.
  Future<void> establecer(TokensPortal t) async {
    _generacion++;
    _enCurso = null;
    try {
      await store.guardar(t);
    } catch (_) {
      try {
        await borrarLocal();
      } catch (_) {}
      rethrow;
    }
  }

  Future<void> borrarLocal() async {
    _generacion++;
    _enCurso = null;
    await store.borrar();
  }

  Future<TokensPortal> _renovar() async {
    final gen = _generacion;
    TokensPortal? recibida;
    for (var intento = 0; recibida == null; intento++) {
      final refresh = await store.refreshToken();
      if (refresh == null) {
        if (gen == _generacion) onSesionPerdida?.call();
        throw const ApiFallo(FalloTipo.sesionInvalida);
      }
      try {
        final r = await _dio.post<Map<String, dynamic>>(
          '/portal/auth/refresh',
          data: {'refreshToken': refresh},
        );
        recibida = TokensPortal.desde(r.data!);
      } catch (e) {
        final fallo = e is FormatException || e is TypeError
            ? const ApiFallo(FalloTipo.servidor)
            : ApiFallo.desde(e);
        if (fallo.tipo == FalloTipo.refreshConcurrente) {
          if (intento == 0 && gen == _generacion) continue;
          throw fallo; // no fatal: los tokens siguen intactos
        }
        if (fallo.tipo == FalloTipo.sesionInvalida && gen == _generacion) {
          await borrarLocal();
          onSesionPerdida?.call();
        }
        throw fallo;
      }
    }
    final nueva = recibida;
    if (gen != _generacion) throw const ApiFallo(FalloTipo.sesionInvalida);
    try {
      await store.guardar(nueva);
    } catch (_) {
      try {
        await store.guardar(nueva);
      } catch (_) {
        throw const ApiFallo(FalloTipo.almacenamiento);
      }
    }
    if (gen != _generacion) throw const ApiFallo(FalloTipo.sesionInvalida);
    onRenovada?.call(nueva);
    return nueva;
  }
}
