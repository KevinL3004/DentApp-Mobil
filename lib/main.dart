import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app.dart';
import 'core/db/local_db.dart';

late final LocalDb localDb;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('es_GT');
  localDb = await LocalDb.open();
  runApp(const DentApp());
}
