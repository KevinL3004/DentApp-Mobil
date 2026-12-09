import 'package:flutter/services.dart';

/// Excluye un directorio de los respaldos de iOS (`isExcludedFromBackup`). Application Support SÍ
/// entra en iCloud y en el respaldo del iPhone salvo que se marque. En Android no hace nada
/// (`allowBackup=false`). Código nativo en `ios/Runner/AppDelegate.swift`: **no verificado**.
abstract final class Respaldo {
  static const _canal = MethodChannel('dentapp/respaldo');

  static Future<bool> excluir(String ruta) async {
    try {
      return (await _canal.invokeMethod<bool>('excluir', {'ruta': ruta})) ?? false;
    } on MissingPluginException {
      return false; // Android y pruebas
    } on PlatformException {
      return false;
    }
  }
}
