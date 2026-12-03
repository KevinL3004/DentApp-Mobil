import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../config/env.dart';

/// Clientes HTTP hacia la API de DentApp: [dio] (con interceptores de sesión) y
/// [dioRefresh] (sin interceptores, solo para `/auth/refresh`).
class ApiClient {
  ApiClient()
      : dio = Dio(opciones()),
        dioRefresh = Dio(opciones()) {
    // OWASP A02: fuera de depuración (también en profile) solo se habla con la API por HTTPS.
    if (!kDebugMode && !Env.apiUrl.startsWith('https://')) {
      throw StateError('API_URL debe usar https:// fuera de depuración');
    }
  }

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
