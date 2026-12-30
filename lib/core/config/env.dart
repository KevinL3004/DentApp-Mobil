/// Configuración por entorno. Se define al compilar, nunca en el código:
///   flutter run --dart-define=API_URL=http://localhost:3001/api/v1
/// Enlaces legales (Play exige la política dentro de la app; el workflow de release los obliga):
///   --dart-define=PRIVACIDAD_URL=https://... --dart-define=TERMINOS_URL=https://...
abstract final class Env {
  static const apiUrl = String.fromEnvironment(
    'API_URL',
    defaultValue:
        'http://10.0.2.2:3001/api/v1', // emulador Android; en iOS pasa localhost
  );

  /// URLs públicas de la política de privacidad y los términos. Vacías por defecto: sin URL válida
  /// la interfaz muestra el enlace deshabilitado (falla cerrado), ver `urlLegalValida`.
  static const privacidadUrl = String.fromEnvironment('PRIVACIDAD_URL');
  static const terminosUrl = String.fromEnvironment('TERMINOS_URL');

  /// Web de la clínica (donde el personal restablece su contraseña). Por defecto la de producción;
  /// para pruebas locales: `--dart-define=WEB_URL=http://localhost:4200` (solo en depuración).
  static const webUrl = String.fromEnvironment('WEB_URL',
      defaultValue: 'https://dentapp.estratok11.com');

  /// `<web>/recuperar-password` si [base] es una URL válida (https; http solo en depuración).
  /// Se descarta cualquier ruta, parámetro o fragmento de [base]: nunca viaja el correo.
  static Uri? urlRecuperarPassword(
      {String base = webUrl, required bool depuracion}) {
    final u = urlLegalValida(base, depuracion: depuracion);
    if (u == null) return null;
    return Uri(
        scheme: u.scheme,
        host: u.host,
        port: u.hasPort ? u.port : null,
        path: '/recuperar-password');
  }

  /// Un enlace legal solo se abre si es una URL absoluta con host y `https`; en depuración se
  /// admite también `http` para probar contra un servidor local. Nunca otros esquemas.
  static Uri? urlLegalValida(String url, {required bool depuracion}) {
    final t = url.trim();
    if (t.isEmpty || t.length > 2048) return null;
    final uri = Uri.tryParse(t);
    if (uri == null || !uri.hasAuthority || uri.host.isEmpty) return null;
    final esquema = uri.scheme.toLowerCase();
    if (esquema == 'https' || (depuracion && esquema == 'http')) return uri;
    return null;
  }

  /// Fuera de depuración (también profile) la API debe ir por https. Falla cerrado
  /// con un mensaje claro; se llama desde `main()` antes de abrir la app.
  static void validar({String url = apiUrl, required bool depuracion}) {
    if (!depuracion && !url.startsWith('https://')) {
      throw StateError(
        'API_URL debe empezar con https:// fuera de depuración. '
        'Compila con --dart-define=API_URL=https://...',
      );
    }
  }
}
