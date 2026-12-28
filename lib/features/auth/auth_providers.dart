import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/datos_locales.dart';
import '../../core/db/local_db.dart';
import '../../core/network/api_client.dart';
import '../../core/network/auth_interceptor.dart';
import '../../core/storage/secure_storage.dart';
import '../agenda/data/agenda_providers.dart';
import 'data/auth_repository.dart';
import 'data/sesion_manager.dart';
import 'data/token_store.dart';

final almacenSeguroProvider =
    Provider<AlmacenSeguro>((_) => const SecureStorage());

/// Solo para pruebas: adaptador HTTP simulado para los dos clientes dio.
final httpAdapterProvider = Provider<HttpClientAdapter?>((_) => null);

/// Se sobrescribe en `main.dart` con la base ya abierta.
final localDbProvider =
    Provider<LocalDb>((_) => throw UnimplementedError('localDbProvider'));

final datosLocalesProvider = Provider<DatosLocales>((ref) {
  final sync = ref.watch(syncServiceProvider);
  return DatosLocalesObjectBox(ref.watch(localDbProvider),
      antesDeBorrar: sync.detener, despuesDeBorrar: sync.reanudar);
});

/// La sincronización real de la agenda (las pruebas de auth la sustituyen por un doble).
final sincronizacionProvider =
    Provider<Sincronizacion>((ref) => ref.watch(syncServiceProvider));

/// Reloj inyectable (pruebas del tope sin red).
final relojProvider = Provider<DateTime Function()>((_) => DateTime.now);

final tokenStoreProvider = Provider(
  (ref) => TokenStore(ref.watch(almacenSeguroProvider),
      ahora: ref.watch(relojProvider)),
);

/// Un solo [ApiClient] por contenedor; se cierra al desechar el contenedor.
final apiClientProvider = Provider<ApiClient>((ref) {
  final cliente = ApiClient();
  final adapter = ref.watch(httpAdapterProvider);
  if (adapter != null) cliente.usarAdaptador(adapter);
  ref.onDispose(cliente.close);
  return cliente;
});

final sesionManagerProvider = Provider((ref) => SesionManager(
      store: ref.watch(tokenStoreProvider),
      dioSinInterceptores: ref.watch(apiClientProvider).dioRefresh,
    ));

/// Cliente dio con Bearer y refresh single-flight.
final dioProvider = Provider<Dio>((ref) {
  final dio = ref.watch(apiClientProvider).dio;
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
