import 'dart:async';

import 'package:flutter/services.dart';

/// Copia un secreto al portapapeles y lo limpia a los 60 s (o antes con [limpiar])
/// solo si el portapapeles sigue teniendo ese mismo valor.
class PortapapelesTemporal {
  PortapapelesTemporal({this.espera = const Duration(seconds: 60)});

  final Duration espera;
  String? _valor;
  Timer? _timer;

  Future<void> copiar(String valor) async {
    await Clipboard.setData(ClipboardData(text: valor));
    _valor = valor;
    _timer?.cancel();
    _timer = Timer(espera, limpiar);
  }

  Future<void> limpiar() async {
    _timer?.cancel();
    final valor = _valor;
    _valor = null;
    if (valor == null) return;
    try {
      final actual = await Clipboard.getData(Clipboard.kTextPlain);
      if (actual?.text == valor) {
        await Clipboard.setData(const ClipboardData(text: ''));
      }
    } catch (_) {}
  }
}
