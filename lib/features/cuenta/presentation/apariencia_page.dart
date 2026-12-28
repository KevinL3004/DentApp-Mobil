import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/tema_provider.dart';

/// Cuenta → Apariencia: Sistema (por defecto) / Claro / Oscuro. El cambio es inmediato, sin botón
/// «Guardar», y la preferencia queda solo en este teléfono.
class AparienciaPage extends ConsumerWidget {
  const AparienciaPage({super.key});

  static const _opciones = [
    (
      ThemeMode.system,
      'Igual que el dispositivo',
      'Tema del sistema activado.'
    ),
    (ThemeMode.light, 'Claro', 'Tema claro activado.'),
    (ThemeMode.dark, 'Oscuro', 'Tema oscuro activado.'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actual = ref.watch(temaProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Apariencia')),
      body: Semantics(
        container: true,
        label: 'Tema',
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text('Tema',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500)),
            ),
            for (final (modo, etiqueta, anuncio) in _opciones)
              RadioListTile<ThemeMode>(
                value: modo,
                groupValue: actual,
                title: Text(etiqueta),
                onChanged: (v) {
                  if (v == null) return;
                  ref.read(temaProvider.notifier).elegir(v);
                  SemanticsService.announce(
                      anuncio, Directionality.of(context));
                },
              ),
          ],
        ),
      ),
    );
  }
}
