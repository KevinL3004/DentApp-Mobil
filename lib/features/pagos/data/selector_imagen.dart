import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../domain/sin_metadatos.dart';

enum OrigenImagen { camara, galeria }

/// Imagen elegida: solo bytes en memoria, ya sin EXIF/GPS; los temporales del selector se borran al leerla.
class ImagenElegida {
  const ImagenElegida(this.bytes);
  final Uint8List bytes;
}

/// El usuario negó el permiso de la cámara o de la galería.
class PermisoImagenDenegado implements Exception {
  const PermisoImagenDenegado(this.origen);
  final OrigenImagen origen;
}

/// Cámara o galería. Es una interfaz para poder simularla en las pruebas.
abstract class SelectorImagen {
  /// `null` si la persona cancela.
  Future<ImagenElegida?> elegir(OrigenImagen origen);
}

/// Cámara o galería reales. Al terminar (también si falla o se cancela) borra lo que el picker
/// crea: el archivo devuelto, su carpeta `<uuid>` si es hija directa del directorio temporal y los
/// archivos `scaled_*` / `image_picker*` de ese directorio (el original de la cámara que
/// `image_picker` conserva al reescalar). No toca nada más del caché, que comparten otras funciones.
///
/// En Android el directorio temporal es el caché de la app, donde escribe el picker. En iOS el
/// picker usa `NSTemporaryDirectory`, distinto del que devuelve `path_provider` (Caches): ahí solo
/// se borra el archivo devuelto.
///
/// Metadatos: en Android `image_picker` copia el EXIF (con la ubicación) a la imagen reescalada, así
/// que los bytes pasan por [quitarMetadatos]. El control principal sigue siendo la recodificación
/// del backend; esto es defensa en el cliente.
class SelectorImagenReal implements SelectorImagen {
  SelectorImagenReal({
    Future<XFile?> Function(OrigenImagen origen)? elegirArchivo,
    Future<Directory> Function()? directorioTemporal,
    void Function(String mensaje)? registro,
  })  : _elegirArchivo = elegirArchivo ?? _delSistema,
        _temporal = directorioTemporal ?? getTemporaryDirectory,
        _registro = registro ??
            ((m) => developer.log(m, name: 'dentapp.selector_imagen'));

  final Future<XFile?> Function(OrigenImagen origen) _elegirArchivo;
  final Future<Directory> Function() _temporal;
  final void Function(String mensaje) _registro;

  static Future<XFile?> _delSistema(OrigenImagen origen) =>
      ImagePicker().pickImage(
        source: origen == OrigenImagen.camara
            ? ImageSource.camera
            : ImageSource.gallery,
        // Reduce el peso del comprobante sin perder legibilidad (el tope del servidor es 5 MB).
        maxWidth: 2048,
        maxHeight: 2048,
        imageQuality: 85,
      );

  @override
  Future<ImagenElegida?> elegir(OrigenImagen origen) async {
    final dir = await _temporal();
    XFile? x;
    try {
      try {
        x = await _elegirArchivo(origen);
      } on PlatformException catch (e) {
        if (e.code == 'camera_access_denied' ||
            e.code == 'photo_access_denied') {
          throw PermisoImagenDenegado(origen);
        }
        rethrow;
      }
      if (x == null) return null;
      return ImagenElegida(quitarMetadatos(await x.readAsBytes()));
    } finally {
      await _limpiar(dir, x?.path);
    }
  }

  /// Borra lo que creó el picker. Un fallo se registra sin datos ni rutas y no impide seguir.
  Future<void> _limpiar(Directory dir, String? rutaElegida) async {
    var fallos = 0;
    Future<void> borrar(FileSystemEntity e) async {
      try {
        if (await e.exists()) await e.delete(recursive: true);
      } catch (_) {
        fallos++;
      }
    }

    if (rutaElegida != null) {
      final archivo = File(rutaElegida);
      await borrar(archivo);
      final carpeta = archivo.parent;
      if (carpeta.parent.path == dir.path && carpeta.path != dir.path) {
        await borrar(carpeta);
      }
    }
    try {
      if (await dir.exists()) {
        await for (final e in dir.list()) {
          final nombre = e.path.split(Platform.pathSeparator).last;
          if (e is File &&
              (nombre.startsWith('scaled_') ||
                  nombre.startsWith('image_picker'))) {
            await borrar(e);
          }
        }
      }
    } catch (_) {
      fallos++;
    }
    if (fallos > 0) {
      _registro(
          'No se pudieron borrar $fallos temporal(es) del selector de imagen.');
    }
  }
}
