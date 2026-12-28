import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/auth_providers.dart' show almacenSeguroProvider;
import '../storage/secure_storage.dart';

/// Clave de la preferencia de tema. Es de dispositivo (nunca al servidor) y no se borra al
/// cerrar sesión ni al borrar los datos locales: la pantalla de acceso también la respeta.
const claveTema = 'dentapp.tema';

const _valores = {
  'sistema': ThemeMode.system,
  'claro': ThemeMode.light,
  'oscuro': ThemeMode.dark
};

String _nombre(ThemeMode m) => switch (m) {
      ThemeMode.system => 'sistema',
      ThemeMode.light => 'claro',
      ThemeMode.dark => 'oscuro',
    };

/// Lee la preferencia guardada. Cualquier fallo o valor desconocido = Sistema (falla abierto aquí:
/// no es un dato sensible).
Future<ThemeMode> leerTema(AlmacenSeguro almacen) async {
  try {
    return _valores[await almacen.read(claveTema)] ?? ThemeMode.system;
  } catch (_) {
    return ThemeMode.system;
  }
}

/// Valor inicial del tema; `main.dart` lo sobrescribe con la preferencia ya leída (así no hay
/// parpadeo de tema al arrancar).
final temaInicialProvider = Provider<ThemeMode>((_) => ThemeMode.system);

final temaProvider =
    NotifierProvider<TemaNotifier, ThemeMode>(TemaNotifier.new);

class TemaNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ref.watch(temaInicialProvider);

  /// Cambio inmediato; guardar es de mejor esfuerzo (si falla, el cambio sigue en esta sesión).
  Future<void> elegir(ThemeMode modo) async {
    state = modo;
    try {
      await ref.read(almacenSeguroProvider).write(claveTema, _nombre(modo));
    } catch (_) {}
  }
}
