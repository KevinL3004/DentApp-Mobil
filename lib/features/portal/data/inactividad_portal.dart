import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/auth_providers.dart' show relojProvider;
import 'portal_auth_controller.dart';
import 'portal_providers.dart';

/// Igual que en la web (`portal-inactividad.service`): aviso a los 28 min sin actividad con cuenta
/// regresiva de 2 min y cierre a los 30. La marca de última actividad también se guarda en el almacén
/// seguro, así que matar y reabrir la app no reinicia el conteo. El corte del lado del servidor para
/// las sesiones MOVIL lo da un bloque de backend aparte; esto es solo el control del cliente.
const avisoInactividadPortal = Duration(minutes: 28);
const cierreInactividadPortal = Duration(minutes: 30);

/// La marca de actividad no se escribe en el almacén más de una vez cada 30 s (y siempre al pasar a
/// segundo plano).
const escrituraActividadMinima = Duration(seconds: 30);

/// Tiempo sin actividad. Sin marca = vencido (falla cerrado); reloj puesto hacia atrás: una pequeña
/// corrección no cuenta y una grande (más de 1 min) se trata como vencida.
Duration transcurridoInactividad(DateTime? marca, DateTime ahora) {
  if (marca == null) return cierreInactividadPortal;
  final t = ahora.difference(marca);
  if (t.isNegative) {
    return t < const Duration(minutes: -1)
        ? cierreInactividadPortal
        : Duration.zero;
  }
  return t;
}

/// El latido hacia el servidor (`GET /portal/cuenta`) no va más de una vez cada 5 min.
const latidoMinimoPortal = Duration(minutes: 5);

class InactividadPortalEstado {
  const InactividadPortalEstado({this.aviso = false, this.segundos = 0});
  final bool aviso;

  /// Segundos que faltan para cerrar la sesión (solo con [aviso]).
  final int segundos;

  @override
  bool operator ==(Object other) =>
      other is InactividadPortalEstado &&
      other.aviso == aviso &&
      other.segundos == segundos;
  @override
  int get hashCode => Object.hash(aviso, segundos);
}

final inactividadPortalProvider =
    NotifierProvider<InactividadPortalController, InactividadPortalEstado>(
        InactividadPortalController.new);

/// Cierra la sesión **del paciente** tras 30 min sin uso. No toca la del personal (que no convive con
/// ella): solo se activa con sesión de paciente.
///
/// El tiempo se mide con la marca de reloj (`relojProvider`), nunca con un `Timer` que cuente: en
/// segundo plano los timers se detienen, así que al volver se compara la hora real con la última
/// actividad y, si pasaron 30 min o más, se cierra de inmediato. Los timers solo despiertan para
/// revisar esa marca.
class InactividadPortalController extends Notifier<InactividadPortalEstado> {
  Timer? _espera;
  Timer? _cuenta;
  DateTime? _ultimaActividad;
  DateTime? _ultimoLatido;
  DateTime? _ultimaEscritura;
  bool _activa = false;
  bool _segundoPlano = false;

  DateTime _ahora() => ref.read(relojProvider)();

  @override
  InactividadPortalEstado build() {
    ref.onDispose(_parar);
    ref.listen<bool>(
      portalAuthControllerProvider.select((s) => s.autenticada),
      (_, hay) => hay ? _iniciar() : _detener(),
    );
    if (ref.read(portalAuthControllerProvider).autenticada) _iniciar();
    return const InactividadPortalEstado();
  }

  void _iniciar() {
    if (_activa) return;
    _activa = true;
    final ahora = _ahora();
    // Arranque con sesión guardada: se parte de la marca del almacén (ya validada al iniciar).
    final restaurada = ref.read(actividadRestauradaPortalProvider);
    if (restaurada != null) {
      ref.read(actividadRestauradaPortalProvider.notifier).state = null;
    }
    _ultimaActividad = restaurada ?? ahora;
    _ultimoLatido = ahora; // el inicio de sesión ya fue una llamada
    _ultimaEscritura = null;
    if (restaurada == null) {
      _guardarMarca(forzar: true); // sesión nueva: primera marca
    }
    _programar();
  }

  /// Guarda la marca en el almacén seguro (sin bloquear; un fallo no cierra nada).
  void _guardarMarca({bool forzar = false}) {
    final marca = _ultimaActividad;
    if (!_activa || marca == null) return;
    final ahora = _ahora();
    final ultima = _ultimaEscritura;
    if (!forzar &&
        ultima != null &&
        ahora.difference(ultima) < escrituraActividadMinima) {
      return;
    }
    _ultimaEscritura = ahora;
    unawaited(ref
        .read(portalTokenStoreProvider)
        .guardarActividad(marca)
        .then((_) => true, onError: (_) => false));
  }

  void _detener() {
    _activa = false;
    _parar();
    if (state.aviso) state = const InactividadPortalEstado();
  }

  void _parar() {
    _espera?.cancel();
    _cuenta?.cancel();
    _espera = null;
    _cuenta = null;
  }

  /// Cualquier toque o navegación. Con el aviso abierto no cuenta (hay que pulsar «Seguir»).
  void registrarActividad() {
    if (!_activa || _segundoPlano || state.aviso) return;
    final ahora = _ahora();
    // Un teléfono congelado puede llegar tarde: si ya se pasó el límite, manda el límite.
    if (_transcurrido(ahora) >= avisoInactividadPortal) {
      _revisar();
      return;
    }
    _ultimaActividad = ahora;
    _guardarMarca();
    final ultimo = _ultimoLatido;
    if (ultimo == null || ahora.difference(ultimo) >= latidoMinimoPortal) {
      _ultimoLatido = ahora;
      unawaited(_latido());
    }
  }

  /// «Seguir» del aviso: reinicia el conteo y avisa al servidor.
  Future<void> seguir() async {
    if (!_activa) return;
    _ultimoLatido = _ahora();
    await _latido();
    if (!_activa) return;
    _cuenta?.cancel();
    _cuenta = null;
    _ultimaActividad = _ahora();
    _guardarMarca(forzar: true);
    state = const InactividadPortalEstado();
    _programar();
  }

  /// La app pasa a segundo plano: los timers se paran; la marca de reloj queda guardada.
  void alSegundoPlano() {
    _segundoPlano = true;
    _guardarMarca(forzar: true);
    _espera?.cancel();
    _espera = null;
  }

  /// La app vuelve al primer plano: se compara la hora real con la última actividad.
  void alPrimerPlano() {
    _segundoPlano = false;
    if (_activa) _revisar();
  }

  Duration _transcurrido(DateTime ahora) =>
      transcurridoInactividad(_ultimaActividad ?? ahora, ahora);

  Future<void> _latido() async {
    try {
      await ref.read(portalApiProvider).cuenta();
    } catch (_) {
      // Un 401 `SESION_INVALIDA` ya lo atiende el interceptor; lo demás no es motivo de cierre.
    }
  }

  void _programar() {
    _espera?.cancel();
    _espera = null;
    if (!_activa || _segundoPlano || state.aviso) return;
    final falta = avisoInactividadPortal - _transcurrido(_ahora());
    _espera = Timer(falta.isNegative ? Duration.zero : falta, _revisar);
  }

  void _revisar() {
    if (!_activa) return;
    final t = _transcurrido(_ahora());
    if (t >= cierreInactividadPortal) {
      _cerrar();
    } else if (t >= avisoInactividadPortal) {
      _mostrarAviso();
    } else if (!state.aviso) {
      _programar();
    }
  }

  void _mostrarAviso() {
    _espera?.cancel();
    _espera = null;
    _actualizarCuenta();
    _cuenta ??= Timer.periodic(const Duration(seconds: 1), (_) => _revisar());
  }

  void _actualizarCuenta() {
    final falta = cierreInactividadPortal - _transcurrido(_ahora());
    final s = (falta.inMilliseconds / 1000).ceil();
    state = InactividadPortalEstado(aviso: true, segundos: s < 0 ? 0 : s);
  }

  void _cerrar() {
    _activa = false;
    _parar();
    state = const InactividadPortalEstado();
    unawaited(ref
        .read(portalAuthControllerProvider.notifier)
        .cerrarSesion(porInactividad: true)
        .then((_) => true, onError: (_) => false));
  }
}

/// Navegar también cuenta como actividad.
class ObservadorActividadPortal extends NavigatorObserver {
  ObservadorActividadPortal(this._alNavegar);
  final VoidCallback _alNavegar;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _alNavegar();
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _alNavegar();
  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _alNavegar();
}
