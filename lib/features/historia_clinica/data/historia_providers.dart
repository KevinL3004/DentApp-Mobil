import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/auth_providers.dart';
import '../domain/historia.dart';
import 'historia_api.dart';

final historiaApiProvider = Provider<HistoriaApi>((ref) => HistoriaApi(
    ref.watch(dioProvider),
    dispositivoId: () => ref.read(tokenStoreProvider).dispositivoId()));

/// Historia clínica del paciente; `null` si todavía no existe. Solo memoria, se descarta al salir.
final historiaProvider =
    FutureProvider.autoDispose.family<HistoriaClinica?, String>(
  (ref, pacienteId) => ref.watch(historiaApiProvider).historia(pacienteId),
);
