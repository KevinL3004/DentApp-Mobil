import 'local_db.dart';

/// Borrado de los datos de trabajo guardados en el teléfono.
abstract class DatosLocales {
  Future<void> borrarTodo();

  /// `true` si hay algún dato local (para fallar cerrado cuando no se sabe de quién es).
  Future<bool> hayDatos();
}

class DatosLocalesObjectBox implements DatosLocales {
  DatosLocalesObjectBox(this._db, {this.antesDeBorrar, this.despuesDeBorrar});

  final LocalDb _db;

  /// Se llama antes de borrar: detiene y espera la sincronización en vuelo (I5).
  final Future<void> Function()? antesDeBorrar;
  final void Function()? despuesDeBorrar;

  @override
  Future<void> borrarTodo() async {
    await antesDeBorrar?.call();
    try {
      await _db.borrarTodo();
    } finally {
      despuesDeBorrar?.call();
    }
  }

  @override
  Future<bool> hayDatos() async => _db.hayDatos();
}

/// Sincronización de la agenda (la implementación real vive en `features/agenda/data`).
abstract class Sincronizacion {
  /// Cambios guardados solo en el teléfono. `null` si no se puede saber.
  Future<int?> cambiosPendientes();

  /// Intenta enviar los cambios pendientes. `true` si no queda nada pendiente.
  Future<bool> sincronizar();
}

/// Sin agenda (o en pruebas de auth): no hay nada pendiente.
class SincronizacionSinPendientes implements Sincronizacion {
  const SincronizacionSinPendientes();

  @override
  Future<int?> cambiosPendientes() async => 0;

  @override
  Future<bool> sincronizar() async => true;
}
