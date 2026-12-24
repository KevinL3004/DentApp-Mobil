/// Modelos y reglas del perfil del paciente (contrato `docs/api/lanzamiento.md` §3).
/// Solo viven en memoria: nada de esto se guarda en el teléfono (PE-17).
library;

typedef Json = Map<String, dynamic>;

const parentescos = {
  'MADRE': 'Madre',
  'PADRE': 'Padre',
  'TUTOR_LEGAL': 'Tutor legal',
  'OTRO': 'Otro',
};

const estadosCiviles = {
  'SOLTERO': 'Soltero(a)',
  'CASADO': 'Casado(a)',
  'UNIDO': 'Unido(a)',
  'DIVORCIADO': 'Divorciado(a)',
  'VIUDO': 'Viudo(a)',
  'OTRO': 'Otro',
};

const maxTutores = 3;

class Tutor {
  const Tutor(
      {this.id,
      required this.nombre,
      required this.parentesco,
      required this.celular,
      this.dpi});

  final String? id;
  final String nombre;
  final String parentesco;
  final String celular;
  final String? dpi;

  factory Tutor.fromJson(Json j) => Tutor(
        id: j['id'] as String?,
        nombre: (j['nombre'] as String?) ?? '',
        parentesco: (j['parentesco'] as String?) ?? 'OTRO',
        celular: (j['celular'] as String?) ?? '',
        dpi: j['dpi'] as String?,
      );
}

class PerfilPaciente {
  PerfilPaciente(this.j);
  final Json j;

  Json get _p => Map<String, dynamic>.from(j['paciente'] as Map);
  String get id => _p['id'] as String;
  int get version => (_p['version'] as int?) ?? 1;
  String get nombres => (_p['nombres'] as String?) ?? '';
  String get apellidos => (_p['apellidos'] as String?) ?? '';
  String get nombreCompleto => '$nombres $apellidos'.trim();
  String get telefono => (_p['telefono'] as String?) ?? '';
  String? get fechaNacimiento => _p['fechaNacimiento'] as String?;

  /// DPI tal como lo envía el servidor: completo para DOCTOR y ENCARGADA, enmascarado para ASISTENTE.
  String? get dpi => _p['dpi'] as String?;
  String? get correo => _p['correo'] as String?;
  String? get ocupacion => _p['ocupacion'] as String?;
  String? get estadoCivil => _p['estadoCivil'] as String?;
  String? get municipioCodigo => _p['municipioCodigo'] as String?;
  String? get fotoArchivoId => _p['fotoArchivoId'] as String?;
  int? get edad => _p['edad'] as int?;
  bool get esMenor => _p['esMenor'] == true;
  bool get faltaFechaNacimiento =>
      _p['faltaFechaNacimiento'] == true || fechaNacimiento == null;

  List<Tutor> get tutores => [
        for (final t in (j['tutores'] as List? ?? const []))
          Tutor.fromJson(Map<String, dynamic>.from(t as Map))
      ];

  /// Solo claves; el texto en español lo da [etiquetaAlerta].
  List<String> get alertas => [
        for (final a in (j['alertas'] as List? ?? const []))
          a is Map ? a['clave'] as String : a as String
      ];

  Json get _r => j['resumen'] is Map
      ? Map<String, dynamic>.from(j['resumen'] as Map)
      : const {};

  /// Dinero como texto del servidor (`"450.00"`); positivo = debe, negativo = a favor.
  String? get saldo => _r['saldo'] as String?;
  int get planesActivos => (_r['planesActivos'] as int?) ?? 0;
}

/// Texto de una clave de alerta médica. Clave desconocida: la clave tal cual (decisión del CTO).
String etiquetaAlerta(String clave) => etiquetasAlerta[clave] ?? clave;

const etiquetasAlerta = <String, String>{
  'ALERGIA_ANTIBIOTICOS': 'Alergia a antibióticos',
  'ALERGIA_ANALGESICOS': 'Alergia a analgésicos',
  'ALERGIA_ANESTESIA': 'Alergia a la anestesia local',
  'ALERGIA_LATEX': 'Alergia al látex',
  'ALERGIA_OTRA': 'Otra alergia',
  'COAGULACION': 'Problemas de coagulación',
  'ANTICOAGULANTES': 'Toma anticoagulantes',
  'BIFOSFONATOS': 'Toma bifosfonatos',
  'ENFERMEDAD_CORAZON': 'Enfermedad del corazón',
  'MARCAPASOS_VALVULA': 'Marcapasos o válvula',
  'DIABETES': 'Diabetes',
  'EMBARAZO': 'Embarazo',
  'EPILEPSIA': 'Epilepsia',
};

// ---------------------------------------------------------------- validaciones (DTO del backend)

/// Quita espacios y guiones. `null` si no son exactamente 13 dígitos.
String? normalizarDpi(String texto) {
  final limpio = texto.replaceAll(RegExp(r'[\s-]'), '');
  return RegExp(r'^\d{13}$').hasMatch(limpio) ? limpio : null;
}

/// DPI para mostrar: 4-5-4 si es completo; el enmascarado del servidor se deja tal cual.
String dpiLegible(String dpi) {
  final n = normalizarDpi(dpi);
  return n == null
      ? dpi
      : '${n.substring(0, 4)} ${n.substring(4, 9)} ${n.substring(9)}';
}

/// `null` = válido. Correo opcional, máximo 254.
String? validarCorreo(String texto) {
  final t = texto.trim();
  if (t.isEmpty) return null;
  if (t.length > 254 || !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(t)) {
    return 'Escribe un correo válido.';
  }
  return null;
}

String? validarOcupacion(String texto) =>
    texto.trim().length > 80 ? 'Máximo 80 caracteres.' : null;

/// Celular de 8 dígitos (el servidor lo guarda como `+502…`).
String? normalizarCelular(String texto) {
  final l = texto.replaceAll(RegExp(r'[\s-]'), '');
  final sin = l.startsWith('+502') ? l.substring(4) : l;
  return RegExp(r'^\d{8}$').hasMatch(sin) ? sin : null;
}

String? validarTutor(
    {required String nombre, required String celular, required String dpi}) {
  if (nombre.trim().isEmpty) return 'El nombre del tutor es obligatorio.';
  if (nombre.trim().length > 120) {
    return 'El nombre del tutor admite máximo 120 caracteres.';
  }
  if (normalizarCelular(celular) == null) {
    return 'El celular del tutor debe tener 8 dígitos.';
  }
  if (dpi.trim().isNotEmpty && normalizarDpi(dpi) == null) {
    return 'El DPI del tutor debe tener 13 dígitos.';
  }
  return null;
}

/// Reglas del campo DPI del paciente según el rol (decisión del CTO 1, 2026-12-23).
/// - DOCTOR y ENCARGADA: editan; vacío quita el DPI (con confirmación en la pantalla).
/// - ASISTENTE: solo puede registrarlo si el paciente no tiene DPI; nunca ve ni cambia uno existente.
enum AccesoDpi { editable, soloLectura, ocultoParaIngresar }

AccesoDpi accesoDpi({required bool esGestor, required String? dpiActual}) {
  if (esGestor) return AccesoDpi.editable;
  return (dpiActual == null || dpiActual.isEmpty)
      ? AccesoDpi.ocultoParaIngresar
      : AccesoDpi.soloLectura;
}

/// Saldo del servidor (`"450.00"`, con signo) a texto: «Debe Q 450.00», «A favor Q 20.00» o «Sin saldo».
String textoSaldoApi(String? saldo) {
  final v = double.tryParse(saldo ?? '');
  if (v == null) return 'Sin dato';
  final abs = _quetzales(saldo!.replaceFirst('-', ''));
  if (v > 0) return 'Debe $abs';
  if (v < 0) return 'A favor $abs';
  return 'Sin saldo';
}

String _quetzales(String monto) {
  final partes = monto.split('.');
  final entero =
      partes[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  final dec =
      partes.length > 1 ? partes[1].padRight(2, '0').substring(0, 2) : '00';
  return 'Q $entero.$dec';
}
