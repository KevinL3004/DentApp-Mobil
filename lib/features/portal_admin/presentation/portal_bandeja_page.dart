import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/platform/pantalla_segura.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/estado_vista.dart';
import '../../agenda/data/agenda_datos.dart';
import '../../agenda/data/agenda_providers.dart';
import '../../agenda/domain/formato.dart';
import '../../agenda/domain/modelos.dart';
import '../../agenda/presentation/widgets_agenda.dart';
import '../../auth/auth_providers.dart' show relojProvider;
import '../../pagos/domain/abono.dart';
import '../../pacientes/presentation/widgets_expediente.dart';
import '../data/portal_admin_providers.dart';
import '../domain/errores_portal_admin.dart';
import '../domain/modelos_portal_admin.dart';

/// Portal de pacientes para el personal en el móvil (diseño §2 A1/A4/A6): comprobantes por validar,
/// citas sin pagar y solicitudes de cuenta. **Solo con red** y solo en memoria.
///
/// Roles (diseño §2.7): ver todo, validar o rechazar comprobantes y aceptar o cancelar citas apartadas lo
/// hacen DOCTOR, ENCARGADA y ASISTENTE; aprobar o denegar solicitudes de cuenta es de DOCTOR y ENCARGADA y
/// **se hace en la web** (necesita verificar la identidad): aquí solo se leen.
class PortalBandejaPage extends ConsumerStatefulWidget {
  const PortalBandejaPage({super.key});

  @override
  ConsumerState<PortalBandejaPage> createState() => _PortalBandejaPageState();
}

class _PortalBandejaPageState extends ConsumerState<PortalBandejaPage> {
  @override
  void initState() {
    super.initState();
    PantallaSegura.activar(); // nombres de pacientes y comprobantes de pago
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(bandejaPortalProvider.notifier).cargar();
    });
  }

  @override
  void dispose() {
    PantallaSegura.desactivar();
    super.dispose();
  }

  Future<void> _revisar(ComprobantePendiente c) async {
    final r = await context.push<String>('/agenda/portal/comprobantes/${c.id}');
    if (!mounted) return;
    if (r != null) avisar(context, r);
    ref.read(bandejaPortalProvider.notifier).cargar();
  }

  @override
  Widget build(BuildContext context) {
    final estado = ref.watch(bandejaPortalProvider);
    final rol = ref.watch(rolActualProvider) ?? Rol.asistente;
    final d = ref.watch(datosAgendaProvider);
    final c = context.dc;

    Widget cuerpo;
    if (!estado.hayDatos) {
      cuerpo = estado.error != null
          ? EstadoVista.error(
              mensaje: mensajeLecturaPortal(estado.error!),
              alAccion: () => ref.read(bandejaPortalProvider.notifier).cargar())
          : const EstadoVista.cargando();
    } else {
      final comprobantes =
          estado.comprobantes ?? const <ComprobantePendiente>[];
      final sinPago = estado.avisos?.citasSinPago ?? const <CitaSinPagoAviso>[];
      final solicitudes =
          estado.avisos?.solicitudes ?? const <SolicitudCuentaAviso>[];
      final zona = d.zona;
      String cuando(DateTime utc) {
        final l = zona.local(utc);
        return '${fechaCorta(l)} · ${hora12(l)}';
      }

      cuerpo = RefreshIndicator(
        onRefresh: () => ref.read(bandejaPortalProvider.notifier).cargar(),
        child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              if (estado.error != null)
                AvisoExpediente(
                    'No se pudo actualizar. Mostrando lo último que se cargó.',
                    tipo: TipoAviso.advertencia,
                    textoAccion: 'Reintentar',
                    alAccion: () =>
                        ref.read(bandejaPortalProvider.notifier).cargar()),
              const TituloSeccion('Comprobantes por validar'),
              if (comprobantes.isEmpty)
                Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text('No hay comprobantes por validar.',
                        style: TextStyle(color: c.textMuted))),
              for (final x in comprobantes)
                _Fila(
                  titulo: x.paciente.nombreCompleto,
                  lineas: [
                    'Cita: ${cuando(x.citaInicio)} · ${d.nombreDoctor(x.doctorId)}',
                    '${quetzales(x.monto)} · ${medioDe(x.medio).etiqueta}'
                  ],
                  etiqueta: 'Comprobante de ${x.paciente.nombreCompleto}',
                  accion: BotonOutline('Revisar', alPulsar: () => _revisar(x)),
                ),
              const SizedBox(height: 8),
              const TituloSeccion('Citas sin pagar'),
              if (sinPago.isEmpty)
                Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text('No hay citas apartadas por atender.',
                        style: TextStyle(color: c.textMuted))),
              for (final x in sinPago)
                _Fila(
                  titulo: x.paciente.nombreCompleto,
                  lineas: [
                    '${cuando(x.inicio)} · ${d.nombreDoctor(x.doctorId)}',
                    x.comprobantePendiente
                        ? 'Comprobante por validar'
                        : 'Reserva sin pagar',
                    if (x.inicio.isBefore(ref.read(relojProvider)().toUtc()))
                      'Sigue apartada y no se cancela sola.',
                  ],
                  etiqueta: 'Cita sin pagar de ${x.paciente.nombreCompleto}',
                  advertencia: true,
                  accion: BotonOutline('Ver cita',
                      alPulsar: () =>
                          context.push('/agenda/citas/${x.citaId}')),
                ),
              const SizedBox(height: 8),
              const TituloSeccion('Solicitudes de cuenta'),
              AvisoExpediente(rol.esGestor
                  ? 'Aprobar o denegar una solicitud necesita verificar la identidad y se hace en la versión web.'
                  : 'Solo el doctor o la encargada pueden aprobar o denegar. Puedes llamar al paciente.'),
              if (solicitudes.isEmpty)
                Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text('No hay solicitudes pendientes.',
                        style: TextStyle(color: c.textMuted))),
              for (final x in solicitudes)
                _Fila(
                  titulo: x.nombreCompleto,
                  lineas: [
                    x.etiquetaTipo,
                    'Pedida el ${cuando(x.creadoEn)}',
                    if (x.vencida72h) 'Sin atender más de 72 h'
                  ],
                  etiqueta: 'Solicitud de cuenta de ${x.nombreCompleto}',
                  advertencia: x.vencida72h,
                ),
            ]),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Portal de pacientes'), actions: [
        IconButton(
            tooltip: 'Actualizar',
            icon: const Icon(Icons.refresh),
            onPressed: estado.cargando
                ? null
                : () => ref.read(bandejaPortalProvider.notifier).cargar()),
      ]),
      body: cuerpo,
    );
  }
}

class _Fila extends StatelessWidget {
  const _Fila(
      {required this.titulo,
      required this.lineas,
      required this.etiqueta,
      this.accion,
      this.advertencia = false});
  final String titulo;
  final List<String> lineas;
  final String etiqueta;
  final Widget? accion;
  final bool advertencia;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: c.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: advertencia ? c.warning : c.divider)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Semantics(
            container: true,
            label: '$etiqueta. ${lineas.join('. ')}.',
            excludeSemantics: true,
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titulo,
                  style: const TextStyle(
                      fontWeight: FontWeight.w600, fontSize: 16)),
              for (final l in lineas)
                Text(l, style: TextStyle(color: c.textMuted)),
            ]),
          ),
          if (accion != null)
            Padding(padding: const EdgeInsets.only(top: 8), child: accion),
        ]),
      ),
    );
  }
}
