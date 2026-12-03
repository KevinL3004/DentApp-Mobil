import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'core/db/local_db.dart';
import 'core/storage/primera_ejecucion.dart';
import 'core/storage/secure_storage.dart';
import 'features/auth/auth_providers.dart';
import 'features/auth/data/token_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('es_GT');
  // Application Support: no es visible al usuario ni se respalda como Documentos.
  final base = await getApplicationSupportDirectory();
  await verificarPrimeraEjecucion(base, TokenStore(const SecureStorage()));
  final localDb = await LocalDb.open(base);
  runApp(ProviderScope(
    overrides: [localDbProvider.overrideWithValue(localDb)],
    child: const DentApp(),
  ));
}
