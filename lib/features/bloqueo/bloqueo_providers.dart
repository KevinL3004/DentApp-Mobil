import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_providers.dart';
import 'biometria.dart';
import 'pin_store.dart';

final pinStoreProvider =
    Provider<PinStore>((ref) => PinStore(ref.watch(almacenSeguroProvider)));

final biometriaProvider = Provider<Biometria>((_) => BiometriaLocalAuth());

/// Reloj monotónico (no lo afecta cambiar la hora del teléfono mientras el proceso vive).
final cronometroProvider = Provider<Duration Function()>((_) {
  final sw = Stopwatch()..start();
  return () => sw.elapsed;
});

/// `true` cuando la app va a segundo plano o está inactiva: se tapa con la capa de marca (§14.1-3).
final cubiertaProvider = StateProvider<bool>((_) => false);
