import 'dart:typed_data';

import 'abono.dart' show tipoImagen;

/// Quita de un JPEG/PNG los metadatos que pueden llevar la ubicación del teléfono (EXIF/GPS, XMP,
/// textos). Es una defensa en el cliente: el control principal es la recodificación del backend.
///
/// - JPEG: conserva solo los segmentos de imagen, el perfil de color (APP2 ICC), APP0 y APP14;
///   descarta APP1 (EXIF y XMP), APP3-APP13, APP15 y comentarios, también los que haya entre
///   escaneos (JPEG progresivo), y todo lo posterior al primer EOI. Si la foto traía orientación,
///   se escribe un EXIF mínimo que solo la contiene (sin ella, la foto vertical se vería girada).
/// - PNG: lista blanca de chunks (IHDR, PLTE, IDAT, IEND, tRNS, gAMA, cHRM, sRGB, iCCP, pHYs) y
///   nada tras `IEND`.
/// - Otro formato: se devuelve igual (la validación de tipo lo rechaza después).
///
/// Lanza [FormatException] si la estructura está dañada: es mejor no subir la imagen que subirla
/// con una ubicación que no se pudo quitar.
Uint8List quitarMetadatos(Uint8List bytes) {
  switch (tipoImagen(bytes)) {
    case 'image/jpeg':
      return _limpiarJpeg(bytes);
    case 'image/png':
      return _limpiarPng(bytes);
  }
  return bytes;
}

int _u16(Uint8List b, int i) => (b[i] << 8) | b[i + 1];

Uint8List _limpiarJpeg(Uint8List b) {
  final out = BytesBuilder(copy: false)..add(const [0xFF, 0xD8]);
  int? orientacion;
  var i = 2;
  while (true) {
    if (i + 1 >= b.length) throw const FormatException('JPEG incompleto');
    if (b[i] != 0xFF) throw const FormatException('JPEG dañado');
    final marcador = b[i + 1];
    if (marcador == 0xFF) {
      i++; // relleno
      continue;
    }
    // Primer fin de imagen: lo que venga después (MPF, miniaturas, remolques) se descarta.
    if (marcador == 0xD9) {
      out.add(const [0xFF, 0xD9]);
      break;
    }
    if (marcador == 0x00) throw const FormatException('JPEG dañado');
    // Marcadores sin largo (TEM, reinicios): no llevan datos.
    if (marcador == 0x01 || (marcador >= 0xD0 && marcador <= 0xD7)) {
      out.add(Uint8List.sublistView(b, i, i + 2));
      i += 2;
      continue;
    }
    if (i + 3 >= b.length) throw const FormatException('JPEG incompleto');
    final largo = _u16(b, i + 2);
    final fin = i + 2 + largo;
    if (largo < 2 || fin > b.length) throw const FormatException('JPEG dañado');
    final datos = Uint8List.sublistView(b, i + 4, fin);
    if (marcador == 0xE1) orientacion ??= _orientacionExif(datos);
    if (_conservar(marcador, datos)) out.add(Uint8List.sublistView(b, i, fin));
    i = fin;
    if (marcador == 0xDA) {
      // Datos comprimidos del escaneo: hasta el siguiente marcador real. En un JPEG progresivo
      // entre escaneos puede haber segmentos APPn, que se filtran en la siguiente vuelta.
      var j = i;
      while (j + 1 < b.length) {
        final m = b[j + 1];
        if (b[j] == 0xFF && m != 0x00 && !(m >= 0xD0 && m <= 0xD7)) break;
        j++;
      }
      if (j + 1 >= b.length) throw const FormatException('JPEG incompleto');
      out.add(Uint8List.sublistView(b, i, j));
      i = j;
    }
  }
  final limpio = out.takeBytes();
  if (orientacion == null || orientacion == 1) return limpio;
  return Uint8List.fromList([
    ...limpio.sublist(0, 2),
    ..._exifSoloOrientacion(orientacion),
    ...limpio.sublist(2),
  ]);
}

bool _conservar(int marcador, Uint8List datos) {
  if (marcador == 0xE0 || marcador == 0xEE) return true; // JFIF, Adobe
  if (marcador == 0xE2) return _empiezaCon(datos, 'ICC_PROFILE');
  if (marcador == 0xFE) return false; // comentario
  return marcador < 0xE1 || marcador > 0xEF; // todo lo que no sea APPn
}

bool _empiezaCon(Uint8List d, String texto) {
  if (d.length < texto.length) return false;
  for (var k = 0; k < texto.length; k++) {
    if (d[k] != texto.codeUnitAt(k)) return false;
  }
  return true;
}

/// Orientación (1-8) del EXIF, o `null` si no hay o no se puede leer.
int? _orientacionExif(Uint8List d) {
  if (!_empiezaCon(d, 'Exif') || d.length < 6 + 8) return null;
  final t = Uint8List.sublistView(d, 6);
  final little = t[0] == 0x49 && t[1] == 0x49;
  if (!little && !(t[0] == 0x4D && t[1] == 0x4D)) return null;
  int u16(int o) => little ? t[o] | (t[o + 1] << 8) : (t[o] << 8) | t[o + 1];
  int u32(int o) => little
      ? t[o] | (t[o + 1] << 8) | (t[o + 2] << 16) | (t[o + 3] << 24)
      : (t[o] << 24) | (t[o + 1] << 16) | (t[o + 2] << 8) | t[o + 3];
  if (u16(2) != 42) return null;
  final ifd = u32(4);
  if (ifd < 8 || ifd + 2 > t.length) return null;
  final n = u16(ifd);
  for (var k = 0; k < n; k++) {
    final e = ifd + 2 + 12 * k;
    if (e + 12 > t.length) return null;
    if (u16(e) == 0x0112 && u16(e + 2) == 3) {
      final v = u16(e + 8);
      return v >= 1 && v <= 8 ? v : null;
    }
  }
  return null;
}

/// APP1 con un EXIF mínimo (big endian) que solo trae la orientación.
List<int> _exifSoloOrientacion(int o) => [
      0xFF, 0xE1, 0x00, 0x22, // largo 34
      0x45, 0x78, 0x69, 0x66, 0x00, 0x00, // "Exif\0\0"
      0x4D, 0x4D, 0x00, 0x2A, 0x00, 0x00, 0x00, 0x08, // MM, 42, IFD0 en 8
      0x00, 0x01, // una entrada
      0x01, 0x12, 0x00, 0x03, 0x00, 0x00, 0x00, 0x01, 0x00, o, 0x00, 0x00,
      0x00, 0x00, 0x00, 0x00, // sin más IFD
    ];

Uint8List _limpiarPng(Uint8List b) {
  // Lista blanca: solo lo necesario para dibujar la imagen. Todo lo demás (eXIf, textos, tIME,
  // chunks privados o desconocidos) se descarta.
  const permitidos = {
    'IHDR', 'PLTE', 'IDAT', 'IEND', 'tRNS', 'gAMA', 'cHRM', 'sRGB', 'iCCP',
    'pHYs', //
  };
  final out = BytesBuilder(copy: false)..add(Uint8List.sublistView(b, 0, 8));
  var i = 8;
  while (i + 12 <= b.length) {
    final largo = (b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3];
    final fin = i + 12 + largo;
    if (largo < 0 || fin > b.length) throw const FormatException('PNG dañado');
    final tipo = String.fromCharCodes(b.sublist(i + 4, i + 8));
    if (permitidos.contains(tipo)) out.add(Uint8List.sublistView(b, i, fin));
    i = fin;
    if (tipo == 'IEND') return out.takeBytes();
  }
  throw const FormatException('PNG incompleto');
}
