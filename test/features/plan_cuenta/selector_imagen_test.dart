import 'dart:convert';
import 'dart:io';

import 'package:dentapp_mobile/features/pagos/data/selector_imagen.dart';
import 'package:dentapp_mobile/features/pagos/domain/sin_metadatos.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

List<int> _seg(int marcador, List<int> datos) => [
      0xFF,
      marcador,
      (datos.length + 2) >> 8,
      (datos.length + 2) & 0xFF,
      ...datos
    ];

/// EXIF little endian con orientación [o] y un texto que hace de coordenadas.
List<int> _exif(int o) => [
      ...'Exif'.codeUnits, 0, 0,
      0x49, 0x49, 0x2A, 0x00, 0x08, 0x00, 0x00, 0x00, // II, 42, IFD0 en 8
      0x02, 0x00, // dos entradas
      0x12, 0x01, 0x03, 0x00, 0x01, 0x00, 0x00, 0x00, o, 0x00, 0x00, 0x00,
      0x25, 0x88, 0x04, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
      0x00, 0x00, 0x00, 0x00,
      ...'GPS-LAT-14.9'.codeUnits,
    ];

final _imagenComprimida = [
  0xFF,
  0xDA,
  0x00,
  0x04,
  0x01,
  0x02,
  9,
  8,
  7,
  0xFF,
  0xD9
];

Uint8List _jpegConUbicacion({int orientacion = 6, bool exif = true}) =>
    Uint8List.fromList([
      0xFF,
      0xD8,
      ..._seg(0xE0, 'JFIF\u0000'.codeUnits),
      if (exif) ..._seg(0xE1, _exif(orientacion)),
      ..._seg(0xE1, 'http://ns.adobe.com/xap/1.0/\u0000xmp-secreto'.codeUnits),
      ..._seg(0xFE, 'comentario-secreto'.codeUnits),
      ..._seg(0xDB, [1, 2]),
      ..._imagenComprimida,
    ]);

String _texto(List<int> b) => latin1.decode(b);

List<int> _chunk(String tipo, List<int> datos) => [
      datos.length >> 24, (datos.length >> 16) & 0xFF,
      (datos.length >> 8) & 0xFF, datos.length & 0xFF,
      ...tipo.codeUnits, ...datos, 0, 0, 0, 0, // el CRC no se revisa
    ];

Uint8List _pngConMetadatos() => Uint8List.fromList([
      0x89,
      0x50,
      0x4E,
      0x47,
      0x0D,
      0x0A,
      0x1A,
      0x0A,
      ..._chunk('IHDR', List.filled(13, 1)),
      ..._chunk('eXIf', 'exif-secreto'.codeUnits),
      ..._chunk('tEXt', 'GPS-LAT-14.9'.codeUnits),
      ..._chunk('IDAT', [5, 6, 7]),
      ..._chunk('IEND', []),
      ...'basura-secreta'.codeUnits,
    ]);

void main() {
  group('quitarMetadatos', () {
    test('JPEG: quita EXIF/GPS, XMP y comentarios; conserva la imagen', () {
      final entrada = _jpegConUbicacion();
      final salida = quitarMetadatos(entrada);
      final t = _texto(salida);
      expect(t, isNot(contains('GPS-LAT')));
      expect(t, isNot(contains('xmp-secreto')));
      expect(t, isNot(contains('comentario-secreto')));
      expect(salida.sublist(0, 2), [0xFF, 0xD8]);
      expect(t, contains('JFIF')); // APP0
      expect(salida.sublist(salida.length - _imagenComprimida.length),
          _imagenComprimida);
      expect(salida.length, lessThan(entrada.length));
    });

    test('JPEG: conserva solo la orientación (si no, saldría girada)', () {
      final salida = quitarMetadatos(_jpegConUbicacion(orientacion: 6));
      // SOI + APP1 mínimo: marcador, largo 34, "Exif\0\0", MM, ..., valor de la orientación.
      expect(salida.sublist(2, 6), [0xFF, 0xE1, 0x00, 0x22]);
      expect(_texto(salida.sublist(6, 10)), 'Exif');
      expect(salida.sublist(30, 32), [0x00, 6]);
      // Una segunda pasada no cambia nada: el resultado ya está limpio.
      expect(quitarMetadatos(salida), salida);
    });

    test('JPEG sin orientación o con orientación 1 no lleva APP1', () {
      for (final b in [
        _jpegConUbicacion(orientacion: 1),
        _jpegConUbicacion(exif: false),
      ]) {
        final salida = quitarMetadatos(b);
        expect(salida.sublist(2, 4), isNot([0xFF, 0xE1]));
        expect(_texto(salida), isNot(contains('Exif')));
      }
    });

    test('PNG: quita eXIf, textos y lo que haya tras IEND', () {
      final salida = quitarMetadatos(_pngConMetadatos());
      final t = _texto(salida);
      expect(t, isNot(contains('exif-secreto')));
      expect(t, isNot(contains('GPS-LAT')));
      expect(t, isNot(contains('basura-secreta')));
      expect(t, contains('IHDR'));
      expect(t, contains('IDAT'));
      expect(t.endsWith('IEND\u0000\u0000\u0000\u0000'), isTrue);
    });

    test('JPEG: un APP1 Exif después del EOI sale sin Exif', () {
      final b = _jpegConUbicacion(exif: false);
      final conRemolque = Uint8List.fromList([
        ...b,
        ..._seg(0xE1, _exif(1)),
        0xFF,
        0xD8,
        ..._seg(0xE1, 'otra-miniatura-GPS'.codeUnits),
        0xFF,
        0xD9,
      ]);
      final salida = quitarMetadatos(conRemolque);
      expect(_texto(salida), isNot(contains('GPS')));
      expect(_texto(salida), isNot(contains('Exif')));
      expect(salida.sublist(salida.length - 2), [0xFF, 0xD9]);
      expect(salida, quitarMetadatos(b));
    });

    test('JPEG progresivo: un APP1 entre escaneos se descarta', () {
      final exifEntre = _seg(0xE1, _exif(1));
      final comentario = _seg(0xFE, 'comentario-secreto'.codeUnits);
      final progresivo = Uint8List.fromList([
        0xFF, 0xD8,
        ..._seg(0xC2, [1, 2, 3]), // SOF2 (progresivo)
        0xFF, 0xDA, 0x00, 0x04, 0x01, 0x02, 0x11, 0xFF, 0x00, 0xFF, 0xD0, 0x22,
        ...exifEntre, // entre escaneos
        ...comentario,
        0xFF, 0xDA, 0x00, 0x04, 0x03, 0x04, 0x33, 0x44,
        0xFF, 0xD9,
      ]);
      final salida = quitarMetadatos(progresivo);
      expect(_texto(salida), isNot(contains('GPS-LAT')));
      expect(_texto(salida), isNot(contains('comentario-secreto')));
      // Se conserva todo lo demás: SOF, los dos escaneos, el byte stuffing y el reinicio.
      expect(salida.length,
          progresivo.length - exifEntre.length - comentario.length);
      expect(salida.sublist(salida.length - 6),
          [0x03, 0x04, 0x33, 0x44, 0xFF, 0xD9]);
    });

    test('PNG: un chunk desconocido o tIME no pasa (lista blanca)', () {
      final b = Uint8List.fromList([
        0x89,
        0x50,
        0x4E,
        0x47,
        0x0D,
        0x0A,
        0x1A,
        0x0A,
        ..._chunk('IHDR', List.filled(13, 1)),
        ..._chunk('tIME', 'fecha-secreta'.codeUnits),
        ..._chunk('gAMA', [0, 1, 2, 3]),
        ..._chunk('prVt', 'privado-secreto'.codeUnits),
        ..._chunk('IDAT', [5, 6, 7]),
        ..._chunk('IEND', []),
      ]);
      final t = _texto(quitarMetadatos(b));
      expect(t, isNot(contains('tIME')));
      expect(t, isNot(contains('prVt')));
      expect(t, isNot(contains('secret')));
      expect(t, contains('gAMA'));
      expect(t, contains('IDAT'));
    });

    test('estructura dañada: lanza FormatException en vez de subir la imagen',
        () {
      final cortado =
          _jpegConUbicacion().sublist(0, 12); // segmento APP1 cortado
      expect(() => quitarMetadatos(cortado), throwsFormatException);
      final sinEscaneo = Uint8List.fromList(
          [0xFF, 0xD8, ..._seg(0xE0, 'JFIF\u0000'.codeUnits)]);
      expect(() => quitarMetadatos(sinEscaneo), throwsFormatException);
      final pngCortado = _pngConMetadatos().sublist(0, 30);
      expect(() => quitarMetadatos(pngCortado), throwsFormatException);
    });

    test('otro formato se devuelve igual (lo rechaza la validación de tipo)',
        () {
      final gif = Uint8List.fromList([0x47, 0x49, 0x46, 0x38, 0x39, 0x61]);
      expect(quitarMetadatos(gif), gif);
    });
  });

  group('SelectorImagenReal y los temporales', () {
    late Directory tmp;
    late List<String> registros;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('selector_imagen_test');
      registros = [];
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });
    });

    SelectorImagenReal selector(Future<XFile?> Function(OrigenImagen) pick,
            {Directory? dir}) =>
        SelectorImagenReal(
          elegirArchivo: pick,
          directorioTemporal: () async => dir ?? tmp,
          registro: registros.add,
        );

    /// Lo que hace `image_picker` al reescalar: deja el original (`scaled_*` o similar) en el
    /// directorio temporal y devuelve la copia dentro de una carpeta `<uuid>`.
    Future<XFile?> camaraReescalada(OrigenImagen _) async {
      await File('${tmp.path}/scaled_original.jpg')
          .writeAsBytes(_jpegConUbicacion());
      await Directory('${tmp.path}/3f2a-uuid').create();
      final copia = File('${tmp.path}/3f2a-uuid/image_picker_reescalada.jpg');
      await copia.writeAsBytes(_jpegConUbicacion());
      return XFile(copia.path);
    }

    Future<List<String>> contenido() async =>
        [for (final e in await tmp.list().toList()) e.path.split('/').last];

    test('devuelve los bytes sin ubicación y deja vacío el directorio temporal',
        () async {
      final img = await selector(camaraReescalada).elegir(OrigenImagen.camara);
      expect(_texto(img!.bytes), isNot(contains('GPS-LAT')));
      expect(await contenido(), isEmpty);
      expect(registros, isEmpty);
    });

    test('no borra archivos ajenos del caché, ni los previos ni los nuevos',
        () async {
      await File('${tmp.path}/ajeno.txt').writeAsString('de otra función');
      final img = await selector((origen) async {
        // Otra función escribe en el caché mientras el selector está abierto.
        await File('${tmp.path}/otra_funcion.tmp').writeAsString('x');
        await Directory('${tmp.path}/carpeta_ajena').create();
        return camaraReescalada(origen);
      }).elegir(OrigenImagen.galeria);
      expect(img, isNotNull);
      expect((await contenido())..sort(),
          ['ajeno.txt', 'carpeta_ajena', 'otra_funcion.tmp']);
    });

    test(
        'un archivo elegido directamente en el temporal no borra el directorio',
        () async {
      final img = await selector((_) async {
        final f = File('${tmp.path}/directa.jpg');
        await f.writeAsBytes(_jpegConUbicacion());
        return XFile(f.path);
      }).elegir(OrigenImagen.galeria);
      expect(img, isNotNull);
      expect(await tmp.exists(), isTrue);
      expect(await contenido(), isEmpty);
    });

    test('si la persona cancela, también limpia lo que dejó el selector',
        () async {
      final img = await selector((_) async {
        await File('${tmp.path}/scaled_original.jpg').writeAsBytes([1, 2, 3]);
        return null;
      }).elegir(OrigenImagen.camara);
      expect(img, isNull);
      expect(await contenido(), isEmpty);
    });

    test('si la imagen está dañada falla y aun así limpia', () async {
      Future<XFile?> danada(OrigenImagen _) async {
        final f = File('${tmp.path}/image_picker_danada.jpg');
        await f.writeAsBytes([0xFF, 0xD8, 0xFF, 0xE1, 0x7F, 0xFF, 1]);
        return XFile(f.path);
      }

      await expectLater(
          selector(danada).elegir(OrigenImagen.galeria), throwsFormatException);
      expect(await contenido(), isEmpty);
    });

    test('permiso denegado se traduce y limpia', () async {
      await expectLater(
          selector((_) async {
            await File('${tmp.path}/scaled_x.jpg').writeAsBytes([1]);
            throw PlatformException(code: 'camera_access_denied');
          }).elegir(OrigenImagen.camara),
          throwsA(isA<PermisoImagenDenegado>()));
      expect(await contenido(), isEmpty);
    });

    test(
        'un fallo al limpiar se registra sin ruta ni datos y no corta el flujo',
        () async {
      final roto = _DirectorioRoto('/ruta/secreta/del/paciente');
      final img = await selector(
              (_) async => XFile.fromData(_jpegConUbicacion(),
                  path: '/ruta/secreta/del/paciente/foto.jpg'),
              dir: roto)
          .elegir(OrigenImagen.camara);
      expect(img, isNotNull);
      expect(registros, isNotEmpty);
      for (final r in registros) {
        expect(r, isNot(contains('secreta')));
        expect(r, isNot(contains('foto.jpg')));
      }
    });
  });
}

/// Directorio cuyo listado falla (disco lleno, permisos…).
class _DirectorioRoto implements Directory {
  _DirectorioRoto(this.path);
  @override
  final String path;

  @override
  Future<bool> exists() async => true;

  @override
  Stream<FileSystemEntity> list(
          {bool recursive = false, bool followLinks = true}) =>
      Stream.error(const FileSystemException('listado imposible'));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
