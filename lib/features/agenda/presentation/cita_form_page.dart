import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../auth/auth_providers.dart';
import '../../auth/presentation/widgets/auth_widgets.dart';
import '../data/agenda_datos.dart';
import '../data/agenda_providers.dart';
import '../data/comandos.dart';
import '../domain/cobros.dart';
import '../domain/errores.dart';
import '../domain/espacios.dart';
import '../domain/formato.dart';
import '../domain/modelos.dart';
import 'agenda_page.dart' show fechaIso;
import 'widgets_agenda.dart';

enum ModoCita { nueva, editar, reprogramar }

/// Crear, editar y reprogramar una cita (AG-18…27, 30…33). Valida con los datos locales
/// antes de enviar y muestra el choque con sugerencias (AG-23/24).
class CitaFormPage extends ConsumerStatefulWidget {
  const CitaFormPage(
      {super.key,
      required this.modo,
      this.citaId,
      this.inicio,
      this.doctorId,
      this.fecha,
      this.pacienteId});
  final ModoCita modo;
  final String? citaId;
  final DateTime? inicio; // UTC (espacio libre tocado)
  final String? doctorId;
  final DateTime? fecha;
  final String? pacienteId;

  @override
  ConsumerState<CitaFormPage> createState() => _CitaFormPageState();
}

class _CitaFormPageState extends ConsumerState<CitaFormPage> {
  String? _pacienteId;
  String? _doctorId;
  String? _sillonId;
  late DateTime _fecha; // fecha local (UTC sin hora)
  int? _minutos; // hora local en minutos desde medianoche
  int _duracion = 30;
  final _motivo = TextEditingController();
  bool _registroTardio = false;
  bool _deTodosModos = false;
  String? _sobrecupoMotivo;
  bool _cuentaComoCancelacion = false;
  bool _guardando = false;
  String? _error;
  Map<String, dynamic>? _detalleError;
  String? _codigoError;
  bool _iniciado = false;
  Cita? _original;

  @override
  void dispose() {
    _motivo.dispose();
    super.dispose();
  }

  void _iniciar(DatosAgenda d, DateTime ahora) {
    _iniciado = true;
    final z = d.zona;
    if (widget.citaId != null) {
      _original = d.cita(widget.citaId!);
      final c = _original;
      if (c != null) {
        _pacienteId = c.pacienteId;
        _doctorId = c.doctorId;
        _sillonId = c.sillonId;
        _duracion = c.duracionMin;
        _motivo.text = c.motivo ?? '';
        final l = z.local(c.inicio);
        _fecha = DateTime.utc(l.year, l.month, l.day);
        _minutos = l.hour * 60 + l.minute;
        if (widget.modo == ModoCita.reprogramar) _minutos = null;
        return;
      }
    }
    _pacienteId = widget.pacienteId;
    _doctorId = widget.doctorId;
    if (widget.inicio != null) {
      final l = z.local(widget.inicio!);
      _fecha = DateTime.utc(l.year, l.month, l.day);
      _minutos = l.hour * 60 + l.minute;
    } else {
      _fecha = widget.fecha ?? z.fechaLocal(ahora);
    }
  }

  DateTime _inicioUtc(DatosAgenda d) => d.zona.aUtc(_fecha, _minutos!);

  /// Etiqueta de la hora para el doctor, la fecha y la duración elegidos (UA-4).
  String _estadoHora(DatosAgenda d, int minutos, Rol rol) {
    if (_doctorId == null) return '';
    final ini = d.zona.aUtc(_fecha, minutos);
    final fin = ini.add(Duration(minutes: _duracion));
    final dia0 = d.zona.inicioDelDiaUtc(_fecha),
        dia1 = d.zona.inicioDelDiaUtc(_fecha.add(const Duration(days: 1)));
    final citas = d.citasEntre(dia0, dia1);
    final base = d.entradaEspacios(
        fecha: _fecha, doctoresIds: [_doctorId!], citas: citas);
    if (motivosFueraDeHorario(
            base: base, doctorId: _doctorId!, inicio: ini, fin: fin)
        .isNotEmpty) return 'Fuera de horario';
    final ocupada = citas.any((c) =>
        c.activa &&
        c.id != widget.citaId &&
        c.doctorId == _doctorId &&
        c.inicio.isBefore(fin) &&
        c.fin.isAfter(ini));
    return ocupada ? 'Ocupada' : 'Libre';
  }

  Future<void> _elegirHora(DatosAgenda d, Rol rol) async {
    final r =
        await hojaInferior<int>(context, titulo: 'Elige la hora', cuerpo: (c) {
      return SizedBox(
        height: MediaQuery.of(c).size.height * 0.6,
        child: ListView.builder(
          itemCount: (22 - 6) * 4,
          itemBuilder: (_, i) {
            final m = 6 * 60 + i * 15;
            final estado = _estadoHora(d, m, rol);
            return ListTile(
              minVerticalPadding: 12,
              selected: m == _minutos,
              title: Text(horaDeMinutos(m)),
              trailing: estado.isEmpty
                  ? null
                  : Text(estado,
                      style: TextStyle(
                          color: estado == 'Libre'
                              ? context.dc.primary
                              : context.dc.warning)),
              onTap: () => Navigator.pop(c, m),
            );
          },
        ),
      );
    });
    if (r != null) setState(() => _minutos = r);
  }

  Future<void> _elegirPaciente() async {
    final r = await context.push<String>('/agenda/buscar?modo=elegir');
    if (r != null) setState(() => _pacienteId = r);
  }

  Future<void> _guardar(DatosAgenda d, Rol rol, DateTime ahora) async {
    setState(() {
      _error = null;
      _codigoError = null;
    });
    String? falta;
    if (_pacienteId == null) {
      falta = 'Elige un paciente.';
    } else if (_doctorId == null) {
      falta = 'Elige un doctor.';
    } else if (_minutos == null) {
      falta = 'Elige una hora.';
    }
    if (falta != null) {
      setState(() => _error = falta);
      return;
    }
    final ini = _inicioUtc(d);
    final fin = ini.add(Duration(minutes: _duracion));
    final cambiaHora = widget.modo != ModoCita.editar;
    // Validación local antes de enviar (el servidor decide al final).
    if (cambiaHora) {
      if (ini.isBefore(ahora) && !_registroTardio) {
        setState(() {
          _codigoError = 'CITA_EN_PASADO';
          _error = textoError('CITA_EN_PASADO', esGestor: rol.esGestor);
        });
        return;
      }
      final dia0 = d.zona.inicioDelDiaUtc(_fecha),
          dia1 = d.zona.inicioDelDiaUtc(_fecha.add(const Duration(days: 1)));
      final citas = d.citasEntre(dia0, dia1);
      final base = d.entradaEspacios(
          fecha: _fecha, doctoresIds: [_doctorId!], citas: citas);
      final fuera = motivosFueraDeHorario(
          base: base, doctorId: _doctorId!, inicio: ini, fin: fin);
      if (fuera.isNotEmpty && (!rol.esGestor || !_deTodosModos)) {
        setState(() {
          _codigoError = 'FUERA_DE_HORARIO';
          _detalleError = {
            'motivos': [for (final m in fuera) m.name.toUpperCase()]
          };
          _error = textoError('FUERA_DE_HORARIO',
              esGestor: rol.esGestor, detalle: _detalleError);
        });
        return;
      }
      final choques = citas
          .where((c) =>
              c.activa &&
              c.id != widget.citaId &&
              c.doctorId == _doctorId &&
              c.inicio.isBefore(fin) &&
              c.fin.isAfter(ini))
          .toList();
      if (choques.isNotEmpty && _sobrecupoMotivo == null) {
        setState(() {
          _codigoError = 'SOLAPE_DOCTOR';
          _detalleError = {
            'citas': [
              {
                'inicio': choques.first.inicio.toIso8601String(),
                'fin': choques.first.fin.toIso8601String()
              }
            ]
          };
          _error = textoError('SOLAPE_DOCTOR',
              detalle: _detalleError, aLocal: d.zona.local);
        });
        return;
      }
    }
    if (_sillonId != null) {
      final dia0 = d.zona.inicioDelDiaUtc(_fecha),
          dia1 = d.zona.inicioDelDiaUtc(_fecha.add(const Duration(days: 1)));
      final libres = sillonesLibres(sillonesActivos: [
        for (final s in d.sillonesActivos) s.id
      ], citas: [
        for (final c in d.citasEntre(dia0, dia1))
          (
            sillonId: c.sillonId,
            inicio: c.inicio,
            fin: c.fin,
            activa: c.activa,
            id: c.id
          )
      ], inicio: ini, fin: fin, ignorarCitaId: widget.citaId);
      final original = _original;
      if (!libres.contains(_sillonId) &&
          !(original != null &&
              original.sillonId == _sillonId &&
              !cambiaHora)) {
        setState(() {
          _codigoError = 'SOLAPE_SILLON';
          _error = textoError('SOLAPE_SILLON');
        });
        return;
      }
    }
    setState(() => _guardando = true);
    final cmd = ref.read(comandosProvider);
    try {
      final ResultadoComando r;
      switch (widget.modo) {
        case ModoCita.nueva:
          r = await cmd.crearCita(
            id: cmd.nuevoId(),
            pacienteId: _pacienteId!,
            doctorId: _doctorId!,
            sillonId: _sillonId,
            inicio: ini,
            duracionMin: _duracion,
            motivo: _motivo.text,
            confirmarFueraDeHorario: _deTodosModos,
            sobrecupoMotivo: _sobrecupoMotivo,
            registroTardio: _registroTardio,
          );
        case ModoCita.editar:
          final o = _original!;
          if (o.pacienteId == _pacienteId &&
              o.doctorId == _doctorId &&
              o.sillonId == _sillonId &&
              o.duracionMin == _duracion &&
              (o.motivo ?? '') == _motivo.text.trim()) {
            setState(() {
              _guardando = false;
              _error = 'No hay cambios para guardar.';
            });
            return;
          }
          r = await cmd.editarCita(
            o.id,
            pacienteId: o.pacienteId != _pacienteId ? _pacienteId : null,
            doctorId: o.doctorId != _doctorId ? _doctorId : null,
            sillonId: o.sillonId != _sillonId ? _sillonId : null,
            quitarSillon: o.sillonId != null && _sillonId == null,
            motivo:
                (o.motivo ?? '') != _motivo.text.trim() ? _motivo.text : null,
            duracionMin: o.duracionMin != _duracion ? _duracion : null,
            sobrecupoMotivo: _sobrecupoMotivo,
          );
        case ModoCita.reprogramar:
          r = await cmd.reprogramarCita(
            _original!.id,
            inicio: ini,
            duracionMin: _duracion != _original!.duracionMin ? _duracion : null,
            doctorId: _doctorId != _original!.doctorId ? _doctorId : null,
            sillonId: _sillonId != _original!.sillonId ? _sillonId : null,
            cuentaComoCancelacion: _cuentaComoCancelacion,
            confirmarFueraDeHorario: _deTodosModos,
            sobrecupoMotivo: _sobrecupoMotivo,
          );
      }
      if (!mounted) return;
      if (r.estado == EstadoComando.rechazada) {
        setState(() {
          _guardando = false;
          _codigoError = r.codigo;
          _detalleError = r.resultadoOp?.detalle;
          _error = textoError(r.codigo,
              esGestor: rol.esGestor,
              detalle: r.resultadoOp?.detalle,
              aLocal: d.zona.local);
        });
        return;
      }
      final local = r.estado == EstadoComando.guardadaLocal;
      final msg = local
          ? 'Guardado en este teléfono. Se enviará cuando haya conexión.'
          : widget.modo == ModoCita.reprogramar
              ? 'Cita reprogramada.'
              : widget.modo == ModoCita.editar
                  ? 'Cambios guardados.'
                  : 'Cita guardada.';
      avisar(context, msg);
      if (widget.modo == ModoCita.reprogramar) {
        context.pushReplacement('/agenda/citas/${_original!.id}/avisar');
      } else {
        context.pop();
      }
    } on ComandoInvalido catch (e) {
      setState(() {
        _guardando = false;
        _error = textoError(e.codigo, esGestor: rol.esGestor);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(datosAgendaProvider);
    final rol = ref.watch(rolActualProvider) ?? Rol.asistente;
    final ahora = ref.watch(relojProvider)().toUtc();
    if (!_iniciado) _iniciar(d, ahora);
    final titulo = switch (widget.modo) {
      ModoCita.nueva => 'Nueva cita',
      ModoCita.editar => 'Editar cita',
      ModoCita.reprogramar => 'Reprogramar cita'
    };
    if (widget.citaId != null && _original == null) {
      return Scaffold(
          appBar: AppBar(title: Text(titulo)),
          body: const Center(child: Text('No encontramos esta cita.')));
    }
    final paciente = _pacienteId == null ? null : d.paciente(_pacienteId!);
    final doctores = d.doctores;
    final cargosPaciente =
        paciente == null ? <Cargo>[] : d.cargosDePaciente(paciente.id);
    final pendientesCobro = cargosPaciente
        .where((c) => c.tipo == 'CANCELACION' && c.estado == 'PENDIENTE')
        .toList();
    final pideAnticipo = widget.modo == ModoCita.nueva &&
        paciente != null &&
        requiereAnticipo(
            pacienteNuevo: paciente.esNuevo, cargosDelPaciente: cargosPaciente);
    final ini = _minutos == null ? null : _inicioUtc(d);
    final fin = ini?.add(Duration(minutes: _duracion));
    final pasada = ini != null && ini.isBefore(ahora);
    final soloLectura = widget.modo == ModoCita.editar;
    return Scaffold(
      appBar: AppBar(title: Text(titulo)),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.all(16), children: [
              if (widget.modo == ModoCita.reprogramar && _original != null)
                TarjetaSeccion(titulo: 'Ahora', children: [
                  Text(
                      '${diaConFecha(d.zona.local(_original!.inicio))}, ${rangoCita(d.zona, _original!)} con ${d.nombreDoctor(_original!.doctorId)}'),
                ]),
              _CampoBoton(
                etiqueta: 'Paciente (obligatorio)',
                valor: paciente?.nombreCompleto ?? 'Elegir paciente',
                icono: Icons.person_search,
                // Reprogramar y editar una SOLICITADA no cambian de paciente (el servidor responde 409 TRANSICION_INVALIDA).
                onTap: widget.modo == ModoCita.reprogramar ||
                        (widget.modo == ModoCita.editar &&
                            _original?.esSolicitada == true)
                    ? null
                    : _elegirPaciente,
              ),
              if (paciente?.esNuevo == true)
                const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Align(
                        alignment: Alignment.centerLeft,
                        child: ChipAgenda('Paciente nuevo', Icons.fiber_new))),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value:
                    doctores.any((x) => x.id == _doctorId) ? _doctorId : null,
                decoration:
                    const InputDecoration(labelText: 'Doctor (obligatorio)'),
                items: [
                  for (final x in doctores)
                    DropdownMenuItem(value: x.id, child: Text(x.nombre))
                ],
                onChanged: (v) => setState(() => _doctorId = v),
              ),
              const SizedBox(height: 12),
              if (soloLectura)
                _CampoBoton(
                  etiqueta: 'Fecha y hora',
                  valor: '${diaConFecha(_fecha)} · ${horaDeMinutos(_minutos!)}',
                  icono: Icons.event,
                  onTap: () => context.pushReplacement(
                      '/agenda/citas/${_original!.id}/reprogramar'),
                  sufijo: 'Cambiar fecha u hora',
                )
              else ...[
                _CampoBoton(
                  etiqueta: 'Fecha (obligatorio)',
                  valor: diaConFecha(_fecha),
                  icono: Icons.event,
                  onTap: () async {
                    final hoy = d.zona.fechaLocal(ahora);
                    final r = await showDatePicker(
                      context: context,
                      initialDate: _fecha,
                      firstDate: rol.esGestor
                          ? DateTime(2020)
                          : DateTime(hoy.year, hoy.month, hoy.day),
                      lastDate: DateTime(2035),
                      locale: const Locale('es', 'GT'),
                    );
                    if (r != null) {
                      setState(
                          () => _fecha = DateTime.utc(r.year, r.month, r.day));
                    }
                  },
                ),
                const SizedBox(height: 12),
                _CampoBoton(
                  etiqueta: 'Hora de inicio (obligatorio)',
                  valor: _minutos == null
                      ? 'Elegir hora'
                      : horaDeMinutos(_minutos!),
                  icono: Icons.schedule,
                  onTap: () => _elegirHora(d, rol),
                ),
              ],
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                value: _duracion,
                decoration: InputDecoration(
                    labelText: 'Duración',
                    helperText: fin == null
                        ? null
                        : 'Termina a las ${hora12(d.zona.local(fin))}'),
                items: [
                  for (var m = 15; m <= 240; m += 15)
                    DropdownMenuItem(value: m, child: Text(duracion(m)))
                ],
                onChanged: (v) => setState(() => _duracion = v ?? 30),
              ),
              if (d.sillonesActivos.isNotEmpty || _sillonId != null) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  value: _sillonId,
                  decoration:
                      const InputDecoration(labelText: 'Sillón (opcional)'),
                  items: [
                    const DropdownMenuItem(
                        value: null, child: Text('Sin sillón')),
                    for (final s in d.sillones)
                      if (s.activo || s.id == _sillonId)
                        DropdownMenuItem(
                            value: s.id,
                            child: Text(s.activo
                                ? s.nombre
                                : '${s.nombre} (desactivado)')),
                  ],
                  onChanged: (v) => setState(() => _sillonId = v),
                ),
              ],
              if (widget.modo != ModoCita.reprogramar) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _motivo,
                  maxLength: 120,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Motivo (opcional)',
                    helperText:
                        'Algo corto, como «Limpieza» o «Revisión». No escribas datos de salud.',
                  ),
                ),
              ],
              if (widget.modo == ModoCita.reprogramar) ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('El paciente canceló y quiere otra fecha'),
                  subtitle: Text(
                      'Si lo activas, se cobra ${quetzales(d.clinica.montoCancelacion)} como si hubiera cancelado.'),
                  value: _cuentaComoCancelacion,
                  onChanged: (v) => setState(() => _cuentaComoCancelacion = v),
                ),
                if (_original?.estado == 'CONFIRMADA')
                  const BannerMensaje(
                      'La cita volverá a quedar como «Agendada». Habrá que confirmarla otra vez.'),
              ],
              if (rol.esGestor && widget.modo == ModoCita.nueva && pasada)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Registrar como cita ya atendida'),
                  subtitle:
                      const Text('Úsalo para anotar una cita que ya ocurrió.'),
                  value: _registroTardio,
                  onChanged: (v) => setState(() => _registroTardio = v),
                ),
              const SizedBox(height: 8),
              if (pideAnticipo)
                BannerMensaje(
                    'Paciente nuevo. Se pedirá un anticipo de ${quetzales(d.clinica.montoAnticipo)} antes de la cita. No se devuelve si cancela o no asiste.'),
              if (pendientesCobro.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: BannerMensaje(
                    '${paciente!.nombreCompleto} tiene un cobro pendiente de ${quetzales(pendientesCobro.fold(0, (a, c) => a + c.monto))}. Puedes registrar el pago en su ficha.',
                    tipo: TipoBanner.aviso,
                  ),
                ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Semantics(
                    liveRegion: true,
                    child: BannerMensaje(_error!, tipo: TipoBanner.error)),
                ..._salidas(d, rol, ahora),
              ],
            ]),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton(
              style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48)),
              onPressed: _guardando ? null : () => _guardar(d, rol, ahora),
              child: Text(_guardando
                  ? 'Guardando…'
                  : switch (widget.modo) {
                      ModoCita.nueva => 'Guardar cita',
                      ModoCita.editar => 'Guardar cambios',
                      ModoCita.reprogramar => 'Reprogramar'
                    }),
            ),
          ),
        ]),
      ),
    );
  }

  /// Sugerencias y salidas del conflicto: espacios cercanos, sillones libres, sobrecupo, fuera de horario.
  List<Widget> _salidas(DatosAgenda d, Rol rol, DateTime ahora) {
    final w = <Widget>[];
    if (_codigoError == 'SOLAPE_DOCTOR' && _doctorId != null) {
      final dia0 = d.zona.inicioDelDiaUtc(_fecha),
          dia1 = d.zona.inicioDelDiaUtc(_fecha.add(const Duration(days: 1)));
      final base = d.entradaEspacios(
          fecha: _fecha,
          doctoresIds: [_doctorId!],
          citas: d.citasEntre(dia0, dia1.add(const Duration(days: 15))),
          ahora: ahora);
      final s = sugerencias(
          base: base,
          doctorId: _doctorId!,
          desde: _fecha,
          duracionMin: _duracion,
          instante: _minutos == null ? null : _inicioUtc(d));
      if (s.isEmpty) {
        w.add(const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
                'No encontramos espacios libres en los próximos 14 días. Prueba con otro doctor.')));
      } else {
        w.add(const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Espacios libres cercanos')));
        w.add(Wrap(spacing: 8, children: [
          for (final t in s)
            ActionChip(
              label: Text(
                  '${diaLista(d.zona.local(t.inicio))} ${hora12(d.zona.local(t.inicio))}'),
              onPressed: () => setState(() {
                final l = d.zona.local(t.inicio);
                _fecha = DateTime.utc(l.year, l.month, l.day);
                _minutos = l.hour * 60 + l.minute;
                _error = null;
                _codigoError = null;
              }),
            ),
        ]));
      }
      if (rol.esGestor) {
        w.add(TextButton(
            onPressed: _pedirSobrecupo,
            child: const Text('Agendar como sobrecupo')));
      }
    }
    if (_codigoError == 'SOLAPE_SILLON' && _minutos != null) {
      final ini = _inicioUtc(d);
      final dia0 = d.zona.inicioDelDiaUtc(_fecha),
          dia1 = d.zona.inicioDelDiaUtc(_fecha.add(const Duration(days: 1)));
      final libres = sillonesLibres(
          sillonesActivos: [
            for (final s in d.sillonesActivos) s.id
          ],
          citas: [
            for (final c in d.citasEntre(dia0, dia1))
              (
                sillonId: c.sillonId,
                inicio: c.inicio,
                fin: c.fin,
                activa: c.activa,
                id: c.id
              )
          ],
          inicio: ini,
          fin: ini.add(Duration(minutes: _duracion)),
          ignorarCitaId: widget.citaId);
      w.add(const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text('Sillones libres a esta hora')));
      w.add(Wrap(spacing: 8, children: [
        for (final id in libres)
          ActionChip(
              label: Text(d.sillon(id)?.nombre ?? 'Sillón'),
              onPressed: () => setState(() {
                    _sillonId = id;
                    _error = null;
                    _codigoError = null;
                  })),
        ActionChip(
            label: const Text('Dejar sin sillón'),
            onPressed: () => setState(() {
                  _sillonId = null;
                  _error = null;
                  _codigoError = null;
                })),
      ]));
    }
    if (_codigoError == 'FUERA_DE_HORARIO' && rol.esGestor) {
      w.add(SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Agendar de todos modos'),
        value: _deTodosModos,
        onChanged: (v) => setState(() {
          _deTodosModos = v;
          if (v) {
            _error = null;
            _codigoError = null;
          }
        }),
      ));
    }
    return w;
  }

  Future<void> _pedirSobrecupo() async {
    final c = TextEditingController();
    final motivo = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Agendar como sobrecupo'),
        content: TextField(
            controller: c,
            maxLength: 200,
            decoration: const InputDecoration(
                labelText: 'Motivo del sobrecupo',
                helperText:
                    'Para saber luego por qué hay dos citas a la vez.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar')),
          FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(96, 48)),
              onPressed: () => Navigator.pop(
                  ctx, c.text.trim().isEmpty ? null : c.text.trim()),
              child: const Text('Agendar sobrecupo')),
        ],
      ),
    );
    c.dispose();
    if (motivo != null) {
      setState(() {
        _sobrecupoMotivo = motivo;
        _error = null;
        _codigoError = null;
      });
    }
  }
}

class _CampoBoton extends StatelessWidget {
  const _CampoBoton(
      {required this.etiqueta,
      required this.valor,
      required this.icono,
      required this.onTap,
      this.sufijo});
  final String etiqueta;
  final String valor;
  final IconData icono;
  final VoidCallback? onTap;
  final String? sufijo;
  @override
  Widget build(BuildContext context) => Semantics(
        button: onTap != null,
        label: '$etiqueta: $valor',
        excludeSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: InputDecorator(
            decoration: InputDecoration(
                labelText: etiqueta,
                suffixIcon: onTap == null ? null : Icon(icono)),
            child: Text(valor, style: const TextStyle(fontSize: 16)),
          ),
        ),
      );
}

/// Convierte "2026-12-10" a fecha (para los parámetros de ruta).
DateTime? fechaDeParametro(String? s) {
  if (s == null) return null;
  final d = DateTime.tryParse(s);
  return d == null ? null : DateTime.utc(d.year, d.month, d.day);
}

String paramFecha(DateTime d) => fechaIso(d);
