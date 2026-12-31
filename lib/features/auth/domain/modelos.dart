/// Persona que inició sesión. Solo datos mínimos para mostrar y decidir rutas.
class Usuario {
  const Usuario({
    required this.id,
    required this.nombre,
    required this.correo,
    required this.rol,
    required this.clinicaId,
    required this.debeCambiarPassword,
  });

  final String id;
  final String nombre;
  final String correo;
  final String rol;
  final String clinicaId;
  final bool debeCambiarPassword;

  factory Usuario.fromJson(Map<String, dynamic> j) => Usuario(
        id: j['id'] as String,
        nombre: j['nombre'] as String,
        correo: j['correo'] as String,
        rol: j['rol'] as String,
        clinicaId: j['clinicaId'] as String,
        debeCambiarPassword: j['debeCambiarPassword'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'nombre': nombre,
        'correo': correo,
        'rol': rol,
        'clinicaId': clinicaId,
        'debeCambiarPassword': debeCambiarPassword,
      };

  Usuario copiarSinCambioPendiente() => Usuario(
        id: id,
        nombre: nombre,
        correo: correo,
        rol: rol,
        clinicaId: clinicaId,
        debeCambiarPassword: false,
      );
}

/// Tokens y usuario devueltos por activación/verificación de MFA y por refresh.
class SesionIniciada {
  const SesionIniciada({
    required this.accessToken,
    required this.refreshToken,
    required this.usuario,
    this.dispositivoConfianza,
  });

  final String accessToken;
  final String refreshToken;
  final Usuario usuario;

  /// Solo tras activar/verificar el MFA: token para no repetir el código en 90 días (43 caracteres).
  final String? dispositivoConfianza;

  factory SesionIniciada.fromJson(Map<String, dynamic> j) => SesionIniciada(
        accessToken: j['accessToken'] as String,
        refreshToken: j['refreshToken'] as String,
        usuario: Usuario.fromJson(j['usuario'] as Map<String, dynamic>),
        dispositivoConfianza: j['dispositivoConfianza'] as String?,
      );
}

enum PasoMfa { configurar, verificar }

/// Respuesta del paso 1 del login: o hay que pasar por el MFA (`mfaToken` y `paso`, solo en
/// memoria) o el dispositivo de confianza lo saltó y ya viene la [sesion] completa.
class ResultadoLogin {
  const ResultadoLogin({this.mfaToken, this.paso, this.sesion});

  final String? mfaToken;
  final PasoMfa? paso;
  final SesionIniciada? sesion;
}

/// Datos para registrar la app autenticadora.
class ConfiguracionMfa {
  const ConfiguracionMfa({
    required this.otpauthUrl,
    required this.qrDataUrl,
    required this.secretoBase32,
  });

  final String otpauthUrl;
  final String qrDataUrl;
  final String secretoBase32;
}

/// Resultado de activar el MFA: sesión nueva + códigos de recuperación (una sola vez).
class ActivacionMfa {
  const ActivacionMfa(
      {required this.sesion, required this.codigosRecuperacion});

  final SesionIniciada sesion;
  final List<String> codigosRecuperacion;
}

/// Dispositivo de confianza del propio usuario (`GET /auth/dispositivos`).
class DispositivoConfianza {
  const DispositivoConfianza({
    required this.id,
    required this.cliente,
    required this.descripcion,
    required this.creadoEn,
    required this.ultimoUsoEn,
    required this.expiraEn,
    required this.actual,
  });

  final String id;
  final String cliente; // WEB | MOVIL
  final String? descripcion;
  final DateTime creadoEn;
  final DateTime? ultimoUsoEn;
  final DateTime expiraEn;
  final bool actual;

  factory DispositivoConfianza.fromJson(Map<String, dynamic> j) =>
      DispositivoConfianza(
        id: j['id'] as String,
        cliente: j['cliente'] as String,
        descripcion: j['descripcion'] as String?,
        creadoEn: DateTime.parse(j['creadoEn'] as String),
        ultimoUsoEn: j['ultimoUsoEn'] == null
            ? null
            : DateTime.parse(j['ultimoUsoEn'] as String),
        expiraEn: DateTime.parse(j['expiraEn'] as String),
        actual: j['actual'] as bool? ?? false,
      );
}

class SesionInfo {
  const SesionInfo({
    required this.id,
    required this.cliente,
    required this.dispositivoNombre,
    required this.ip,
    required this.creadoEn,
    required this.ultimaActividadEn,
    required this.actual,
  });

  final String id;
  final String cliente; // WEB | MOVIL
  final String? dispositivoNombre;
  final String? ip;
  final DateTime creadoEn;
  final DateTime? ultimaActividadEn;
  final bool actual;

  factory SesionInfo.fromJson(Map<String, dynamic> j) => SesionInfo(
        id: j['id'] as String,
        cliente: j['cliente'] as String,
        dispositivoNombre: j['dispositivoNombre'] as String?,
        ip: j['ip'] as String?,
        creadoEn: DateTime.parse(j['creadoEn'] as String),
        ultimaActividadEn: j['ultimaActividadEn'] == null
            ? null
            : DateTime.parse(j['ultimaActividadEn'] as String),
        actual: j['actual'] as bool? ?? false,
      );
}
