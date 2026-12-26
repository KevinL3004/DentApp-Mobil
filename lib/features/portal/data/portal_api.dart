import 'package:dio/dio.dart';

import '../../../core/network/api_error.dart';
import '../domain/modelos.dart';

/// Datos del formulario de solicitud de cuenta (P1). Solo en memoria.
class DatosRegistro {
  const DatosRegistro({
    required this.clinicaSlug,
    required this.nombres,
    required this.apellidos,
    required this.fechaNacimiento,
    required this.password,
    required this.terminosVersion,
    required this.privacidadVersion,
    this.celular,
    this.correo,
    this.dpi,
  });
  final String clinicaSlug;
  final String nombres;
  final String apellidos;

  /// `YYYY-MM-DD`.
  final String fechaNacimiento;
  final String password;
  final String terminosVersion;
  final String privacidadVersion;
  final String? celular;
  final String? correo;
  final String? dpi;
}

/// Menor de edad de una solicitud de tutor (P4b).
class DatosMenor {
  const DatosMenor(
      {required this.nombres,
      required this.apellidos,
      required this.fechaNacimiento,
      this.dpi});
  final String nombres;
  final String apellidos;
  final String fechaNacimiento;
  final String? dpi;
}

/// Cliente de `/portal/**` (contrato `docs/api/lanzamiento.md` §8). Todo error sale como [ApiFallo];
/// nunca se registra el cuerpo de peticiones ni respuestas (contraseñas, tokens, datos de salud).
/// Solo en línea: ninguna respuesta se guarda en disco.
class PortalApi {
  PortalApi(this._dio);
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

  Json _mapa(Response<dynamic> r) {
    if (r.data is! Map) throw const FormatException('cuerpo');
    return Map<String, dynamic>.from(r.data as Map);
  }

  List<Json> _lista(Response<dynamic> r) {
    if (r.data is! List) throw const FormatException('cuerpo');
    return [
      for (final e in r.data as List)
        if (e is Map) Map<String, dynamic>.from(e)
    ];
  }

  String _e(String enlaceId) => '/portal/enlaces/$enlaceId';

  // ---------------------------------------------------------------- públicas

  /// `GET /portal/clinicas/:slug` → nombre. 404 uniforme si no existe o está inactiva.
  Future<String> clinicaPublica(String slug) => _llamar(() async {
        final r = await _dio
            .get<dynamic>('/portal/clinicas/${Uri.encodeComponent(slug)}');
        final n = _mapa(r)['nombre'];
        if (n is! String) throw const FormatException('nombre');
        return n;
      });

  /// `POST /portal/registro`: siempre 202 `EN_REVISION` (anti-enumeración); 422 solo de forma.
  Future<void> registrar(DatosRegistro d) => _llamar(() async {
        await _dio.post<dynamic>('/portal/registro', data: {
          'clinicaSlug': d.clinicaSlug,
          'nombres': d.nombres,
          'apellidos': d.apellidos,
          'fechaNacimiento': d.fechaNacimiento,
          if (d.celular != null) 'celular': d.celular,
          if (d.correo != null) 'correo': d.correo,
          if (d.dpi != null) 'dpi': d.dpi,
          'password': d.password,
          'terminosVersion': d.terminosVersion,
          'privacidadVersion': d.privacidadVersion,
        });
      });

  // ---------------------------------------------------------------- sesión

  Future<TokensPortal> login(
          String identificador, String password, String dispositivoId) =>
      _llamar(() async {
        final r = await _dio.post<dynamic>('/portal/auth/login', data: {
          'identificador': identificador.trim(),
          'password': password,
          'cliente': 'MOVIL',
          'dispositivoId': dispositivoId,
        });
        return TokensPortal.desde(_mapa(r));
      });

  /// [bearer]: access token ya borrado del teléfono, para revocar en el servidor sin esperar (cierre
  /// por inactividad: primero se limpia lo local y después se revoca).
  Future<void> logout({bool todas = false, String? bearer}) =>
      _llamar(() async {
        await _dio.post<dynamic>('/portal/auth/logout',
            data: {if (todas) 'todas': true},
            options: bearer == null
                ? null
                : Options(headers: {'Authorization': 'Bearer $bearer'}));
      });

  /// `POST /portal/auth/password`: 401 `PASSWORD_ACTUAL_INCORRECTA` no cierra la sesión.
  Future<void> cambiarPassword(String actual, String nueva) =>
      _llamar(() async {
        await _dio.post<dynamic>('/portal/auth/password',
            data: {'passwordActual': actual, 'passwordNueva': nueva});
      });

  Future<List<SesionPortalInfo>> sesiones() => _llamar(() async {
        final r = await _dio.get<dynamic>('/portal/auth/sesiones');
        return [for (final s in _lista(r)) SesionPortalInfo.desde(s)];
      });

  Future<void> cerrarSesion(String id) => _llamar(() async {
        await _dio.delete<dynamic>('/portal/auth/sesiones/$id');
      });

  // ---------------------------------------------------------------- cuenta

  Future<CuentaPortal> cuenta() => _llamar(() async {
        final r = await _dio.get<dynamic>('/portal/cuenta');
        return CuentaPortal.desde(_mapa(r));
      });

  Future<void> actualizarCuenta(
          {required String passwordActual, String? celular, String? correo}) =>
      _llamar(() async {
        await _dio.patch<dynamic>('/portal/cuenta', data: {
          'passwordActual': passwordActual,
          if (celular != null) 'celular': celular,
          if (correo != null) 'correo': correo,
        });
      });

  Future<void> eliminarCuenta(String password) => _llamar(() async {
        await _dio
            .delete<dynamic>('/portal/cuenta', data: {'password': password});
      });

  /// `POST /portal/solicitudes` → 202. [tipo]: `TITULAR` o `TUTOR` (con [menor]).
  Future<void> solicitarAcceso(
          {required String clinicaSlug,
          required String tipo,
          DatosMenor? menor,
          String? dpi}) =>
      _llamar(() async {
        await _dio.post<dynamic>('/portal/solicitudes', data: {
          'clinicaSlug': clinicaSlug,
          'tipo': tipo,
          if (dpi != null && tipo == 'TITULAR') 'dpi': dpi,
          if (menor != null)
            'menor': {
              'nombres': menor.nombres,
              'apellidos': menor.apellidos,
              'fechaNacimiento': menor.fechaNacimiento,
              if (menor.dpi != null) 'dpi': menor.dpi,
            },
        });
      });

  // ---------------------------------------------------------------- citas

  Future<ConfiguracionPortal> configuracion(String enlaceId) =>
      _llamar(() async {
        final r = await _dio.get<dynamic>('${_e(enlaceId)}/configuracion');
        return ConfiguracionPortal.desde(_mapa(r));
      });

  Future<List<DoctorPortal>> doctores(String enlaceId) => _llamar(() async {
        final r = await _dio.get<dynamic>('${_e(enlaceId)}/doctores');
        return [
          for (final d in _lista(r))
            DoctorPortal(d['id'] as String, (d['nombre'] as String?) ?? '')
        ];
      });

  /// Espacios libres de [desde] a [hasta] (`YYYY-MM-DD`, ≤ 30 días).
  Future<List<DiaEspacios>> espacios(String enlaceId,
          {required String desde, required String hasta, String? doctorId}) =>
      _llamar(() async {
        final r = await _dio
            .get<dynamic>('${_e(enlaceId)}/espacios', queryParameters: {
          'desde': desde,
          'hasta': hasta,
          if (doctorId != null) 'doctorId': doctorId,
        });
        final dias = _mapa(r)['dias'];
        return [
          for (final d in (dias as List? ?? const []))
            if (d is Map) diaEspaciosDe(Map<String, dynamic>.from(d))
        ];
      });

  Future<List<CitaPortal>> citas(String enlaceId) => _llamar(() async {
        final r = await _dio.get<dynamic>('${_e(enlaceId)}/citas');
        return [for (final c in _lista(r)) CitaPortal.desde(c)];
      });

  /// `POST .../citas`. [opId] e [id] se reutilizan en los reintentos: el servidor devuelve el
  /// resultado original y no duplica la cita.
  Future<CitaPortal> apartarCita(String enlaceId,
          {required String opId,
          required String id,
          required DateTime inicio,
          String? doctorId,
          String? motivo}) =>
      _llamar(() async {
        final r = await _dio.post<dynamic>('${_e(enlaceId)}/citas', data: {
          'opId': opId,
          'id': id,
          'inicio': inicio.toUtc().toIso8601String(),
          if (doctorId != null) 'doctorId': doctorId,
          if (motivo != null && motivo.isNotEmpty) 'motivo': motivo,
        });
        final c = _mapa(r)['cita'];
        if (c is! Map) throw const FormatException('cita');
        return CitaPortal.desde(Map<String, dynamic>.from(c));
      });

  /// `POST .../citas/:id/comprobantes` (multipart, solo JPEG/PNG ≤ 5 MB). [alProgreso] recibe 0..1.
  Future<void> subirComprobante(String enlaceId, String citaId,
          {required List<int> bytes,
          required String mime,
          required String monto,
          required String pagadoEn,
          required String medio,
          required String referencia,
          void Function(double)? alProgreso,
          CancelToken? cancelar}) =>
      _llamar(() async {
        final ext = mime == 'image/png' ? 'png' : 'jpg';
        await _dio.post<dynamic>('${_e(enlaceId)}/citas/$citaId/comprobantes',
            data: FormData.fromMap({
              // El nombre local del archivo nunca se envía: se manda uno genérico.
              'archivo': MultipartFile.fromBytes(bytes,
                  filename: 'comprobante.$ext',
                  contentType: DioMediaType.parse(mime)),
              'monto': monto,
              'pagadoEn': pagadoEn,
              'medio': medio,
              'referencia': referencia,
            }),
            cancelToken: cancelar,
            onSendProgress: alProgreso == null
                ? null
                : (e, t) {
                    if (t > 0) alProgreso(e / t);
                  },
            options: Options(
                sendTimeout: const Duration(seconds: 60),
                receiveTimeout: const Duration(seconds: 60)));
      });

  // ---------------------------------------------------------------- lecturas

  Future<PerfilPortal> perfil(String enlaceId) => _llamar(() async {
        final r = await _dio.get<dynamic>('${_e(enlaceId)}/perfil');
        return PerfilPortal.desde(_mapa(r));
      });

  Future<HistoriaPortal> historia(String enlaceId) => _llamar(() async {
        final r = await _dio.get<dynamic>('${_e(enlaceId)}/historia');
        return HistoriaPortal.desde(_mapa(r));
      });

  Future<PaginaNotas> notas(String enlaceId, {String? cursor}) =>
      _llamar(() async {
        final r = await _dio.get<dynamic>('${_e(enlaceId)}/notas',
            queryParameters: {if (cursor != null) 'cursor': cursor});
        final m = _mapa(r);
        return PaginaNotas([
          for (final n in (m['items'] as List? ?? const []))
            if (n is Map) NotaPortal.desde(Map<String, dynamic>.from(n))
        ], m['siguienteCursor'] as String?);
      });

  Future<List<PlanPortal>> planes(String enlaceId) => _llamar(() async {
        final r = await _dio.get<dynamic>('${_e(enlaceId)}/planes');
        return [for (final p in _lista(r)) PlanPortal.desde(p)];
      });

  Future<PlanPortal> plan(String enlaceId, String planId) => _llamar(() async {
        final r = await _dio.get<dynamic>('${_e(enlaceId)}/planes/$planId');
        return PlanPortal.desde(_mapa(r));
      });

  /// Mismo formato que el estado de cuenta del personal, sin motivos ni `retenido`.
  Future<Json> estadoCuenta(String enlaceId) => _llamar(() async {
        final r = await _dio.get<dynamic>('${_e(enlaceId)}/estado-cuenta');
        return _mapa(r);
      });
}
