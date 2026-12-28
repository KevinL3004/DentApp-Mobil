import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_error.dart';
import '../../auth/auth_controller.dart';
import '../../auth/auth_providers.dart';
import '../domain/modelos_portal_admin.dart';
import 'portal_admin_api.dart';

final portalAdminApiProvider = Provider<PortalAdminApi>((ref) => PortalAdminApi(
    ref.watch(dioProvider),
    dispositivoId: () => ref.read(tokenStoreProvider).dispositivoId()));

/// Estado de la bandeja del portal. Solo memoria: nunca se escribe en disco.
class EstadoBandeja {
  const EstadoBandeja(
      {this.avisos, this.comprobantes, this.cargando = false, this.error});
  final AvisosPortal? avisos;
  final List<ComprobantePendiente>? comprobantes;
  final bool cargando;
  final ApiFallo? error;

  bool get hayDatos => avisos != null || comprobantes != null;

  /// Pendientes que atender (insignia de la agenda): solicitudes de cuenta, comprobantes y citas sin pagar.
  int get pendientes =>
      (avisos?.solicitudes.length ?? 0) +
      (comprobantes?.length ?? 0) +
      (avisos?.citasSinPago.length ?? 0);

  EstadoBandeja copiar(
          {bool? cargando,
          ApiFallo? error,
          bool borrarError = false,
          AvisosPortal? avisos,
          List<ComprobantePendiente>? comprobantes}) =>
      EstadoBandeja(
        avisos: avisos ?? this.avisos,
        comprobantes: comprobantes ?? this.comprobantes,
        cargando: cargando ?? this.cargando,
        error: borrarError ? null : (error ?? this.error),
      );
}

/// Bandeja del portal para el personal (avisos + comprobantes por validar).
///
/// - Cada carga lleva un **contador de generación**: una respuesta que llega fuera de orden (o tras
///   un cierre de sesión o un cambio de usuario) se descarta y nunca repuebla el estado.
/// - Depende de la identidad de la sesión: al cerrar sesión o entrar otra persona se reconstruye vacía,
///   así nada de pacientes persiste tras el logout.
/// - `autoDispose`: vive solo mientras la agenda o la bandeja la miran.
class BandejaPortal extends AutoDisposeNotifier<EstadoBandeja> {
  int _generacion = 0;

  @override
  EstadoBandeja build() {
    ref.watch(authControllerProvider.select((a) => a.usuario?.id));
    _generacion++; // invalida cualquier carga que siga en vuelo de la identidad anterior
    ref.onDispose(() => _generacion++);
    return const EstadoBandeja();
  }

  Future<void> cargar() async {
    final mia = ++_generacion;
    state = state.copiar(cargando: true, borrarError: true);
    try {
      final api = ref.read(portalAdminApiProvider);
      final r = await Future.wait<Object>([api.avisos(), api.comprobantes()]);
      if (mia != _generacion) return;
      state = EstadoBandeja(
          avisos: r[0] as AvisosPortal,
          comprobantes: r[1] as List<ComprobantePendiente>);
    } catch (e) {
      if (mia != _generacion) return;
      state = state.copiar(cargando: false, error: ApiFallo.desde(e));
    }
  }
}

final bandejaPortalProvider =
    NotifierProvider.autoDispose<BandejaPortal, EstadoBandeja>(
        BandejaPortal.new);
