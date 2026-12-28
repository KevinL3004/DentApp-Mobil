import 'package:dio/dio.dart';

import '../../../core/network/api_error.dart';
import '../../agenda/domain/formato.dart';
import '../../pagos/domain/abono.dart';
import '../domain/modelos_portal_admin.dart';

/// Portal visto por el personal (contrato §6 y §7). Solo en línea: nada se guarda en disco ni en
/// ObjectBox. Los errores se convierten en [ApiFallo] sin copiar el cuerpo.
class PortalAdminApi {
  PortalAdminApi(this._dio, {this.dispositivoId});
  final Dio _dio;
  final Future<String?> Function()? dispositivoId;

  Future<Options> _opts() async {
    final d = await dispositivoId?.call();
    return Options(headers: {if (d != null) 'X-Dispositivo-Id': d});
  }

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

  /// `GET /avisos` (cualquier rol del personal; el servidor filtra las secciones por rol).
  Future<AvisosPortal> avisos() => _llamar(() async {
        final r = await _dio.get<dynamic>('/avisos', options: await _opts());
        if (r.data is! Map) throw const ApiFallo(FalloTipo.servidor);
        return AvisosPortal.desde(Map<String, dynamic>.from(r.data as Map));
      });

  /// `GET /admin-portal/comprobantes?estado=PENDIENTE` (más antiguos primero).
  Future<List<ComprobantePendiente>> comprobantes() => _llamar(() async {
        final r = await _dio.get<dynamic>('/admin-portal/comprobantes',
            queryParameters: {'estado': 'PENDIENTE'}, options: await _opts());
        if (r.data is! List) throw const ApiFallo(FalloTipo.servidor);
        return [
          for (final x in r.data as List)
            ComprobantePendiente.desde(Map<String, dynamic>.from(x as Map))
        ];
      });

  /// `POST /admin-portal/comprobantes/:id/validar`: registra el pago, adjunta el comprobante y confirma la cita.
  /// El mismo [opId] en un reintento devuelve el resultado original y no duplica el pago.
  Future<void> validar(String id,
          {required String opId,
          required int versionEsperada,
          required int montoCentavos,
          required String pagadoEn,
          required MedioPago medio,
          required String referencia}) =>
      _llamar(() async {
        await _dio.post<dynamic>('/admin-portal/comprobantes/$id/validar',
            data: {
              'opId': opId,
              'versionEsperada': versionEsperada,
              'monto': montoApi(montoCentavos),
              'pagadoEn': pagadoEn,
              'medio': medio.api,
              'referencia': referencia
            },
            options: await _opts());
      });

  /// `POST /admin-portal/comprobantes/:id/rechazar`: la cita sigue SOLICITADA y se avisa al paciente.
  Future<void> rechazar(String id,
          {required int versionEsperada,
          required MotivoRechazoComprobante motivo}) =>
      _llamar(() async {
        await _dio.post<dynamic>('/admin-portal/comprobantes/$id/rechazar',
            data: {'versionEsperada': versionEsperada, 'motivo': motivo.api},
            options: await _opts());
      });

  /// `POST /agenda/citas/:id/aceptar-sin-pago` (solo REST, no va al push): SOLICITADA → CONFIRMADA, reserva PENDIENTE.
  Future<void> aceptarSinPago(String citaId,
          {required String opId, required int versionEsperada}) =>
      _llamar(() async {
        await _dio.post<dynamic>('/agenda/citas/$citaId/aceptar-sin-pago',
            data: {'opId': opId, 'versionEsperada': versionEsperada},
            options: await _opts());
      });

  /// `POST /agenda/citas/:id/rechazar-solicitud` (solo REST): SOLICITADA → CANCELADA por la clínica, sin cobro.
  Future<void> rechazarSolicitud(String citaId,
          {required String opId,
          required int versionEsperada,
          required String motivoCancelacionId,
          String? motivoTexto}) =>
      _llamar(() async {
        await _dio.post<dynamic>('/agenda/citas/$citaId/rechazar-solicitud',
            data: {
              'opId': opId,
              'versionEsperada': versionEsperada,
              'motivoCancelacionId': motivoCancelacionId,
              if (motivoTexto != null && motivoTexto.trim().isNotEmpty)
                'motivoTexto': motivoTexto.trim()
            },
            options: await _opts());
      });
}
