import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../auth/auth_providers.dart';
import '../../auth/presentation/widgets/auth_widgets.dart';
import '../data/agenda_datos.dart';
import '../data/agenda_providers.dart';
import '../domain/cobros.dart';
import '../domain/formato.dart';
import '../domain/modelos.dart';
import '../domain/transiciones.dart';
import '../../portal_admin/presentation/acciones_solicitada.dart' as solicitada;
import '../../portal/presentation/widgets_portal.dart' show PantallaProtegida;
import 'hojas_cita.dart';
import 'widgets_agenda.dart';

/// Detalle de la cita con las acciones según rol, estado y hora (AG-09, 34…40).
class CitaDetallePage extends ConsumerWidget {
  const CitaDetallePage({super.key, required this.citaId});
  final String citaId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(datosAgendaProvider);
    final rol = ref.watch(rolActualProvider) ?? Rol.asistente;
    final ahora = ref.watch(relojProvider)().toUtc();
    final cita = d.cita(citaId);
    if (cita == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Cita')),
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('No encontramos esta cita.'),
            TextButton(
                onPressed: () => context.go('/agenda'),
                child: const Text('Volver a la agenda')),
          ]),
        ),
      );
    }
    final z = d.zona;
    final paciente = d.paciente(cita.pacienteId);
    final acciones = accionesDeCita(cita, rol, ahora);
    final ini = z.local(cita.inicio), fin = z.local(cita.fin);
    final cargos = d.cargosDeCita(cita.id);
    final anticipoPend = cargos
        .where((c) =>
            (c.tipo == 'ANTICIPO' || c.tipo == 'RESERVA') &&
            c.estado == 'PENDIENTE' &&
            !c.aplicadoComoAbono)
        .firstOrNull;
    final nombreAnticipo =
        anticipoPend?.tipo == 'RESERVA' ? 'reserva' : 'anticipo';
    final conflictosSync = ref
        .watch(almacenAgendaProvider)
        .conflictos()
        .where((c) => c.entidadId == cita.id)
        .toList();

    Future<void> atender() async {
      if (anticipoPend != null) {
        final r = await showDialog<String>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(
                'Falta ${nombreAnticipo == 'reserva' ? 'la reserva' : 'el anticipo'}'),
            content: Text(
                'Esta cita tiene ${nombreAnticipo == 'reserva' ? 'una reserva pendiente' : 'un anticipo pendiente'} de ${quetzales(anticipoPend.monto)}. Puedes marcarla como atendida igual.'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(c, 'cancelar'),
                  child: const Text('Cancelar')),
              TextButton(
                  onPressed: () => Navigator.pop(c, 'atender'),
                  child: const Text('Marcar como atendida')),
              FilledButton(
                  style:
                      FilledButton.styleFrom(minimumSize: const Size(96, 48)),
                  onPressed: () => Navigator.pop(c, 'pagar'),
                  child: const Text('Registrar pago ahora')),
            ],
          ),
        );
        if (r == 'pagar' && context.mounted) {
          await hojaRegistrarPago(context, ref, anticipoPend, d, rol);
          return;
        }
        if (r != 'atender') return;
      }
      if (!context.mounted) return;
      await ejecutarYAvisar(
          context, ref, () => ref.read(comandosProvider).atenderCita(cita.id),
          exito: 'Cita marcada como atendida.', datos: d);
    }

    // Cargos, pagos y montos de reserva: sin capturas (FLAG_SECURE en Android).
    return PantallaProtegida(
        child: Scaffold(
      appBar: AppBar(
        title: const Text('Cita'),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Más acciones',
            onSelected: (v) {
              if (v == 'editar') {
                context.push('/agenda/citas/${cita.id}/editar');
              }
              if (v == 'ficha') {
                context.push('/pacientes/${cita.pacienteId}/datos');
              }
              if (v == 'corregir') hojaCorregirEstado(context, ref, cita);
            },
            itemBuilder: (_) => [
              if (acciones.puede(Accion.editar))
                const PopupMenuItem(value: 'editar', child: Text('Editar')),
              if (acciones.puede(Accion.corregirEstado))
                const PopupMenuItem(
                    value: 'corregir', child: Text('Corregir estado')),
              const PopupMenuItem(
                  value: 'ficha', child: Text('Ver expediente')),
            ],
          ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Semantics(
            header: true,
            child: Text(fechaLargaConAnio(ini),
                style: Theme.of(context).textTheme.titleLarge)),
        Text('${rangoHoras(ini, fin)} · ${duracion(cita.duracionMin)}'),
        const SizedBox(height: 8),
        Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [ChipEstado(cita.estado), ...marcasCita(cita)]),
        for (final k in conflictosSync)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const BannerMensaje('Tu cambio no se pudo aplicar.',
                      tipo: TipoBanner.aviso),
                  TextButton(
                      onPressed: () => context.push('/agenda/cambios/${k.id}'),
                      child: const Text('Revisar')),
                ]),
          ),
        if (cita.conflicto != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const BannerMensaje('Esta cita está en conflicto de horario.',
                      tipo: TipoBanner.aviso),
                  TextButton(
                      onPressed: () =>
                          context.push('/agenda/citas/${cita.id}/conflicto'),
                      child: const Text('Resolver')),
                ]),
          ),
        const SizedBox(height: 12),
        TarjetaSeccion(titulo: 'Paciente', children: [
          InkWell(
            onTap: () => context.push('/pacientes/${cita.pacienteId}/datos'),
            child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(paciente?.nombreCompleto ?? 'Paciente',
                    style: TextStyle(fontSize: 18, color: context.dc.primary))),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () =>
                  context.push('/pacientes/${cita.pacienteId}/datos'),
              child: const Text('Ver expediente'),
            ),
          ),
          if (paciente != null) Text(telefonoCompleto(paciente.telefono)),
          if (paciente?.esNuevo == true)
            const Padding(
                padding: EdgeInsets.only(top: 4),
                child: ChipAgenda('Paciente nuevo', Icons.fiber_new)),
        ]),
        TarjetaSeccion(titulo: 'Detalle', children: [
          FilaDato('Doctor', d.nombreDoctor(cita.doctorId)),
          if (d.sillon(cita.sillonId) != null)
            FilaDato('Sillón', d.sillon(cita.sillonId)!.nombre),
          FilaDato('Motivo',
              (cita.motivo?.isNotEmpty ?? false) ? cita.motivo! : 'Sin motivo'),
          FilaDato('Confirmación', _textoConfirmacion(cita, z.local)),
          if (cita.reprogramaciones > 0)
            FilaDato('Reprogramada',
                '${cita.reprogramaciones} ${cita.reprogramaciones == 1 ? 'vez' : 'veces'}'),
          if (cita.sobrecupo) FilaDato('Sobrecupo', cita.sobrecupoMotivo ?? ''),
          if (cita.creadoPorId != null && d.usuario(cita.creadoPorId!) != null)
            FilaDato('Creada por',
                '${d.usuario(cita.creadoPorId!)!.nombre}${cita.creadoEn != null ? ' el ${fechaCorta(z.local(cita.creadoEn!))}' : ''}'),
        ]),
        if (cita.esSolicitada) _TarjetaSolicitada(cita: cita, ahora: ahora),
        if (cita.avisoEstado != 'NO_REQUIERE') _TarjetaAviso(cita: cita, d: d),
        for (final c in cargos)
          _TarjetaCargo(cargo: c, d: d, rol: rol, cita: cita),
        const SizedBox(height: 8),
        ..._botones(context, ref, cita, acciones, rol, d, atender),
      ]),
    ));
  }

  String _textoConfirmacion(Cita c, DateTime Function(DateTime) local) {
    if (c.confirmacionRespuesta == 'SIN_RESPUESTA') return 'Sin confirmar';
    final medio = switch (c.confirmacionMedio) {
      'LLAMADA' => 'llamada',
      'WHATSAPP' => 'WhatsApp',
      'EN_PERSONA' => 'en persona',
      _ => ''
    };
    final en = c.confirmacionEn == null
        ? ''
        : ' el ${fechaCorta(local(c.confirmacionEn!))} a las ${hora12(local(c.confirmacionEn!))}';
    return c.confirmacionRespuesta == 'ASISTIRA'
        ? 'Confirmada por $medio$en'
        : 'Dijo que no asistirá (por $medio)';
  }

  List<Widget> _botones(BuildContext context, WidgetRef ref, Cita c,
      AccionesCita a, Rol rol, DatosAgenda d, Future<void> Function() atender) {
    final w = <Widget>[];
    var rellenos =
        0; // una sola acción rellena por pantalla; las demás, outline
    void primario(String t, VoidCallback f) => w.add(Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: rellenos++ == 0
            ? FilledButton(onPressed: f, child: Text(t))
            : OutlinedButton(onPressed: f, child: Text(t))));
    void secundario(String t, VoidCallback f) => w.add(Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: OutlinedButton(
            style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48)),
            onPressed: f,
            child: Text(t))));
    // SOLICITADA: solo se acepta sin pago o se rechaza (REST). Nunca atender, no asistió ni cancelar.
    if (c.esSolicitada) {
      Future<void> resolver(
          Future<solicitada.ResultadoSolicitada?> Function() accion,
          String exito) async {
        final r = await accion();
        if (!context.mounted || r == null) return;
        avisar(
            context,
            r == solicitada.ResultadoSolicitada.hecho
                ? exito
                : 'Otra persona ya resolvió esta cita. Se actualizó la agenda.');
      }

      if (a.puede(Accion.aceptarSinPago)) {
        primario(
            'Aceptar sin pago',
            () => resolver(() => solicitada.aceptarSinPago(context, ref, c),
                'Cita aceptada. La reserva quedó pendiente.'));
      }
      if (a.puede(Accion.rechazarSolicitud)) {
        secundario(
            'Rechazar solicitud',
            () => resolver(
                () => solicitada.rechazarSolicitud(context, ref, c, d),
                'Solicitud rechazada. Se avisó al paciente.'));
      }
      secundario('Comprobantes y portal', () => context.push('/agenda/portal'));
      return w;
    }
    if (a.puede(Accion.confirmar)) {
      primario('Confirmar cita', () => hojaConfirmarCita(context, ref, c));
    }
    if (a.puede(Accion.atender)) primario('Marcar como atendida', atender);
    if (!a.puede(Accion.confirmar) &&
        !a.puede(Accion.atender) &&
        a.puede(Accion.reprogramar)) {
      primario('Reprogramar',
          () => context.push('/agenda/citas/${c.id}/reprogramar'));
    } else if (a.puede(Accion.reprogramar)) {
      secundario('Reprogramar',
          () => context.push('/agenda/citas/${c.id}/reprogramar'));
    }
    if (a.puede(Accion.noAsistio)) {
      secundario('No asistió', () => hojaNoAsistio(context, ref, c, d));
    }
    if (a.puede(Accion.cancelar)) {
      secundario('Cancelar cita', () async {
        final ok = await hojaCancelar(context, ref, c, d, rol);
        if (ok && context.mounted) context.push('/agenda/citas/${c.id}/avisar');
      });
    }
    if (c.activa) {
      if (a.atenderDesde != null) {
        w.add(Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
                'Podrás marcarla como atendida desde las ${hora12(d.zona.local(a.atenderDesde!))}',
                style: TextStyle(color: context.dc.textMuted))));
      }
      if (a.noAsistioDesde != null) {
        w.add(Text(
            'Podrás marcar «No asistió» desde las ${hora12(d.zona.local(a.noAsistioDesde!))}',
            style: TextStyle(color: context.dc.textMuted)));
      }
    } else {
      primario('Agendar nueva cita',
          () => context.push('/agenda/citas/nueva?pacienteId=${c.pacienteId}'));
      if (a.puede(Accion.corregirEstado)) {
        secundario(
            'Corregir estado', () => hojaCorregirEstado(context, ref, c));
      }
      w.add(Text('Esta cita ya terminó. Para cambiarla, agenda una nueva.',
          style: TextStyle(color: context.dc.textMuted)));
    }
    return w;
  }
}

/// Explica en la cita qué es una SOLICITADA y qué la resuelve (nunca cambia sola, ni al pasar la hora).
class _TarjetaSolicitada extends StatelessWidget {
  const _TarjetaSolicitada({required this.cita, required this.ahora});
  final Cita cita;
  final DateTime ahora;
  @override
  Widget build(BuildContext context) {
    final pasada = !cita.inicio.isAfter(ahora);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        BannerMensaje(
            pasada
                ? 'Cita pedida desde el portal. Ya pasó la hora y sigue apartada: no se cancela sola. Acéptala o recházala.'
                : 'Cita pedida desde el portal. Ocupa el horario y no se cancela sola. Se confirma al validar el comprobante o al aceptarla sin pago.',
            tipo: pasada ? TipoBanner.aviso : TipoBanner.info),
      ]),
    );
  }
}

class _TarjetaAviso extends ConsumerWidget {
  const _TarjetaAviso({required this.cita, required this.d});
  final Cita cita;
  final DatosAgenda d;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (cita.avisoEstado == 'NOTIFICADO') {
      final medio = cita.avisoMedio == 'WHATSAPP'
          ? 'WhatsApp'
          : cita.avisoMedio == 'LLAMADA'
              ? 'llamada'
              : 'en persona';
      final en = cita.avisoEn == null
          ? ''
          : ' el ${fechaCorta(d.zona.local(cita.avisoEn!))} a las ${hora12(d.zona.local(cita.avisoEn!))}';
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(children: [
          Icon(Icons.check_circle_outline, color: context.dc.primary),
          const SizedBox(width: 8),
          Expanded(child: Text('Paciente avisado por $medio$en.'))
        ]),
      );
    }
    final texto = cita.avisoMotivo == 'REPROGRAMACION'
        ? 'Falta avisar al paciente que se movió su cita.'
        : 'Falta avisar al paciente que se canceló su cita.';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.warning_amber, color: context.dc.warning),
          const SizedBox(width: 8),
          Expanded(child: Text(texto))
        ]),
        const SizedBox(height: 8),
        OutlinedButton.icon(
            onPressed: () => context.push('/agenda/citas/${cita.id}/avisar'),
            icon: const Icon(Icons.chat),
            label: const Text('Avisar al paciente')),
      ]),
    );
  }
}

class _TarjetaCargo extends ConsumerWidget {
  const _TarjetaCargo(
      {required this.cargo,
      required this.d,
      required this.rol,
      required this.cita});
  final Cargo cargo;
  final DatosAgenda d;
  final Rol rol;
  final Cita cita;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pagos = d.pagosDeCargo(cargo.id);
    final pagadoV = pagado(pagos, cargo.id);
    final falta = cargo.monto - pagadoV;
    final retenido = cargo.estado == 'RETENIDO';
    final (icono, estado) = switch (cargo.estado) {
      'PAGADO' => (Icons.check_circle_outline, 'Pagado'),
      'EXONERADO' => (Icons.do_not_disturb_alt, 'Exonerado'),
      'ANULADO' => (Icons.cancel_outlined, 'Anulado'),
      'RETENIDO' => (
          Icons.savings_outlined,
          'Anticipo conservado por la clínica'
        ),
      _ => (Icons.schedule, 'Pendiente'),
    };
    final abierto = cargo.estado == 'PENDIENTE';
    return TarjetaSeccion(titulo: tituloCargo(cargo), children: [
      Wrap(spacing: 6, children: [
        ChipAgenda(estado, icono, primario: cargo.estado == 'PAGADO'),
        if (cargo.pendiente)
          const ChipAgenda('Pendiente de enviar', Icons.cloud_upload_outlined,
              primario: true),
      ]),
      const SizedBox(height: 4),
      Text(
          '${quetzales(cargo.monto)}${pagadoV > 0 ? ' · Pagado ${quetzales(pagadoV)}${falta > 0 ? ' · Falta ${quetzales(falta)}' : ''}' : ''}'
          '${falta < 0 ? ' · Saldo a favor ${quetzales(-falta)}' : ''}'),
      if (cargo.estado == 'EXONERADO' &&
          rol.esGestor &&
          cargo.exoneradoMotivo != null)
        Text('Exonerado: ${cargo.exoneradoMotivo}'),
      if (cargo.montoSugerido != cargo.monto && rol.esGestor)
        Text('Monto sugerido de la clínica: ${quetzales(cargo.montoSugerido)}',
            style: TextStyle(color: context.dc.textMuted)),
      for (final p in pagos)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(children: [
            Expanded(
              child: Text(
                  '${fechaCorta(d.zona.local(p.pagadoEn))} · ${_medio(p.medio)} · ${quetzales(p.monto)}${p.anulado ? ' · Anulado' : ''}',
                  style: TextStyle(
                      color:
                          p.anulado ? context.dc.textMuted : context.dc.text)),
            ),
            if (rol.esGestor && !p.anulado)
              TextButton(
                onPressed: () => hojaMotivo(context, ref,
                    titulo: 'Anular pago',
                    boton: 'Anular pago',
                    peligro: true,
                    exito: 'Pago anulado.',
                    texto:
                        'Pago de ${quetzales(p.monto)} del ${fechaCorta(d.zona.local(p.pagadoEn))}. El pago quedará anulado y el cobro volverá a estar pendiente.',
                    accion: (m) =>
                        ref.read(comandosProvider).anularPago(p.id, motivo: m)),
                child: const Text('Anular'),
              ),
          ]),
        ),
      if (pagos.isNotEmpty && !rol.esGestor)
        Text(
            'Si te equivocaste, el doctor o la encargada pueden anular el pago.',
            style: TextStyle(color: context.dc.textMuted)),
      if (abierto) ...[
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          OutlinedButton(
              onPressed: () => hojaRegistrarPago(context, ref, cargo, d, rol),
              child: const Text('Registrar pago')),
          if (rol.esGestor)
            OutlinedButton(
                onPressed: () => hojaCambiarMonto(context, ref, cargo),
                child: const Text('Cambiar monto')),
          if (rol.esGestor && pagadoV == 0)
            OutlinedButton(
              onPressed: () => hojaMotivo(context, ref,
                  titulo: 'Exonerar cobro',
                  boton: 'Exonerar',
                  exito: 'Cobro exonerado.',
                  texto:
                      'El paciente no tendrá que pagar ${quetzales(cargo.monto)}.',
                  accion: (m) => ref
                      .read(comandosProvider)
                      .exonerarCargo(cargo.id, motivo: m)),
              child: const Text('Exonerar'),
            ),
        ]),
      ],
      if (retenido)
        Text('No es abono ni saldo a favor.',
            style: TextStyle(color: context.dc.textMuted)),
    ]);
  }

  String _medio(String m) => switch (m) {
        'EFECTIVO' => 'Efectivo',
        'TRANSFERENCIA' => 'Transferencia',
        'DEPOSITO' => 'Depósito',
        'TARJETA' => 'Tarjeta',
        _ => 'Otro'
      };
}
