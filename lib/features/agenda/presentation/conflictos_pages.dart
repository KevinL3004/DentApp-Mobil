import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../auth/presentation/widgets/auth_widgets.dart';
import '../data/agenda_datos.dart';
import '../data/agenda_providers.dart';
import '../data/almacen_agenda.dart';
import '../data/comandos.dart';
import '../domain/errores.dart';
import '../domain/formato.dart';
import '../domain/modelos.dart';
import 'hojas_cita.dart';
import 'widgets_agenda.dart';

String _razon(String codigo) => switch (codigo) {
      'VERSION_DESACTUALIZADA' =>
        'Se guardó primero lo de la otra persona. Elige qué hacer con tu cambio.',
      'ACCION_NO_PERMITIDA' => 'Tu rol no permite este cambio.',
      'TRANSICION_INVALIDA' ||
      'CITA_NO_EDITABLE' =>
        'La cita ya no se podía cambiar así. Otra persona la actualizó.',
      'SOLAPE_DOCTOR' ||
      'SOLAPE_SILLON' =>
        'A esa hora el doctor (o el sillón) ya tenía otra cita.',
      'FUERA_DE_HORARIO' => 'Esa hora quedó fuera del horario.',
      'DOCTOR_NO_VALIDO' ||
      'SILLON_NO_VALIDO' ||
      'CATALOGO_NO_VALIDO' =>
        'Una opción que elegiste ya no está disponible.',
      'NO_ENCONTRADO' => 'La cita ya no existe.',
      _ => 'El servidor no pudo aplicar tu cambio.',
    };

/// Descripción corta de lo que hacía una operación, con la hora de la clínica.
List<String> describirCambio(
    String tipo, Map<String, dynamic> datos, DatosAgenda d) {
  String? hora(Object? iso) {
    final t = DateTime.tryParse('$iso');
    return t == null
        ? null
        : '${fechaCorta(d.zona.local(t.toUtc()))} ${hora12(d.zona.local(t.toUtc()))}';
  }

  return switch (tipo) {
    'CITA_REPROGRAMAR' => [
        'Hora: ${hora(datos['inicio']) ?? ''}',
        if (datos['doctorId'] != null)
          'Doctor: ${d.nombreDoctor(datos['doctorId'] as String)}'
      ],
    'CITA_CONFIRMAR' => [
        'Estado: ${datos['respuesta'] == 'ASISTIRA' ? 'Confirmada' : 'No asistirá'}'
      ],
    'CITA_ATENDER' => ['Estado: Atendida'],
    'CITA_NO_ASISTIO' => ['Estado: No asistió'],
    'CITA_CANCELAR' => ['Estado: Cancelada'],
    'CITA_CORREGIR_ESTADO' => [
        'Estado: ${estadoVisual('${datos['estadoNuevo']}').$2}'
      ],
    'CITA_EDITAR' => [
        if (datos['doctorId'] != null)
          'Doctor: ${d.nombreDoctor(datos['doctorId'] as String)}',
        if (datos['duracionMin'] != null)
          'Duración: ${duracion(datos['duracionMin'] as int)}',
        if (datos.containsKey('sillonId'))
          'Sillón: ${d.sillon(datos['sillonId'] as String?)?.nombre ?? 'Sin sillón'}',
        if (datos['motivo'] != null) 'Motivo: ${datos['motivo']}',
      ],
    'PAGO_REGISTRAR' => ['Pago: ${datos['monto']}'],
    _ => ['Cambio de ${tipo.toLowerCase().replaceAll('_', ' ')}'],
  };
}

/// "Tu cambio / lo que quedó guardado" (AG-67, AG-70).
class ConflictoSyncPage extends ConsumerWidget {
  const ConflictoSyncPage({super.key, required this.conflictoId});
  final String conflictoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(datosAgendaProvider);
    ref.watch(cambiosLocalesProvider);
    final c =
        d.almacen.conflictos().where((x) => x.id == conflictoId).firstOrNull;
    if (c == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Cambio')),
        body: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Este cambio ya se resolvió.'),
          TextButton(
              onPressed: () => context.go('/agenda'),
              child: const Text('Volver')),
        ])),
      );
    }
    final version = c.codigo == 'VERSION_DESACTUALIZADA';
    final cita = c.entidadCol == Col.cita ? d.cita(c.entidadId) : null;
    final paciente = cita == null ? null : d.paciente(cita.pacienteId);
    final reintentable = const {
      'SOLAPE_DOCTOR',
      'SOLAPE_SILLON',
      'FUERA_DE_HORARIO',
      'DOCTOR_NO_VALIDO',
      'SILLON_NO_VALIDO'
    }.contains(c.codigo);
    final puedeReaplicar = version || reintentable;
    final tuCambio = [
      for (final t in c.tuCambio)
        ...describirCambio(t['tipo'] as String,
            Map<String, dynamic>.from(t['datos'] as Map), d)
    ];
    final actual = cita == null
        ? <String>[]
        : [
            'Hora: ${fechaCorta(d.zona.local(cita.inicio))} ${hora12(d.zona.local(cita.inicio))}',
            'Doctor: ${d.nombreDoctor(cita.doctorId)}',
            'Estado: ${estadoVisual(cita.estado).$2}'
          ];
    return Scaffold(
      appBar: AppBar(title: const Text('Cambio sin aplicar')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Titulo(version
            ? 'Alguien cambió esta cita antes que tú'
            : 'No se pudo aplicar tu cambio'),
        const SizedBox(height: 4),
        Text(_razon(c.codigo)),
        if (cita != null)
          Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                  '${paciente?.nombreCompleto ?? 'Paciente'} · ${fechaCorta(d.zona.local(cita.inicio))}')),
        const SizedBox(height: 12),
        TarjetaSeccion(titulo: 'Tu cambio', children: [
          for (final l in tuCambio.take(8)) Text(l),
          if (c.tuCambio.length > 1)
            Text('Tu cambio y ${c.tuCambio.length - 1} más sobre esta cita.',
                style: TextStyle(color: context.dc.textMuted)),
        ]),
        if (actual.isNotEmpty)
          TarjetaSeccion(
              titulo: 'Lo que quedó guardado',
              children: [for (final l in actual) Text(l)]),
        const SizedBox(height: 8),
        if (puedeReaplicar && ref.read(comandosProvider).esReaplicable(c))
          FilledButton(
            style:
                FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: () async {
              final r = await ref.read(comandosProvider).reaplicar(c);
              if (!context.mounted) return;
              if (r.completo) {
                avisar(context, 'Tu cambio se aplicó.');
                context.pop();
              } else if (r.noReaplicables.isNotEmpty) {
                avisar(context,
                    'Este cambio no se puede rehacer con un toque. Hazlo de nuevo desde la cita.');
              } else {
                avisar(
                  context,
                  r.aplicadas > 0
                      ? 'Se rehízo una parte de tu cambio. Lo que falta no se pudo aplicar: ${textoError(r.error)}'
                      : textoError(r.error),
                );
              }
            },
            child: Text(version
                ? 'Aplicar mi cambio otra vez'
                : 'Revisar y guardar de nuevo'),
          )
        else if (puedeReaplicar)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
                'Este cambio no se puede rehacer con un toque. Hazlo de nuevo desde su pantalla.'),
          ),
        const SizedBox(height: 8),
        OutlinedButton(
          style:
              OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: () async {
            final ok = await confirmar(context, '¿Descartar tu cambio?',
                'Se perderá lo que cambiaste. La cita queda como está ahora.',
                si: 'Descartar');
            if (ok && context.mounted) {
              ref.read(comandosProvider).descartarConflicto(c.id);
              avisar(context, 'Cambio descartado.');
              context.pop();
            }
          },
          child: Text(
              puedeReaplicar ? 'Descartar mi cambio' : 'Entendido, descartar'),
        ),
        if (cita != null)
          TextButton(
              onPressed: () => context.push('/agenda/citas/${cita.id}'),
              child: const Text('Ver la cita')),
      ]),
    );
  }
}

/// Conflicto de horario de una cita guardada sin red (AG-68, S1).
class ConflictoCitaPage extends ConsumerWidget {
  const ConflictoCitaPage({super.key, required this.citaId});
  final String citaId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(datosAgendaProvider);
    final rol = ref.watch(rolActualProvider) ?? Rol.asistente;
    final cita = d.cita(citaId);
    if (cita == null) {
      return Scaffold(
          appBar: AppBar(title: const Text('Conflicto')),
          body: const Center(child: Text('No encontramos esta cita.')));
    }
    final causa = cita.conflicto;
    final otra = d
        .citasEntre(cita.inicio.subtract(const Duration(hours: 12)),
            cita.fin.add(const Duration(hours: 12)))
        .where((x) =>
            x.id != cita.id &&
            x.activa &&
            x.inicio.isBefore(cita.fin) &&
            x.fin.isAfter(cita.inicio) &&
            (causa == 'SOLAPE_SILLON'
                ? x.sillonId == cita.sillonId
                : x.doctorId == cita.doctorId))
        .firstOrNull;
    Future<void> comprobar() async {
      final r = await ref.read(comandosProvider).revalidarCita(citaId);
      if (!context.mounted) return;
      final nueva = ref.read(datosAgendaProvider).cita(citaId);
      avisar(
          context,
          r.estado == EstadoComando.rechazada
              ? 'Todavía hay un cruce.'
              : nueva?.conflicto == null
                  ? 'Listo, el conflicto se resolvió.'
                  : 'Todavía hay un cruce.');
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Conflicto de horario')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Titulo('Conflicto de horario'),
        const SizedBox(height: 8),
        Text(switch (causa) {
          'SOLAPE_DOCTOR' =>
            'Esta cita se cruza con otra del mismo doctor. Reprograma una de las dos.',
          'SOLAPE_SILLON' =>
            'Esta cita usa un sillón que ya estaba ocupado. Cambia el sillón o reprograma una de las dos.',
          'FUERA_DE_HORARIO' =>
            'Esta cita quedó fuera del horario o en un bloqueo. Solo el doctor o la encargada pueden aprobarla.',
          _ => 'Esta cita ya no tiene conflicto.',
        }),
        if (causa == 'FUERA_DE_HORARIO' && !rol.esGestor)
          const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                  'Pide al doctor o a la encargada que la aprueben, o reprograma la cita.')),
        const SizedBox(height: 12),
        _MiniCita('Esta cita', cita, d),
        if (otra != null)
          _MiniCita('La otra cita', otra, d,
              alTocar: () => context.push('/agenda/citas/${otra.id}')),
        const SizedBox(height: 8),
        FilledButton(
            style:
                FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: () => context.push('/agenda/citas/$citaId/reprogramar'),
            child: const Text('Reprogramar esta cita')),
        if (causa == 'SOLAPE_SILLON')
          OutlinedButton(
              onPressed: () => context.push('/agenda/citas/$citaId/editar'),
              child: const Text('Cambiar de sillón')),
        if (otra != null)
          OutlinedButton(
              onPressed: () =>
                  context.push('/agenda/citas/${otra.id}/reprogramar'),
              child: const Text('Reprogramar la otra cita')),
        if (rol.esGestor && causa == 'SOLAPE_DOCTOR')
          TextButton(
            onPressed: () async {
              final ok = await hojaMotivo(context, ref,
                  titulo: 'Dejar como sobrecupo',
                  boton: 'Dejar como sobrecupo',
                  exito: 'Quedó como sobrecupo.',
                  texto: 'Para saber luego por qué hay dos citas a la vez.',
                  accion: (m) => ref
                      .read(comandosProvider)
                      .revalidarCita(citaId, sobrecupoMotivo: m));
              if (ok && context.mounted) context.pop();
            },
            child: const Text('Dejar como sobrecupo'),
          ),
        if (rol.esGestor && causa == 'FUERA_DE_HORARIO')
          TextButton(
            onPressed: () async {
              final r = await ref
                  .read(comandosProvider)
                  .revalidarCita(citaId, confirmarFueraDeHorario: true);
              if (context.mounted) {
                avisar(
                    context,
                    r.ok
                        ? 'Cita aprobada fuera de horario.'
                        : textoError(r.codigo, esGestor: true));
              }
            },
            child: const Text('Aprobar fuera de horario'),
          ),
        TextButton(
            onPressed: comprobar, child: const Text('Comprobar de nuevo')),
      ]),
    );
  }
}

class _MiniCita extends StatelessWidget {
  const _MiniCita(this.titulo, this.cita, this.d, {this.alTocar});
  final String titulo;
  final Cita cita;
  final DatosAgenda d;
  final VoidCallback? alTocar;
  @override
  Widget build(BuildContext context) =>
      TarjetaSeccion(titulo: titulo, children: [
        InkWell(
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
                '${d.paciente(cita.pacienteId)?.nombreCompleto ?? 'Paciente'}\n${diaLista(d.zona.local(cita.inicio))} · ${rangoCita(d.zona, cita)} · ${d.nombreDoctor(cita.doctorId)}'),
          ),
        ),
      ]);
}
