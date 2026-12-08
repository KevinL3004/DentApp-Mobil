import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_controller.dart';
import '../auth/auth_providers.dart';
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
  const BloqueoState(this.estado, {this.esperaHasta, this.mensaje, this.biometria = false});
  final EstadoBloqueo estado;
  final DateTime? esperaHasta;
  final String? mensaje;
  final bool biometria;
  bool get bloqueada => estado == EstadoBloqueo.bloqueada;
}

final bloqueoControllerProvider =
    NotifierProvider<BloqueoController, BloqueoState>(BloqueoController.new);

class BloqueoController extends Notifier<BloqueoState> {
  Duration? _pausadoEn;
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
      state = BloqueoState(EstadoBloqueo.bloqueada, biometria: await _biometriaOk());
    } else if (sesion && !tienePin) {
      // Sesión de una versión anterior sin PIN: se pide crear uno antes de abrir la agenda.
      state = const BloqueoState(EstadoBloqueo.configurarPin);
    } else {
      state = const BloqueoState(EstadoBloqueo.desbloqueada);
    }
  }

  Future<bool> _biometriaOk() async {
    final pin = ref.read(pinStoreProvider);
    return await pin.biometriaActivada() && await ref.read(biometriaProvider).disponible();
  }

  /// Tras iniciar sesión (contraseña y MFA): si no hay PIN, se obliga a crearlo.
  Future<void> sesionIniciada() async {
    final tiene = await ref.read(pinStoreProvider).tienePin();
    state = BloqueoState(tiene ? EstadoBloqueo.desbloqueada : EstadoBloqueo.configurarPin);
  }

  /// Sin sesión: nada que bloquear.
  void sinSesion() => state = const BloqueoState(EstadoBloqueo.desbloqueada);

  void alPausar() {
    _pausadoEn ??= ref.read(cronometroProvider)();
  }

  /// Al volver a primer plano: bloquea si pasaron >= 5 min (monotónico).
  Future<void> alReanudar() async {
    final desde = _pausadoEn;
    _pausadoEn = null;
    if (desde == null || state.estado != EstadoBloqueo.desbloqueada) return;
    if (!ref.read(authControllerProvider).autenticada) return;
    if (ref.read(cronometroProvider)() - desde >= tiempoBloqueo) {
      state = BloqueoState(EstadoBloqueo.bloqueada, biometria: await _biometriaOk());
    }
  }

  Future<void> configurar(String pin, {required bool usarBiometria}) async {
    final store = ref.read(pinStoreProvider);
    await store.guardar(pin);
    await store.activarBiometria(usarBiometria);
    state = const BloqueoState(EstadoBloqueo.desbloqueada);
  }

  /// Intenta la biometría; si falla o se cancela, se usa el PIN.
  Future<bool> desbloquearConBiometria() async {
    if (_procesando || !state.bloqueada || !state.biometria) return false;
    _procesando = true;
    try {
      final ok = await ref.read(biometriaProvider).autenticar('Desbloquea DentApp');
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
              esperaHasta: r.esperaHasta, biometria: state.biometria, mensaje: 'PIN incorrecto.');
        case ResultadoPin.esperando:
          state = BloqueoState(EstadoBloqueo.bloqueada,
              esperaHasta: r.esperaHasta, biometria: state.biometria, mensaje: 'Espera para volver a intentar.');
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
