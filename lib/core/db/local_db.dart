import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../objectbox.g.dart';

/// Base de datos local ObjectBox. Se abre una sola vez al iniciar la app.
class LocalDb {
  LocalDb._(this.store);

  final Store store;

  static Future<LocalDb> open() async {
    final dir = await getApplicationDocumentsDirectory();
    final store = await openStore(directory: p.join(dir.path, 'dentapp-db'));
    return LocalDb._(store);
  }

  void close() => store.close();
}
