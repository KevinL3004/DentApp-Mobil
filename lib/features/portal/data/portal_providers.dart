import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_error.dart';
import '../../../core/time/zona.dart';
import '../../auth/auth_providers.dart';
import '../domain/modelos.dart';
import 'notificaciones_portal.dart';
import 'portal_auth_controller.dart';
import 'portal_api.dart';
import 'portal_interceptor.dart';
import 'portal_sesion_manager.dart';
import 'portal_token_store.dart';

/// Última actividad leída del almacén al arrancar con sesión vigente: el control de inactividad
/// parte de ella en vez de «ahora» (si no, matar y reabrir la app reiniciaría los 30 min).
final actividadRestauradaPortalProvider = StateProvider<DateTime?>((_) => null);

final portalTokenStoreProvider =
    Provider((ref) => PortalTokenStore(ref.watch(almacenSeguroProvider)));

/// Dos clientes dio propios del portal (con y sin interceptor), distintos de los del personal.
final _clientesPortalProvider = Provider<({Dio dio, Dio refresh})>((ref) {
  final dio = Dio(ApiClient.opciones());
  final refresh = Dio(ApiClient.opciones());
  final adapter = ref.watch(httpAdapterProvider);
  if (adapter != null) {
    dio.httpClientAdapter = adapter;
    refresh.httpClientAdapter = adapter;
  }
  ref.onDispose(() {
    dio.close();
    refresh.close();
  });
  return (dio: dio, refresh: refresh);
});

final portalSesionManagerProvider = Provider((ref) => PortalSesionManager(
      store: ref.watch(portalTokenStoreProvider),
      dioSinInterceptores: ref.watch(_clientesPortalProvider).refresh,
    ));

/// Cliente dio con el Bearer del paciente y refresh single-flight (solo ante `SESION_INVALIDA`).
final portalDioProvider = Provider<Dio>((ref) {
  final dio = ref.watch(_clientesPortalProvider).dio;
  dio.interceptors.add(PortalInterceptor(
    dio: dio,
    store: ref.watch(portalTokenStoreProvider),
    sesiones: ref.watch(portalSesionManagerProvider),
  ));
  return dio;
});

final portalApiProvider =
    Provider((ref) => PortalApi(ref.watch(portalDioProvider)));

/// Servicio aislado de avisos (B5); las pruebas lo sustituyen.
final notificacionesPortalProvider = Provider<NotificacionesPortal>(
    (ref) => NotificacionesPortalHttp(ref.watch(portalDioProvider)));

/// Hora de la clínica (Guatemala): la del teléfono no decide qué día es.
final zonaPortalProvider = Provider<Zona>((_) => Zona.de(Zona.guatemala));

/// Clínica y paciente elegidos en el selector (P4). Solo en memoria; se borra al cerrar sesión.
final enlaceElegidoProvider = StateProvider<String?>((_) => null);

/// `GET /portal/cuenta`: enlaces y solicitudes. Se descarta al cerrar sesión.
final cuentaPortalProvider = FutureProvider<CuentaPortal>((ref) {
  // Al abrir o cerrar sesión se descarta lo cargado (nunca se mezcla con otra persona) y, sin
  // sesión, ni se llama al servidor.
  final conSesion =
      ref.watch(portalAuthControllerProvider.select((s) => s.autenticada));
  if (!conSesion) throw const ApiFallo(FalloTipo.sesionInvalida);
  return ref.watch(portalApiProvider).cuenta();
});

/// Enlace con el que se trabaja: el elegido si sigue vigente; si solo hay uno, ese.
final enlaceActivoProvider = Provider<EnlacePortal?>((ref) {
  final cuenta = ref.watch(cuentaPortalProvider).valueOrNull;
  if (cuenta == null) return null;
  final vigentes = cuenta.vigentes;
  final elegido = ref.watch(enlaceElegidoProvider);
  if (elegido != null) {
    for (final e in vigentes) {
      if (e.enlaceId == elegido) return e;
    }
  }
  return vigentes.length == 1 ? vigentes.first : null;
});
