import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Tokens y llaves en Keychain (iOS) / Keystore (Android). Nunca en ObjectBox.
class SecureStorage {
  const SecureStorage();

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );

  Future<String?> read(String key) => _storage.read(key: key);
  Future<void> write(String key, String value) => _storage.write(key: key, value: value);
  Future<void> delete(String key) => _storage.delete(key: key);
}
