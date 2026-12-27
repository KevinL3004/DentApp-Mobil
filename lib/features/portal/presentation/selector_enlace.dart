import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../pacientes/presentation/widgets_expediente.dart';
import '../data/portal_providers.dart';
import '../domain/modelos.dart';
import 'widgets_portal.dart';

/// P4. Elegir clínica y paciente («Yo» o el menor) cuando la cuenta tiene más de una opción vigente.
/// El selector solo lista lo de esta cuenta. Al cambiar se descartan los datos en memoria del anterior
/// (los proveedores de lectura son `autoDispose` y van por enlace).
class SelectorEnlaceView extends ConsumerWidget {
  const SelectorEnlaceView({super.key, required this.cuenta});
  final CuentaPortal cuenta;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dc;
    final elegido = ref.watch(enlaceActivoProvider)?.enlaceId;
    return ListView(padding: const EdgeInsets.all(16), children: [
      const TituloSeccion('¿De quién quieres ver la información?'),
      RadioGroupTarjetas(
        enlaces: cuenta.enlaces,
        elegido: elegido,
        alElegir: (e) {
          ref.read(enlaceElegidoProvider.notifier).state = e.enlaceId;
          context.go('/portal');
        },
      ),
      if (cuenta.enlaces.any((e) => e.esTutor && !e.suspendido))
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              color: c.surfaceAlt, borderRadius: BorderRadius.circular(12)),
          child: const Text(
              'Como tutor, tu acceso termina cuando la persona cumpla 18 años.'),
        ),
      BotonOutline('Pedir acceso a otra clínica o a un menor',
          alPulsar: () => context.push('/portal/solicitar')),
    ]);
  }
}

class RadioGroupTarjetas extends StatelessWidget {
  const RadioGroupTarjetas(
      {super.key,
      required this.enlaces,
      required this.elegido,
      required this.alElegir});
  final List<EnlacePortal> enlaces;
  final String? elegido;
  final void Function(EnlacePortal) alElegir;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: 'Ver información de',
      child: Column(children: [
        for (final e in enlaces)
          TarjetaPlana(
            onTap: e.suspendido ? null : () => alElegir(e),
            child: Row(children: [
              Icon(
                  e.suspendido
                      ? Icons.lock_outline
                      : e.enlaceId == elegido
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                  color:
                      e.suspendido ? context.dc.textMuted : context.dc.primary),
              const SizedBox(width: 12),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(e.clinicaNombre,
                        style: Theme.of(context).textTheme.titleMedium),
                    Text('Ver: ${e.esTutor ? e.pacienteNombres : 'Yo'}'),
                    if (e.suspendido)
                      const Text('Acceso en revisión por la clínica'),
                  ])),
            ]),
          ),
      ]),
    );
  }
}

/// Cuenta sin ningún enlace vigente: dice en qué quedó cada solicitud o acceso, sin motivos internos.
class SinAccesoView extends StatelessWidget {
  const SinAccesoView({super.key, required this.cuenta});
  final CuentaPortal cuenta;

  @override
  Widget build(BuildContext context) {
    final suspendidos = cuenta.enlaces.where((e) => e.suspendido).toList();
    final pendientes =
        cuenta.solicitudes.where((s) => s.estado == 'PENDIENTE').toList();
    final denegadas =
        cuenta.solicitudes.where((s) => s.estado == 'DENEGADA').toList();
    final vencidas =
        cuenta.solicitudes.where((s) => s.estado == 'VENCIDA').toList();
    final vacio = suspendidos.isEmpty &&
        pendientes.isEmpty &&
        denegadas.isEmpty &&
        vencidas.isEmpty;
    return ListView(padding: const EdgeInsets.all(16), children: [
      const TituloSeccion('Tu acceso'),
      if (pendientes.isNotEmpty)
        AvisoExpediente(
            'Tu solicitud sigue en revisión.${pendientes.length > 1 ? ' (${pendientes.length} solicitudes)' : ''}'),
      if (denegadas.isNotEmpty)
        const AvisoExpediente(
            'No pudimos activar tu cuenta. Comunícate con la clínica.',
            tipo: TipoAviso.advertencia),
      if (vencidas.isNotEmpty)
        const AvisoExpediente(
            'Tu solicitud venció. Vuelve a enviarla o llama a la clínica.',
            tipo: TipoAviso.advertencia),
      for (final e in suspendidos)
        AvisoExpediente(
            'Para volver a ver tu información de ${e.clinicaNombre}, pide a esa clínica que reactive tu acceso.',
            tipo: TipoAviso.advertencia),
      if (vacio)
        const AvisoExpediente(
            'Todavía no tienes acceso a ninguna clínica. Pide acceso con el código de tu clínica.'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (suspendidos.isNotEmpty)
          BotonLlamar(telefono: suspendidos.first.clinicaTelefono),
        BotonOutline(vencidas.isNotEmpty ? 'Enviar de nuevo' : 'Pedir acceso',
            alPulsar: () => context.push('/portal/solicitar')),
      ]),
    ]);
  }
}

/// `/portal/seleccionar`: cambiar de clínica o de paciente desde cualquier parte.
class SeleccionarEnlacePage extends ConsumerWidget {
  const SeleccionarEnlacePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PortalPagina(
      titulo: 'Ver información de',
      conAvisos: false,
      cuerpo: vistaPortal(
        ref.watch(cuentaPortalProvider),
        reintentar: () => ref.invalidate(cuentaPortalProvider),
        datos: (cuenta) => SelectorEnlaceView(cuenta: cuenta),
      ),
    );
  }
}
