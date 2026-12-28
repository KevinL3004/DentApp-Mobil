import 'package:flutter/material.dart';

import '../../../core/widgets/estado_vista.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/network/api_error.dart';
import '../../auth/auth_providers.dart';
import '../../auth/domain/modelos.dart';
import '../../auth/domain/textos.dart';
import '../../auth/presentation/dialogo_cerrar_sesion.dart';

final sesionesProvider =
    FutureProvider.autoDispose<List<SesionInfo>>((ref) async {
  try {
    return await ref.read(authRepositoryProvider).listarSesiones();
  } catch (e) {
    throw ApiFallo.desde(e);
  }
});

String _tipo(SesionInfo s) =>
    s.cliente == 'MOVIL' ? 'App móvil' : 'Navegador web';

/// "hace 5 minutos" a partir de una fecha (sin dependencias nuevas).
String haceCuanto(DateTime fecha, DateTime ahora) {
  final d = ahora.difference(fecha);
  if (d.inMinutes < 1) return 'hace un momento';
  if (d.inMinutes < 60) {
    return 'hace ${d.inMinutes} ${d.inMinutes == 1 ? 'minuto' : 'minutos'}';
  }
  if (d.inHours < 24) {
    return 'hace ${d.inHours} ${d.inHours == 1 ? 'hora' : 'horas'}';
  }
  return 'hace ${d.inDays} ${d.inDays == 1 ? 'día' : 'días'}';
}

class SesionesPage extends ConsumerStatefulWidget {
  const SesionesPage({super.key});

  @override
  ConsumerState<SesionesPage> createState() => _SesionesPageState();
}

class _SesionesPageState extends ConsumerState<SesionesPage> {
  Future<void> _cerrarUna(SesionInfo s) async {
    final messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(authRepositoryProvider);
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Cerrar esta sesión?'),
        content: const Text(
            'Quien la esté usando tendrá que iniciar sesión de nuevo.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(96, 48),
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cerrar sesión'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await repo.cerrarSesionRemota(s.id);
      messenger.showSnackBar(const SnackBar(content: Text('Sesión cerrada.')));
    } on ApiFallo catch (f) {
      messenger.showSnackBar(SnackBar(content: Text(Textos.fallo(f.tipo))));
    }
    if (mounted) ref.invalidate(sesionesProvider);
  }

  @override
  Widget build(BuildContext context) {
    final sesiones = ref.watch(sesionesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Mis sesiones')),
      body: sesiones.when(
        loading: () => const EstadoVista.cargando(),
        error: (e, _) => EstadoVista.error(
          mensaje: Textos.fallo(e is ApiFallo ? e.tipo : FalloTipo.desconocido),
          alAccion: () => ref.invalidate(sesionesProvider),
        ),
        data: (lista) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
                'Estos son los lugares donde tu cuenta está abierta. Cierra los que no reconozcas.'),
            const SizedBox(height: 12),
            for (final s in lista)
              _TarjetaSesion(sesion: s, onCerrar: () => _cerrarUna(s)),
            const SizedBox(height: 12),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: () =>
                  confirmarYCerrarSesion(context, ref, todas: true),
              child: const Text('Cerrar sesión en todos los dispositivos'),
            ),
          ],
        ),
      ),
    );
  }
}

class _TarjetaSesion extends ConsumerWidget {
  const _TarjetaSesion({required this.sesion, required this.onCerrar});

  final SesionInfo sesion;
  final VoidCallback onCerrar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fmt = DateFormat('dd/MM/yyyy HH:mm', 'es_GT');
    final nombre = sesion.dispositivoNombre ?? 'Dispositivo sin nombre';
    final actividad = sesion.ultimaActividadEn;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(sesion.cliente == 'MOVIL' ? Icons.phone_android : Icons.web),
            const SizedBox(width: 8),
            Expanded(
                child: Text(_tipo(sesion),
                    style: Theme.of(context).textTheme.titleMedium)),
            if (sesion.actual)
              const Chip(
                  avatar: Icon(Icons.check_circle, size: 18),
                  label: Text('Esta sesión')),
          ]),
          Text(nombre),
          if (sesion.ip != null) Text('Dirección IP: ${sesion.ip}'),
          Text('Inició: ${fmt.format(sesion.creadoEn.toLocal())}'),
          if (actividad != null)
            Text(
                'Última actividad: ${haceCuanto(actividad, ref.read(relojProvider)())}'),
          if (!sesion.actual)
            Align(
              alignment: Alignment.centerRight,
              child: Semantics(
                label: 'Cerrar la sesión de ${_tipo(sesion)}, $nombre',
                excludeSemantics: true,
                button: true,
                child: TextButton(
                    onPressed: onCerrar, child: const Text('Cerrar')),
              ),
            ),
        ]),
      ),
    );
  }
}
