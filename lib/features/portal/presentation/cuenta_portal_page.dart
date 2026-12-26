import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/estado_vista.dart';
import '../../agenda/domain/formato.dart';
import '../../pacientes/presentation/widgets_expediente.dart';
import '../../pagos/domain/estado_cuenta.dart';
import '../data/portal_datos.dart';
import '../data/portal_providers.dart';
import '../domain/formatos_portal.dart';
import 'widgets_portal.dart';

/// P9. Estado de cuenta (solo lectura). Movimientos como tarjetas planas con su estado en texto;
/// nunca se muestran ajustes, exoneraciones ni anulaciones (lo que el servidor no manda no se infiere).
/// `FLAG_SECURE`: datos financieros. Sin descarga ni compartir.
class EstadoCuentaPortalPage extends ConsumerWidget {
  const EstadoCuentaPortalPage({super.key});

  /// Estados que el paciente no ve aunque llegaran.
  static const _ocultos = {'ANULADO', 'EXONERADO'};

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enlace = ref.watch(enlaceActivoProvider);
    final c = context.dc;
    final zona = ref.watch(zonaPortalProvider);
    return PortalPagina(
      titulo: 'Estado de cuenta',
      seguro: true,
      conAvisos: false,
      cuerpo: enlace == null
          ? const EstadoVista.vacio(
              mensaje: 'Elige primero una clínica en el inicio.')
          : vistaPortal(
              ref.watch(estadoCuentaPortalProvider(enlace.enlaceId)),
              reintentar: () =>
                  ref.invalidate(estadoCuentaPortalProvider(enlace.enlaceId)),
              datos: (cuenta) {
                final movs = [
                  for (final m in cuenta.movimientos)
                    if (!_ocultos.contains(m.estado)) m
                ];
                final hayRetenido = movs.any((m) => m.estado == 'RETENIDO');
                return ListView(padding: const EdgeInsets.all(16), children: [
                  Semantics(
                    liveRegion: true,
                    child: TarjetaPlana(
                        child: Text(etiquetaSaldo(cuenta.saldo, quetzales),
                            style: Theme.of(context)
                                .textTheme
                                .headlineSmall
                                ?.copyWith(fontFeatures: const [
                              FontFeature.tabularFigures()
                            ]))),
                  ),
                  if (movs.isEmpty)
                    const EstadoVista.vacio(
                        mensaje: 'Todavía no hay movimientos.',
                        icono: Icons.receipt_long_outlined)
                  else
                    for (final m in movs)
                      TarjetaPlana(
                        etiqueta:
                            '${conceptoMovimiento(m)}, ${fechaDe(zona, m.fecha)}, ${etiquetaEstadoMovimiento(m.estado)}, ${m.monto < 0 ? 'menos ' : ''}${quetzales(m.monto.abs())}',
                        child: ExcludeSemantics(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(children: [
                                  Expanded(
                                      child: Text(conceptoMovimiento(m),
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleMedium)),
                                  Text(quetzales(m.monto),
                                      style: const TextStyle(fontFeatures: [
                                        FontFeature.tabularFigures()
                                      ])),
                                ]),
                                Text(fechaDe(zona, m.fecha),
                                    style: TextStyle(color: c.textMuted)),
                                Text(etiquetaEstadoMovimiento(m.estado)),
                                Text(
                                    'Saldo: ${etiquetaSaldo(m.saldoAcumulado, quetzales)}',
                                    style: TextStyle(color: c.textMuted)),
                              ]),
                        ),
                      ),
                  if (hayRetenido)
                    const AvisoExpediente(
                        'Retenido: la reserva no se devuelve si cancelas o no asistes.'),
                ]);
              },
            ),
    );
  }
}
