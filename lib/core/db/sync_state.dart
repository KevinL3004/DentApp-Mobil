import 'package:objectbox/objectbox.dart';

/// Marca de la última sincronización por colección (offline primero).
@Entity()
class SyncState {
  SyncState({this.id = 0, required this.collection, this.lastSyncedAt});

  @Id()
  int id;

  @Unique()
  String collection;

  @Property(type: PropertyType.date)
  DateTime? lastSyncedAt;
}
