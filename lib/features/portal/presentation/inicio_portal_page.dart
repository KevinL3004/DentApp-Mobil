import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/estado_vista.dart';
import '../../auth/auth_providers.dart' show relojProvider;
import '../../pacientes/presentation/widgets_expediente.dart';
import '../data/portal_datos.dart';
import '../data/portal_providers.dart';
import '../domain/errores_portal.dart';
import '../domain/formatos_portal.dart';
import '../domain/modelos.dart';
import 'citas_widgets.dart';
import 'selector_enlace.dart';
import 'widgets_portal.dart';

/// P5. Inicio: ≤ 3 bloques (aviso de pago pendiente, próxima cita, accesos). Muestra la fecha de la
/// próxima cita pero ni historia, notas, plan ni saldos; por decisión del CTO solo `Citas` y `Apartar`
/// llevan `FLAG_SECURE`, así que esta pantalla no. Si la cuenta tiene varias opciones y ninguna
/// elegida, aquí se elige (P4).
class InicioPortalPage extends ConsumerWidget {
  const InicioPortalPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PortalPagina(
      titulo: 'Inicio',
      indice: 0,
      conMarca: true,
      cuerpo: vistaPortal(
        ref.watch(cuentaPortalProvider),
        reintentar: () => ref.invalidate(cuentaPortalProvider),
        datos: (cuenta) {
          final enlace = ref.watch(enlaceActivoProvider);
          if (enlace == null) {
            return cuenta.vigentes.length >= 2
                ? SelectorEnlaceView(cuenta: cuenta)
                : SinAccesoView(cuenta: cuenta);
          }
          return _Contenido(cuenta: cuenta, enlace: enlace);
        },
      ),
    );
  }
}

class _Contenido extends ConsumerWidget {
  const _Contenido({required this.cuenta, required this.enlace});
  final CuentaPortal cuenta;
  final EnlacePortal enlace;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = enlace.enlaceId;
    final c = context.dc;
    final zona = ref.watch(zonaPortalProvider);
    final ahora = ref.watch(relojProvider)();
    final pacienteTexto =
        enlace.esTutor ? enlace.pacienteNombres : 'tu información';
    return vistaPortal(
      ref.watch(citasPortalProvider(id)),
      reintentar: () => ref.invalidate(citasPortalProvider(id)),
      datos: (citas) {
        final prox = proximas(citas, ahora);
        final porPagar =
            prox.where((x) => x.puedeSubirComprobante(ahora)).toList();
        final aviso = porPagar.isEmpty ? null : porPagar.first;
        final siguiente = prox.isEmpty ? null : prox.first;
        return RefreshIndicator(
          onRefresh: () async => ref.invalidate(citasPortalProvider(id)),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Semantics(
              header: true,
              child: Text('Hola, ${nombreDePila(cuenta.nombres)}',
                  style: Theme.of(context).textTheme.headlineSmall),
            ),
            const SizedBox(height: 4),
            Text(enlace.esTutor
                ? 'Estás viendo la información de ${enlace.pacienteNombres}.'
                : 'Estás viendo $pacienteTexto en ${enlace.clinicaNombre}.'),
            if (cuenta.vigentes.length >= 2)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: () => context.push('/portal/seleccionar'),
                  child: const Text('Cambiar clínica o persona'),
                ),
              ),
            const SizedBox(height: 12),
            if (aviso != null) ...[
              AvisoExpediente(
                  aviso.comprobante?.rechazado == true
                      ? 'Tu comprobante no fue aceptado: ${textoRechazoComprobante(aviso.comprobante!.motivoRechazo)}. Sube otro.'
                      : 'Tu cita del ${fechaDe(zona, aviso.inicio)} está apartada. Falta el pago de la reserva para confirmarla.',
                  tipo: TipoAviso.advertencia),
              FilledButton(
                style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48)),
                onPressed: () =>
                    context.push('/portal/citas/${aviso.id}/comprobante'),
                child: Text(aviso.comprobante?.rechazado == true
                    ? 'Subir otro comprobante'
                    : 'Subir comprobante'),
              ),
              const SizedBox(height: 16),
            ],
            const SeccionPortal('Próxima cita'),
            if (siguiente == null) ...[
              const EstadoVista.vacio(
                  mensaje: 'Todavía no tienes citas.',
                  icono: Icons.event_busy_outlined),
              Center(
                  child: BotonOutline('Apartar una cita',
                      alPulsar: () => context.push('/portal/apartar'))),
            ] else ...[
              FilaCita(cita: siguiente, zona: zona, ahora: ahora),
              BotonOutline('Ver mis citas',
                  alPulsar: () => context.go('/portal/citas')),
            ],
            const SizedBox(height: 16),
            const SeccionPortal('Accesos'),
            _Acceso(Icons.add_circle_outline, 'Apartar cita', '/portal/apartar',
                c.primary),
            _Acceso(Icons.assignment_ind_outlined, 'Mi información',
                '/portal/mis-datos', c.primary,
                ir: true),
            _Acceso(Icons.medical_services_outlined, 'Plan de tratamiento',
                '/portal/plan', c.primary),
            _Acceso(Icons.receipt_long_outlined, 'Estado de cuenta',
                '/portal/estado-de-cuenta', c.primary),
          ]),
        );
      },
    );
  }
}

class _Acceso extends StatelessWidget {
  const _Acceso(this.icono, this.texto, this.ruta, this.color,
      {this.ir = false});
  final IconData icono;
  final String texto;
  final String ruta;
  final Color color;
  final bool ir;

  @override
  Widget build(BuildContext context) => ListTile(
        minVerticalPadding: 12,
        contentPadding: EdgeInsets.zero,
        leading: Icon(icono, color: color),
        title: Text(texto),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => ir ? context.go(ruta) : context.push(ruta),
      );
}
