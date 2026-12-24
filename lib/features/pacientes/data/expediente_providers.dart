import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/auth_providers.dart';
import '../domain/perfil.dart';
import 'expediente_api.dart';

final expedienteApiProvider = Provider<ExpedienteApi>((ref) => ExpedienteApi(
    ref.watch(dioProvider),
    dispositivoId: () => ref.read(tokenStoreProvider).dispositivoId()));

/// Perfil del paciente. `autoDispose`: vive solo mientras la pantalla lo mira y se descarta al salir
/// (nada clínico queda en memoria ni en disco después). Una petición por pantalla.
final perfilProvider =
    FutureProvider.autoDispose.family<PerfilPaciente, String>(
  (ref, id) => ref.watch(expedienteApiProvider).perfil(id),
);

final municipiosProvider = FutureProvider.autoDispose<List<Municipio>>(
  (ref) => ref.watch(expedienteApiProvider).municipios(),
);

/// Bytes de la foto (solo memoria, sin caché en disco).
final fotoProvider = FutureProvider.autoDispose.family<List<int>, String>(
  (ref, archivoId) => ref.watch(expedienteApiProvider).fotoBytes(archivoId),
);
