import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// El texto cifrado no se pudo autenticar (llave, AAD o contenido incorrectos).
class CifradoInvalido implements Exception {
  const CifradoInvalido([this.motivo = 'contenido no autenticable']);
  final String motivo;
  @override
  String toString() => 'CifradoInvalido($motivo)';
}

/// Cifrado por campo AES-256-GCM (AG-94, diseño §3.6).
///
/// Formato: `base64( version(1) ‖ nonce(12) ‖ ciphertext ‖ tag(16) )`.
/// AAD = `entidad|campo|id`: un valor copiado a otro registro o campo no autentica.
class CifradoCampos {
  CifradoCampos(Uint8List llave, {Random? random})
      : assert(llave.length == 32, 'AES-256 exige 32 bytes'),
        _llave = Uint8List.fromList(llave),
        _random = random ?? Random.secure();

  static const versionFormato = 0x01;
  static const _nonceBytes = 12;
  static const _tagBits = 128;

  final Uint8List _llave;
  final Random _random;

  static Uint8List _aad(String entidad, String campo, String id) =>
      Uint8List.fromList(utf8.encode('$entidad|$campo|$id'));

  String cifrar(String entidad, String campo, String id, String texto) {
    final nonce = Uint8List.fromList(
        List<int>.generate(_nonceBytes, (_) => _random.nextInt(256)));
    final cifra = GCMBlockCipher(AESEngine())
      ..init(
          true,
          AEADParameters(
              KeyParameter(_llave), _tagBits, nonce, _aad(entidad, campo, id)));
    final salida = cifra.process(Uint8List.fromList(utf8.encode(texto)));
    final todo = BytesBuilder()
      ..addByte(versionFormato)
      ..add(nonce)
      ..add(salida);
    return base64.encode(todo.toBytes());
  }

  String descifrar(String entidad, String campo, String id, String cifrado) {
    final Uint8List bytes;
    try {
      bytes = base64.decode(cifrado);
    } on FormatException {
      throw const CifradoInvalido('base64 inválido');
    }
    if (bytes.length < 1 + _nonceBytes + 16 || bytes[0] != versionFormato) {
      throw const CifradoInvalido('formato desconocido');
    }
    final nonce = bytes.sublist(1, 1 + _nonceBytes);
    final datos = bytes.sublist(1 + _nonceBytes);
    final cifra = GCMBlockCipher(AESEngine())
      ..init(
          false,
          AEADParameters(
              KeyParameter(_llave), _tagBits, nonce, _aad(entidad, campo, id)));
    try {
      return utf8.decode(cifra.process(datos));
    } on InvalidCipherTextException {
      throw const CifradoInvalido();
    } on FormatException {
      throw const CifradoInvalido('utf8 inválido');
    }
  }
}
