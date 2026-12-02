import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_error.dart';
import 'auth_providers.dart';
import 'domain/modelos.dart';

enum EstadoSesion { iniciando, sinSesion, autenticada }

/// Avisos informativos que muestra la pantalla de login (spec UI §4.1).
enum AvisoLogin {
  sesionExpirada,
  cerroSesion,
  cerroSesionSoloAqui, // UX-4: sin red, la sesión puede seguir abierta en el servidor
  pasoDemasiadoTiempo,
  noPudimosVerificar,
  datosAnterioresBorrados, // UX-3: entró otra persona
}

class AuthState {
  const AuthState({required this.estado, this.usuario, this.sinConexion = false});

  final EstadoSesion estado;
  final Usuario? usuario;

  /// Sesión guardada que no se pudo renovar por falta de red (UX-2).
  final bool sinConexion;

  bool get autenticada => estado == EstadoSesion.autenticada;
  bool get debeCambiarPassword => usuario?.debeCambiarPassword ?? false;
}

final avisoLoginProvider = StateProvider<AvisoLogin?>((_) => null);

final authControllerProvider = NotifierProvider<AuthController, AuthState>(AuthController.new);

class AuthController extends Notifier<AuthState> {
  @override
  AuthState build() {
    ref.read(sesionManagerProvider).onSesionPerdida = _sesionPerdida;
    return const AuthState(estado: EstadoSesion.iniciando);
  }

  /// Arranque (UX-2): con sesión guardada se abre ya la agenda local y la
  /// renovación va en segundo plano. Solo `SESION_INVALIDA` lleva a login.
  Future<void> iniciar() async {
    final store = ref.read(tokenStoreProvider);
    final usuario = await store.usuario();
    final refresh = await store.refreshToken();
    if (usuario == null || refresh == null) {
      state = const AuthState(estado: EstadoSesion.sinSesion);
      return;
    }
    state = AuthState(estado: EstadoSesion.autenticada, usuario: usuario);
    await renovarEnSegundoPlano();
  }

  Future<void> renovarEnSegundoPlano() async {
    try {
      final sesion = await ref.read(sesionManagerProvider).renovar();
      state = AuthState(estado: EstadoSesion.autenticada, usuario: sesion.usuario);
    } on ApiFallo catch (f) {
      if (f.tipo == FalloTipo.sesionInvalida) return; // ya la atendió _sesionPerdida
      state = AuthState(
        estado: EstadoSesion.autenticada,
        usuario: state.usuario,
        sinConexion: true,
      );
    }
  }

  /// UX-3: expirada o revocada borra los tokens, NO los datos locales.
  void _sesionPerdida() {
    ref.read(avisoLoginProvider.notifier).state = AvisoLogin.sesionExpirada;
    state = const AuthState(estado: EstadoSesion.sinSesion);
  }

  /// Guarda la sesión tras MFA. Si entra otra persona distinta, se borran los
  /// datos locales de la anterior (UX-3) y se deja un aviso.
  Future<void> establecerSesion(SesionIniciada s) async {
    final store = ref.read(tokenStoreProvider);
    final dueno = await store.duenoDatos();
    if (dueno != null && dueno != s.usuario.id) {
      await ref.read(datosLocalesProvider).borrarTodo();
      ref.read(avisoLoginProvider.notifier).state = AvisoLogin.datosAnterioresBorrados;
    }
    await store.marcarDuenoDatos(s.usuario.id);
    await ref.read(authRepositoryProvider).guardarSesion(s);
    state = AuthState(estado: EstadoSesion.autenticada, usuario: s.usuario);
  }

  /// Tras cambiar la contraseña temporal.
  Future<void> contrasenaCambiada() async {
    final u = state.usuario;
    if (u == null) return;
    final nuevo = u.copiarSinCambioPendiente();
    await ref.read(tokenStoreProvider).guardarUsuario(nuevo);
    state = AuthState(estado: EstadoSesion.autenticada, usuario: nuevo);
  }

  /// Cierre voluntario (P9/UX-4). Borra tokens y datos locales aunque el servidor
  /// no responda. Devuelve `true` si el servidor no pudo enterarse por falta de red.
  Future<bool> cerrarSesion({bool todas = false}) async {
    var sinRed = false;
    try {
      await ref.read(authRepositoryProvider).logout(todas: todas);
    } on ApiFallo catch (f) {
      sinRed = f.tipo == FalloTipo.sinRed;
    }
    final store = ref.read(tokenStoreProvider);
    try {
      await ref.read(datosLocalesProvider).borrarTodo();
      await store.marcarDuenoDatos(null);
    } finally {
      await store.borrarSesion();
    }
    ref.read(avisoLoginProvider.notifier).state =
        sinRed ? AvisoLogin.cerroSesionSoloAqui : AvisoLogin.cerroSesion;
    state = const AuthState(estado: EstadoSesion.sinSesion);
    return sinRed;
  }
}
