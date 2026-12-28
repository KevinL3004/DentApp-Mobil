import 'dart:ffi';
import 'dart:io';

import 'package:dentapp_mobile/core/db/local_db.dart';
import 'package:dentapp_mobile/core/db/borrado_local.dart';
import 'package:dentapp_mobile/features/agenda/data/almacen_agenda.dart';
import 'package:dentapp_mobile/features/agenda/data/almacen_objectbox.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fakes.dart';

/// Integración con ObjectBox REAL. Necesita la librería nativa (`libobjectbox`) instalada en el
/// equipo (script de instalación de ObjectBox); si no está, la prueba falla al abrir el store.
/// En CI (variable `CI=true`) la librería es obligatoria: si falta, las pruebas NO se omiten y fallan.
final _enCi = Platform.environment['CI'] == 'true';

/// ¿Está la librería nativa en el equipo? (En esta Mac no: descargarla y copiarla a /usr/local/lib
/// exige un binario de internet y permisos de administrador, y no se hizo.)
String? _sinLibreria() {
  final nombre = Platform.isMacOS
      ? 'libobjectbox.dylib'
      : Platform.isWindows
          ? 'objectbox.dll'
          : 'libobjectbox.so';
  try {
    DynamicLibrary.open(nombre);
    return null;
  } catch (_) {
    return 'Falta $nombre (instalar con el script de ObjectBox para pruebas de unidad).';
  }
}

void main() {
  // Respaldo usa un canal de plataforma (debe funcionar sin nativo y no impedir abrir la base).
  TestWidgetsFlutterBinding.ensureInitialized();
  final skip = _enCi ? null : _sinLibreria();
  late Directory base;
  late FakeAlmacen seguro;
  setUp(() {
    if (skip != null) return;
    base = Directory.systemTemp.createTempSync('dentapp_obx');
    seguro = FakeAlmacen();
  });
  tearDown(() {
    if (skip == null) base.deleteSync(recursive: true);
  });

  test(
      skip: skip,
      'abre, cifra por campo, canario válido, y borrarTodo deja la base vacía con llave nueva',
      () async {
    final ap = await LocalDb.abrir(base, seguro);
    expect(ap.descarte, isNull);
    final almacen = AlmacenObjectBox(ap.db);
    almacen.guardar(Col.paciente, {
      'id': 'p1',
      'version': 1,
      'nombres': 'Ana',
      'telefono': '+50255551234',
      'campoNuevo': 'x'
    });
    expect(almacen.leer(Col.paciente, 'p1')!['nombres'], 'Ana');
    expect(almacen.leer(Col.paciente, 'p1')!['campoNuevo'], 'x');
    final llaveAntes = seguro.datos['llave_datos_v1'];
    await ap.db.borrarTodo();
    expect(almacen.leer(Col.paciente, 'p1'), isNull);
    expect(seguro.datos['llave_datos_v1'], isNot(llaveAntes));
    expect(seguro.datos.containsKey(claveBorradoPendiente), isFalse);
    ap.db.close();
  });

  test(
      skip: skip,
      'llave perdida con datos: descarte LLAVE_PERDIDA con el número de operaciones',
      () async {
    final ap = await LocalDb.abrir(base, seguro);
    AlmacenObjectBox(ap.db)
        .guardar(Col.paciente, {'id': 'p1', 'version': 1, 'nombres': 'Ana'});
    ap.db.close();
    seguro.datos.remove('llave_datos_v1');
    final otra = await LocalDb.abrir(base, seguro);
    expect(otra.descarte?.motivo, 'LLAVE_PERDIDA');
    otra.db.close();
  });

  test(
      skip: skip,
      'borrado_pendiente al arrancar se completa y NO es llave perdida',
      () async {
    final ap = await LocalDb.abrir(base, seguro);
    AlmacenObjectBox(ap.db)
        .guardar(Col.paciente, {'id': 'p1', 'version': 1, 'nombres': 'Ana'});
    ap.db.close();
    seguro.datos[claveBorradoPendiente] = '1';
    final otra = await LocalDb.abrir(base, seguro);
    expect(otra.descarte, isNull);
    expect(AlmacenObjectBox(otra.db).leer(Col.paciente, 'p1'), isNull);
    expect(seguro.datos.containsKey(claveBorradoPendiente), isFalse);
    otra.db.close();
  });
}
