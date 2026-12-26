import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Quién inicia sesión en este teléfono: el personal de la clínica o un paciente (portal).
/// Son dos sesiones distintas, con tokens separados en el almacén seguro; nunca conviven.
enum TipoSesion { personal, paciente }

/// Selección del selector de la pantalla de acceso (y a qué login volver al cerrar sesión).
final tipoSesionProvider =
    StateProvider<TipoSesion>((_) => TipoSesion.personal);
