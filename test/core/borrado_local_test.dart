import 'package:dentapp_mobile/core/db/borrado_local.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fakes.dart';

void main() {
  late FakeAlmacen seguro;
  late List<String> orden;
  setUp(() {
    seguro = FakeAlmacen();
    orden = [];
  });

  Future<void> borrar(
          {bool fallaLlave = false,
          bool fallaDir = false,
          bool fallaStore = false}) =>
      borrarDatosLocales(
        seguro: seguro,
        borrarLlave: () async {
          orden.add('llave');
          if (fallaLlave) throw StateError('keystore');
        },
        cerrarStore: () {
          orden.add('store');
          if (fallaStore) throw StateError('store');
        },
        borrarDirectorio: () async {
          orden.add('directorio');
          if (fallaDir) throw StateError('disco');
        },
      );

  test(
      'orden: marca, llave, store, directorio; la marca se quita solo al terminar bien',
      () async {
    seguro.datos[claveBorradoPendiente] = 'viejo';
    seguro.datos.remove(claveBorradoPendiente);
    final f = borrar();
    await f;
    expect(orden, ['llave', 'store', 'directorio']);
    expect(seguro.datos.containsKey(claveBorradoPendiente), isFalse);
    expect(seguro.escrituras.first,
        claveBorradoPendiente); // la marca fue lo primero
  });

  test('si falla la llave el directorio se borra igual y la marca queda',
      () async {
    await expectLater(
        borrar(fallaLlave: true),
        throwsA(isA<BorradoIncompleto>()
            .having((e) => e.fallos, 'fallos', ['llave'])));
    expect(orden, ['llave', 'store', 'directorio']);
    expect(seguro.datos[claveBorradoPendiente], '1');
  });

  test(
      'si falla el directorio se avisa y la marca queda para terminarlo al arrancar',
      () async {
    await expectLater(
        borrar(fallaDir: true), throwsA(isA<BorradoIncompleto>()));
    expect(seguro.datos[claveBorradoPendiente], '1');
  });

  test('si no se puede ni escribir la marca no se toca nada', () async {
    seguro.claveQueFalla = claveBorradoPendiente;
    await expectLater(borrar(), throwsA(isA<StateError>()));
    expect(orden, isEmpty);
  });
}
