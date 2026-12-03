import 'package:dio/dio.dart';

import '../config/env.dart';

/// Clientes HTTP hacia la API de DentApp: [dio] (con interceptores de sesión) y
/// [dioRefresh] (sin interceptores, solo para `/auth/refresh`).
/// La exigencia de https (OWASP A02) se valida en `main()` con `Env.validar`.
class ApiClient {
  ApiClient()
      : dio = Dio(opciones()),
        dioRefresh = Dio(opciones());

  final Dio dio;
  final Dio dioRefresh;

  void usarAdaptador(HttpClientAdapter adapter) {
    dio.httpClientAdapter = adapter;
    dioRefresh.httpClientAdapter = adapter;
  }

  void close() {
    dio.close();
    dioRefresh.close();
  }

  static BaseOptions opciones() => BaseOptions(
        baseUrl: Env.apiUrl,
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 20),
        // Una redirección podría llevar el Bearer a otro destino (OWASP A02/M5).
        followRedirects: false,
        headers: {'Accept': 'application/json'},
      );
}
