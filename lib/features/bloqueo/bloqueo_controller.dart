import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_controller.dart';
import '../auth/auth_providers.dart' show relojProvider, tokenStoreProvider;
import 'bloqueo_providers.dart';
import 'pin_store.dart';

/// Tiempo en segundo plano a partir del cual se vuelve a pedir el desbloqueo.
const tiempoBloqueo = Duration(minutes: 5);

enum EstadoBloqueo {
  /// Aún no se sabe (arranque): no se muestra la agenda.
  desconocido,
  bloqueada,
  desbloqueada,

  /// Primer inicio de sesión en el teléfono (o tras "olvidé mi PIN"): hay que crear el PIN.
  configurarPin,
}

class BloqueoState {
  const BloqueoState(this.estado,
      {this.esperaHasta, this.mensaje, this.biometria = false});
  final EstadoBloqueo estado;
  final DateTime? esperaHasta;
  final String? mensaje;
  final bool biometria;
  bool get bloqueada => estado == EstadoBloqueo.bloqueada;
}

class ResultadoConfigurar {
  const ResultadoConfigurar(
      {required this.biometriaActivada, required this.biometriaPedida});
  final bool biometriaActivada;
  final bool biometriaPedida;
}

final bloqueoControllerProvider =
    NotifierProvider<BloqueoController, BloqueoState>(BloqueoController.new);

class BloqueoController extends Notifier<BloqueoState> {
  Duration? _pausadoEn; // reloj monotónico
  DateTime? _pausadoPared; // reloj de pared
  bool _procesando = false;

  @override
  BloqueoState build() => const BloqueoState(EstadoBloqueo.desconocido);

  /// Arranque: con sesión guardada y PIN, se pide desbloqueo SIEMPRE (si el proceso murió,
  /// no hay cronómetro); sin sesión, se deja pasar al login.
  Future<void> iniciar() async {
    final pin = ref.read(pinStoreProvider);
    bool tienePin = false, sesion = false;
    try {
      tienePin = await pin.tienePin();
      sesion = await ref.read(tokenStoreProvider).refreshToken() != null;
    } catch (_) {
      // Almacén ilegible: falla cerrado hacia login (iniciar() de auth lo atiende).
    }
    if (sesion && tienePin) {
      state = BloqueoState(EstadoBloqueo.bloqueada,
          biometria: await _biometriaOk());
    } else if (sesion && !tienePin) {
      // Sesión de una versión anterior sin PIN: se pide crear uno antes de abrir la agenda.
      state = const BloqueoState(EstadoBloqueo.configurarPin);
    } else {
      state = const BloqueoState(EstadoBloqueo.desbloqueada);
    }
  }

  Future<bool> _biometriaOk() async {
    final pin = ref.read(pinStoreProvider);
    return await pin.biometriaActivada() &&
        await ref.read(biometriaProvider).disponible();
  }

  /// Tras iniciar sesión (contraseña y MFA): si no hay PIN, se obliga a crearlo.
  Future<void> sesionIniciada() async {
    final tiene = await ref.read(pinStoreProvider).tienePin();
    state = BloqueoState(
        tiene ? EstadoBloqueo.desbloqueada : EstadoBloqueo.configurarPin);
  }

  /// Sin sesión: nada que bloquear.
  void sinSesion() => state = const BloqueoState(EstadoBloqueo.desbloqueada);

  void alPausar() {
    _pausadoEn ??= ref.read(cronometroProvider)();
    _pausadoPared ??= ref.read(relojProvider)();
  }

  /// Al volver a primer plano: bloquea si pasaron >= 5 min con **cualquiera** de los dos relojes
  /// (el monotónico no avanza con el teléfono dormido; el de pared se puede mover a mano) o si el
  /// de pared retrocedió (M1).
  Future<void> alReanudar() async {
    final desde = _pausadoEn;
    final desdePared = _pausadoPared;
    _pausadoEn = null;
    _pausadoPared = null;
    if (desde == null || state.estado != EstadoBloqueo.desbloqueada) return;
    if (!ref.read(authControllerProvider).autenticada) return;
    final mono = ref.read(cronometroProvider)() - desde;
    final pared = desdePared == null
        ? Duration.zero
        : ref.read(relojProvider)().difference(desdePared);
    if (mono >= tiempoBloqueo || pared >= tiempoBloqueo || pared.isNegative) {
      state = BloqueoState(EstadoBloqueo.bloqueada,
          biometria: await _biometriaOk());
    }
  }

  /// Guarda el PIN y **después** (si se pidió) verifica la biometría una vez: solo se activa si la
  /// persona se autentica en ese momento (M3). Límite: el PIN y la llave de datos están en el
  /// Keystore/Keychain del teléfono; esto no protege contra un teléfono con root.
  Future<ResultadoConfigurar> configurar(String pin,
      {required bool usarBiometria}) async {
    final store = ref.read(pinStoreProvider);
    await store.guardar(pin);
    var activada = false;
    if (usarBiometria && await ref.read(biometriaProvider).disponible()) {
      activada = await ref
          .read(biometriaProvider)
          .autenticar('Confirma tu huella o rostro para activarlo');
    }
    await store.activarBiometria(activada);
    state = const BloqueoState(EstadoBloqueo.desbloqueada);
    return ResultadoConfigurar(
        biometriaActivada: activada, biometriaPedida: usarBiometria);
  }

  /// Intenta la biometría; si falla o se cancela, se usa el PIN.
  Future<bool> desbloquearConBiometria() async {
    if (_procesando || !state.bloqueada || !state.biometria) return false;
    _procesando = true;
    try {
      final ok =
          await ref.read(biometriaProvider).autenticar('Desbloquea DentApp');
      if (ok) state = const BloqueoState(EstadoBloqueo.desbloqueada);
      return ok;
    } finally {
      _procesando = false;
    }
  }

  /// Verifica el PIN. A los 10 fallos cierra la sesión (tokens) conservando los datos.
  Future<void> desbloquearConPin(String pin) async {
    if (_procesando) return;
    _procesando = true;
    try {
      final r = await ref.read(pinStoreProvider).verificar(pin);
      switch (r.resultado) {
        case ResultadoPin.correcto:
          state = const BloqueoState(EstadoBloqueo.desbloqueada);
        case ResultadoPin.incorrecto:
          state = BloqueoState(EstadoBloqueo.bloqueada,
              esperaHasta: r.esperaHasta,
              biometria: state.biometria,
              mensaje: 'PIN incorrecto.');
        case ResultadoPin.esperando:
          state = BloqueoState(EstadoBloqueo.bloqueada,
              esperaHasta: r.esperaHasta,
              biometria: state.biometria,
              mensaje: 'Espera para volver a intentar.');
        case ResultadoPin.agotado:
          await olvideMiPin();
      }
    } finally {
      _procesando = false;
    }
  }

  /// "Olvidé mi PIN" y 10 fallos: login completo conservando los datos locales (UX-3).
  Future<void> olvideMiPin() async {
    try {
      await ref.read(pinStoreProvider).borrar();
    } catch (_) {}
    await ref.read(authControllerProvider.notifier).cerrarPorPin();
    state = const BloqueoState(EstadoBloqueo.desbloqueada);
  }
}
