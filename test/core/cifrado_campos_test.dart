import 'dart:convert';
import 'dart:typed_data';

import 'package:dentapp_mobile/core/crypto/cifrado_campos.dart';
import 'package:dentapp_mobile/core/crypto/llave_datos.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fakes.dart';

void main() {
  final llave = Uint8List.fromList(List<int>.generate(32, (i) => i));
  late CifradoCampos c;
  setUp(() => c = CifradoCampos(llave));

  test('ida y vuelta con tildes y emojis', () {
    final t =
        c.cifrar('paciente', 'nombres', 'id1', 'María José Pérez ñandú 😀');
    expect(t, isNot(contains('María')));
    expect(c.descifrar('paciente', 'nombres', 'id1', t),
        'María José Pérez ñandú 😀');
  });

  test('el nonce es aleatorio: el mismo texto cifra distinto', () {
    expect(c.cifrar('p', 'n', 'i', 'x'), isNot(c.cifrar('p', 'n', 'i', 'x')));
  });

  test('AAD distinta (otro id, otro campo u otra entidad) falla', () {
    final t = c.cifrar('paciente', 'nombres', 'id1', 'Ana');
    expect(() => c.descifrar('paciente', 'nombres', 'id2', t),
        throwsA(isA<CifradoInvalido>()));
    expect(() => c.descifrar('paciente', 'apellidos', 'id1', t),
        throwsA(isA<CifradoInvalido>()));
    expect(() => c.descifrar('cita', 'nombres', 'id1', t),
        throwsA(isA<CifradoInvalido>()));
  });

  test('un bit alterado en cualquier posición falla', () {
    final t = c.cifrar('paciente', 'nombres', 'id1', 'Ana');
    final bytes = base64.decode(t);
    for (var i = 1; i < bytes.length; i++) {
      final copia = Uint8List.fromList(bytes)..[i] ^= 0x01;
      expect(
          () => c.descifrar('paciente', 'nombres', 'id1', base64.encode(copia)),
          throwsA(isA<CifradoInvalido>()),
          reason: 'byte $i');
    }
  });

  test('otra llave, formato desconocido o base64 inválido fallan', () {
    final t = c.cifrar('p', 'n', 'i', 'Ana');
    final otra = CifradoCampos(Uint8List(32));
    expect(() => otra.descifrar('p', 'n', 'i', t),
        throwsA(isA<CifradoInvalido>()));
    final bytes = base64.decode(t)..[0] = 0x02;
    expect(() => c.descifrar('p', 'n', 'i', base64.encode(bytes)),
        throwsA(isA<CifradoInvalido>()));
    expect(() => c.descifrar('p', 'n', 'i', '###'),
        throwsA(isA<CifradoInvalido>()));
    expect(() => c.descifrar('p', 'n', 'i', 'AAAA'),
        throwsA(isA<CifradoInvalido>()));
  });

  test(
      'GestorLlave: crea una vez, reutiliza, y borrar elimina (crypto-shredding)',
      () async {
    final almacen = FakeAlmacen();
    final g = GestorLlave(almacen);
    expect(await g.existe(), isFalse);
    final a = await g.cargarOCrear();
    expect(a.length, 32);
    expect(await g.cargarOCrear(), a);
    await g.borrar();
    expect(await g.existe(), isFalse);
    expect(await g.cargarOCrear(), isNot(a));
  });
}
