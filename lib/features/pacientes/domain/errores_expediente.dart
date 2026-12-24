import '../../../core/network/api_error.dart';

/// Textos de error del expediente (spec UI §0). Nunca incluyen datos del paciente ni texto clínico.
String textoSinConexion(String queVer) =>
    'Necesitas conexión para ver $queVer.';

const textoNoGuardadoSinRed =
    'No se pudo guardar. Tus datos siguen aquí; reintenta cuando haya conexión.';

bool esSinRed(ApiFallo f) => f.tipo == FalloTipo.sinRed;

bool esVersionDesactualizada(ApiFallo f) =>
    f.statusCode == 409 && f.codigo == 'VERSION_DESACTUALIZADA';

/// Versión vigente en el servidor que acompaña a un 409 (`detalle.actual.version`), si viene.
int? versionActualDe(ApiFallo f) {
  final a = f.detalle?['actual'];
  if (a is Map && a['version'] is int) return a['version'] as int;
  return null;
}

const textoVersion =
    'Otra persona modificó esto mientras lo editabas. Recarga para ver los cambios; tu texto se conserva abajo.';

/// Mensaje para un fallo al **leer**. `queVer`: «la historia», «las notas», «el perfil»…
String mensajeLectura(ApiFallo f, String queVer) {
  if (esSinRed(f)) return textoSinConexion(queVer);
  return _comun(f) ?? 'No se pudo cargar. Intenta de nuevo.';
}

/// Mensaje para un fallo al **escribir** (guardar, compartir…). [especificos]: código del servidor → texto.
String mensajeEscritura(ApiFallo f,
    [Map<String, String> especificos = const {}]) {
  if (esSinRed(f)) return textoNoGuardadoSinRed;
  if (esVersionDesactualizada(f)) return textoVersion;
  final c = f.codigo;
  if (c != null && especificos.containsKey(c)) return especificos[c]!;
  if (f.statusCode == 422 && c == 'FORMULARIO_INVALIDO') {
    return 'Revisa los campos marcados.';
  }
  if (f.statusCode == 422) return 'Revisa los campos marcados.';
  return _comun(f) ??
      'No se pudo guardar. Tus datos siguen aquí; intenta de nuevo.';
}

String? _comun(ApiFallo f) {
  if (f.tipo == FalloTipo.accesoDenegado || f.statusCode == 403) {
    return 'Tu rol no permite esta acción.';
  }
  if (f.tipo == FalloTipo.noEncontrado || f.statusCode == 404) {
    return 'No encontramos este paciente. Puede que ya no esté disponible.';
  }
  if (f.tipo == FalloTipo.demasiadosIntentos) {
    return 'Demasiados intentos. Espera un momento.';
  }
  if (f.codigo == 'ARCHIVO_NO_DISPONIBLE') {
    return 'La imagen no está disponible por ahora.';
  }
  return null;
}
