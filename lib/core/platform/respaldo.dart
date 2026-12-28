import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Excluye un directorio de los respaldos de iOS (`isExcludedFromBackup`). Application Support SÍ
/// entra en iCloud y en el respaldo del iPhone salvo que se marque. En Android no aplica
/// (`allowBackup=false`). Código nativo en `ios/Runner/AppDelegate.swift`: **implementado, sin
/// verificar en iOS**. Nunca impide abrir la base: cualquier error devuelve `false`.
abstract final class Respaldo {
  static const _canal = MethodChannel('dentapp/respaldo');

  /// Llamada nativa; se sustituye en pruebas.
  @visibleForTesting
  static Future<bool?> Function(String ruta) invocador =
      (ruta) => _canal.invokeMethod<bool>('excluir', {'ruta': ruta});

  /// Registro no sensible del fallo (sin rutas ni datos).
  @visibleForTesting
  static void Function(String mensaje) registro =
      (m) => developer.log(m, name: 'dentapp.respaldo');

  /// `true` si quedó excluido; `false` si falló o no aplica. Captura cualquier error.
  static Future<bool> excluir(String ruta) async {
    try {
      return (await invocador(ruta)) ?? false;
    } catch (_) {
      return false; // Android (sin canal), pruebas, error nativo: no es motivo para no abrir la base
    }
  }

  /// Reintenta una vez si falla y deja un registro no sensible (O3).
  static Future<bool> excluirConReintento(String ruta) async {
    if (await excluir(ruta)) return true;
    if (await excluir(ruta)) return true;
    registro('No se pudo excluir la base del respaldo de iOS');
    return false;
  }
}
