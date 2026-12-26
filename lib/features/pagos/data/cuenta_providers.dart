import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/auth_providers.dart';
import '../domain/estado_cuenta.dart';
import 'cuenta_api.dart';
import 'selector_imagen.dart';

final cuentaApiProvider = Provider<CuentaApi>((ref) => CuentaApi(
    ref.watch(dioProvider),
    dispositivoId: () => ref.read(tokenStoreProvider).dispositivoId()));

final selectorImagenProvider =
    Provider<SelectorImagen>((ref) => SelectorImagenReal());

/// Estado de cuenta del paciente. `autoDispose`: solo en memoria mientras se mira el expediente.
final estadoCuentaProvider =
    FutureProvider.autoDispose.family<EstadoCuenta, String>(
  (ref, pacienteId) => ref.watch(cuentaApiProvider).estadoCuenta(pacienteId),
);
