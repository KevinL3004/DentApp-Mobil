import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../objectbox.g.dart' hide SyncState; // SyncState choca con el de ObjectBox Sync
import 'sync_state.dart';

/// Base de datos local ObjectBox. Se abre una sola vez al iniciar la app.
class LocalDb {
  LocalDb._(this.store);

  final Store store;

  static Future<LocalDb> open() async {
    final dir = await getApplicationDocumentsDirectory();
    final store = await openStore(directory: p.join(dir.path, 'dentapp-db'));
    return LocalDb._(store);
  }

  /// Borra todos los datos locales (cierre de sesión o cambio de persona, UX-3).
  /// Al agregar una entidad nueva, añade aquí su `removeAll()`.
  void borrarTodo() {
    store.box<SyncState>().removeAll();
  }

  void close() => store.close();
}
