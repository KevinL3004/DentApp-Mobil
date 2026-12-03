/// Configuración por entorno. Se define al compilar, nunca en el código:
///   flutter run --dart-define=API_URL=http://localhost:3001/api/v1
abstract final class Env {
  static const apiUrl = String.fromEnvironment(
    'API_URL',
    defaultValue: 'http://10.0.2.2:3001/api/v1', // emulador Android; en iOS pasa localhost
  );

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
