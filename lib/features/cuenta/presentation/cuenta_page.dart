import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../auth/auth_controller.dart';
import '../../auth/presentation/dialogo_cerrar_sesion.dart';
import '../../legal/presentation/enlaces_legales.dart';

/// "Mi cuenta": cambiar contraseña, mis sesiones y cerrar sesión.
/// ("Mis datos" no entra en esta entrega: la spec lo marca solo para web.)
class CuentaPage extends ConsumerWidget {
  const CuentaPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usuario = ref.watch(authControllerProvider).usuario;
    final colorError = Theme.of(context).colorScheme.error;
    return Scaffold(
      appBar: AppBar(title: const Text('Mi cuenta')),
      body: ListView(
        children: [
          if (usuario != null)
            ListTile(
              leading: const Icon(Icons.account_circle, size: 40),
              title: Text(usuario.nombre),
              subtitle: Text(usuario.correo),
            ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.key),
            title: const Text('Cambiar contraseña'),
            onTap: () => context.push('/cuenta/password'),
          ),
          ListTile(
            leading: const Icon(Icons.brightness_6_outlined),
            title: const Text('Apariencia'),
            onTap: () => context.push('/cuenta/apariencia'),
          ),
          ListTile(
            leading: const Icon(Icons.devices),
            title: const Text('Mis sesiones'),
            onTap: () => context.push('/cuenta/sesiones'),
          ),
          ListTile(
            leading: Icon(Icons.logout, color: colorError),
            title: Text('Cerrar sesión', style: TextStyle(color: colorError)),
            onTap: () => confirmarYCerrarSesion(context, ref),
          ),
          const Divider(),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: EnlacesLegales(),
          ),
        ],
      ),
    );
  }
}
