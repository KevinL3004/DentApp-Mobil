import 'dart:io';

import 'package:dentapp_mobile/core/storage/primera_ejecucion.dart';
import 'package:dentapp_mobile/features/auth/data/token_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fakes.dart';

void main() {
  test(
      'B3: una reinstalación (sin marcador) borra también la llave de datos y el PIN que sobrevivieron en el Keychain',
      () async {
    final base = Directory.systemTemp.createTempSync('dentapp_pe');
    addTearDown(() => base.deleteSync(recursive: true));
    final almacen = FakeAlmacen();
    almacen.datos.addAll({
      'refresh_token': 'r',
      'access_token': 'a',
      'llave_datos_v1': 'llave',
      'pin_v1': 'pin',
      'pin_iter': '1000',
      'pin_fallos': '3',
      'pin_espera_hasta': 'x',
      'pin_biometria': '1',
      'dispositivo_confianza': '{"correo":"a@b.gt","token":"t"}',
      'dispositivo_id': 'disp',
    });
    final store = TokenStore(almacen);
    expect(
        await verificarPrimeraEjecucion(base, store, seguro: almacen), isTrue);
    for (final k in [
      'refresh_token',
      'access_token',
      'llave_datos_v1',
      'pin_v1',
      'pin_iter',
      'pin_fallos',
      'pin_espera_hasta',
      'pin_biometria',
      'dispositivo_confianza'
    ]) {
      expect(almacen.datos.containsKey(k), isFalse, reason: k);
    }
    expect(almacen.datos['dispositivo_id'],
        'disp'); // el id del teléfono se conserva
  });

  test('B3: con marcador (arranque normal) no se toca nada', () async {
    final base = Directory.systemTemp.createTempSync('dentapp_pe');
    addTearDown(() => base.deleteSync(recursive: true));
    File('${base.path}/.primera_ejecucion').writeAsStringSync('1');
    final almacen = FakeAlmacen()
      ..datos.addAll(
          {'refresh_token': 'r', 'llave_datos_v1': 'llave', 'pin_v1': 'pin'});
    expect(
        await verificarPrimeraEjecucion(base, TokenStore(almacen),
            seguro: almacen),
        isFalse);
    expect(almacen.datos.keys,
        containsAll(['refresh_token', 'llave_datos_v1', 'pin_v1']));
  });
}
