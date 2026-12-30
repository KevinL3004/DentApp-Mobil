import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_controller.dart';
import 'auth_providers.dart';
import 'domain/modelos.dart';

/// Estado del ingreso en dos pasos. Vive solo en memoria: el `mfaToken`, los
/// códigos de recuperación y los tokens pendientes nunca se guardan en disco.
class MfaFlowState {
  const MfaFlowState({
    this.correo = '',
    this.mfaToken,
    this.paso,
    this.activacion,
  });

  final String correo;
  final String? mfaToken;
  final PasoMfa? paso;

  /// Tokens + códigos tras activar el MFA; se confirman con "Los guardé".
  final ActivacionMfa? activacion;

  bool get puedeConfigurar =>
      mfaToken != null && paso == PasoMfa.configurar && activacion == null;
  bool get puedeVerificar => mfaToken != null && paso == PasoMfa.verificar;
  bool get puedeVerCodigos => activacion != null;
}

final mfaFlowProvider = NotifierProvider<MfaFlow, MfaFlowState>(MfaFlow.new);

class MfaFlow extends Notifier<MfaFlowState> {
  @override
  MfaFlowState build() => const MfaFlowState();

  /// Paso 1. Lanza [ApiFallo] si falla.
  Future<void> iniciarSesion(String correo, String password) async {
    final r = await ref.read(authRepositoryProvider).login(correo, password);
    final correoN = correo.trim().toLowerCase();
    final sesion = r.sesion;
    if (sesion != null) {
      // Dispositivo de confianza: entra directo, sin MFA (el router lleva a /inicio).
      await ref.read(authControllerProvider.notifier).establecerSesion(sesion);
      state = MfaFlowState(correo: correoN);
      return;
    }
    state = MfaFlowState(correo: correoN, mfaToken: r.mfaToken, paso: r.paso);
  }

  /// Pide la clave del MFA. No se guarda en el estado: vive en la pantalla.
  Future<ConfiguracionMfa> cargarConfiguracion() =>
      ref.read(authRepositoryProvider).configurarMfa(state.mfaToken!);

  Future<void> activar(String codigo) async {
    final a = await ref
        .read(authRepositoryProvider)
        .activarMfa(state.mfaToken!, codigo);
    state = MfaFlowState(correo: state.correo, activacion: a);
  }

  /// "Los guardé": recién aquí se guarda la sesión y se sale de las pantallas MFA.
  Future<void> confirmarCodigos() async {
    final a = state.activacion;
    if (a == null) return;
    await ref.read(authControllerProvider.notifier).establecerSesion(a.sesion);
    await ref
        .read(authRepositoryProvider)
        .recordarDispositivo(state.correo, a.sesion.dispositivoConfianza);
    state = const MfaFlowState();
  }

  Future<void> verificar({String? codigo, String? codigoRecuperacion}) async {
    final sesion = await ref.read(authRepositoryProvider).verificarMfa(
          state.mfaToken!,
          codigo: codigo,
          codigoRecuperacion: codigoRecuperacion,
        );
    await ref.read(authControllerProvider.notifier).establecerSesion(sesion);
    await ref
        .read(authRepositoryProvider)
        .recordarDispositivo(state.correo, sesion.dispositivoConfianza);
    state = const MfaFlowState();
  }

  /// Vuelve a login conservando el correo y, si se pide, con un aviso.
  void volverALogin([AvisoLogin? aviso]) {
    state = MfaFlowState(correo: state.correo);
    if (aviso != null) ref.read(avisoLoginProvider.notifier).state = aviso;
  }
}
