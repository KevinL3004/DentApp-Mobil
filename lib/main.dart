import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app.dart';
import 'core/db/local_db.dart';
import 'features/auth/auth_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('es_GT');
  final localDb = await LocalDb.open();
  runApp(ProviderScope(
    overrides: [localDbProvider.overrideWithValue(localDb)],
    child: const DentApp(),
  ));
}
