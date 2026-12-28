import 'package:dio/dio.dart';

import '../../../core/network/api_error.dart';
import '../domain/modelos.dart';
import 'sesion_manager.dart';
import 'token_store.dart';

/// Llamadas a `/auth/*`. Todo error sale como [ApiFallo]; nunca se registra
/// el cuerpo de peticiones ni respuestas (contienen tokens y contraseñas).
class AuthRepository {
  AuthRepository(
      {required this.dio, required this.store, required this.sesiones});

  final Dio dio;
  final TokenStore store;
  final SesionManager sesiones;

  Future<T> _llamar<T>(Future<T> Function() accion) async {
    try {
      return await accion();
    } catch (e) {
      throw ApiFallo.desde(e);
    }
  }

  /// Paso 1: correo + contraseña. Devuelve el `mfaToken` (solo en memoria).
  Future<ResultadoLogin> login(String correo, String password) =>
      _llamar(() async {
        final r = await dio.post<Map<String, dynamic>>('/auth/login', data: {
          'correo': correo.trim().toLowerCase(),
          'password': password,
          'cliente': 'MOVIL',
          'dispositivoId': await store.dispositivoId(),
        });
        final paso = r.data!['siguientePaso'] == 'VERIFICAR'
            ? PasoMfa.verificar
            : PasoMfa.configurar;
        return ResultadoLogin(
            mfaToken: r.data!['mfaToken'] as String, paso: paso);
      });

  Future<ConfiguracionMfa> configurarMfa(String mfaToken) => _llamar(() async {
        final r = await dio.post<Map<String, dynamic>>(
            '/auth/mfa/configuracion',
            data: {'mfaToken': mfaToken});
        return ConfiguracionMfa(
          otpauthUrl: r.data!['otpauthUrl'] as String,
          qrDataUrl: r.data!['qrDataUrl'] as String,
          secretoBase32: r.data!['secretoBase32'] as String,
        );
      });

  /// No guarda la sesión: la pantalla de códigos no se cierra hasta "Los guardé".
  Future<ActivacionMfa> activarMfa(String mfaToken, String codigo) =>
      _llamar(() async {
        final r = await dio.post<Map<String, dynamic>>('/auth/mfa/activacion',
            data: {'mfaToken': mfaToken, 'codigo': codigo});
        return ActivacionMfa(
          sesion: SesionIniciada.fromJson(r.data!),
          codigosRecuperacion: (r.data!['codigosRecuperacion'] as List)
              .map((c) => c as String)
              .toList(),
        );
      });

  /// Exactamente uno de [codigo] o [codigoRecuperacion].
  Future<SesionIniciada> verificarMfa(String mfaToken,
          {String? codigo, String? codigoRecuperacion}) =>
      _llamar(() async {
        final r = await dio
            .post<Map<String, dynamic>>('/auth/mfa/verificacion', data: {
          'mfaToken': mfaToken,
          if (codigo != null) 'codigo': codigo,
          if (codigoRecuperacion != null)
            'codigoRecuperacion': codigoRecuperacion,
        });
        return SesionIniciada.fromJson(r.data!);
      });

  Future<void> guardarSesion(SesionIniciada s) => sesiones.establecer(s);

  Future<void> cambiarPassword(
          {required String actual, required String nueva}) =>
      _llamar(() async {
        await dio.post<void>('/auth/password',
            data: {'actual': actual, 'nueva': nueva});
      });

  Future<List<SesionInfo>> listarSesiones() => _llamar(() async {
        final r = await dio.get<List<dynamic>>('/auth/sesiones');
        return r.data!
            .map((e) => SesionInfo.fromJson(e as Map<String, dynamic>))
            .toList();
      });

  Future<void> cerrarSesionRemota(String id) =>
      _llamar(() async => dio.delete<void>('/auth/sesiones/$id'));

  /// Revoca en el servidor. Un 401 por access vencido renueva y reintenta una vez
  /// (lo hace el interceptor); si la renovación falla, el error llega aquí.
  Future<void> logout({bool todas = false}) => _llamar(
      () async => dio.post<void>('/auth/logout', data: {'todas': todas}));
}
