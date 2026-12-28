import 'package:local_auth/local_auth.dart';

/// Contrato mínimo de biometría (permite un doble en pruebas).
abstract class Biometria {
  Future<bool> disponible();

  /// `true` si la persona se autenticó con su huella o rostro.
  Future<bool> autenticar(String motivo);
}

/// `local_auth` 2.3.0: solo biometría (`biometricOnly`); el respaldo es el PIN propio.
class BiometriaLocalAuth implements Biometria {
  BiometriaLocalAuth([LocalAuthentication? la])
      : _la = la ?? LocalAuthentication();
  final LocalAuthentication _la;

  @override
  Future<bool> disponible() async {
    try {
      return await _la.canCheckBiometrics &&
          (await _la.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> autenticar(String motivo) async {
    try {
      return await _la.authenticate(
        localizedReason: motivo,
        options:
            const AuthenticationOptions(biometricOnly: true, stickyAuth: true),
      );
    } catch (_) {
      return false; // cancelado o no disponible: se usa el PIN
    }
  }
}
