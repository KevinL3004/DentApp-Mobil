import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/datos_locales.dart';
import '../../core/db/local_db.dart';
import '../../core/network/api_client.dart';
import '../../core/network/auth_interceptor.dart';
import '../../core/storage/secure_storage.dart';
import 'data/auth_repository.dart';
import 'data/sesion_manager.dart';
import 'data/token_store.dart';

final almacenSeguroProvider = Provider<AlmacenSeguro>((_) => const SecureStorage());

/// Solo para pruebas: adaptador HTTP simulado para los dos clientes dio.
final httpAdapterProvider = Provider<HttpClientAdapter?>((_) => null);

/// Se sobrescribe en `main.dart` con la base ya abierta.
final localDbProvider = Provider<LocalDb>((_) => throw UnimplementedError('localDbProvider'));

final datosLocalesProvider =
    Provider<DatosLocales>((ref) => DatosLocalesObjectBox(ref.watch(localDbProvider)));

final sincronizacionProvider = Provider<Sincronizacion>((_) => const SincronizacionSinPendientes());

final tokenStoreProvider = Provider((ref) => TokenStore(ref.watch(almacenSeguroProvider)));

Dio _nuevoDio(HttpClientAdapter? adapter) {
  final dio = ApiClient().dio;
  if (adapter != null) dio.httpClientAdapter = adapter;
  return dio;
}

final sesionManagerProvider = Provider((ref) {
  final adapter = ref.watch(httpAdapterProvider);
  return SesionManager(
    store: ref.watch(tokenStoreProvider),
    dioSinInterceptores: _nuevoDio(adapter),
  );
});

/// Cliente dio con Bearer y refresh single-flight.
final dioProvider = Provider<Dio>((ref) {
  final dio = _nuevoDio(ref.watch(httpAdapterProvider));
  dio.interceptors.add(AuthInterceptor(
    dio: dio,
    store: ref.watch(tokenStoreProvider),
    sesiones: ref.watch(sesionManagerProvider),
  ));
  return dio;
});

final authRepositoryProvider = Provider((ref) => AuthRepository(
      dio: ref.watch(dioProvider),
      store: ref.watch(tokenStoreProvider),
      sesiones: ref.watch(sesionManagerProvider),
    ));
