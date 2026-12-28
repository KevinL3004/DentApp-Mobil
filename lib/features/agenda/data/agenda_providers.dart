import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/zona.dart';
import '../../auth/auth_controller.dart';
import '../../auth/auth_providers.dart';
import '../domain/modelos.dart';
import 'agenda_api.dart';
import 'almacen_agenda.dart';
import 'almacen_objectbox.dart';
import 'comandos.dart';
import 'sync_service.dart';

/// Almacén de la agenda. En la app es ObjectBox; las pruebas lo reemplazan por memoria.
final almacenAgendaProvider = Provider<AlmacenAgenda>(
    (ref) => AlmacenObjectBox(ref.watch(localDbProvider)));

final agendaApiProvider = Provider<AgendaApi>((ref) => AgendaApi(
    ref.watch(dioProvider),
    dispositivoId: () => ref.read(tokenStoreProvider).dispositivoId()));

final zonaClinicaProvider = Provider<Zona>((ref) {
  final cfg = ref.watch(almacenAgendaProvider).leer(Col.clinica, 'clinica');
  return Zona.de(ClinicaCfg(cfg ?? const {}).zonaHoraria);
});

final syncServiceProvider = Provider<SyncService>((ref) {
  final s = SyncService(
    almacen: ref.watch(almacenAgendaProvider),
    api: ref.watch(agendaApiProvider),
    dispositivoId: () => ref.read(tokenStoreProvider).dispositivoId(),
    rolActual: () => ref.read(authControllerProvider).usuario?.rol,
    seguro: ref.watch(almacenSeguroProvider),
    ahora: ref.watch(relojProvider),
  );
  ref.onDispose(s.dispose);
  return s;
});

final contextoComandoProvider =
    Provider<ContextoComando Function()>((ref) => () {
          final u = ref.read(authControllerProvider).usuario;
          final rol = rolDe(u?.rol);
          if (u == null || rol == null) {
            throw const ComandoInvalido('ACCION_NO_PERMITIDA');
          }
          return ContextoComando(
              usuarioId: u.id, rol: rol, clinicaId: u.clinicaId);
        });

final comandosProvider = Provider<AgendaComandos>((ref) => AgendaComandos(
      almacen: ref.watch(almacenAgendaProvider),
      sync: ref.watch(syncServiceProvider),
      contexto: ref.watch(contextoComandoProvider),
      ahora: ref.watch(relojProvider),
    ));

/// Contador que sube con cada cambio de datos locales: las pantallas lo observan.
final cambiosLocalesProvider = StreamProvider<int>((ref) async* {
  final almacen = ref.watch(almacenAgendaProvider);
  var n = 0;
  yield n;
  await for (final _ in almacen.cambios) {
    yield ++n;
  }
});

/// Rol de quien usa la app (null si no hay sesión).
final rolActualProvider = Provider<Rol?>(
    (ref) => rolDe(ref.watch(authControllerProvider).usuario?.rol));
