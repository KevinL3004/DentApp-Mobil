import 'package:dio/dio.dart';

import '../../../core/network/api_error.dart';
import '../domain/perfil.dart';

/// Un municipio del catálogo fijo (`GET /catalogos/municipios`).
class Municipio {
  const Municipio(this.codigo, this.nombre, this.departamento);
  final String codigo;
  final String nombre;
  final String departamento;
  String get etiqueta => '$nombre, $departamento';
}

/// Llamadas del expediente (perfil, tutores, foto). Todas son en línea: no hay caché en disco
/// y los errores se traducen a [ApiFallo] sin copiar el cuerpo (puede traer datos del paciente).
class ExpedienteApi {
  ExpedienteApi(this._dio, {this.dispositivoId});
  final Dio _dio;
  final Future<String?> Function()? dispositivoId;

  Future<Options> _opts({ResponseType? tipo}) async {
    final d = await dispositivoId?.call();
    return Options(
        headers: {if (d != null) 'X-Dispositivo-Id': d}, responseType: tipo);
  }

  Future<T> _llamar<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on DioException catch (e) {
      throw ApiFallo.desde(e);
    }
  }

  Future<PerfilPaciente> perfil(String id) => _llamar(() async {
        final r = await _dio.get<dynamic>('/pacientes/$id/perfil',
            options: await _opts());
        if (r.data is! Map) throw const ApiFallo(FalloTipo.servidor);
        return PerfilPaciente(Map<String, dynamic>.from(r.data as Map));
      });

  /// `PATCH /pacientes/:id`. [cambios] lleva solo lo modificado (`dpi: null` lo quita).
  /// El mismo [opId] en un reintento devuelve el resultado original.
  Future<void> editarPerfil(String id,
          {required String opId,
          required int versionEsperada,
          required Map<String, dynamic> cambios}) =>
      _llamar(() async {
        await _dio.patch<dynamic>('/pacientes/$id',
            data: {
              'opId': opId,
              'versionEsperada': versionEsperada,
              ...cambios
            },
            options: await _opts());
      });

  /// `PUT /pacientes/:id/tutores` (reemplaza la lista, ≤ 3). Devuelve la versión nueva del paciente.
  Future<int> guardarTutores(String id,
          {required int versionEsperada,
          required List<Map<String, dynamic>> tutores}) =>
      _llamar(() async {
        final r = await _dio.put<dynamic>('/pacientes/$id/tutores',
            data: {'versionEsperada': versionEsperada, 'tutores': tutores},
            options: await _opts());
        final d = r.data;
        return d is Map && d['version'] is int
            ? d['version'] as int
            : versionEsperada + 1;
      });

  Future<List<Municipio>> municipios() => _llamar(() async {
        final r = await _dio.get<dynamic>('/catalogos/municipios',
            options: await _opts());
        final l = r.data is List ? r.data as List : const [];
        return [
          for (final m in l)
            if (m is Map && m['codigo'] is String)
              Municipio(m['codigo'] as String, (m['nombre'] as String?) ?? '',
                  (m['departamento'] as String?) ?? ''),
        ];
      });

  /// Foto del perfil. Se pide el contenido a la API (`no-store`) y vive solo en memoria:
  /// no hay caché en disco (spec §6). 503 `ARCHIVO_NO_DISPONIBLE` si el almacén falla.
  Future<List<int>> fotoBytes(String archivoId) => _llamar(() async {
        final r = await _dio.get<List<int>>('/archivos/$archivoId/contenido',
            options: await _opts(tipo: ResponseType.bytes));
        return r.data ?? const <int>[];
      });
}
