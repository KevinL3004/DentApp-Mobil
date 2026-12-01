/// Configuración por entorno. Se define al compilar, nunca en el código:
///   flutter run --dart-define=API_URL=http://localhost:3000/api/v1
abstract final class Env {
  static const apiUrl = String.fromEnvironment(
    'API_URL',
    defaultValue: 'http://localhost:3000/api/v1',
  );
}
