import 'package:dio/dio.dart';

import '../../../core/network/api_error.dart';
import '../../agenda/domain/formato.dart';
import '../domain/abono.dart';
import '../domain/estado_cuenta.dart';

/// Estado de cuenta, abonos y comprobantes (contrato §5). Solo en línea: nada se guarda en disco.
class CuentaApi {
  CuentaApi(this._dio, {this.dispositivoId});
  final Dio _dio;
  final Future<String?> Function()? dispositivoId;

  Future<Options> _opts({Duration? tiempo}) async {
    final d = await dispositivoId?.call();
    return Options(
        headers: {if (d != null) 'X-Dispositivo-Id': d},
        sendTimeout: tiempo,
        receiveTimeout: tiempo);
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

  /// `GET /pacientes/:id/estado-cuenta`.
  Future<EstadoCuenta> estadoCuenta(String pacienteId) => _llamar(() async {
        final r = await _dio.get<dynamic>(
            '/pacientes/$pacienteId/estado-cuenta',
            options: await _opts());
        if (r.data is! Map) throw const ApiFallo(FalloTipo.servidor);
        return EstadoCuenta.desde(Map<String, dynamic>.from(r.data as Map));
      });

  /// `POST /pacientes/:id/abonos`. [id] hace de `opId` y de id del pago: reenviarlo tras un fallo
  /// sin respuesta devuelve el resultado original y no duplica el abono.
  Future<void> registrarAbono(String pacienteId,
          {required String id,
          required int centavos,
          required String pagadoEn,
          required MedioPago medio,
          String? referencia}) =>
      _llamar(() async {
        await _dio.post<dynamic>('/pacientes/$pacienteId/abonos',
            data: {
              'opId': id,
              'id': id,
              'monto': montoApi(centavos),
              'pagadoEn': pagadoEn,
              'medio': medio.api,
              if (referencia != null && referencia.isNotEmpty)
                'referencia': referencia,
            },
            options: await _opts());
      });

  /// `POST /pagos/:id/anular` (solo DOCTOR/ENCARGADA). [versionEsperada] es el `pagoVersion` de la
  /// fila; el mismo [opId] en un reintento devuelve el resultado original y no anula dos veces.
  Future<void> anularPago(String pagoId,
          {required String opId,
          required int versionEsperada,
          required String motivo}) =>
      _llamar(() async {
        await _dio.post<dynamic>('/pagos/$pagoId/anular',
            data: {
              'opId': opId,
              'versionEsperada': versionEsperada,
              'motivo': motivo,
            },
            options: await _opts());
      });

  /// `POST /pagos/:id/comprobante` (multipart, campo `archivo`, JPEG/PNG ≤ 5 MB).
  Future<void> subirComprobante(String pagoId, List<int> bytes, String mime) =>
      _llamar(() async {
        final ext = mime == 'image/png' ? 'png' : 'jpg';
        await _dio.post<dynamic>('/pagos/$pagoId/comprobante',
            data: FormData.fromMap({
              'archivo': MultipartFile.fromBytes(bytes,
                  filename: 'comprobante.$ext',
                  contentType: DioMediaType.parse(mime)),
            }),
            options: await _opts(tiempo: const Duration(seconds: 60)));
      });
}
