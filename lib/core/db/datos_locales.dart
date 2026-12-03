import 'local_db.dart';

/// Borrado de los datos de trabajo guardados en el teléfono.
abstract class DatosLocales {
  Future<void> borrarTodo();

  /// `true` si hay algún dato local (para fallar cerrado cuando no se sabe de quién es).
  Future<bool> hayDatos();
}

class DatosLocalesObjectBox implements DatosLocales {
  DatosLocalesObjectBox(this._db);

  final LocalDb _db;

  @override
  Future<void> borrarTodo() async => _db.borrarTodo();

  @override
  Future<bool> hayDatos() async => _db.hayDatos();
}

/// Punto de extensión con la sincronización (aún no existe: llegará con la Agenda).
abstract class Sincronizacion {
  /// Cambios guardados solo en el teléfono. `null` si no se puede saber.
  Future<int?> cambiosPendientes();

  /// Intenta enviar los cambios pendientes. `true` si no queda nada pendiente.
  Future<bool> sincronizar();
}

/// Mientras no haya entidades sincronizables, no hay nada pendiente.
class SincronizacionSinPendientes implements Sincronizacion {
  const SincronizacionSinPendientes();

  @override
  Future<int?> cambiosPendientes() async => 0;

  @override
  Future<bool> sincronizar() async => true;
}
