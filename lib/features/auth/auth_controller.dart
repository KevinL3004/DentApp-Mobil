import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_error.dart';
import 'auth_providers.dart';
import 'domain/modelos.dart';

enum EstadoSesion { iniciando, sinSesion, autenticada }

/// Avisos informativos que muestra la pantalla de login (spec UI §4.1).
enum AvisoLogin {
  sesionExpirada,
  cerroSesion,
  cerroSesionSoloAqui, // UX-4: el servidor no confirmó el cierre; puede seguir abierta allí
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
  bool _cerrando = false;

  @override
  AuthState build() {
    final sesiones = ref.read(sesionManagerProvider);
    sesiones.onSesionPerdida = _sesionPerdida;
    sesiones.onRenovada = _renovada;
    return const AuthState(estado: EstadoSesion.iniciando);
  }

  /// Arranque (UX-2): con sesión guardada se abre ya la agenda local y la
  /// renovación va en segundo plano. Solo `SESION_INVALIDA` lleva a login.
  /// Si el almacén seguro falla, se descarta lo ilegible y se va a login
  /// (nunca se queda en /cargando).
  Future<void> iniciar() async {
    final store = ref.read(tokenStoreProvider);
    Usuario? usuario;
    String? refresh;
    try {
      usuario = await store.usuario();
      refresh = await store.refreshToken();
    } catch (_) {
      try {
        await ref.read(sesionManagerProvider).borrarLocal();
      } catch (_) {}
      state = const AuthState(estado: EstadoSesion.sinSesion);
      return;
    }
    if (usuario == null || refresh == null) {
      state = const AuthState(estado: EstadoSesion.sinSesion);
      return;
    }
    state = AuthState(estado: EstadoSesion.autenticada, usuario: usuario);
    await renovarEnSegundoPlano();
  }

  /// Intenta renovar sin bloquear la UI (arranque y vuelta a primer plano).
  Future<void> renovarEnSegundoPlano() async {
    if (!state.autenticada || _cerrando) return;
    try {
      await ref.read(sesionManagerProvider).renovar(); // _renovada actualiza el estado
    } on ApiFallo catch (f) {
      if (f.tipo == FalloTipo.sesionInvalida) return; // ya la atendió _sesionPerdida
      // Solo la falta de red o un fallo del servidor son "sin conexión"; un fallo al
      // guardar la rotación (almacenamiento) no lo es y no se presenta como tal.
      final sinRed = f.tipo == FalloTipo.sinRed || f.tipo == FalloTipo.servidor;
      if (sinRed && state.autenticada) {
        state = AuthState(estado: EstadoSesion.autenticada, usuario: state.usuario, sinConexion: true);
      }
    }
  }

  void _renovada(SesionIniciada s) {
    if (!state.autenticada || _cerrando) return;
    state = AuthState(estado: EstadoSesion.autenticada, usuario: s.usuario);
  }

  /// UX-3: expirada o revocada borra los tokens, NO los datos locales.
  void _sesionPerdida() {
    if (!state.autenticada || _cerrando) return;
    ref.read(avisoLoginProvider.notifier).state = AvisoLogin.sesionExpirada;
    state = const AuthState(estado: EstadoSesion.sinSesion);
  }

  /// Guarda la sesión tras MFA. Primero los tokens; después, si entra otra persona
  /// (o no se sabe de quién son los datos locales), se borran los datos (UX-3, falla cerrado).
  /// Cualquier error sale como [ApiFallo] genérico para que la pantalla libere el botón.
  Future<void> establecerSesion(SesionIniciada s) async {
    final store = ref.read(tokenStoreProvider);
    final datos = ref.read(datosLocalesProvider);
    try {
      final dueno = await store.duenoDatos();
      await ref.read(authRepositoryProvider).guardarSesion(s);
      try {
        final otraPersona = dueno != null && dueno != s.usuario.id;
        if (otraPersona || (dueno == null && await datos.hayDatos())) {
          await datos.borrarTodo();
          ref.read(avisoLoginProvider.notifier).state = AvisoLogin.datosAnterioresBorrados;
        }
        await store.marcarDuenoDatos(s.usuario.id);
      } catch (_) {
        // No se puede garantizar el aislamiento de datos: no se deja la sesión abierta.
        await ref.read(sesionManagerProvider).borrarLocal();
        rethrow;
      }
      state = AuthState(estado: EstadoSesion.autenticada, usuario: s.usuario);
    } catch (_) {
      throw const ApiFallo(FalloTipo.desconocido);
    }
  }

  /// Tras cambiar la contraseña temporal. El estado se actualiza siempre; si no se
  /// puede persistir, el refresh del próximo arranque lo corrige.
  Future<void> contrasenaCambiada() async {
    final u = state.usuario;
    if (u == null) return;
    final nuevo = u.copiarSinCambioPendiente();
    state = AuthState(estado: EstadoSesion.autenticada, usuario: nuevo, sinConexion: state.sinConexion);
    try {
      await ref.read(tokenStoreProvider).guardarUsuario(nuevo);
    } catch (_) {}
  }

  /// Cierre voluntario (P9/UX-4). Pide al servidor revocar (un 401 por access vencido
  /// renueva y reintenta una vez) y, pase lo que pase, borra tokens y datos locales.
  /// Devuelve `true` si el servidor confirmó el cierre (o ya no reconocía la sesión);
  /// `false` si solo se cerró en este teléfono (sin red, 5xx, timeout).
  Future<bool> cerrarSesion({bool todas = false}) async {
    _cerrando = true;
    var servidorSabe = false;
    try {
      try {
        await ref.read(authRepositoryProvider).logout(todas: todas);
        servidorSabe = true;
      } on ApiFallo catch (f) {
        // SESION_INVALIDA tras renovar: el servidor ya no tiene esa sesión.
        servidorSabe = f.tipo == FalloTipo.sesionInvalida;
      }
      try {
        // Invalida cualquier refresh en curso: su resultado se descarta.
        await ref.read(sesionManagerProvider).borrarLocal();
      } finally {
        try {
          await ref.read(datosLocalesProvider).borrarTodo();
          await ref.read(tokenStoreProvider).marcarDuenoDatos(null);
        } catch (_) {}
      }
    } finally {
      ref.read(avisoLoginProvider.notifier).state =
          servidorSabe ? AvisoLogin.cerroSesion : AvisoLogin.cerroSesionSoloAqui;
      state = const AuthState(estado: EstadoSesion.sinSesion);
      _cerrando = false;
    }
    return servidorSabe;
  }
}
