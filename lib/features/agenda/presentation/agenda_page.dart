import 'package:flutter/material.dart';

/// Pantalla inicial: la agenda (Fase 1). Por ahora solo el marco.
class AgendaPage extends StatelessWidget {
  const AgendaPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Agenda')),
      body: const Center(child: Text('DentApp')),
    );
  }
}
