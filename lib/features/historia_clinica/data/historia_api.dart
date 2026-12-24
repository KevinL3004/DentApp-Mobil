import 'package:dio/dio.dart';

import '../../../core/network/api_error.dart';
import '../domain/historia.dart';
import '../domain/nota.dart';

/// Versión anterior de la historia (solo DOCTOR): metadatos, sin contenido.
class VersionHistoria {
  const VersionHistoria(this.version, this.autor, this.creadoEn);
  final int version;
  final String? autor;
  final DateTime? creadoEn;
}

/// Historia clínica y notas (contrato §4). Todo en línea y en memoria: nada clínico se escribe
/// en disco. Los errores se convierten en [ApiFallo] sin conservar el cuerpo (puede traer texto clínico).
class HistoriaApi {
  HistoriaApi(this._dio, {this.dispositivoId});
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
    }
  }

  Map<String, dynamic> _mapa(Response<dynamic> r) {
    if (r.data is! Map) throw const ApiFallo(FalloTipo.servidor);
    return Map<String, dynamic>.from(r.data as Map);
  }

  // ------------------------------------------------------------------ historia

  /// `null` si el paciente todavía no tiene historia (el servidor responde el JSON `null`).
  Future<HistoriaClinica?> historia(String pacienteId) => _llamar(() async {
        final r = await _dio.get<dynamic>('/pacientes/$pacienteId/historia',
            options: await _opts());
        return r.data is Map
            ? HistoriaClinica(Map<String, dynamic>.from(r.data as Map))
            : null;
      });

  /// `PUT /pacientes/:id/historia` (solo DOCTOR). Devuelve la versión nueva y las claves de alerta vigentes.
  Future<({int version, List<String> alertas})> guardarHistoria(
    String pacienteId, {
    required int versionEsperada,
    required Map<String, dynamic> datos,
    required List<Map<String, dynamic>> agregar,
    required List<String> quitar,
  }) =>
      _llamar(() async {
        final r = await _dio.put<dynamic>(
          '/pacientes/$pacienteId/historia',
          data: {
            'versionEsperada': versionEsperada,
            'formularioVersion': formularioActual,
            'datos': datos,
            'alertasManuales': {'agregar': agregar, 'quitar': quitar},
          },
          options: await _opts(),
        );
        final d = r.data;
        return (
          version: d is Map && d['version'] is int
              ? d['version'] as int
              : versionEsperada + 1,
          alertas: [
            if (d is Map && d['alertas'] is List)
              for (final a in d['alertas'] as List)
                if (a is Map && a['clave'] is String) a['clave'] as String,
          ],
        );
      });

  Future<List<VersionHistoria>> versiones(String pacienteId) =>
      _llamar(() async {
        final r = await _dio.get<dynamic>(
            '/pacientes/$pacienteId/historia/versiones',
            options: await _opts());
        final l = r.data is List ? r.data as List : const [];
        return [
          for (final v in l)
            if (v is Map && v['version'] is int)
              VersionHistoria(
                v['version'] as int,
                v['autor'] is Map
                    ? (v['autor'] as Map)['nombre'] as String?
                    : null,
                DateTime.tryParse((v['creadoEn'] as String?) ?? '')?.toUtc(),
              ),
        ];
      });

  Future<HistoriaClinica> version(String pacienteId, int v) =>
      _llamar(() async {
        final r = await _dio.get<dynamic>(
            '/pacientes/$pacienteId/historia/versiones/$v',
            options: await _opts());
        return HistoriaClinica(_mapa(r));
      });

  // ------------------------------------------------------------------ notas

  Future<PaginaNotas> notas(String pacienteId,
          {int? pieza, String? doctorId, String? cursor}) =>
      _llamar(() async {
        final r = await _dio.get<dynamic>(
          '/pacientes/$pacienteId/notas',
          queryParameters: {
            if (pieza != null) 'pieza': pieza,
            if (doctorId != null) 'doctorId': doctorId,
            if (cursor != null) 'cursor': cursor,
          },
          options: await _opts(),
        );
        final m = _mapa(r);
        final items = [
          for (final i in (m['items'] as List? ?? const []))
            if (i is Map)
              NotaConAdendas(
                Nota.fromJson(Map<String, dynamic>.from(i['nota'] as Map)),
                [
                  for (final a in (i['adendas'] as List? ?? const []))
                    Adenda.fromJson(Map<String, dynamic>.from(a as Map))
                ],
              ),
        ];
        return PaginaNotas(items, m['siguienteCursor'] as String?);
      });

  /// `POST /pacientes/:id/notas`. [id] lo genera el cliente: reenviar el mismo id devuelve la nota original.
  Future<Nota> crearNota(
    String pacienteId, {
    required String id,
    required String fechaAtencion,
    required String comentario,
    List<int> piezas = const [],
    int? sistolica,
    int? diastolica,
    int? pulso,
    required Visibilidad visibilidad,
  }) =>
      _llamar(() async {
        final r = await _dio.post<dynamic>(
          '/pacientes/$pacienteId/notas',
          data: {
            'id': id,
            'fechaAtencion': fechaAtencion,
            if (piezas.isNotEmpty) 'piezas': piezas,
            if (sistolica != null && diastolica != null)
              'presion': {'sistolica': sistolica, 'diastolica': diastolica},
            if (pulso != null) 'pulso': pulso,
            'comentario': comentario,
            'visibilidad': codigoVisibilidad(visibilidad),
          },
          options: await _opts(),
        );
        return Nota.fromJson(_mapa(r));
      });

  /// `PATCH /notas/:id`: solo se envía lo que cambió.
  Future<Nota> editarNota(String id,
          {required int versionEsperada,
          String? comentario,
          List<int>? piezas,
          Visibilidad? visibilidad}) =>
      _llamar(() async {
        final r = await _dio.patch<dynamic>(
          '/notas/$id',
          data: {
            'versionEsperada': versionEsperada,
            if (comentario != null) 'comentario': comentario,
            if (piezas != null) 'piezas': piezas,
            if (visibilidad != null)
              'visibilidad': codigoVisibilidad(visibilidad),
          },
          options: await _opts(),
        );
        return Nota.fromJson(_mapa(r));
      });

  /// Compartir exige `confirmado: true`, que la pantalla solo envía tras el diálogo explícito.
  Future<Nota> compartir(String id, {required int versionEsperada}) =>
      _llamar(() async {
        final r = await _dio.post<dynamic>('/notas/$id/compartir',
            data: {'versionEsperada': versionEsperada, 'confirmado': true},
            options: await _opts());
        return Nota.fromJson(_mapa(r));
      });

  Future<Nota> dejarDeCompartir(String id, {required int versionEsperada}) =>
      _llamar(() async {
        final r = await _dio.post<dynamic>('/notas/$id/dejar-de-compartir',
            data: {'versionEsperada': versionEsperada, 'confirmado': true},
            options: await _opts());
        return Nota.fromJson(_mapa(r));
      });

  /// `POST /notas/:id/adendas`. Mismo [id] en un reintento = idempotente.
  Future<Adenda> crearAdenda(String notaId,
          {required String id,
          required String texto,
          required Visibilidad visibilidad}) =>
      _llamar(() async {
        final r = await _dio.post<dynamic>('/notas/$notaId/adendas',
            data: {
              'id': id,
              'texto': texto,
              'visibilidad': codigoVisibilidad(visibilidad)
            },
            options: await _opts());
        return Adenda.fromJson(_mapa(r));
      });

  Future<Adenda> compartirAdenda(String id, {required bool compartir}) =>
      _llamar(() async {
        final r = await _dio.post<dynamic>(
            '/adendas/$id/${compartir ? 'compartir' : 'dejar-de-compartir'}',
            data: {'confirmado': true},
            options: await _opts());
        return Adenda.fromJson(_mapa(r));
      });
}
