import '../../../core/storage/secure_storage.dart';
import '../domain/modelos.dart';

/// Tokens del portal del paciente en el almacén seguro (Keychain/Keystore), con claves **propias**
/// (`portal_*`), separadas de las del personal. Nunca en ObjectBox ni en disco plano.
class PortalTokenStore {
  PortalTokenStore(this._almacen);

  final AlmacenSeguro _almacen;

  static const _kAccess = 'portal_access_token';
  static const _kRefresh = 'portal_refresh_token';
  static const _kDebeCambiar = 'portal_debe_cambiar_password';

  String? _accessEnMemoria;

  Future<String?> accessToken() async =>
      _accessEnMemoria ??= await _almacen.read(_kAccess);

  Future<String?> refreshToken() => _almacen.read(_kRefresh);

  Future<bool> debeCambiarPassword() async =>
      (await _almacen.read(_kDebeCambiar)) == '1';

  /// Orden de escritura: primero el refresh (el que rota en el servidor), luego el access.
  /// El access en memoria se actualiza solo cuando ya se persistió.
  Future<void> guardar(TokensPortal t) async {
    await _almacen.write(_kRefresh, t.refreshToken);
    await _almacen.write(_kAccess, t.accessToken);
    await _almacen.write(_kDebeCambiar, t.debeCambiarPassword ? '1' : '0');
    _accessEnMemoria = t.accessToken;
  }

  Future<void> marcarDebeCambiar(bool valor) =>
      _almacen.write(_kDebeCambiar, valor ? '1' : '0');

  Future<void> borrar() async {
    _accessEnMemoria = null;
    await _almacen.delete(_kRefresh);
    await _almacen.delete(_kAccess);
    await _almacen.delete(_kDebeCambiar);
  }
}
