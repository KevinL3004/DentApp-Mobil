import 'dart:io';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

enum OrigenImagen { camara, galeria }

/// Imagen elegida: solo bytes en memoria (el archivo temporal del selector se borra al leerlo).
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

class SelectorImagenReal implements SelectorImagen {
  final _picker = ImagePicker();

  @override
  Future<ImagenElegida?> elegir(OrigenImagen origen) async {
    final XFile? x;
    try {
      x = await _picker.pickImage(
        source: origen == OrigenImagen.camara
            ? ImageSource.camera
            : ImageSource.gallery,
        // Reduce el peso del comprobante sin perder legibilidad (el tope del servidor es 5 MB).
        maxWidth: 2048,
        maxHeight: 2048,
        imageQuality: 85,
      );
    } on PlatformException catch (e) {
      if (e.code == 'camera_access_denied' || e.code == 'photo_access_denied') {
        throw PermisoImagenDenegado(origen);
      }
      rethrow;
    }
    if (x == null) return null;
    final bytes = await x.readAsBytes();
    // El comprobante no debe quedar en el teléfono: se borra la copia temporal del selector.
    try {
      await File(x.path).delete();
    } catch (_) {}
    return ImagenElegida(bytes);
  }
}
