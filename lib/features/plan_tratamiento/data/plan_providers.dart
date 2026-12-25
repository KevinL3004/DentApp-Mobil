import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/auth_providers.dart';
import '../domain/plan.dart';
import 'plan_api.dart';

final planApiProvider = Provider<PlanApi>((ref) => PlanApi(
    ref.watch(dioProvider),
    dispositivoId: () => ref.read(tokenStoreProvider).dispositivoId()));

/// Planes del paciente. `autoDispose`: viven solo mientras se mira el expediente (nada clínico ni
/// financiero queda en memoria después ni se escribe en disco).
final planesProvider =
    FutureProvider.autoDispose.family<List<PlanTratamiento>, String>(
  (ref, pacienteId) => ref.watch(planApiProvider).planes(pacienteId),
);
