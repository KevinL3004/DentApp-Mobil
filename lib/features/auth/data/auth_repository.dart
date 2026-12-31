import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;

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

  /// Paso 1: correo + contraseña. Devuelve el `mfaToken` (solo en memoria) o, si este teléfono es
  /// de confianza para ese correo y el servidor lo acepta, la sesión completa (sin MFA).
  Future<ResultadoLogin> login(String correo, String password) =>
      _llamar(() async {
        final correoN = correo.trim().toLowerCase();
        final confianza = await store.dispositivoConfianza(correoN);
        final r = await dio.post<Map<String, dynamic>>('/auth/login', data: {
          'correo': correoN,
          'password': password,
          'cliente': 'MOVIL',
          'dispositivoId': await store.dispositivoId(),
          if (confianza != null) 'dispositivoConfianza': confianza,
        });
        if (r.data!['siguientePaso'] == 'COMPLETADO') {
          return ResultadoLogin(sesion: SesionIniciada.fromJson(r.data!));
        }
        // El servidor pide MFA pese al token: ya no vale (vencido, revocado); se reemplaza al verificar.
        if (confianza != null) await _olvidarConfianza();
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

  /// Guarda el token de dispositivo de confianza recibido tras el MFA. Un fallo al guardarlo solo
  /// significa que la próxima vez se pedirá el código: no rompe el ingreso.
  Future<void> recordarDispositivo(String correo, String? token) async {
    if (token == null) return;
    try {
      await store.guardarDispositivoConfianza(correo, token);
    } catch (e) {
      debugPrint(
          'No se pudo guardar el dispositivo de confianza: ${e.runtimeType}');
    }
  }

  Future<void> _olvidarConfianza() async {
    try {
      await store.borrarDispositivoConfianza();
    } catch (e) {
      debugPrint(
          'No se pudo borrar el dispositivo de confianza: ${e.runtimeType}');
    }
  }

  /// Quita el token local (cambio de contraseña, olvido del PIN, baja de la cuenta, reinstalación).
  Future<void> olvidarDispositivoConfianza() => _olvidarConfianza();

  Future<void> cambiarPassword(
          {required String actual, required String nueva}) =>
      _llamar(() async {
        await dio.post<void>('/auth/password',
            data: {'actual': actual, 'nueva': nueva});
        // Cambiar la contraseña invalida los dispositivos de confianza: el token guardado ya no sirve.
        await _olvidarConfianza();
      });

  Future<List<DispositivoConfianza>> listarDispositivosConfianza() =>
      _llamar(() async {
        final r = await dio.get<List<dynamic>>('/auth/dispositivos');
        return r.data!
            .map(
                (e) => DispositivoConfianza.fromJson(e as Map<String, dynamic>))
            .toList();
      });

  /// `DELETE /auth/dispositivos/:id` (204; 404 si ya no existe). Si era el de este teléfono,
  /// se borra también el token local (incluso con 404 o error: ver abajo).
  Future<void> quitarDispositivoConfianza(DispositivoConfianza d) =>
      _llamar(() async {
        try {
          await dio.delete<void>('/auth/dispositivos/${d.id}');
        } finally {
          // Si era el de este teléfono, el token local ya no sirve aunque el servidor responda 404
          // (otra pantalla ya lo había quitado) o falle: se pide el código la próxima vez.
          if (d.actual) await _olvidarConfianza();
        }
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
