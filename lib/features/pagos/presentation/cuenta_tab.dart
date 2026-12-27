import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_error.dart';
import '../../../core/platform/pantalla_segura.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/estado_vista.dart';
import '../../agenda/data/agenda_datos.dart';
import '../../agenda/data/agenda_providers.dart';
import '../../agenda/domain/cobros.dart';
import '../../agenda/domain/formato.dart';
import '../../agenda/domain/modelos.dart';
import '../../agenda/presentation/widgets_agenda.dart';
import '../../pacientes/data/expediente_providers.dart';
import '../../pacientes/domain/errores_expediente.dart';
import '../../pacientes/presentation/widgets_expediente.dart';
import '../data/cuenta_providers.dart';
import '../domain/errores_cuenta.dart';
import '../domain/estado_cuenta.dart';
import 'acciones_pago.dart';

/// Pestaña Cuenta: saldo, movimientos en orden cronológico con saldo acumulado y «Registrar abono».
/// Solo en línea. Sin red solo se ven los «Cobros de agenda» guardados en el teléfono, con un aviso.
class CuentaTab extends ConsumerStatefulWidget {
  const CuentaTab({super.key, required this.pacienteId});
  final String pacienteId;

  @override
  ConsumerState<CuentaTab> createState() => _CuentaTabState();
}

class _CuentaTabState extends ConsumerState<CuentaTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    PantallaSegura.activar();
  }

  @override
  void dispose() {
    PantallaSegura.desactivar();
    super.dispose();
  }

  Future<void> _abonar() async {
    final ok = await context
        .push<bool>('/pacientes/${widget.pacienteId}/cuenta/abono');
    if (ok == true && mounted) {
      ref.invalidate(estadoCuentaProvider(widget.pacienteId));
      ref.invalidate(perfilProvider(widget.pacienteId));
      avisar(context, 'Abono registrado.');
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final cuenta = ref.watch(estadoCuentaProvider(widget.pacienteId));
    void reintentar() =>
        ref.invalidate(estadoCuentaProvider(widget.pacienteId));
    return cuenta.when(
      skipLoadingOnRefresh: false,
      loading: () => const EstadoVista.cargando(),
      error: (e, _) {
        final f = ApiFallo.desde(e);
        if (esSinRed(f)) {
          return _SinConexionCuenta(
              pacienteId: widget.pacienteId, alReintentar: reintentar);
        }
        return EstadoVista.error(
            mensaje: mensajeLecturaCuenta(f), alAccion: reintentar);
      },
      data: (estado) => RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(estadoCuentaProvider(widget.pacienteId));
          await ref
              .read(estadoCuentaProvider(widget.pacienteId).future)
              .then((_) {}, onError: (_) {});
        },
        child: _Contenido(
            pacienteId: widget.pacienteId, estado: estado, alAbonar: _abonar),
      ),
    );
  }
}

/// Sin red: aviso + «Cobros de agenda» del caché local (decisión del CTO 2026-12-23).
class _SinConexionCuenta extends ConsumerWidget {
  const _SinConexionCuenta(
      {required this.pacienteId, required this.alReintentar});
  final String pacienteId;
  final VoidCallback alReintentar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(datosAgendaProvider);
    final cargos = d.cargosDePaciente(pacienteId);
    final saldo = saldoPaciente(cargos, d.pagos());
    return ListView(padding: const EdgeInsets.all(16), children: [
      const AvisoExpediente(
          'Sin conexión: solo se ven los cobros de agenda guardados en el teléfono. El estado de cuenta completo necesita conexión.',
          tipo: TipoAviso.advertencia),
      if (cargos.isNotEmpty)
        TarjetaSeccion(titulo: 'Cobros de agenda', children: [
          Text(textoSaldo(saldo, quetzales),
              style: const TextStyle(fontWeight: FontWeight.w600)),
        ]),
      SinConexionExpediente('el estado de cuenta', alReintentar: alReintentar),
    ]);
  }
}

class _Contenido extends ConsumerWidget {
  const _Contenido(
      {required this.pacienteId, required this.estado, required this.alAbonar});
  final String pacienteId;
  final EstadoCuenta estado;
  final VoidCallback alAbonar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dc;
    final zona = ref.watch(zonaClinicaProvider);
    final saldoTexto = etiquetaSaldo(estado.saldo, quetzales);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        Semantics(
          container: true,
          liveRegion: true,
          child: Row(children: [
            ExcludeSemantics(
                child: Icon(
                    estado.saldo < 0
                        ? Icons.savings_outlined
                        : Icons.account_balance_wallet_outlined,
                    color: estado.saldo < 0 ? c.success : c.textMuted)),
            const SizedBox(width: 8),
            Expanded(
                child: Text('Saldo: $saldoTexto',
                    style: Theme.of(context).textTheme.titleMedium)),
          ]),
        ),
        if (estado.retenido != null && estado.retenido! > 0)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
                'Retenido por reservas y anticipos: ${quetzales(estado.retenido!)}',
                style: TextStyle(color: c.textMuted)),
          ),
        const SizedBox(height: 12),
        // Única acción rellena de la pantalla.
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
          onPressed: alAbonar,
          child: const Text('Registrar abono'),
        ),
        const SizedBox(height: 16),
        const TituloSeccion('Movimientos'),
        if (estado.movimientos.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
                child: Text('Todavía no hay movimientos.',
                    style: TextStyle(color: c.textMuted))),
          ),
        for (final m in estado.movimientos)
          _TarjetaMovimiento(
              pacienteId: pacienteId,
              movimiento: m,
              fecha: fechaCorta(zona.local(m.fecha))),
      ],
    );
  }
}

class _TarjetaMovimiento extends ConsumerWidget {
  const _TarjetaMovimiento(
      {required this.pacienteId, required this.movimiento, required this.fecha});
  final String pacienteId;
  final MovimientoCuenta movimiento;
  final String fecha;

  void _refrescar(WidgetRef ref) {
    ref.invalidate(estadoCuentaProvider(pacienteId));
    ref.invalidate(perfilProvider(pacienteId));
  }

  Future<void> _adjuntar(BuildContext context, WidgetRef ref) async {
    final ok = await context.push<bool>(
        '/pacientes/$pacienteId/cuenta/pagos/${movimiento.pagoId}/comprobante');
    if (ok == true && context.mounted) {
      _refrescar(ref);
      avisar(context, 'Comprobante adjuntado.');
    }
  }

  Future<void> _anular(BuildContext context, WidgetRef ref) async {
    final r = await dialogoAnularPago(context, movimiento, fecha);
    if (r == null || !context.mounted) return;
    _refrescar(ref);
    avisar(
        context,
        r == ResultadoAnulacion.anulado
            ? 'Pago anulado.'
            : 'Este pago ya cambió. Se actualizó la lista.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dc;
    final m = movimiento;
    final rol = ref.watch(rolActualProvider) ?? Rol.asistente;
    final anulado = m.estado == 'ANULADO';
    // Pagos y abonos restan: signo en el texto (nunca solo color).
    final monto = m.esCobro ? quetzales(m.monto) : '−${quetzales(m.monto)}';
    final concepto = conceptoMovimiento(m);
    final estado = etiquetaEstadoMovimiento(m.estado);
    final cubierto = m.cubiertoPorAbono;
    final tachado = anulado ? TextDecoration.lineThrough : null;
    final saldo = etiquetaSaldo(m.saldoAcumulado, quetzales);
    // Acciones por fila de pago (contrato §5): ver y adjuntar, cualquier rol; reemplazar y anular, solo gestores.
    final puedeVer = m.esPago && m.comprobanteArchivoId != null;
    final puedeAdjuntar = m.esPago && !m.pagoAnulado && (!m.tieneComprobante || rol.esGestor);
    final puedeAnular = m.esPago && !m.pagoAnulado && m.pagoVersion != null && rol.esGestor;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: c.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: c.divider)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Semantics(
            container: true,
            label:
                '$fecha. $concepto. $estado.${m.tieneComprobante ? ' Con comprobante.' : ''} ${m.esCobro ? '' : 'Menos '}${quetzales(m.monto)}. Saldo acumulado: $saldo.',
            excludeSemantics: true,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                        child: Text('$fecha · $concepto',
                            style: TextStyle(
                                fontWeight: FontWeight.w600,
                                decoration: tachado))),
                    Text(monto,
                        style: TextStyle(
                            decoration: tachado,
                            fontFeatures: const [FontFeature.tabularFigures()])),
                  ]),
                  const SizedBox(height: 2),
                  Text(estado, style: TextStyle(color: c.textMuted)),
                  if (m.esPago && m.tieneComprobante)
                    Text('Con comprobante',
                        style: TextStyle(color: c.textMuted)),
                  if (cubierto != null && cubierto > 0)
                    Text('Cubierto con abono: ${quetzales(cubierto)}',
                        style: TextStyle(color: c.textMuted)),
                  for (final e in m.motivos.entries)
                    Text('${etiquetaMotivo(e.key)}: ${e.value}',
                        style: TextStyle(color: c.textMuted)),
                  const SizedBox(height: 4),
                  Text('Saldo acumulado: $saldo',
                      style: TextStyle(color: c.textMuted)),
                ]),
          ),
          if (puedeVer || puedeAdjuntar || puedeAnular)
            Wrap(spacing: 8, children: [
              if (puedeVer)
                TextButton(
                    style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                    onPressed: () => context.push(
                        '/pacientes/$pacienteId/cuenta/comprobante/${m.comprobanteArchivoId}'),
                    child: const Text('Ver comprobante')),
              if (puedeAdjuntar)
                TextButton(
                    style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                    onPressed: () => _adjuntar(context, ref),
                    child: Text(m.tieneComprobante
                        ? 'Reemplazar comprobante'
                        : 'Adjuntar comprobante')),
              if (puedeAnular)
                TextButton(
                    style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        foregroundColor: c.error),
                    onPressed: () => _anular(context, ref),
                    child: const Text('Anular pago')),
            ]),
        ]),
      ),
    );
  }
}
