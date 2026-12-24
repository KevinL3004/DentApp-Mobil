import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../data/expediente_providers.dart';

/// Una sola copia y un solo `MemoryImage` por respuesta (se asocia a la lista de bytes recibida).
final _imagenes = Expando<MemoryImage>();
MemoryImage _imagenDe(List<int> bytes) => _imagenes[bytes] ??=
    MemoryImage(bytes is Uint8List ? bytes : Uint8List.fromList(bytes));

/// Foto de perfil (40 px) o iniciales. Los bytes viven solo en memoria; si la imagen no carga,
/// se muestran las iniciales (no se bloquea el expediente por una foto).
class FotoPaciente extends ConsumerWidget {
  const FotoPaciente(
      {super.key,
      required this.archivoId,
      required this.nombre,
      this.tamano = 48});
  final String? archivoId;
  final String nombre;
  final double tamano;

  String get _iniciales {
    final p =
        nombre.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
    if (p.isEmpty) return '?';
    return (p.first[0] + (p.length > 1 ? p[1][0] : '')).toUpperCase();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dc;
    final bytes = archivoId == null
        ? null
        : ref.watch(fotoProvider(archivoId!)).valueOrNull;
    final avatar = bytes != null && bytes.isNotEmpty
        ? CircleAvatar(radius: tamano / 2, backgroundImage: _imagenDe(bytes))
        : CircleAvatar(
            radius: tamano / 2,
            backgroundColor: c.surfaceAlt,
            child: ExcludeSemantics(
                child: Text(_iniciales,
                    style:
                        TextStyle(color: c.text, fontWeight: FontWeight.w600))),
          );
    return Semantics(
        label: bytes != null ? 'Foto de $nombre' : null,
        image: bytes != null,
        excludeSemantics: bytes == null,
        child: avatar);
  }
}
