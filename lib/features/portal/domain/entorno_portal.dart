/// Versiones vigentes de los términos y del aviso de privacidad del portal, por entorno
/// (`--dart-define`); el servidor rechaza con 422 `TERMINOS_DESACTUALIZADOS` si no coinciden
/// con `PORTAL_TERMINOS_VERSION` / `PORTAL_PRIVACIDAD_VERSION` (por defecto `1`).
abstract final class EntornoPortal {
  static const terminosVersion =
      String.fromEnvironment('PORTAL_TERMINOS_VERSION', defaultValue: '1');
  static const privacidadVersion =
      String.fromEnvironment('PORTAL_PRIVACIDAD_VERSION', defaultValue: '1');
}
