import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_error.dart';
import '../agenda/data/agenda_datos.dart';
import '../agenda/data/agenda_providers.dart';
import '../bloqueo/bloqueo_controller.dart';
import '../bloqueo/bloqueo_providers.dart';
import '../portal/data/portal_auth_controller.dart';
import 'auth_providers.dart';
import 'domain/modelos.dart';
import 'domain/tipo_sesion.dart';
import 'domain/tope_sin_red.dart';

enum EstadoSesion { iniciando, sinSesion, autenticada }

/// Avisos informativos que muestra la pantalla de login (spec UI §4.1).
enum AvisoLogin {
  sesionExpirada,
  cerroSesion,
  cerroSesionSoloAqui, // UX-4: el servidor no confirmó el cierre; puede seguir abierta allí
  pasoDemasiadoTiempo,
  noPudimosVerificar,
  datosAnterioresBorrados, // UX-3: entró otra persona
  sinRedVencido, // pasó el tope de días sin red (maxDiasSinRed)
  sesionNoRestaurada, // tope vencido y la renovación falló por otra causa
  pinAgotado, // 10 fallos con el PIN: login completo, los datos se conservan
  cuentaDesactivadaSinBorrar, // baja de la cuenta pero el borrado quedó a medias: se termina al abrir
  cuentaDesactivada, // baja de la cuenta: se borraron los datos del teléfono (H-10)
}

class AuthState {
  const AuthState({
    required this.estado,
    this.usuario,
    this.sinConexion = false,
    this.comprobandoConexion = false,
  });

  final EstadoSesion estado;
  final Usuario? usuario;

  /// Sesión guardada que no se pudo renovar por falta de red (UX-2).
  final bool sinConexion;

  /// Arranque con el tope vencido: se intenta renovar antes de abrir la agenda.
  final bool comprobandoConexion;

  bool get autenticada => estado == EstadoSesion.autenticada;
  bool get debeCambiarPassword => usuario?.debeCambiarPassword ?? false;
}

final avisoLoginProvider = StateProvider<AvisoLogin?>((_) => null);

final authControllerProvider =
    NotifierProvider<AuthController, AuthState>(AuthController.new);

class AuthController extends Notifier<AuthState> {
  bool _cerrando = false;

  /// Tras borrar los datos locales las pantallas no pueden conservar lo anterior (O1).
  void _olvidarDatosEnMemoria() {
    ref.invalidate(datosAgendaProvider);
    ref.invalidate(indiceBusquedaProvider);
  }

  /// Personal y paciente no conviven en el teléfono: siempre que el personal queda autenticado se
  /// borra la sesión guardada del paciente (por los tokens, no por el estado en memoria).
  /// Nunca lanza: `descartarLocal` atrapa sus propios errores.
  Future<void> _descartarPaciente() async {
    ref.read(tipoSesionProvider.notifier).state = TipoSesion.personal;
    await ref.read(portalAuthControllerProvider.notifier).descartarLocal();
  }

  @override
  AuthState build() {
    final sesiones = ref.read(sesionManagerProvider);
    sesiones.onSesionPerdida = _sesionPerdida;
    sesiones.onRenovada = _renovada;
    sesiones.onCuentaDesactivada = _cuentaDesactivada;
    return const AuthState(estado: EstadoSesion.iniciando);
  }

  /// Arranque (UX-2 con tope de [maxDiasSinRed] días): con sesión guardada y última
  /// renovación dentro del tope se abre ya la agenda local y se renueva en segundo
  /// plano. Si el tope ya pasó (o la fecha falta), no se abre la agenda hasta renovar:
  /// sin red se va a login con aviso. Solo `SESION_INVALIDA` o el tope llevan a login;
  /// los datos locales nunca se borran por esto (UX-3). Si el almacén seguro falla,
  /// se descarta lo ilegible y se va a login (nunca se queda en /cargando).
  Future<void> iniciar() async {
    final store = ref.read(tokenStoreProvider);
    final ahora = ref.read(relojProvider)();
    Usuario? usuario;
    String? refresh;
    var vencido = true;
    try {
      usuario = await store.usuario();
      refresh = await store.refreshToken();
      vencido = topeVencido(
        ultimaRenovacion: await store.ultimaRenovacion(),
        ultimoRelojVisto: await store.ultimoRelojVisto(),
        ahora: ahora,
      );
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
    await _registrarReloj(ahora);
    if (!vencido) {
      await _descartarPaciente();
      state = AuthState(estado: EstadoSesion.autenticada, usuario: usuario);
      await renovarEnSegundoPlano();
      return;
    }
    // Tope vencido: la agenda local no se abre sin una renovación exitosa.
    state = const AuthState(
        estado: EstadoSesion.iniciando, comprobandoConexion: true);
    try {
      await ref
          .read(sesionManagerProvider)
          .renovar(); // _renovada abre la sesión
    } on ApiFallo catch (f) {
      if (f.tipo == FalloTipo.sesionInvalida) {
        return; // ya la atendió _sesionPerdida
      }
      await _cerrarPorTope(f);
    }
    if (state.estado == EstadoSesion.iniciando) await _cerrarPorTope(null);
  }

  Future<void> _registrarReloj(DateTime ahora) async {
    try {
      await ref.read(tokenStoreProvider).registrarReloj(ahora);
    } catch (_) {}
  }

  /// Intenta renovar sin bloquear la UI (arranque y vuelta a primer plano).
  Future<void> renovarEnSegundoPlano() async {
    if (!state.autenticada || _cerrando) return;
    try {
      await ref
          .read(sesionManagerProvider)
          .renovar(); // _renovada actualiza el estado
    } on ApiFallo catch (f) {
      if (f.tipo == FalloTipo.sesionInvalida) {
        return; // ya la atendió _sesionPerdida
      }
      if (!state.autenticada || _cerrando) return;
      final store = ref.read(tokenStoreProvider);
      final ahora = ref.read(relojProvider)();
      bool vencido;
      try {
        vencido = topeVencido(
          ultimaRenovacion: await store.ultimaRenovacion(),
          ultimoRelojVisto: await store.ultimoRelojVisto(),
          ahora: ahora,
        );
      } catch (_) {
        vencido = true; // no se puede comprobar: falla cerrado
      }
      if (vencido) {
        await _cerrarPorTope(f);
        return;
      }
      await _registrarReloj(ahora);
      // Solo la falta de red o un fallo del servidor son "sin conexión"; un fallo al
      // guardar la rotación (almacenamiento) no lo es y no se presenta como tal.
      final sinRed = f.tipo == FalloTipo.sinRed || f.tipo == FalloTipo.servidor;
      if (sinRed) {
        state = AuthState(
            estado: EstadoSesion.autenticada,
            usuario: state.usuario,
            sinConexion: true);
      }
    }
  }

  /// Pasó el tope sin red: se borran los tokens (hay que volver a entrar) pero NO los
  /// datos locales, para sincronizar los cambios pendientes tras iniciar sesión.
  /// Solo la falta de red o el servidor caído muestran el aviso del tope; cualquier
  /// otro fallo muestra un aviso genérico (y también va a login).
  Future<void> _cerrarPorTope(ApiFallo? fallo) async {
    if (state.estado == EstadoSesion.sinSesion || _cerrando) return;
    // REFRESH_CONCURRENTE no es sesión perdida: se va a login sin borrar los tokens.
    if (fallo?.tipo != FalloTipo.refreshConcurrente) {
      try {
        await ref.read(sesionManagerProvider).borrarLocal();
      } catch (_) {}
    }
    final porRed = fallo == null ||
        fallo.tipo == FalloTipo.sinRed ||
        fallo.tipo == FalloTipo.servidor;
    ref.read(avisoLoginProvider.notifier).state =
        porRed ? AvisoLogin.sinRedVencido : AvisoLogin.sesionNoRestaurada;
    state = const AuthState(estado: EstadoSesion.sinSesion);
  }

  void _renovada(SesionIniciada s) {
    if (state.estado == EstadoSesion.sinSesion || _cerrando) return;
    unawaited(_descartarPaciente());
    state = AuthState(estado: EstadoSesion.autenticada, usuario: s.usuario);
  }

  /// H-10: baja de la cuenta. Orden: llave y base local primero, luego tokens, y a login con
  /// aviso. **No** se envían pendientes: el servidor ya no aceptaría al usuario.
  Future<void> _cuentaDesactivada() async {
    if (state.estado == EstadoSesion.sinSesion || _cerrando) return;
    _cerrando = true;
    var borrado = true;
    try {
      try {
        await ref.read(datosLocalesProvider).borrarTodo();
      } catch (_) {
        borrado =
            false; // no se dice "se borraron" si algo falló; la marca lo termina al abrir
      }
      try {
        await ref.read(pinStoreProvider).borrar();
      } catch (_) {}
      try {
        await ref.read(sesionManagerProvider).borrarLocal();
        await ref.read(tokenStoreProvider).marcarDuenoDatos(null);
      } catch (_) {}
      // Cuenta dada de baja: el teléfono deja de ser de confianza para ella.
      try {
        await ref.read(authRepositoryProvider).olvidarDispositivoConfianza();
      } catch (_) {} // nunca debe impedir llegar a login
    } finally {
      _olvidarDatosEnMemoria();
      ref.read(avisoLoginProvider.notifier).state = borrado
          ? AvisoLogin.cuentaDesactivada
          : AvisoLogin.cuentaDesactivadaSinBorrar;
      state = const AuthState(estado: EstadoSesion.sinSesion);
      _cerrando = false;
    }
  }

  /// 10 fallos con el PIN (o "olvidé mi PIN"): se cierran los tokens y se exige login completo.
  /// Los datos locales **se conservan** (UX-3); si entra otra persona se aplica la regla de borrado.
  Future<void> cerrarPorPin() async {
    if (state.estado == EstadoSesion.sinSesion || _cerrando) return;
    _cerrando = true;
    try {
      try {
        await ref.read(sesionManagerProvider).borrarLocal();
      } catch (_) {}
      // No se pudo comprobar quién es: el próximo ingreso exige también el código de verificación.
      try {
        await ref.read(authRepositoryProvider).olvidarDispositivoConfianza();
      } catch (_) {} // nunca debe impedir llegar a login
    } finally {
      ref.read(avisoLoginProvider.notifier).state = AvisoLogin.pinAgotado;
      state = const AuthState(estado: EstadoSesion.sinSesion);
      _cerrando = false;
    }
  }

  /// UX-3: expirada o revocada borra los tokens, NO los datos locales.
  void _sesionPerdida() {
    if (state.estado == EstadoSesion.sinSesion || _cerrando) return;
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
          _olvidarDatosEnMemoria();
          await ref.read(pinStoreProvider).borrar();
          ref.read(avisoLoginProvider.notifier).state =
              AvisoLogin.datosAnterioresBorrados;
        }
        await store.marcarDuenoDatos(s.usuario.id);
        await ref.read(bloqueoControllerProvider.notifier).sesionIniciada();
      } catch (_) {
        // No se puede garantizar el aislamiento de datos: no se deja la sesión abierta.
        await ref.read(sesionManagerProvider).borrarLocal();
        rethrow;
      }
      state = AuthState(estado: EstadoSesion.autenticada, usuario: s.usuario);
      await _descartarPaciente();
      ref
          .read(syncServiceProvider)
          .iniciarPrimerPlano(); // S1: tras iniciar sesión vuelve el pull periódico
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
    state = AuthState(
        estado: EstadoSesion.autenticada,
        usuario: nuevo,
        sinConexion: state.sinConexion);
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
          _olvidarDatosEnMemoria();
          await ref.read(pinStoreProvider).borrar();
          await ref.read(tokenStoreProvider).marcarDuenoDatos(null);
        } catch (_) {}
      }
    } finally {
      ref.read(avisoLoginProvider.notifier).state = servidorSabe
          ? AvisoLogin.cerroSesion
          : AvisoLogin.cerroSesionSoloAqui;
      state = const AuthState(estado: EstadoSesion.sinSesion);
      _cerrando = false;
    }
    return servidorSabe;
  }
}
