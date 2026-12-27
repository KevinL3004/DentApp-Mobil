import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_error.dart';
import '../../auth/auth_providers.dart';
import '../../auth/domain/tipo_sesion.dart';
import '../domain/modelos.dart';
import 'inactividad_portal.dart'
    show cierreInactividadPortal, transcurridoInactividad;
import 'portal_providers.dart';

/// Avisos que muestra la pantalla de acceso del paciente.
enum AvisoPortal {
  sesionTerminada,
  sesionPorInactividad,
  cerroSesion,
  cerroSesionSoloAqui,
  cuentaEliminada
}

final avisoPortalProvider = StateProvider<AvisoPortal?>((_) => null);

class PortalAuthState {
  const PortalAuthState(
      {this.autenticada = false, this.debeCambiarPassword = false});
  final bool autenticada;

  /// Contraseña temporal: la única pantalla permitida es «Cambiar contraseña» (P3).
  final bool debeCambiarPassword;
}

final portalAuthControllerProvider =
    NotifierProvider<PortalAuthController, PortalAuthState>(
        PortalAuthController.new);

/// Sesión del paciente, **separada** de la del personal: otros tokens, otro cliente HTTP, sin PIN,
/// sin ObjectBox y sin sincronización (PP-16b). Solo `SESION_INVALIDA` la cierra.
class PortalAuthController extends Notifier<PortalAuthState> {
  bool _cerrando = false;

  @override
  PortalAuthState build() {
    final s = ref.read(portalSesionManagerProvider);
    s.onSesionPerdida = _sesionPerdida;
    s.onRenovada = _renovada;
    s.onCambioPasswordRequerido = _cambioRequerido;
    return const PortalAuthState();
  }

  /// Arranque: con tokens guardados se abre el portal; cada pantalla pide sus datos en línea y,
  /// si el access venció, el interceptor renueva. Sin red solo se ve el estado «Sin conexión».
  Future<void> iniciar() async {
    final store = ref.read(portalTokenStoreProvider);
    try {
      if (await store.refreshToken() == null) return;
      // Dos sesiones guardadas (p. ej. un cierre a medias): gana la del personal, que tiene sus datos
      // y su PIN; la del paciente se borra y no vuelve a abrirse al cerrar la del personal.
      if (await ref.read(tokenStoreProvider).refreshToken() != null) {
        await descartarLocal();
        return;
      }
      // Inactividad entre arranques: sin marca (o con 30 min o más) la sesión ya venció aunque se
      // matara la app; sin marca pero con tokens también (falla cerrado).
      final marca = await store.ultimaActividad();
      final ahora = ref.read(relojProvider)();
      if (transcurridoInactividad(marca, ahora) >= cierreInactividadPortal) {
        ref.read(tipoSesionProvider.notifier).state = TipoSesion.paciente;
        await _cerrarPorInactividad();
        return;
      }
      final debe = await store.debeCambiarPassword();
      ref.read(actividadRestauradaPortalProvider.notifier).state = marca;
      ref.read(tipoSesionProvider.notifier).state = TipoSesion.paciente;
      state = PortalAuthState(autenticada: true, debeCambiarPassword: debe);
    } catch (_) {
      // Almacén ilegible: sin sesión (falla cerrado).
      try {
        await ref.read(portalSesionManagerProvider).borrarLocal();
      } catch (_) {}
    }
  }

  /// `POST /portal/auth/login`. Un error sale como [ApiFallo] para que la pantalla lo explique.
  Future<void> iniciarSesion(String identificador, String password) async {
    final api = ref.read(portalApiProvider);
    final dispositivo = await ref.read(tokenStoreProvider).dispositivoId();
    final tokens = await api.login(identificador, password, dispositivo);
    try {
      // Personal y paciente no conviven: se borran los tokens guardados del personal (también los de
      // un cierre por REFRESH_CONCURRENTE). Los datos locales de ObjectBox se conservan (UX-3).
      await ref.read(sesionManagerProvider).borrarLocal();
      await ref.read(portalSesionManagerProvider).establecer(tokens);
    } catch (_) {
      throw const ApiFallo(FalloTipo.almacenamiento);
    }
    _olvidarDatos();
    ref.read(avisoPortalProvider.notifier).state = null;
    ref.read(tipoSesionProvider.notifier).state = TipoSesion.paciente;
    state = PortalAuthState(
        autenticada: true, debeCambiarPassword: tokens.debeCambiarPassword);
  }

  /// Tras cambiar la contraseña: se renueva la sesión para tomar la bandera del servidor; si no se
  /// puede renovar, se da por cambiada (el servidor ya la aceptó y mantiene esta sesión).
  Future<void> contrasenaCambiada() async {
    var debe = false;
    try {
      debe = (await ref.read(portalSesionManagerProvider).renovar())
          .debeCambiarPassword;
    } on ApiFallo {
      // Sesión perdida: _sesionPerdida ya actuó. Otro fallo: seguimos con la bandera local.
    }
    if (!state.autenticada) return;
    try {
      await ref.read(portalTokenStoreProvider).marcarDebeCambiar(debe);
    } catch (_) {}
    state = PortalAuthState(autenticada: true, debeCambiarPassword: debe);
  }

  /// Cierra la sesión: pide al servidor revocar (un 401 renueva y reintenta una vez) y, pase lo que
  /// pase, borra tokens y todo lo que hubiera en memoria. `true` si el servidor lo confirmó.
  Future<bool> cerrarSesion(
      {bool todas = false, bool porInactividad = false}) async {
    if (porInactividad) return _cerrarPorInactividad();
    _cerrando = true;
    var servidorSabe = false;
    try {
      try {
        await ref.read(portalApiProvider).logout(todas: todas);
        servidorSabe = true;
      } on ApiFallo catch (f) {
        servidorSabe = f.tipo == FalloTipo.sesionInvalida;
      }
      try {
        await ref.read(portalSesionManagerProvider).borrarLocal();
      } catch (_) {}
    } finally {
      _olvidarDatos();
      ref.read(avisoPortalProvider.notifier).state = servidorSabe
          ? AvisoPortal.cerroSesion
          : AvisoPortal.cerroSesionSoloAqui;
      state = const PortalAuthState();
      _cerrando = false;
    }
    return servidorSabe;
  }

  /// Inactividad (30 min): primero se borra todo lo local y se vuelve al acceso (nada en pantalla
  /// esperando al servidor) y después se revoca la sesión con el access ya retirado, sin bloquear.
  Future<bool> _cerrarPorInactividad() async {
    _cerrando = true;
    String? access;
    try {
      access = await ref.read(portalTokenStoreProvider).accessToken();
    } catch (_) {}
    try {
      try {
        await ref.read(portalSesionManagerProvider).borrarLocal();
      } catch (_) {}
    } finally {
      _olvidarDatos();
      ref.read(avisoPortalProvider.notifier).state =
          AvisoPortal.sesionPorInactividad;
      state = const PortalAuthState();
      _cerrando = false;
    }
    if (access != null) {
      try {
        await ref.read(portalApiProvider).logout(bearer: access);
        return true;
      } catch (_) {}
    }
    return false;
  }

  /// `DELETE /portal/cuenta`: si el servidor la elimina, se borra todo lo local. Un error (p. ej.
  /// contraseña incorrecta) sale como [ApiFallo] y no cierra la sesión.
  Future<void> eliminarCuenta(String password) async {
    await ref.read(portalApiProvider).eliminarCuenta(password);
    _cerrando = true;
    try {
      try {
        await ref.read(portalSesionManagerProvider).borrarLocal();
      } catch (_) {}
    } finally {
      _olvidarDatos();
      ref.read(avisoPortalProvider.notifier).state =
          AvisoPortal.cuentaEliminada;
      state = const PortalAuthState();
      _cerrando = false;
    }
  }

  /// Si el personal inicia sesión en este teléfono, la sesión del paciente no se conserva.
  Future<void> descartarLocal() async {
    try {
      try {
        await ref.read(portalSesionManagerProvider).borrarLocal();
      } catch (_) {}
      _olvidarDatos();
      state = const PortalAuthState();
    } catch (_) {
      // Contenedor ya cerrado (cierre de la app o de una prueba): no hay nada más que limpiar.
    }
  }

  void _olvidarDatos() {
    ref.read(enlaceElegidoProvider.notifier).state = null;
  }

  void _sesionPerdida() {
    if (!state.autenticada || _cerrando) return;
    _olvidarDatos();
    ref.read(avisoPortalProvider.notifier).state = AvisoPortal.sesionTerminada;
    state = const PortalAuthState();
  }

  void _renovada(TokensPortal t) {
    if (!state.autenticada || _cerrando) return;
    if (t.debeCambiarPassword != state.debeCambiarPassword) {
      state = PortalAuthState(
          autenticada: true, debeCambiarPassword: t.debeCambiarPassword);
    }
  }

  void _cambioRequerido() {
    if (!state.autenticada || state.debeCambiarPassword || _cerrando) return;
    ref.read(portalTokenStoreProvider).marcarDebeCambiar(true).ignore();
    state = const PortalAuthState(autenticada: true, debeCambiarPassword: true);
  }
}
