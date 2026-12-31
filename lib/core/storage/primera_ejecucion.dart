import 'dart:io';

import 'package:path/path.dart' as p;

import '../../features/auth/data/token_store.dart';
import 'secure_storage.dart';

/// Claves de datos del teléfono que en iOS sobreviven a una desinstalación (Keychain) y se borran
/// al detectar una reinstalación: llave de datos y todo lo del PIN. El `dispositivo_id` se conserva.
const clavesDeReinstalacion = [
  'llave_datos_v1',
  'pin_v1',
  'pin_iter',
  'pin_fallos',
  'pin_espera_hasta',
  'pin_espera_desde',
  'pin_biometria',
  'borrado_pendiente',
  'dispositivo_confianza', // una reinstalación vuelve a pedir el código de verificación
];

/// Variante para `main()`: si el almacén seguro falla, intenta borrar la sesión y
/// sigue (la app debe poder abrir siempre; sin sesión legible irá a login).
Future<void> verificarPrimeraEjecucionSegura(Directory base, TokenStore store,
    {AlmacenSeguro? seguro}) async {
  try {
    await verificarPrimeraEjecucion(base, store, seguro: seguro);
  } catch (_) {
    try {
      await store.borrarSesion();
    } catch (_) {}
  }
}

/// En iOS el Keychain sobrevive a la desinstalación. Si no existe el marcador de
/// primera ejecución (vive en Application Support, que sí se borra) pero hay tokens,
/// es una reinstalación: se descarta la sesión heredada. Luego se crea el marcador.
Future<bool> verificarPrimeraEjecucion(Directory base, TokenStore store,
    {AlmacenSeguro? seguro}) async {
  final marcador = File(p.join(base.path, '.primera_ejecucion'));
  if (marcador.existsSync()) return false;
  // Reinstalación: la llave de datos y el PIN del Keychain ya no corresponden a ninguna base (B3).
  if (seguro != null) {
    for (final k in clavesDeReinstalacion) {
      await seguro.delete(k);
    }
  }
  if (await store.refreshToken() != null || await store.accessToken() != null) {
    await store.borrarSesion();
    await store.marcarDuenoDatos(null);
  }
  await base.create(recursive: true);
  await marcador.writeAsString('1');
  return true;
}
