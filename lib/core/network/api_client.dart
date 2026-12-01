import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../config/env.dart';

/// Cliente HTTP único hacia la API de DentApp.
class ApiClient {
  ApiClient() : dio = Dio(_options()) {
    // OWASP A02: una versión de producción solo habla con la API por HTTPS.
    if (kReleaseMode && !Env.apiUrl.startsWith('https://')) {
      throw StateError('API_URL debe usar https:// en producción');
    }
  }

  final Dio dio;

  static BaseOptions _options() => BaseOptions(
        baseUrl: Env.apiUrl,
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 20),
        headers: {'Accept': 'application/json'},
      );
}
