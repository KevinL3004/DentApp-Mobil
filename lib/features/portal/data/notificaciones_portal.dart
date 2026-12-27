import 'package:dio/dio.dart';

import '../../../core/network/api_error.dart';
import '../domain/modelos.dart';

/// Avisos del paciente (`GET /portal/notificaciones`, `POST /portal/notificaciones/leidas`).
/// Endpoints del bloque backend B5 (aún en desarrollo): se consumen **solo** desde este servicio
/// aislado, según el contrato `docs/api/lanzamiento.md` §8, y las pruebas lo sustituyen por un doble.
abstract class NotificacionesPortal {
  Future<List<NotificacionPortal>> listar();
  Future<void> marcarLeidas(List<String> ids);
}

class NotificacionesPortalHttp implements NotificacionesPortal {
  NotificacionesPortalHttp(this._dio);
  final Dio _dio;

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

  @override
  Future<List<NotificacionPortal>> listar() => _llamar(() async {
        final r = await _dio.get<dynamic>('/portal/notificaciones');
        if (r.data is! List) throw const FormatException('cuerpo');
        return [
          for (final n in r.data as List)
            if (n is Map) NotificacionPortal.desde(Map<String, dynamic>.from(n))
        ];
      });

  @override
  Future<void> marcarLeidas(List<String> ids) => _llamar(() async {
        if (ids.isEmpty) return;
        await _dio
            .post<dynamic>('/portal/notificaciones/leidas', data: {'ids': ids});
      });
}

/// Texto fijo por tipo (PP-42): sin datos clínicos ni motivos. Un tipo desconocido no se inventa.
String textoNotificacion(String tipo) => switch (tipo) {
      'SOLICITUD_APROBADA' => 'Tu solicitud fue aprobada. Ya puedes entrar.',
      'SOLICITUD_DENEGADA' =>
        'No pudimos activar tu cuenta. Llama a la clínica.',
      'CITA_APARTADA' => 'Tu cita quedó apartada. Falta pagar la reserva.',
      'COMPROBANTE_RECIBIDO' => 'Recibimos tu comprobante.',
      'COMPROBANTE_RECHAZADO' => 'Tu comprobante no fue aceptado. Sube otro.',
      'CITA_CONFIRMADA' => 'Tu cita fue confirmada.',
      'CITA_CANCELADA' =>
        'La clínica canceló tu cita. Llámanos para reprogramar.',
      'TUTOR_ACCESO_POR_TERMINAR' => 'Tu acceso como tutor termina pronto.',
      'NUEVO_INICIO_SESION' => 'Se inició sesión en tu cuenta.',
      'PASSWORD_CAMBIADA' => 'Tu contraseña fue cambiada.',
      'PASSWORD_TEMPORAL_ASIGNADA' =>
        'La clínica te asignó una contraseña temporal.',
      _ => 'Tienes un aviso nuevo.',
    };
