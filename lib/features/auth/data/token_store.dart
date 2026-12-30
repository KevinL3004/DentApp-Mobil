import 'dart:convert';
import 'dart:math';

import '../../../core/storage/secure_storage.dart';
import '../domain/modelos.dart';

/// Sesión guardada en el almacenamiento seguro (Keychain/Keystore). Nunca en ObjectBox.
class TokenStore {
  TokenStore(this._almacen, {DateTime Function()? ahora})
      : _ahora = ahora ?? DateTime.now;

  final AlmacenSeguro _almacen;
  final DateTime Function() _ahora;

  static const _kAccess = 'access_token';
  static const _kRefresh = 'refresh_token';
  static const _kUsuario = 'usuario';
  static const _kDispositivo = 'dispositivo_id';
  static const _kDueno = 'dueno_datos_id';
  static const _kUltimaRenovacion = 'ultima_renovacion';
  static const _kRelojVisto = 'ultimo_reloj_visto';
  static const _kConfianza = 'dispositivo_confianza';

  String? _accessEnMemoria;

  Future<String?> accessToken() async =>
      _accessEnMemoria ??= await _almacen.read(_kAccess);

  Future<String?> refreshToken() => _almacen.read(_kRefresh);

  Future<Usuario?> usuario() async {
    final raw = await _almacen.read(_kUsuario);
    if (raw == null) return null;
    try {
      return Usuario.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// Orden de escritura: primero el refresh (el que rota en el servidor), luego
  /// access y usuario. El access en memoria se actualiza solo cuando ya se persistió.
  Future<void> guardarSesion(SesionIniciada s) async {
    await _almacen.write(_kRefresh, s.refreshToken);
    await _almacen.write(_kAccess, s.accessToken);
    await _almacen.write(_kUsuario, jsonEncode(s.usuario.toJson()));
    // Última vez que el servidor respondió con una sesión vigente (tope sin red).
    final ahora = _ahora().toUtc().toIso8601String();
    await _almacen.write(_kUltimaRenovacion, ahora);
    // El servidor confirmó la sesión: el reloj visto se reinicia a la hora actual.
    await _almacen.write(_kRelojVisto, ahora);
    _accessEnMemoria = s.accessToken;
  }

  /// Fecha de la última renovación exitosa con el servidor; `null` si falta o es ilegible.
  Future<DateTime?> ultimaRenovacion() async {
    final raw = await _almacen.read(_kUltimaRenovacion);
    return raw == null ? null : DateTime.tryParse(raw);
  }

  /// Mayor hora del reloj del teléfono que la app ha visto (detecta relojes atrasados).
  Future<DateTime?> ultimoRelojVisto() async {
    final raw = await _almacen.read(_kRelojVisto);
    return raw == null ? null : DateTime.tryParse(raw);
  }

  /// Guarda `max(visto, ahora)`; nunca retrocede salvo una renovación exitosa.
  Future<void> registrarReloj(DateTime ahora) async {
    final visto = await ultimoRelojVisto();
    if (visto != null && !ahora.isAfter(visto)) return;
    await _almacen.write(_kRelojVisto, ahora.toUtc().toIso8601String());
  }

  Future<void> guardarUsuario(Usuario u) =>
      _almacen.write(_kUsuario, jsonEncode(u.toJson()));

  /// Borra la sesión pero conserva el `dispositivoId` (identifica al teléfono).
  Future<void> borrarSesion() async {
    _accessEnMemoria = null;
    await _almacen.delete(_kRefresh);
    await _almacen.delete(_kAccess);
    await _almacen.delete(_kUsuario);
    await _almacen.delete(_kUltimaRenovacion);
    await _almacen.delete(_kRelojVisto);
  }

  /// Token de «dispositivo de confianza» (salta el MFA hasta 90 días). Misma protección que el
  /// refresh token y ligado al correo con el que se obtuvo: con otro correo no se envía. Se conserva
  /// al cerrar sesión; no viaja a ningún sitio salvo al `login` del propio servidor.
  Future<String?> dispositivoConfianza(String correo) async {
    try {
      final raw = await _almacen.read(_kConfianza);
      if (raw == null) return null;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final token = j['token'];
      return j['correo'] == correo.trim().toLowerCase() && token is String
          ? token
          : null;
    } catch (_) {
      return null; // ilegible: se pide el código, nunca se bloquea el login
    }
  }

  Future<void> guardarDispositivoConfianza(String correo, String token) =>
      _almacen.write(_kConfianza,
          jsonEncode({'correo': correo.trim().toLowerCase(), 'token': token}));

  Future<void> borrarDispositivoConfianza() => _almacen.delete(_kConfianza);

  /// Persona dueña de los datos locales (UX-3: si entra otra, se borran).
  Future<String?> duenoDatos() => _almacen.read(_kDueno);

  Future<void> marcarDuenoDatos(String? usuarioId) => usuarioId == null
      ? _almacen.delete(_kDueno)
      : _almacen.write(_kDueno, usuarioId);

  /// UUID v4 generado una sola vez para este teléfono.
  Future<String> dispositivoId() async {
    final existente = await _almacen.read(_kDispositivo);
    if (existente != null) return existente;
    final nuevo = generarUuidV4();
    await _almacen.write(_kDispositivo, nuevo);
    return nuevo;
  }
}

String generarUuidV4([Random? random]) {
  final r = random ?? Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  String h(int from, int to) => b
      .sublist(from, to)
      .map((x) => x.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${h(0, 4)}-${h(4, 6)}-${h(6, 8)}-${h(8, 10)}-${h(10, 16)}';
}
