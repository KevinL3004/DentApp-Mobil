import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'core/config/env.dart';
import 'core/db/local_db.dart';
import 'core/storage/primera_ejecucion.dart';
import 'core/storage/secure_storage.dart';
import 'features/auth/auth_providers.dart';
import 'features/auth/data/token_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    Env.validar(depuracion: kDebugMode);
  } on StateError catch (e) {
    // Falla cerrado con un mensaje claro: no se abre la app con una API insegura.
    runApp(_ErrorConfiguracion(e.message));
    return;
  }
  await initializeDateFormatting('es_GT');
  // Application Support: no es visible al usuario. Ojo: en iOS SÍ entra en los
  // respaldos salvo que se marque `isExcludedFromBackup` (pendiente, código nativo).
  final base = await getApplicationSupportDirectory();
  await verificarPrimeraEjecucionSegura(base, TokenStore(const SecureStorage()));
  final localDb = await LocalDb.open(base);
  runApp(ProviderScope(
    overrides: [localDbProvider.overrideWithValue(localDb)],
    child: const DentApp(),
  ));
}

class _ErrorConfiguracion extends StatelessWidget {
  const _ErrorConfiguracion(this.mensaje);

  final String mensaje;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Error de configuración: $mensaje', textAlign: TextAlign.center),
          ),
        ),
      ),
    );
  }
}
