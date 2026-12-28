import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../storage/secure_storage.dart';

/// Llave de 32 bytes de los datos locales. Vive solo en el almacén seguro
/// (Keychain/Keystore), nunca en ObjectBox ni en logs (diseño §3.6).
class GestorLlave {
  GestorLlave(this._almacen, {Random? random})
      : _random = random ?? Random.secure();

  static const clave = 'llave_datos_v1';

  final AlmacenSeguro _almacen;
  final Random _random;

  Future<bool> existe() async => (await _almacen.read(clave)) != null;

  /// Devuelve la llave; si no existe, la genera y la guarda.
  Future<Uint8List> cargarOCrear() async {
    final guardada = await _almacen.read(clave);
    if (guardada != null) {
      final bytes = base64.decode(guardada);
      if (bytes.length == 32) return Uint8List.fromList(bytes);
    }
    final nueva =
        Uint8List.fromList(List<int>.generate(32, (_) => _random.nextInt(256)));
    await _almacen.write(clave, base64.encode(nueva));
    return nueva;
  }

  /// Crypto-shredding: sin la llave los campos cifrados quedan ilegibles.
  Future<void> borrar() => _almacen.delete(clave);
}
