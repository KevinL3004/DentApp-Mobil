import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../auth/presentation/widgets/auth_widgets.dart';
import '../../auth/auth_providers.dart' show relojProvider;
import '../data/agenda_datos.dart';
import '../data/agenda_providers.dart';
import '../data/comandos.dart';
import '../domain/cobros.dart';
import '../domain/errores.dart';
import '../domain/formato.dart';
import '../domain/modelos.dart';
import 'widgets_agenda.dart';

/// Ejecuta un comando y muestra el resultado con los textos de la spec. Devuelve `true` si
/// quedó aplicado o guardado en el teléfono.
Future<bool> ejecutarYAvisar(
  BuildContext context,
  WidgetRef ref,
  Future<ResultadoComando> Function() accion, {
  required String exito,
  DatosAgenda? datos,
  void Function(String)? alError,
}) async {
  final rol = ref.read(rolActualProvider) ?? Rol.asistente;
  try {
    final r = await accion();
    if (!context.mounted) return r.ok;
    if (r.estado == EstadoComando.rechazada) {
      final t = textoError(r.codigo,
          esGestor: rol.esGestor,
          detalle: r.resultadoOp?.detalle,
          aLocal: datos?.zona.local);
      alError != null ? alError(t) : avisar(context, t);
      return false;
    }
    avisar(
        context,
        r.estado == EstadoComando.guardadaLocal
            ? 'Guardado en este teléfono. Se enviará cuando haya conexión.'
            : exito);
    return true;
  } on ComandoInvalido catch (e) {
    if (!context.mounted) return false;
    final t = textoError(e.codigo, esGestor: rol.esGestor);
    alError != null ? alError(t) : avisar(context, t);
    return false;
  }
}

/// Hoja con un formulario simple: campos, validación y botón principal.
class _Hoja extends StatelessWidget {
  const _Hoja(
      {required this.hijos,
      required this.boton,
      required this.alGuardar,
      this.peligro = false,
      this.error});
  final List<Widget> hijos;
  final String boton;
  final VoidCallback alGuardar;
  final bool peligro;
  final String? error;
  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ...hijos,
        if (error != null)
          Padding(
              padding: const EdgeInsets.only(top: 8),
              child: BannerMensaje(error!, tipo: TipoBanner.error)),
        const SizedBox(height: 16),
        FilledButton(
          style: peligro
              ? FilledButton.styleFrom(
                  backgroundColor: context.dc.error,
                  foregroundColor: Theme.of(context).colorScheme.onError)
              : null,
          onPressed: alGuardar,
          child: Text(boton),
        ),
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Volver')),
      ]);
}

Future<bool> hojaConfirmarCita(
    BuildContext context, WidgetRef ref, Cita c) async {
  bool? asistira;
  String? medio;
  final just = TextEditingController();
  String? error;
  final r = await hojaInferior<bool>(context,
      titulo: 'Confirmar cita',
      cuerpo: (ctx) => StatefulBuilder(builder: (ctx, set) {
            return _Hoja(
              boton: 'Guardar',
              error: error,
              alGuardar: () async {
                if (asistira == null) {
                  return set(() => error = 'Elige qué respondió el paciente.');
                }
                if (medio == null) {
                  return set(() => error = 'Elige cómo lo supiste.');
                }
                final ok = await ejecutarYAvisar(
                    ctx,
                    ref,
                    () => ref.read(comandosProvider).confirmarCita(c.id,
                        asistira: asistira!,
                        medio: medio!,
                        justificacion: just.text),
                    exito: asistira!
                        ? 'Cita confirmada.'
                        : 'Respuesta guardada. La cita sigue agendada.',
                    alError: (t) => set(() => error = t));
                if (ok && ctx.mounted) Navigator.pop(ctx, true);
              },
              hijos: [
                const Text('¿Qué respondió el paciente?'),
                const SizedBox(height: 8),
                SegmentedButton<bool>(
                  emptySelectionAllowed: true,
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: true, label: Text('Asistirá')),
                    ButtonSegment(value: false, label: Text('No asistirá'))
                  ],
                  selected: asistira == null ? {} : {asistira!},
                  onSelectionChanged: (s) =>
                      set(() => asistira = s.isEmpty ? null : s.first),
                ),
                const SizedBox(height: 12),
                const Text('¿Cómo lo supiste?'),
                for (final m in const [
                  ('LLAMADA', 'Llamada'),
                  ('WHATSAPP', 'WhatsApp'),
                  ('EN_PERSONA', 'En persona')
                ])
                  ListTile(
                    minVerticalPadding: 12,
                    leading: Icon(
                        medio == m.$1
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        color: context.dc.primary),
                    title: Text(m.$2),
                    onTap: () => set(() => medio = m.$1),
                  ),
                if (asistira == false)
                  TextField(
                      controller: just,
                      maxLength: 300,
                      decoration: const InputDecoration(
                          labelText: '¿Qué dijo? (opcional)',
                          helperText: 'Sin datos de salud.')),
              ],
            );
          }));
  just.dispose();
  return r ?? false;
}

Future<bool> hojaNoAsistio(
    BuildContext context, WidgetRef ref, Cita c, DatosAgenda d) async {
  final just = TextEditingController();
  final anticipo =
      d.cargosDeCita(c.id).where((x) => x.tipo == 'ANTICIPO').firstOrNull;
  final pagado = anticipo != null && pagadoDe(d, anticipo) > 0;
  // RESERVA pagada: la clínica la conserva y **reemplaza** el cobro por no asistir (contrato §6).
  final reserva = d
      .cargosDeCita(c.id)
      .where((x) =>
          x.tipo == 'RESERVA' &&
          (x.estado == 'PENDIENTE' || x.estado == 'PAGADO') &&
          !x.aplicadoComoAbono)
      .firstOrNull;
  final regla = reglaPerdidaCita(CausaPerdida.noAsistio,
      tipo: reserva?.tipo,
      conPagoVigente: reserva != null && pagadoDe(d, reserva) > 0);
  final r = await hojaInferior<bool>(context,
      titulo: 'Marcar «No asistió»',
      cuerpo: (ctx) => _Hoja(
            boton: 'Marcar «No asistió»',
            alGuardar: () async {
              final ok = await ejecutarYAvisar(
                  ctx,
                  ref,
                  () => ref
                      .read(comandosProvider)
                      .noAsistio(c.id, justificacion: just.text),
                  exito:
                      'Marcada como «No asistió». Quedó un cobro pendiente de ${quetzales(d.clinica.montoCancelacion)}.');
              if (ok && ctx.mounted) Navigator.pop(ctx, true);
            },
            hijos: [
              BannerMensaje(regla.generaCancelacion
                  ? 'Se generará un cobro de ${quetzales(d.clinica.montoCancelacion)} por no asistir.'
                      '${pagado ? ' El anticipo ya estaba pagado: la clínica lo conserva.' : anticipo != null ? ' El anticipo pendiente se anulará.' : reserva != null ? ' La reserva pendiente se anulará.' : ''}'
                  : 'No se genera cobro por no asistir: la reserva de ${quetzales(reserva!.monto)} ya está pagada y la clínica la conserva (no se devuelve).'),
              const SizedBox(height: 12),
              TextField(
                  controller: just,
                  maxLength: 300,
                  decoration: const InputDecoration(
                      labelText: '¿Qué dijo el paciente? (opcional)')),
            ],
          ));
  just.dispose();
  return r ?? false;
}

int pagadoDe(DatosAgenda d, Cargo c) => pagado(d.pagos(), c.id);

Future<bool> hojaCancelar(
    BuildContext context, WidgetRef ref, Cita c, DatosAgenda d, Rol rol) async {
  bool clinica = false;
  bool sinCobro = false;
  String? motivoId;
  final texto = TextEditingController();
  final motivoSin = TextEditingController();
  String? error;
  final motivos = d.entradasDe('MOTIVO_CANCELACION');
  final anticipo = d
      .cargosDeCita(c.id)
      .where((x) =>
          x.tipo == 'ANTICIPO' &&
          (x.estado == 'PENDIENTE' || x.estado == 'PAGADO'))
      .firstOrNull;
  final reserva = d
      .cargosDeCita(c.id)
      .where((x) =>
          x.tipo == 'RESERVA' &&
          (x.estado == 'PENDIENTE' || x.estado == 'PAGADO') &&
          !x.aplicadoComoAbono)
      .firstOrNull;
  final reservaPagada = reserva != null && pagadoDe(d, reserva) > 0;
  final r = await hojaInferior<bool>(context,
      titulo: 'Cancelar cita',
      cuerpo: (ctx) => StatefulBuilder(builder: (ctx, set) {
            final esOtro =
                motivos.where((m) => m.id == motivoId).firstOrNull?.pideTexto ==
                    true;
            return _Hoja(
              boton: 'Cancelar cita',
              peligro: true,
              error: error,
              alGuardar: () async {
                if (motivoId == null) {
                  return set(() => error = 'Elige el motivo.');
                }
                if (esOtro && texto.text.trim().isEmpty) {
                  return set(() => error = 'Cuéntanos el motivo.');
                }
                if (sinCobro && motivoSin.text.trim().isEmpty) {
                  return set(() => error = 'Escribe el motivo para no cobrar.');
                }
                final ok = await ejecutarYAvisar(
                    ctx,
                    ref,
                    () => ref.read(comandosProvider).cancelarCita(c.id,
                        canceladaPorClinica: clinica,
                        motivoCancelacionId: motivoId!,
                        motivoTexto: esOtro ? texto.text : null,
                        sinCobroMotivo:
                            sinCobro && !clinica ? motivoSin.text : null),
                    exito: 'Cita cancelada.',
                    alError: (t) => set(() => error = t));
                if (ok && ctx.mounted) Navigator.pop(ctx, true);
              },
              hijos: [
                const Text('¿Quién cancela?'),
                ListTile(
                    minVerticalPadding: 12,
                    leading: Icon(
                        !clinica
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        color: context.dc.primary),
                    title: const Text('El paciente'),
                    onTap: () => set(() => clinica = false)),
                if (rol.esGestor)
                  ListTile(
                      minVerticalPadding: 12,
                      leading: Icon(
                          clinica
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          color: context.dc.primary),
                      title: const Text('La clínica'),
                      onTap: () => set(() {
                            clinica = true;
                            sinCobro = false;
                          })),
                const SizedBox(height: 8),
                const Text('Motivo'),
                for (final m in motivos)
                  ListTile(
                      minVerticalPadding: 12,
                      leading: Icon(
                          motivoId == m.id
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          color: context.dc.primary),
                      title: Text(m.nombre),
                      onTap: () => set(() => motivoId = m.id)),
                if (esOtro)
                  TextField(
                      controller: texto,
                      maxLength: 200,
                      decoration: const InputDecoration(
                          labelText: 'Cuéntanos el motivo')),
                Text(
                    'Anota solo la razón de la cancelación, sin datos de salud.',
                    style: TextStyle(color: context.dc.textMuted)),
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: BannerMensaje(clinica
                      ? 'No se cobra cuando cancela la clínica.'
                      : sinCobro
                          ? 'No se generará cobro.'
                          : reservaPagada
                              ? 'No se genera cobro por cancelación: la reserva ya pagada reemplaza ese cobro.'
                              : 'Cobro por cancelación: ${quetzales(d.clinica.montoCancelacion)}. Quedará pendiente de pago.'),
                ),
                if (rol.esGestor && !clinica) ...[
                  SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Sin cobro (fuerza mayor)'),
                      value: sinCobro,
                      onChanged: (v) => set(() => sinCobro = v)),
                  if (sinCobro)
                    TextField(
                        controller: motivoSin,
                        maxLength: 200,
                        decoration: const InputDecoration(
                            labelText: 'Motivo para no cobrar (obligatorio)')),
                ],
                if (reserva != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(clinica
                        ? (reservaPagada
                            ? 'La reserva de ${quetzales(reserva.monto)} queda como saldo a favor del paciente.'
                            : 'La reserva pendiente de ${quetzales(reserva.monto)} se anulará.')
                        : reservaPagada
                            ? 'La reserva de ${quetzales(reserva.monto)} ya está pagada. La clínica la conserva: no se devuelve.'
                            : 'La reserva pendiente de ${quetzales(reserva.monto)} se anulará.'),
                  ),
                if (anticipo != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(clinica
                        ? 'El anticipo de ${quetzales(anticipo.monto)} no cambia: sirve para la siguiente cita del paciente.'
                        : anticipo.estado == 'PAGADO' ||
                                pagadoDe(d, anticipo) > 0
                            ? 'El anticipo de ${quetzales(anticipo.monto)} ya está pagado. La clínica lo conserva: no se devuelve.'
                            : 'El anticipo pendiente de ${quetzales(anticipo.monto)} se anulará.'),
                  ),
              ],
            );
          }));
  texto.dispose();
  motivoSin.dispose();
  return r ?? false;
}

Future<bool> hojaCorregirEstado(
    BuildContext context, WidgetRef ref, Cita c) async {
  String? nuevo;
  bool? clinica; // quién canceló, solo al pasar a CANCELADA
  final motivo = TextEditingController();
  String? error;
  final r = await hojaInferior<bool>(context,
      titulo: 'Corregir estado',
      cuerpo: (ctx) => StatefulBuilder(builder: (ctx, set) {
            return _Hoja(
              boton: 'Corregir estado',
              error: error,
              alGuardar: () async {
                if (nuevo == null) {
                  return set(() => error = 'Elige el estado nuevo.');
                }
                if (nuevo == 'CANCELADA' && clinica == null) {
                  return set(() => error = 'Elige quién canceló.');
                }
                if (motivo.text.trim().isEmpty) {
                  return set(
                      () => error = 'Escribe el motivo de la corrección.');
                }
                final ok = await ejecutarYAvisar(
                    ctx,
                    ref,
                    () => ref.read(comandosProvider).corregirEstado(c.id,
                        estadoNuevo: nuevo!,
                        motivo: motivo.text,
                        canceladaPorClinica: clinica == true),
                    exito: 'Estado corregido.',
                    alError: (t) => set(() => error = t));
                if (ok && ctx.mounted) Navigator.pop(ctx, true);
              },
              hijos: [
                Text(
                    'La cita está en «${estadoVisual(c.estado).$2}». ¿A cuál quieres pasarla?'),
                for (final e in const [
                  'AGENDADA',
                  'CONFIRMADA',
                  'ATENDIDA',
                  'NO_ASISTIO',
                  'CANCELADA'
                ])
                  if (e != c.estado)
                    ListTile(
                        minVerticalPadding: 12,
                        leading: Icon(
                            nuevo == e
                                ? Icons.radio_button_checked
                                : Icons.radio_button_unchecked,
                            color: context.dc.primary),
                        title: Text(estadoVisual(e).$2),
                        onTap: () => set(() => nuevo = e)),
                if (nuevo == 'CANCELADA') ...[
                  const Text('¿Quién canceló?'),
                  ListTile(
                      minVerticalPadding: 12,
                      leading: Icon(
                          clinica == false
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          color: context.dc.primary),
                      title: const Text('El paciente'),
                      onTap: () => set(() => clinica = false)),
                  ListTile(
                      minVerticalPadding: 12,
                      leading: Icon(
                          clinica == true
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          color: context.dc.primary),
                      title: const Text('La clínica'),
                      onTap: () => set(() => clinica = true)),
                  Text(clinica == true
                      ? 'No se cobra cuando cancela la clínica y el anticipo no cambia.'
                      : 'Se generará el cobro por cancelación.'),
                ],
                TextField(
                    controller: motivo,
                    maxLength: 200,
                    decoration: const InputDecoration(
                        labelText: 'Motivo de la corrección (obligatorio)',
                        helperText: 'Queda registrado para auditoría.')),
                if (c.estado == 'NO_ASISTIO' || c.estado == 'CANCELADA')
                  const Text('El cobro pendiente de esta cita se anulará.'),
              ],
            );
          }));
  motivo.dispose();
  return r ?? false;
}

Future<bool> hojaRegistrarPago(BuildContext context, WidgetRef ref, Cargo cargo,
    DatosAgenda d, Rol rol) async {
  final falta = faltaDe(cargo, d.pagos());
  final monto = TextEditingController(text: falta > 0 ? montoApi(falta) : '');
  final ref_ = TextEditingController();
  String medio = 'EFECTIVO';
  String? error;
  final r = await hojaInferior<bool>(context,
      titulo: 'Registrar pago',
      cuerpo: (ctx) => StatefulBuilder(builder: (ctx, set) {
            final m = parseQuetzales(monto.text);
            return _Hoja(
              boton: 'Guardar pago',
              error: error,
              alGuardar: () async {
                if (monto.text.trim().isEmpty) {
                  return set(() => error = 'Escribe el monto.');
                }
                if (m == null) {
                  return set(() => error =
                      'Usa solo números con hasta 2 decimales, por ejemplo 200.00.');
                }
                if (m <= 0) {
                  return set(() => error = 'El monto debe ser mayor que cero.');
                }
                if (medio != 'EFECTIVO' && ref_.text.trim().isEmpty) {
                  return set(() =>
                      error = 'Escribe el número de referencia o de boleta.');
                }
                final ok = await ejecutarYAvisar(
                    ctx,
                    ref,
                    () => ref.read(comandosProvider).registrarPago(
                        cargoId: cargo.id,
                        montoCentavos: m,
                        medio: medio,
                        referencia: ref_.text,
                        pagadoEn: ref.read(relojProvider)().toUtc()),
                    exito: m >= falta
                        ? 'Pago guardado. El cobro quedó pagado.'
                        : 'Pago guardado.',
                    alError: (t) => set(() => error = t));
                if (ok && ctx.mounted) Navigator.pop(ctx, true);
              },
              hijos: [
                Text(
                    '${tituloCargo(cargo)} · Falta ${quetzales(falta < 0 ? 0 : falta)}'),
                const SizedBox(height: 12),
                TextField(
                  controller: monto,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))
                  ],
                  decoration: const InputDecoration(
                      labelText: 'Monto (obligatorio)', prefixText: 'Q '),
                  onChanged: (_) => set(() {}),
                ),
                if (m != null && m > falta && falta > 0)
                  Text(
                      'Pagan ${quetzales(m - falta)} más de lo que falta. Ese resto queda como saldo a favor.')
                else if (m != null && m < falta)
                  Text('Quedará pendiente ${quetzales(falta - m)}.'),
                const SizedBox(height: 8),
                const Text('¿Cómo pagó?'),
                for (final o in const [
                  ('EFECTIVO', 'Efectivo'),
                  ('TRANSFERENCIA', 'Transferencia'),
                  ('DEPOSITO', 'Depósito'),
                  ('TARJETA', 'Tarjeta'),
                  ('OTRO', 'Otro')
                ])
                  ListTile(
                      minVerticalPadding: 8,
                      leading: Icon(
                          medio == o.$1
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          color: context.dc.primary),
                      title: Text(o.$2),
                      onTap: () => set(() => medio = o.$1)),
                TextField(
                  controller: ref_,
                  maxLength: 60,
                  decoration: InputDecoration(
                      labelText: medio == 'EFECTIVO'
                          ? 'Número de referencia o boleta'
                          : 'Número de referencia o boleta (obligatorio)'),
                ),
              ],
            );
          }));
  monto.dispose();
  ref_.dispose();
  return r ?? false;
}

String tituloCargo(Cargo c) => switch (c.origen) {
      'PACIENTE_NUEVO' => 'Anticipo de paciente nuevo',
      'NO_ASISTIO' => 'Cobro por no asistir',
      'REPROGRAMACION_COMO_CANCELACION' =>
        'Cobro por reprogramar como cancelación',
      'RESERVA_PORTAL' => 'Reserva de cita del portal',
      _ => c.tipo == 'ANTICIPO'
          ? 'Anticipo de paciente nuevo'
          : c.tipo == 'RESERVA'
              ? 'Reserva de cita'
              : 'Cobro por cancelación',
    };

Future<bool> hojaMotivo(
  BuildContext context,
  WidgetRef ref, {
  required String titulo,
  required String boton,
  required Future<ResultadoComando> Function(String motivo) accion,
  required String exito,
  String? texto,
  bool peligro = false,
  Widget? extra,
}) async {
  final motivo = TextEditingController();
  String? error;
  final r = await hojaInferior<bool>(context,
      titulo: titulo,
      cuerpo: (ctx) => StatefulBuilder(
          builder: (ctx, set) => _Hoja(
                boton: boton,
                peligro: peligro,
                error: error,
                alGuardar: () async {
                  if (motivo.text.trim().isEmpty) {
                    return set(() => error = 'Escribe el motivo.');
                  }
                  final ok = await ejecutarYAvisar(
                      ctx, ref, () => accion(motivo.text),
                      exito: exito, alError: (t) => set(() => error = t));
                  if (ok && ctx.mounted) Navigator.pop(ctx, true);
                },
                hijos: [
                  if (texto != null) Text(texto),
                  if (extra != null) extra,
                  const SizedBox(height: 8),
                  TextField(
                      controller: motivo,
                      maxLength: 200,
                      decoration: const InputDecoration(
                          labelText: 'Motivo (obligatorio)')),
                ],
              )));
  motivo.dispose();
  return r ?? false;
}

Future<bool> hojaCambiarMonto(
    BuildContext context, WidgetRef ref, Cargo c) async {
  final monto = TextEditingController(text: montoApi(c.monto));
  final motivo = TextEditingController();
  String? error;
  final r = await hojaInferior<bool>(context,
      titulo: 'Cambiar el monto',
      cuerpo: (ctx) => StatefulBuilder(
          builder: (ctx, set) => _Hoja(
                boton: 'Guardar monto',
                error: error,
                alGuardar: () async {
                  final m = parseQuetzales(monto.text);
                  if (monto.text.trim().isEmpty) {
                    return set(() => error = 'Escribe el nuevo monto.');
                  }
                  if (m == null) {
                    return set(() => error =
                        'Usa solo números con hasta 2 decimales, por ejemplo 200.00.');
                  }
                  if (motivo.text.trim().isEmpty) {
                    return set(() => error = 'Escribe el motivo.');
                  }
                  final ok = await ejecutarYAvisar(
                      ctx,
                      ref,
                      () => ref.read(comandosProvider).ajustarCargo(c.id,
                          montoCentavos: m, motivo: motivo.text),
                      exito: 'Monto cambiado.',
                      alError: (t) => set(() => error = t));
                  if (ok && ctx.mounted) Navigator.pop(ctx, true);
                },
                hijos: [
                  TextField(
                      controller: monto,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                          labelText: 'Monto nuevo', prefixText: 'Q ')),
                  TextField(
                      controller: motivo,
                      maxLength: 200,
                      decoration: const InputDecoration(
                          labelText: 'Motivo (obligatorio)')),
                ],
              )));
  monto.dispose();
  motivo.dispose();
  return r ?? false;
}
