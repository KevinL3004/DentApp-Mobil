/// Historia clínica estándar (formulario 1, contrato `docs/api/lanzamiento.md` §4 y `historia-v1.ts` del backend).
/// El servidor aplica una lista blanca estricta: aquí solo se escriben claves del esquema.
/// Todo vive en memoria; nunca se persiste en el teléfono.
library;

import '../../pacientes/domain/perfil.dart' show Json, etiquetaAlerta;

export '../../pacientes/domain/perfil.dart' show Json;

const formularioActual = 1;

/// Límites del esquema del backend (`ESQUEMA_V1`).
const maxMotivo = 500;
const maxMedicoNombre = 120;
const maxMedicoTelefono = 20;
const maxDetalle = 300;
const maxCirugias = 500;
const maxMedicamentos = 30;
const maxMedNombre = 80;
const maxMedDosis = 40;
const maxMedFrecuencia = 40;
const maxUltimaVisita = 40;
const maxAlcohol = 80;

class Antecedente {
  const Antecedente(this.clave, this.etiqueta);
  final String clave;
  final String etiqueta;
}

class SeccionHistoria {
  const SeccionHistoria(this.clave, this.titulo, this.antecedentes);
  final String clave;
  final String titulo;
  final List<Antecedente> antecedentes;
}

const seccionMotivo = 'motivo';
const seccionMedicos = 'antecedentesMedicos';
const seccionAlergias = 'alergias';
const seccionMedicamentos = 'medicamentos';
const seccionOdonto = 'odontologicos';
const seccionHabitos = 'habitos';

const antecedentesMedicos =
    SeccionHistoria(seccionMedicos, 'Antecedentes médicos', [
  Antecedente('hipertension', 'Hipertensión'),
  Antecedente('diabetes', 'Diabetes'),
  Antecedente('enfermedadCorazon', 'Enfermedad del corazón'),
  Antecedente('marcapasosValvula', 'Marcapasos o válvula cardíaca'),
  Antecedente('coagulacion', 'Problemas de coagulación'),
  Antecedente('respiratoria', 'Enfermedad respiratoria'),
  Antecedente('epilepsia', 'Epilepsia'),
  Antecedente('higado', 'Enfermedad del hígado'),
  Antecedente('rinon', 'Enfermedad del riñón'),
  Antecedente('tiroides', 'Enfermedad de la tiroides'),
  Antecedente('inmunosupresion', 'Inmunosupresión'),
  Antecedente('cancer', 'Cáncer'),
  Antecedente('osteoporosis', 'Osteoporosis'),
  Antecedente(
      'psiquiatricoNeurologico', 'Condición psiquiátrica o neurológica'),
  Antecedente('otra', 'Otra condición'),
]);

const alergias = SeccionHistoria(seccionAlergias, 'Alergias', [
  Antecedente('penicilina', 'Penicilina o antibióticos'),
  Antecedente('analgesicos', 'Analgésicos'),
  Antecedente('anestesiaLocal', 'Anestesia local'),
  Antecedente('latex', 'Látex'),
  Antecedente('otras', 'Otras alergias'),
]);

const odontologicos =
    SeccionHistoria(seccionOdonto, 'Antecedentes odontológicos', [
  Antecedente('problemasAnestesia', 'Problemas con la anestesia'),
  Antecedente('complicacionesExtraccion', 'Complicaciones en extracciones'),
  Antecedente('sangradoEncias', 'Sangrado de encías'),
  Antecedente('sensibilidad', 'Sensibilidad dental'),
  Antecedente('atm', 'Dolor o ruido en la mandíbula (ATM)'),
  Antecedente('ortodonciaPrevia', 'Ortodoncia previa'),
  Antecedente('protesis', 'Prótesis'),
]);

/// Hábitos que usan la forma Sí / No / No sabe.
const habitosAnt = SeccionHistoria(seccionHabitos, 'Hábitos', [
  Antecedente('bruxismo', 'Rechina o aprieta los dientes'),
  Antecedente('morderUnasObjetos', 'Muerde uñas u objetos'),
  Antecedente('respiracionBucal', 'Respira por la boca'),
  Antecedente('succionDedoChupon', 'Succiona dedo o chupón'),
]);

const respuestas = {'SI': 'Sí', 'NO': 'No', 'NO_SABE': 'No sabe'};

const marcasMedicamentos = {
  'anticoagulantes': 'Anticoagulantes',
  'bifosfonatos': 'Bifosfonatos',
  'corticoides': 'Corticoides',
  'insulina': 'Insulina',
};

/// Claves permitidas para alertas manuales: `bloque.campo` de cada antecedente Sí/No/No sabe.
final Map<String, String> clavesAlertaManual = {
  for (final s in [antecedentesMedicos, alergias, odontologicos, habitosAnt])
    for (final a in s.antecedentes) '${s.clave}.${a.clave}': a.etiqueta,
};

/// Texto de una alerta: AUTO por diccionario; manual por su antecedente; desconocida, la clave tal cual.
String textoAlerta(String clave) =>
    clavesAlertaManual[clave] ?? etiquetaAlerta(clave);

class AlertaHistoria {
  const AlertaHistoria(this.clave, this.origen, this.visiblePaciente);
  final String clave;
  final String origen; // AUTO | MANUAL
  final bool visiblePaciente;
  bool get esManual => origen == 'MANUAL';

  factory AlertaHistoria.fromJson(Json j) => AlertaHistoria(
      j['clave'] as String,
      (j['origen'] as String?) ?? 'AUTO',
      j['visiblePaciente'] == true);
}

class HistoriaClinica {
  HistoriaClinica(this.j);
  final Json j;

  int get formularioVersion =>
      (j['formularioVersion'] as int?) ?? formularioActual;
  int get version => (j['version'] as int?) ?? 0;
  Json get datos => j['datos'] is Map
      ? Map<String, dynamic>.from(j['datos'] as Map)
      : <String, dynamic>{};
  DateTime? get actualizadoEn =>
      DateTime.tryParse((j['actualizadoEn'] as String?) ?? '')?.toUtc();
  String? get actualizadoPor => j['actualizadoPor'] is Map
      ? (j['actualizadoPor'] as Map)['nombre'] as String?
      : null;
  List<AlertaHistoria> get alertas => [
        for (final a in (j['alertas'] as List? ?? const []))
          if (a is Map) AlertaHistoria.fromJson(Map<String, dynamic>.from(a)),
      ];
}

/// Copia profunda de los datos (el borrador no comparte referencias con lo cargado).
Json clonarDatos(Json d) => _clon(d) as Json;

Object? _clon(Object? v) {
  if (v is Map) {
    return {for (final e in v.entries) e.key as String: _clon(e.value)};
  }
  if (v is List) return [for (final x in v) _clon(x)];
  return v;
}

/// Deja solo lo que tiene valor (sin textos vacíos, objetos ni listas vacías) antes de enviar.
/// Es lo que evita guardar claves en blanco y mantiene el cuerpo dentro del esquema.
Json limpiarDatos(Json d) => (_limpiar(d) as Json?) ?? <String, dynamic>{};

Object? _limpiar(Object? v) {
  if (v is String) {
    final t = v.trim();
    return t.isEmpty ? null : t;
  }
  if (v is Map) {
    final m = <String, dynamic>{};
    for (final e in v.entries) {
      final x = _limpiar(e.value);
      if (x != null) m[e.key as String] = x;
    }
    return m.isEmpty ? null : m;
  }
  if (v is List) {
    final l = [for (final x in v) _limpiar(x)].whereType<Object>().toList();
    return l.isEmpty ? null : l;
  }
  return v;
}

/// Texto legible de una respuesta Sí/No/No sabe con su detalle, o null si no se respondió.
String? textoRespuesta(Object? ant) {
  if (ant is! Map) return null;
  final r = respuestas[ant['respuesta']];
  if (r == null) return null;
  final det = (ant['detalle'] as String?)?.trim() ?? '';
  return det.isEmpty ? r : '$r: $det';
}

/// Cuántos antecedentes de la sección tienen respuesta «Sí» (se muestra en el encabezado, no por color).
int cuantosSi(Json datos, SeccionHistoria s) {
  final b = datos[s.clave];
  if (b is! Map) return 0;
  return s.antecedentes
      .where(
          (a) => b[a.clave] is Map && (b[a.clave] as Map)['respuesta'] == 'SI')
      .length;
}

/// Etiqueta en español de una ruta de error del servidor (`antecedentesMedicos.diabetes.detalle`).
String etiquetaRuta(String ruta) {
  final partes = ruta.split('.');
  if (partes.length >= 2) {
    final clave = '${partes[0]}.${partes[1]}';
    final e = clavesAlertaManual[clave];
    if (e != null) return e;
  }
  const bloques = {
    'motivo': 'Motivo de consulta',
    seccionMedicos: 'Antecedentes médicos',
    seccionAlergias: 'Alergias',
    seccionMedicamentos: 'Medicamentos',
    seccionOdonto: 'Antecedentes odontológicos',
    seccionHabitos: 'Hábitos',
  };
  return bloques[partes.first.replaceAll(RegExp(r'\[\d+\]'), '')] ??
      'Un campo del formulario';
}
