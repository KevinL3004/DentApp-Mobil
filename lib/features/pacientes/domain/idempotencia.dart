import 'dart:convert';

import 'package:uuid/uuid.dart';

/// Identificador de operación (`opId` / `id` de entidad nueva) para reintentos seguros.
///
/// - Mismo contenido y sin respuesta definitiva del servidor (red caída, tiempo agotado): se reenvía
///   el **mismo** id; el servidor devuelve el resultado original y no duplica nada.
/// - Contenido distinto, o el servidor ya rechazó el intento ([rechazada]): id nuevo, porque el
///   mismo id con otro cuerpo se tomaría como conflicto.
class IdempotenciaOp {
  IdempotenciaOp({String Function()? generar})
      : _generar = generar ?? (() => const Uuid().v4());
  final String Function() _generar;
  String? _id;
  String? _huella;

  String para(Object? cuerpo) {
    final h = jsonEncode(cuerpo);
    if (_id == null || h != _huella) {
      _id = _generar();
      _huella = h;
    }
    return _id!;
  }

  /// El servidor respondió con un rechazo definitivo: el siguiente intento usa un id nuevo.
  void rechazada() => _id = null;
}
