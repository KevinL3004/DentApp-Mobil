import '../storage/secure_storage.dart';

/// Marca (en el almacén seguro) de un borrado que empezó y aún no terminó. Si la app muere a
/// medias, el siguiente arranque lo completa y **no** lo trata como llave perdida.
const claveBorradoPendiente = 'borrado_pendiente';

/// El borrado no se pudo completar del todo: no se debe decir "se borraron los datos".
class BorradoIncompleto implements Exception {
  const BorradoIncompleto(this.fallos);
  final List<String> fallos;
  @override
  String toString() => 'BorradoIncompleto($fallos)';
}

/// Orden de §3.6, pero sin abortar a la mitad: 1) marca, 2) llave, 3) cierra el store, 4) borra el
/// directorio **aunque la llave falle**. La marca solo se quita si todo salió bien.
Future<void> borrarDatosLocales({
  required AlmacenSeguro seguro,
  required Future<void> Function() borrarLlave,
  required void Function() cerrarStore,
  required Future<void> Function() borrarDirectorio,
}) async {
  await seguro.write(
      claveBorradoPendiente, '1'); // si esto falla no se tocó nada: se propaga
  final fallos = <String>[];
  try {
    await borrarLlave();
  } catch (_) {
    fallos.add('llave');
  }
  try {
    cerrarStore();
  } catch (_) {
    fallos.add('store');
  }
  try {
    await borrarDirectorio();
  } catch (_) {
    fallos.add('directorio');
  }
  if (fallos.isNotEmpty) throw BorradoIncompleto(fallos);
  try {
    await seguro.delete(claveBorradoPendiente);
  } catch (_) {
    throw const BorradoIncompleto(['marca']);
  }
}
