import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_error.dart';
import '../../auth/auth_controller.dart';
import '../../auth/auth_providers.dart';
import '../domain/resumen_inicio.dart';
import 'inicio_api.dart';

final inicioApiProvider =
    Provider<InicioApi>((ref) => InicioApi(ref.watch(dioProvider)));

/// Estado del inicio. Solo memoria: nunca se escribe en disco ni en ObjectBox.
class EstadoInicio {
  const EstadoInicio({this.resumen, this.cargando = false, this.error});
  final ResumenInicio? resumen;
  final bool cargando;
  final ApiFallo? error;

  EstadoInicio copiar(
          {bool? cargando,
          ApiFallo? error,
          bool borrarError = false,
          ResumenInicio? resumen}) =>
      EstadoInicio(
        resumen: resumen ?? this.resumen,
        cargando: cargando ?? this.cargando,
        error: borrarError ? null : (error ?? this.error),
      );
}

/// Resumen de inicio del personal.
///
/// - Cada carga lleva un **contador de generación**: una respuesta fuera de orden (o tras un cierre de
///   sesión o un cambio de usuario) se descarta y nunca repuebla el estado.
/// - Depende de la identidad de la sesión: al cerrar sesión o entrar otra persona se reconstruye vacía.
/// - `autoDispose`: vive solo mientras la pantalla la mira.
class InicioController extends AutoDisposeNotifier<EstadoInicio> {
  int _generacion = 0;

  @override
  EstadoInicio build() {
    ref.watch(authControllerProvider.select((a) => a.usuario?.id));
    _generacion++; // invalida cualquier carga en vuelo de la identidad anterior
    ref.onDispose(() => _generacion++);
    return const EstadoInicio();
  }

  Future<void> cargar() async {
    final mia = ++_generacion;
    state = state.copiar(cargando: true, borrarError: true);
    try {
      final r = await ref.read(inicioApiProvider).resumen();
      if (mia != _generacion) return;
      state = EstadoInicio(resumen: r);
    } catch (e) {
      if (mia != _generacion) return;
      state = state.copiar(cargando: false, error: ApiFallo.desde(e));
    }
  }
}

final inicioControllerProvider =
    NotifierProvider.autoDispose<InicioController, EstadoInicio>(
        InicioController.new);
