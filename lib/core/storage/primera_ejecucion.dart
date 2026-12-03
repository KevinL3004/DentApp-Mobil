import 'dart:io';

import 'package:path/path.dart' as p;

import '../../features/auth/data/token_store.dart';

/// Variante para `main()`: si el almacén seguro falla, intenta borrar la sesión y
/// sigue (la app debe poder abrir siempre; sin sesión legible irá a login).
Future<void> verificarPrimeraEjecucionSegura(Directory base, TokenStore store) async {
  try {
    await verificarPrimeraEjecucion(base, store);
  } catch (_) {
    try {
      await store.borrarSesion();
    } catch (_) {}
  }
}

/// En iOS el Keychain sobrevive a la desinstalación. Si no existe el marcador de
/// primera ejecución (vive en Application Support, que sí se borra) pero hay tokens,
/// es una reinstalación: se descarta la sesión heredada. Luego se crea el marcador.
Future<bool> verificarPrimeraEjecucion(Directory base, TokenStore store) async {
  final marcador = File(p.join(base.path, '.primera_ejecucion'));
  if (marcador.existsSync()) return false;
  if (await store.refreshToken() != null || await store.accessToken() != null) {
    await store.borrarSesion();
    await store.marcarDuenoDatos(null);
  }
  await base.create(recursive: true);
  await marcador.writeAsString('1');
  return true;
}
