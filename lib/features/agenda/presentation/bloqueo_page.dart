import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../auth/auth_providers.dart';
import '../../auth/presentation/widgets/auth_widgets.dart';
import '../data/agenda_datos.dart';
import '../data/agenda_providers.dart';
import '../data/almacen_agenda.dart';
import '../data/comandos.dart';
import '../domain/errores.dart';
import '../domain/formato.dart';
import '../domain/modelos.dart';
import 'widgets_agenda.dart';

const _tipos = [
  ('FERIADO', 'Feriado'),
  ('VACACIONES', 'Vacaciones'),
  ('CURSO', 'Curso'),
  ('PERSONAL', 'Personal'),
  ('OTRO', 'Otro'),
];

/// Bloqueo rápido (AG-44b/c/d). Solo DOCTOR y ENCARGADA; la asistente ve el acceso denegado.
class BloqueoPage extends ConsumerStatefulWidget {
  const BloqueoPage(
      {super.key, this.bloqueoId, this.inicio, this.fin, this.fecha});
  final String? bloqueoId;
  final DateTime? inicio;
  final DateTime? fin;
  final DateTime? fecha;

  @override
  ConsumerState<BloqueoPage> createState() => _BloqueoPageState();
}

class _BloqueoPageState extends ConsumerState<BloqueoPage> {
  late DateTime _fecha;
  int _desde = 15 * 60;
  int _hasta = 17 * 60;
  bool _restoDelDia = false;
  String? _doctorId; // null = toda la clínica
  String _tipo = 'PERSONAL';
  final _motivo = TextEditingController();
  bool _iniciado = false;
  bool _guardando = false;
  String? _error;
  List<Cita> _citasChocan = const [];

  @override
  void dispose() {
    _motivo.dispose();
    super.dispose();
  }

  void _iniciar(DatosAgenda d, DateTime ahora) {
    _iniciado = true;
    final z = d.zona;
    final b = widget.bloqueoId == null
        ? null
        : d.almacen.leer(Col.bloqueo, widget.bloqueoId!);
    if (b != null) {
      final x = Bloqueo(b);
      final l = z.local(x.inicio), f = z.local(x.fin);
      _fecha = DateTime.utc(l.year, l.month, l.day);
      _desde = l.hour * 60 + l.minute;
      _hasta = f.hour * 60 + f.minute == 0 ? 24 * 60 : f.hour * 60 + f.minute;
      _doctorId = x.doctorId;
      _tipo = x.tipo;
      _motivo.text = x.motivoTexto ?? '';
      return;
    }
    if (widget.inicio != null) {
      final l = z.local(widget.inicio!);
      _fecha = DateTime.utc(l.year, l.month, l.day);
      _desde = l.hour * 60 + l.minute;
      if (widget.fin != null) {
        final f = z.local(widget.fin!);
        _hasta = f.hour * 60 + f.minute;
      }
    } else {
      _fecha = widget.fecha ?? z.fechaLocal(ahora);
    }
  }

  Future<void> _guardar(DatosAgenda d, DateTime ahora) async {
    final z = d.zona;
    if (_tipo == 'OTRO' && _motivo.text.trim().isEmpty) {
      return setState(() => _error = 'Escribe el motivo.');
    }
    final hasta = _restoDelDia ? 24 * 60 : _hasta;
    if (hasta <= _desde) {
      return setState(
          () => _error = 'La hora final debe ser después de la inicial.');
    }
    final ini = z.aUtc(_fecha, _desde);
    final fin = hasta >= 24 * 60
        ? z.inicioDelDiaUtc(_fecha.add(const Duration(days: 1)))
        : z.aUtc(_fecha, hasta);
    if (fin.isBefore(ahora)) {
      return setState(() => _error = textoError('BLOQUEO_PASADO'));
    }
    // Un bloqueo no se crea sobre citas activas (AG-44c): se listan para resolverlas primero.
    final choques = d
        .citasEntre(ini.subtract(const Duration(hours: 24)), fin)
        .where((c) =>
            c.activa &&
            c.inicio.isBefore(fin) &&
            c.fin.isAfter(ini) &&
            (_doctorId == null || c.doctorId == _doctorId))
        .toList();
    if (choques.isNotEmpty) {
      return setState(() {
        _citasChocan = choques;
        _error = textoError('BLOQUEO_CON_CITAS', detalle: {
          'citas': choques.map((c) => {'id': c.id}).toList()
        });
      });
    }
    setState(() {
      _guardando = true;
      _error = null;
      _citasChocan = const [];
    });
    final cmd = ref.read(comandosProvider);
    try {
      final r = widget.bloqueoId == null
          ? await cmd.crearBloqueo(
              id: cmd.nuevoId(),
              doctorId: _doctorId,
              inicio: ini,
              fin: fin,
              tipo: _tipo,
              motivoTexto: _tipo == 'OTRO' ? _motivo.text : null)
          : await cmd.editarBloqueo(widget.bloqueoId!, {
              'doctorId': _doctorId,
              'inicio': ini.toUtc().toIso8601String(),
              'fin': fin.toUtc().toIso8601String(),
              'tipo': _tipo,
              'motivoTexto': _tipo == 'OTRO' ? _motivo.text.trim() : null
            });
      if (!mounted) return;
      if (r.estado == EstadoComando.rechazada) {
        return setState(() {
          _guardando = false;
          _error = textoError(r.codigo,
              esGestor: true, detalle: r.resultadoOp?.detalle);
        });
      }
      avisar(
          context,
          r.estado == EstadoComando.guardadaLocal
              ? 'Guardado en este teléfono. Se enviará cuando haya conexión.'
              : 'Bloqueo guardado.');
      context.pop();
    } on ComandoInvalido catch (e) {
      setState(() {
        _guardando = false;
        _error = textoError(e.codigo);
      });
    }
  }

  Future<int?> _hora(int actual) => hojaInferior<int>(context,
      titulo: 'Elige la hora',
      cuerpo: (c) => SizedBox(
            height: MediaQuery.of(c).size.height * 0.6,
            child: ListView.builder(
              itemCount: 24 * 4 + 1,
              itemBuilder: (_, i) => ListTile(
                minVerticalPadding: 12,
                selected: i * 15 == actual,
                title: Text(i * 15 == 24 * 60
                    ? '12:00 a. m. (fin del día)'
                    : horaDeMinutos(i * 15)),
                onTap: () => Navigator.pop(c, i * 15),
              ),
            ),
          ));

  @override
  Widget build(BuildContext context) {
    final rol = ref.watch(rolActualProvider) ?? Rol.asistente;
    if (!rol.esGestor) {
      return Scaffold(
          appBar: AppBar(title: const Text('Bloqueo')),
          body:
              const Center(child: Text('No tienes permiso para esta acción.')));
    }
    final d = ref.watch(datosAgendaProvider);
    final ahora = ref.watch(relojProvider)().toUtc();
    if (!_iniciado) _iniciar(d, ahora);
    final existente = widget.bloqueoId == null
        ? null
        : d.almacen.leer(Col.bloqueo, widget.bloqueoId!);
    final b = existente == null ? null : Bloqueo(existente);
    if (widget.bloqueoId != null && b == null) {
      return Scaffold(
          appBar: AppBar(title: const Text('Bloqueo')),
          body: const Center(child: Text('Ese bloqueo ya no existe.')));
    }
    final conflicto = b?.conflicto == true;
    final enConflicto = conflicto
        ? d
            .citasEntre(b!.inicio.subtract(const Duration(hours: 24)), b.fin)
            .where((c) =>
                c.activa &&
                c.inicio.isBefore(b.fin) &&
                c.fin.isAfter(b.inicio) &&
                (b.doctorId == null || c.doctorId == b.doctorId))
            .toList()
        : const <Cita>[];
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.bloqueoId == null
              ? 'Bloquear horario'
              : conflicto
                  ? 'Bloqueo en conflicto'
                  : 'Bloqueo')),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.all(16), children: [
              if (conflicto) ...[
                const BannerMensaje(
                    'Este bloqueo se creó sin conexión y chocó con citas que se agendaron antes.',
                    tipo: TipoBanner.aviso),
                for (final c in enConflicto)
                  ListTile(
                    title: Text(
                        d.paciente(c.pacienteId)?.nombreCompleto ?? 'Paciente'),
                    subtitle: Text(
                        '${rangoCita(d.zona, c)} · ${d.nombreDoctor(c.doctorId)}'),
                    onTap: () =>
                        context.push('/agenda/citas/${c.id}/reprogramar'),
                  ),
                TextButton(
                  onPressed: () async {
                    final r = await ref
                        .read(comandosProvider)
                        .revalidarBloqueo(b!.id);
                    if (context.mounted) {
                      avisar(
                          context,
                          r.ok
                              ? 'Listo, el bloqueo ya no choca con citas.'
                              : textoError(r.codigo));
                    }
                  },
                  child: const Text('Comprobar de nuevo'),
                ),
                const SizedBox(height: 12),
              ],
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(diaConFecha(_fecha)),
                subtitle: const Text('Fecha'),
                trailing: const Icon(Icons.event),
                onTap: () async {
                  final r = await showDatePicker(
                      context: context,
                      initialDate: _fecha,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2035),
                      locale: const Locale('es', 'GT'));
                  if (r != null) {
                    setState(
                        () => _fecha = DateTime.utc(r.year, r.month, r.day));
                  }
                },
              ),
              SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Resto del día'),
                  value: _restoDelDia,
                  onChanged: (v) => setState(() => _restoDelDia = v)),
              ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(horaDeMinutos(_desde)),
                  subtitle: const Text('Desde'),
                  onTap: () async {
                    final r = await _hora(_desde);
                    if (r != null) setState(() => _desde = r);
                  }),
              if (!_restoDelDia)
                ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(_hasta >= 24 * 60
                        ? 'Fin del día'
                        : horaDeMinutos(_hasta)),
                    subtitle: const Text('Hasta'),
                    onTap: () async {
                      final r = await _hora(_hasta);
                      if (r != null) setState(() => _hasta = r);
                    }),
              DropdownButtonFormField<String?>(
                value: _doctorId,
                decoration: const InputDecoration(labelText: 'Alcance'),
                items: [
                  const DropdownMenuItem(
                      value: null, child: Text('Toda la clínica')),
                  for (final x in d.doctores)
                    DropdownMenuItem(value: x.id, child: Text(x.nombre))
                ],
                onChanged: (v) => setState(() => _doctorId = v),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: _tipo,
                decoration: const InputDecoration(labelText: 'Tipo'),
                items: [
                  for (final t in _tipos)
                    DropdownMenuItem(value: t.$1, child: Text(t.$2))
                ],
                onChanged: (v) => setState(() => _tipo = v ?? 'PERSONAL'),
              ),
              if (_tipo == 'OTRO') ...[
                const SizedBox(height: 12),
                TextField(
                    controller: _motivo,
                    maxLength: 120,
                    decoration: const InputDecoration(
                        labelText: 'Motivo (obligatorio)')),
              ],
              if (_error != null)
                Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: BannerMensaje(_error!, tipo: TipoBanner.error)),
              for (final c in _citasChocan)
                ListTile(
                  title: Text(
                      d.paciente(c.pacienteId)?.nombreCompleto ?? 'Paciente'),
                  subtitle: Text(
                      '${rangoCita(d.zona, c)} · ${d.nombreDoctor(c.doctorId)}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () =>
                      context.push('/agenda/citas/${c.id}/reprogramar'),
                ),
              if (b != null)
                TextButton(
                  style:
                      TextButton.styleFrom(foregroundColor: context.dc.warning),
                  onPressed: () async {
                    final ok = await confirmar(context, 'Eliminar bloqueo',
                        'El horario volverá a estar disponible.',
                        si: 'Eliminar');
                    if (!ok || !context.mounted) return;
                    final r =
                        await ref.read(comandosProvider).eliminarBloqueo(b.id);
                    if (context.mounted) {
                      avisar(context,
                          r.ok ? 'Bloqueo eliminado.' : textoError(r.codigo));
                      if (r.ok) context.pop();
                    }
                  },
                  child: const Text('Eliminar bloqueo'),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton(
                style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48)),
                onPressed: _guardando ? null : () => _guardar(d, ahora),
                child: Text(_guardando ? 'Guardando…' : 'Guardar bloqueo')),
          ),
        ]),
      ),
    );
  }
}
