import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../auth/auth_controller.dart';
import '../../auth/presentation/widgets/auth_widgets.dart';

/// Pantalla inicial: la agenda (Fase 1). Por ahora solo el marco.
class AgendaPage extends ConsumerWidget {
  const AgendaPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sinConexion = ref.watch(authControllerProvider.select((s) => s.sinConexion));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Agenda'),
        actions: [
          IconButton(
            tooltip: 'Mi cuenta',
            icon: const Icon(Icons.account_circle),
            onPressed: () => context.push('/cuenta'),
          ),
        ],
      ),
      body: Column(
        children: [
          if (sinConexion)
            const Padding(
              padding: EdgeInsets.all(16),
              child: BannerMensaje(
                'Sin conexión. Trabajas con los datos guardados en este teléfono.',
              ),
            ),
          const Expanded(child: Center(child: Text('Aquí verás tus citas.'))),
        ],
      ),
    );
  }
}
