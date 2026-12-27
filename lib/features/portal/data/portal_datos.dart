import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_error.dart';
import '../../pagos/domain/estado_cuenta.dart';
import '../domain/modelos.dart';
import 'portal_providers.dart';

/// Lecturas del portal por enlace. Todas son `autoDispose`: lo clínico y lo financiero vive solo en
/// memoria mientras la pantalla está abierta y se descarta al salir (nada en disco, PP-16b).
final citasPortalProvider = FutureProvider.autoDispose
    .family<List<CitaPortal>, String>(
        (ref, e) => ref.watch(portalApiProvider).citas(e));

final configuracionPortalProvider = FutureProvider.autoDispose
    .family<ConfiguracionPortal, String>(
        (ref, e) => ref.watch(portalApiProvider).configuracion(e));

final doctoresPortalProvider = FutureProvider.autoDispose
    .family<List<DoctorPortal>, String>(
        (ref, e) => ref.watch(portalApiProvider).doctores(e));

final perfilPortalProvider = FutureProvider.autoDispose
    .family<PerfilPortal, String>(
        (ref, e) => ref.watch(portalApiProvider).perfil(e));

final historiaPortalProvider = FutureProvider.autoDispose
    .family<HistoriaPortal, String>(
        (ref, e) => ref.watch(portalApiProvider).historia(e));

final notasPortalProvider = FutureProvider.autoDispose
    .family<PaginaNotas, String>(
        (ref, e) => ref.watch(portalApiProvider).notas(e));

final planesPortalProvider = FutureProvider.autoDispose
    .family<List<PlanPortal>, String>(
        (ref, e) => ref.watch(portalApiProvider).planes(e));

final estadoCuentaPortalProvider =
    FutureProvider.autoDispose.family<EstadoCuenta, String>((ref, e) async {
  final json = await ref.watch(portalApiProvider).estadoCuenta(e);
  try {
    return EstadoCuenta.desde(json);
  } on FormatException {
    throw const ApiFallo(FalloTipo.servidor);
  } on TypeError {
    throw const ApiFallo(FalloTipo.servidor);
  }
});
