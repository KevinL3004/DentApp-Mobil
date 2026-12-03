import 'dart:io';

import 'package:path/path.dart' as p;

import '../../objectbox.g.dart' hide SyncState; // SyncState choca con el de ObjectBox Sync
import 'sync_state.dart';

/// Base de datos local ObjectBox. Se abre una sola vez al iniciar la app.
class LocalDb {
  LocalDb._(this.store);

  final Store store;

  /// [base] debe ser el directorio de Application Support (no el de Documentos,
  /// que es visible para el usuario). En iOS Application Support SÍ entra en los
  /// respaldos salvo `isExcludedFromBackup` (pendiente, código nativo).
  static Future<LocalDb> open(Directory base) async {
    final store = await openStore(directory: p.join(base.path, 'dentapp-db'));
    return LocalDb._(store);
  }

  /// Borra todos los datos locales (cierre de sesión o cambio de persona, UX-3).
  /// Al agregar una entidad nueva, añade aquí su `removeAll()` y su `count()` en [hayDatos].
  void borrarTodo() {
    store.box<SyncState>().removeAll();
  }

  bool hayDatos() => !store.box<SyncState>().isEmpty();

  void close() => store.close();
}
