import 'package:objectbox/objectbox.dart';

/// Marca de la última sincronización por colección y estado de la sincronización (offline primero).
@Entity()
class SyncState {
  SyncState(
      {this.id = 0, required this.collection, this.lastSyncedAt, this.valor});

  @Id()
  int id;

  @Unique()
  String collection;

  @Property(type: PropertyType.date)
  DateTime? lastSyncedAt;

  /// Valor de texto: cursor (`epoca:valor`), `ventanaHasta`, `rolDatos`, etc. (clave = [collection]).
  String? valor;
}
