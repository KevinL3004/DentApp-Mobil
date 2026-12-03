import 'package:flutter/services.dart';

/// Bloquea capturas y grabación de pantalla (Android `FLAG_SECURE`) mientras haya
/// alguna pantalla con secretos abierta (clave del MFA, códigos de recuperación).
/// Cuenta usos para que el cambio entre dos pantallas seguras no deje un hueco.
/// iOS: pendiente (requiere código nativo); en iOS y en pruebas no hace nada.
class PantallaSegura {
  PantallaSegura._();

  static const _canal = MethodChannel('dentapp/pantalla_segura');
  static int _usos = 0;

  static Future<void> activar() async {
    _usos++;
    if (_usos == 1) await _invocar('activar');
  }

  static Future<void> desactivar() async {
    if (_usos == 0) return;
    _usos--;
    if (_usos == 0) await _invocar('desactivar');
  }

  static Future<void> _invocar(String metodo) async {
    try {
      await _canal.invokeMethod<void>(metodo);
    } on MissingPluginException {
      // iOS u otra plataforma sin implementación.
    } on PlatformException {
      // No bloquear la pantalla por esto.
    }
  }
}
