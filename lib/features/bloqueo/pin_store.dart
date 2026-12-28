import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import '../../core/storage/secure_storage.dart';

enum ResultadoPin { correcto, incorrecto, esperando, agotado }

class IntentoPin {
  const IntentoPin(this.resultado, {this.fallos = 0, this.esperaHasta});
  final ResultadoPin resultado;
  final int fallos;
  final DateTime? esperaHasta;
}

/// PIN de 6 dígitos de respaldo del bloqueo (H-10, §14.1).
///
/// Se guarda como `PBKDF2-HMAC-SHA256` con sal aleatoria de 16 bytes en el almacén seguro
/// (`pin_v1 = base64(sal ‖ hash)` + número de iteraciones). Comparación en tiempo constante.
/// El contador de fallos sobrevive a reinicios; desde el 5.º fallo hay espera de 30 s que se
/// duplica; al 10.º se agota (el llamador cierra la sesión conservando los datos).
class PinStore {
  PinStore(
    this._almacen, {
    this.iteraciones = 100000,
    this.usarIsolate = true,
    DateTime Function()? ahora,
    Random? random,
  })  : _ahora = ahora ?? DateTime.now,
        _random = random ?? Random.secure();

  static const _kPin = 'pin_v1';
  static const _kIter = 'pin_iter';
  static const _kFallos = 'pin_fallos';
  static const _kHasta = 'pin_espera_hasta';
  static const _kDesde = 'pin_espera_desde';
  static const _kBiometria = 'pin_biometria';
  static const maxFallos = 10;
  static const _fallosSinEspera = 4;
  static const _esperaBase = 30; // segundos

  final AlmacenSeguro _almacen;
  final int iteraciones;
  final bool usarIsolate;
  final DateTime Function() _ahora;
  final Random _random;

  Future<bool> tienePin() async => (await _almacen.read(_kPin)) != null;

  /// Secuencias triviales no se aceptan: 000000, 123456, 654321, 121212…
  static String? validar(String pin) {
    if (!RegExp(r'^\d{6}$').hasMatch(pin)) {
      return 'El PIN debe tener 6 números.';
    }
    final d = pin.codeUnits.map((c) => c - 48).toList();
    final iguales = d.every((x) => x == d.first);
    final sube = List.generate(5, (i) => d[i + 1] - d[i]).every((x) => x == 1);
    final baja = List.generate(5, (i) => d[i + 1] - d[i]).every((x) => x == -1);
    final pares = pin.substring(0, 2) * 3 == pin;
    if (iguales || sube || baja || pares) {
      return 'Elige un PIN menos obvio, sin números repetidos ni en fila.';
    }
    return null;
  }

  Future<void> guardar(String pin) async {
    final error = validar(pin);
    if (error != null) throw ArgumentError(error);
    final sal =
        Uint8List.fromList(List<int>.generate(16, (_) => _random.nextInt(256)));
    final hash = await _derivar(pin, sal, iteraciones);
    await _almacen.write(_kPin, base64.encode([...sal, ...hash]));
    await _almacen.write(_kIter, '$iteraciones');
    await _reiniciarFallos();
  }

  Future<IntentoPin> verificar(String pin) async {
    final fallos = int.tryParse(await _almacen.read(_kFallos) ?? '') ?? 0;
    if (fallos >= maxFallos) {
      return IntentoPin(ResultadoPin.agotado, fallos: fallos);
    }
    final hasta = DateTime.tryParse(await _almacen.read(_kHasta) ?? '');
    final desde = DateTime.tryParse(await _almacen.read(_kDesde) ?? '');
    // Si el reloj de pared retrocedió desde que se fijó la espera, no es confiable: se ignora la
    // espera (no puede dejar a la persona esperando días); el tope de 10 fallos sigue vigente.
    final relojRetrocedio = desde != null && _ahora().isBefore(desde);
    if (hasta != null && !relojRetrocedio && _ahora().isBefore(hasta)) {
      return IntentoPin(ResultadoPin.esperando,
          fallos: fallos, esperaHasta: hasta);
    }
    final guardado = await _almacen.read(_kPin);
    if (guardado == null) {
      return IntentoPin(ResultadoPin.agotado, fallos: fallos);
    }
    final bytes = base64.decode(guardado);
    final iter = int.tryParse(await _almacen.read(_kIter) ?? '') ?? iteraciones;
    final calculado =
        await _derivar(pin, Uint8List.fromList(bytes.sublist(0, 16)), iter);
    if (_igualesEnTiempoConstante(calculado, bytes.sublist(16))) {
      await _reiniciarFallos();
      return const IntentoPin(ResultadoPin.correcto);
    }
    final nuevos = fallos + 1;
    await _almacen.write(_kFallos, '$nuevos');
    if (nuevos >= maxFallos) {
      return IntentoPin(ResultadoPin.agotado, fallos: nuevos);
    }
    if (nuevos > _fallosSinEspera) {
      final espera = Duration(
          seconds: _esperaBase * (1 << (nuevos - _fallosSinEspera - 1)));
      final h = _ahora().add(espera);
      await _almacen.write(_kHasta, h.toUtc().toIso8601String());
      await _almacen.write(_kDesde, _ahora().toUtc().toIso8601String());
      return IntentoPin(ResultadoPin.incorrecto,
          fallos: nuevos, esperaHasta: h);
    }
    return IntentoPin(ResultadoPin.incorrecto, fallos: nuevos);
  }

  Future<void> _reiniciarFallos() async {
    await _almacen.delete(_kFallos);
    await _almacen.delete(_kHasta);
    await _almacen.delete(_kDesde);
  }

  Future<bool> biometriaActivada() async =>
      (await _almacen.read(_kBiometria)) == '1';

  Future<void> activarBiometria(bool activa) =>
      activa ? _almacen.write(_kBiometria, '1') : _almacen.delete(_kBiometria);

  /// Se borra con el resto en logout, cambio de persona y borrado remoto.
  Future<void> borrar() async {
    for (final k in [_kPin, _kIter, _kFallos, _kHasta, _kDesde, _kBiometria]) {
      await _almacen.delete(k);
    }
  }

  Future<Uint8List> _derivar(String pin, Uint8List sal, int iter) {
    if (!usarIsolate) return Future.value(_pbkdf2(pin, sal, iter));
    return Isolate.run(() => _pbkdf2(pin, sal, iter));
  }

  static bool _igualesEnTiempoConstante(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var d = 0;
    for (var i = 0; i < a.length; i++) {
      d |= a[i] ^ b[i];
    }
    return d == 0;
  }
}

Uint8List _pbkdf2(String pin, Uint8List sal, int iter) {
  final kdf = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
    ..init(Pbkdf2Parameters(sal, iter, 32));
  return kdf.process(Uint8List.fromList(utf8.encode(pin)));
}
