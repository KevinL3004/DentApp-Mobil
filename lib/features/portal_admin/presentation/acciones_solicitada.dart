import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_error.dart';
import '../../../core/theme/app_colors.dart';
import '../../agenda/data/agenda_datos.dart';
import '../../agenda/data/agenda_providers.dart';
import '../../agenda/domain/modelos.dart';
import '../../pacientes/domain/idempotencia.dart';
import '../../pacientes/presentation/widgets_expediente.dart';
import '../data/portal_admin_providers.dart';
import '../domain/errores_portal_admin.dart';

/// Acciones sobre una cita `SOLICITADA` (pedida desde el portal). Son **solo REST**: no viajan por el
/// push de la agenda ni se encolan. La cita local se actualiza con el siguiente pull (se dispara uno al
/// terminar). La cita nunca cambia sola: estas dos acciones son la única salida.

enum ResultadoSolicitada { hecho, yaResuelto }

void _sincronizar(WidgetRef ref) {
  try {
    unawaited(ref
        .read(syncServiceProvider)
        .sincronizar()
        .then((_) {}, onError: (_) {}));
  } catch (_) {
    // El pull es solo para refrescar la cita local; el próximo disparador de sincronización lo hará.
  }
}

/// «Aceptar sin pago»: la cita queda CONFIRMADA y la reserva queda pendiente en el estado de cuenta.
Future<ResultadoSolicitada?> aceptarSinPago(
    BuildContext context, WidgetRef ref, Cita cita) async {
  final r = await showDialog<ResultadoSolicitada>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DialogoAceptar(cita: cita));
  if (r != null) {
    ref.read(bandejaPortalProvider.notifier).cargar();
    _sincronizar(ref);
  }
  return r;
}

/// «Rechazar solicitud» (cancelar la cita apartada): motivo del catálogo; se avisa al paciente y la
/// reserva sin pagar se anula (pagada, queda como saldo a favor).
Future<ResultadoSolicitada?> rechazarSolicitud(
    BuildContext context, WidgetRef ref, Cita cita, DatosAgenda d) async {
  final r = await showDialog<ResultadoSolicitada>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DialogoRechazarSolicitud(
          cita: cita, motivos: d.entradasDe('MOTIVO_CANCELACION')));
  if (r != null) {
    ref.read(bandejaPortalProvider.notifier).cargar();
    _sincronizar(ref);
  }
  return r;
}

class _DialogoAceptar extends ConsumerStatefulWidget {
  const _DialogoAceptar({required this.cita});
  final Cita cita;

  @override
  ConsumerState<_DialogoAceptar> createState() => _DialogoAceptarState();
}

class _DialogoAceptarState extends ConsumerState<_DialogoAceptar> {
  final _op = IdempotenciaOp();
  String? _error;
  bool _enviando = false;

  Future<void> _aceptar() async {
    setState(() {
      _enviando = true;
      _error = null;
    });
    final c = widget.cita;
    final opId = _op.para({'c': c.id, 'v': c.version});
    try {
      await ref
          .read(portalAdminApiProvider)
          .aceptarSinPago(c.id, opId: opId, versionEsperada: c.version);
    } catch (e) {
      final f = ApiFallo.desde(e);
      if (f.statusCode != null &&
          f.statusCode! < 500 &&
          f.tipo != FalloTipo.demasiadosIntentos) _op.rechazada();
      if (!mounted) return;
      if (yaResuelto(f) && f.codigo != 'COMPROBANTE_PENDIENTE') {
        Navigator.pop(context, ResultadoSolicitada.yaResuelto);
        return;
      }
      setState(() {
        _enviando = false;
        _error = mensajeAceptarSinPago(f);
      });
      return;
    }
    if (mounted) Navigator.pop(context, ResultadoSolicitada.hecho);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Aceptar sin pago'),
        content: SingleChildScrollView(
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                    'La cita queda confirmada y la reserva queda pendiente en el estado de cuenta.'),
                if (_error != null)
                  Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: AvisoExpediente(_error!, tipo: TipoAviso.error)),
              ]),
        ),
        actions: [
          TextButton(
              onPressed: _enviando ? null : () => Navigator.pop(context),
              child: const Text('Cancelar')),
          FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(96, 48)),
              onPressed: _enviando ? null : _aceptar,
              child: Text(_enviando ? 'Aceptando…' : 'Aceptar')),
        ],
      );
}

class _DialogoRechazarSolicitud extends ConsumerStatefulWidget {
  const _DialogoRechazarSolicitud({required this.cita, required this.motivos});
  final Cita cita;
  final List<Entrada> motivos;

  @override
  ConsumerState<_DialogoRechazarSolicitud> createState() =>
      _DialogoRechazarSolicitudState();
}

class _DialogoRechazarSolicitudState
    extends ConsumerState<_DialogoRechazarSolicitud> {
  final _op = IdempotenciaOp();
  final _texto = TextEditingController();
  String? _motivoId;
  String? _error;
  bool _enviando = false;

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  bool get _pideTexto =>
      widget.motivos.where((m) => m.id == _motivoId).firstOrNull?.pideTexto ==
      true;

  Future<void> _rechazar() async {
    final motivo = _motivoId;
    if (motivo == null) return setState(() => _error = 'Elige el motivo.');
    if (_pideTexto && _texto.text.trim().isEmpty) {
      return setState(() => _error = 'Cuéntanos el motivo.');
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    final c = widget.cita;
    final texto = _pideTexto ? _texto.text.trim() : null;
    final opId = _op.para({'c': c.id, 'v': c.version, 'm': motivo, 't': texto});
    try {
      await ref.read(portalAdminApiProvider).rechazarSolicitud(c.id,
          opId: opId,
          versionEsperada: c.version,
          motivoCancelacionId: motivo,
          motivoTexto: texto);
    } catch (e) {
      final f = ApiFallo.desde(e);
      if (f.statusCode != null &&
          f.statusCode! < 500 &&
          f.tipo != FalloTipo.demasiadosIntentos) _op.rechazada();
      if (!mounted) return;
      if (yaResuelto(f)) {
        Navigator.pop(context, ResultadoSolicitada.yaResuelto);
        return;
      }
      setState(() {
        _enviando = false;
        _error = mensajeRechazarSolicitud(f);
      });
      return;
    }
    if (mounted) Navigator.pop(context, ResultadoSolicitada.hecho);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return AlertDialog(
      title: const Text('Rechazar solicitud'),
      content: SingleChildScrollView(
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                  'Se cancela la cita y se avisa al paciente. La reserva sin pagar se anula; si ya estaba pagada, queda como saldo a favor.'),
              if (_error != null)
                Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: AvisoExpediente(_error!, tipo: TipoAviso.error)),
              const SizedBox(height: 8),
              const Text('Motivo'),
              for (final m in widget.motivos)
                ListTile(
                  minVerticalPadding: 12,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                      _motivoId == m.id
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      color: c.primary),
                  title: Text(m.nombre),
                  onTap:
                      _enviando ? null : () => setState(() => _motivoId = m.id),
                ),
              if (_pideTexto)
                TextField(
                    controller: _texto,
                    maxLength: 200,
                    decoration: const InputDecoration(
                        labelText: 'Cuéntanos el motivo')),
              Text('Anota solo la razón de la cancelación, sin datos de salud.',
                  style: TextStyle(color: c.textMuted)),
            ]),
      ),
      actions: [
        TextButton(
            onPressed: _enviando ? null : () => Navigator.pop(context),
            child: const Text('Cancelar')),
        FilledButton(
          style: FilledButton.styleFrom(
              minimumSize: const Size(96, 48),
              backgroundColor: c.error,
              foregroundColor: c.onPrimary),
          onPressed: _enviando ? null : _rechazar,
          child: Text(_enviando ? 'Rechazando…' : 'Rechazar solicitud'),
        ),
      ],
    );
  }
}
