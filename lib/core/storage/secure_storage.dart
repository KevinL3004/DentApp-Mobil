import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Contrato mínimo de almacenamiento seguro (permite un doble en pruebas).
abstract class AlmacenSeguro {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Tokens y llaves en Keychain (iOS) / Keystore (Android). Nunca en ObjectBox.
class SecureStorage implements AlmacenSeguro {
  const SecureStorage();

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(
        accessibility: KeychainAccessibility.first_unlock_this_device),
  );

  @override
  Future<String?> read(String key) => _storage.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}
