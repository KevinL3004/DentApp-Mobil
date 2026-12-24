/// Notas de evolución (contrato §4). Solo en memoria.
library;

import '../../pacientes/domain/perfil.dart' show Json;

const maxComentarioNota = 4000;
const maxTextoAdenda = 2000;

/// Piezas FDI válidas: permanentes 11-48 y temporales 51-85 (igual que `notas-reglas.ts`).
const piezasFdi = {
  11,
  12,
  13,
  14,
  15,
  16,
  17,
  18,
  21,
  22,
  23,
  24,
  25,
  26,
  27,
  28,
  31,
  32,
  33,
  34,
  35,
  36,
  37,
  38,
  41,
  42,
  43,
  44,
  45,
  46,
  47,
  48,
  51,
  52,
  53,
  54,
  55,
  61,
  62,
  63,
  64,
  65,
  71,
  72,
  73,
  74,
  75,
  81,
  82,
  83,
  84,
  85,
};

/// Convierte «16, 26» en [16, 26] (sin repetidas, ordenadas). `null` si alguna no es FDI o hay más de 32.
List<int>? parsearPiezas(String texto) {
  final t = texto.trim();
  if (t.isEmpty) return const [];
  final nums = <int>{};
  for (final p in t.split(RegExp(r'[,\s]+'))) {
    if (p.isEmpty) continue;
    final n = int.tryParse(p);
    if (n == null || !piezasFdi.contains(n)) return null;
    nums.add(n);
  }
  if (nums.length > 32) return null;
  return nums.toList()..sort();
}

String? validarComentario(String t) {
  final x = t.trim();
  if (x.isEmpty) return 'Escribe el comentario de la nota.';
  if (x.length > maxComentarioNota) {
    return 'Máximo $maxComentarioNota caracteres.';
  }
  return null;
}

/// Presión: ambas o ninguna; rangos del DTO del backend (sistólica 1-400, diastólica 1-300).
String? validarPresion(String sistolica, String diastolica) {
  final s = sistolica.trim(), d = diastolica.trim();
  if (s.isEmpty && d.isEmpty) return null;
  if (s.isEmpty || d.isEmpty) {
    return 'Escribe la presión completa (alta y baja) o déjala vacía.';
  }
  final a = int.tryParse(s), b = int.tryParse(d);
  if (a == null || b == null) return 'La presión debe ser un número entero.';
  if (a < 1 || a > 400 || b < 1 || b > 300) {
    return 'La presión está fuera del rango permitido.';
  }
  return null;
}

String? validarPulso(String t) {
  final x = t.trim();
  if (x.isEmpty) return null;
  final n = int.tryParse(x);
  if (n == null || n < 1 || n > 400) {
    return 'El pulso debe estar entre 1 y 400.';
  }
  return null;
}

enum Visibilidad { equipo, soloDoctores, compartida }

Visibilidad visibilidadDe(String? s) => switch (s) {
      'SOLO_DOCTORES' => Visibilidad.soloDoctores,
      'COMPARTIDA' => Visibilidad.compartida,
      _ => Visibilidad.equipo,
    };

String textoVisibilidad(Visibilidad v) => switch (v) {
      Visibilidad.equipo => 'Equipo',
      Visibilidad.soloDoctores => 'Solo doctores',
      Visibilidad.compartida => 'Compartida con el paciente',
    };

String codigoVisibilidad(Visibilidad v) => switch (v) {
      Visibilidad.equipo => 'EQUIPO',
      Visibilidad.soloDoctores => 'SOLO_DOCTORES',
      Visibilidad.compartida => 'COMPARTIDA',
    };

class Autor {
  const Autor(this.id, this.nombre);
  final String id;
  final String? nombre;
  String get texto => (nombre == null || nombre!.isEmpty) ? 'Doctor' : nombre!;

  static Autor desde(Object? o, [String? idPlano]) {
    if (o is Map) {
      return Autor(
          (o['id'] as String?) ?? (idPlano ?? ''), o['nombre'] as String?);
    }
    return Autor(idPlano ?? '', null);
  }
}

class Adenda {
  const Adenda(
      {required this.id,
      required this.autor,
      required this.texto,
      required this.visibilidad,
      required this.creadoEn});
  final String id;
  final Autor autor;
  final String texto;
  final Visibilidad visibilidad;
  final DateTime? creadoEn;

  factory Adenda.fromJson(Json j) => Adenda(
        id: j['id'] as String,
        autor: Autor.desde(j['autor'], j['autorId'] as String?),
        texto: (j['texto'] as String?) ?? '',
        visibilidad: visibilidadDe(j['visibilidad'] as String?),
        creadoEn: DateTime.tryParse((j['creadoEn'] as String?) ?? '')?.toUtc(),
      );
}

class Nota {
  const Nota({
    required this.id,
    required this.autor,
    required this.fechaAtencion,
    required this.piezas,
    required this.comentario,
    required this.visibilidad,
    required this.editableHasta,
    required this.version,
    this.sistolica,
    this.diastolica,
    this.pulso,
  });

  final String id;
  final Autor autor;
  final String fechaAtencion; // YYYY-MM-DD en la zona de la clínica
  final List<int> piezas;
  final String comentario;
  final Visibilidad visibilidad;
  final DateTime? editableHasta;
  final int version;
  final int? sistolica;
  final int? diastolica;
  final int? pulso;

  factory Nota.fromJson(Json j) {
    final p = j['presion'];
    return Nota(
      id: j['id'] as String,
      autor: Autor.desde(j['autor'], j['autorId'] as String?),
      fechaAtencion: (j['fechaAtencion'] as String?) ?? '',
      piezas: [for (final x in (j['piezas'] as List? ?? const [])) x as int],
      comentario: (j['comentario'] as String?) ?? '',
      visibilidad: visibilidadDe(j['visibilidad'] as String?),
      editableHasta:
          DateTime.tryParse((j['editableHasta'] as String?) ?? '')?.toUtc(),
      version: (j['version'] as int?) ?? 1,
      sistolica: p is Map ? p['sistolica'] as int? : null,
      diastolica: p is Map ? p['diastolica'] as int? : null,
      pulso: j['pulso'] as int?,
    );
  }

  /// El texto y las piezas se editan solo hasta `editableHasta` y si no está compartida.
  bool editable(DateTime ahora) =>
      visibilidad != Visibilidad.compartida &&
      editableHasta != null &&
      !ahora.toUtc().isAfter(editableHasta!);
}

class NotaConAdendas {
  const NotaConAdendas(this.nota, this.adendas);
  final Nota nota;
  final List<Adenda> adendas;

  NotaConAdendas conNota(Nota n) => NotaConAdendas(n, adendas);
  NotaConAdendas conAdenda(Adenda a) {
    final existe = adendas.any((x) => x.id == a.id);
    return NotaConAdendas(
        nota,
        existe
            ? [for (final x in adendas) x.id == a.id ? a : x]
            : [...adendas, a]);
  }
}

class PaginaNotas {
  const PaginaNotas(this.items, this.siguienteCursor);
  final List<NotaConAdendas> items;
  final String? siguienteCursor;
}
