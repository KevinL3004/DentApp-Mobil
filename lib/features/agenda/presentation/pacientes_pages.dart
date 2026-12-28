import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_error.dart';
import '../../../core/theme/app_colors.dart';
import '../../auth/auth_providers.dart';
import '../../auth/presentation/widgets/auth_widgets.dart';
import '../data/agenda_datos.dart';
import '../data/agenda_providers.dart';
import '../data/almacen_agenda.dart';
import '../data/comandos.dart';
import '../domain/busqueda.dart' show minimoBusqueda;
import '../domain/errores.dart';
import '../domain/formato.dart';
import '../domain/modelos.dart';
import 'widgets_agenda.dart';

/// Buscador de pacientes (AG-10…13). Con `elegir` devuelve el id al formulario de cita.
class BuscadorPage extends ConsumerStatefulWidget {
  const BuscadorPage({super.key, this.elegir = false});
  final bool elegir;

  @override
  ConsumerState<BuscadorPage> createState() => _BuscadorPageState();
}

class _BuscadorPageState extends ConsumerState<BuscadorPage> {
  final _q = TextEditingController();
  Timer? _espera;
  List<String> _ids = const [];
  bool _sinConexion = false;
  bool _buscando = false;

  @override
  void dispose() {
    _espera?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _cambio(String v) {
    _espera?.cancel();
    if (v.trim().length < minimoBusqueda) {
      setState(() {
        _ids = const [];
        _buscando = false;
      });
      return;
    }
    _espera = Timer(const Duration(milliseconds: 300), () => _buscar(v));
  }

  /// En línea consulta al servidor; si falla o no hay red, cae al índice local (AG-12).
  Future<void> _buscar(String v) async {
    setState(() => _buscando = true);
    final indice = ref.read(indiceBusquedaProvider);
    List<String> ids = indice.buscar(v);
    var local = true;
    try {
      final r = await ref.read(agendaApiProvider).buscarPacientes(v.trim());
      final almacen = ref.read(almacenAgendaProvider);
      ids = [];
      for (final x in r) {
        final id = x['id'] as String;
        ids.add(id);
        // Solo se completa lo que falta; los datos locales (completos) mandan.
        if (almacen.leer(Col.paciente, id) == null) {
          almacen.guardar(Col.paciente, {
            ...x,
            'version': x['version'] ?? 0,
            'telefono': x['telefono'] ?? ''
          });
        }
      }
      local = false;
    } on ApiFallo {
      // sin red o error: resultados locales
    }
    if (!mounted) return;
    setState(() {
      _ids = ids;
      _sinConexion = local;
      _buscando = false;
    });
    if (mounted) {
      SemanticsService.announce(
          ids.length == 1
              ? '1 paciente encontrado.'
              : '${ids.length} pacientes encontrados.',
          Directionality.of(context));
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(datosAgendaProvider);
    final hoy = ref.watch(relojProvider)().toUtc();
    final q = _q.text.trim();
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _q,
          autofocus: true,
          textInputAction: TextInputAction.search,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            hintText: widget.elegir ? 'Elegir paciente' : 'Buscar paciente',
            border: InputBorder.none,
            filled: false,
            suffixIcon: q.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Borrar búsqueda',
                    icon: const Icon(Icons.clear),
                    onPressed: () {
                      _q.clear();
                      _cambio('');
                      setState(() {});
                    }),
          ),
          onChanged: (v) {
            setState(() {});
            _cambio(v);
          },
        ),
      ),
      body: Column(children: [
        if (_sinConexion)
          const Padding(
            padding: EdgeInsets.all(16),
            child: BannerMensaje(
                'Resultados sin conexión. Solo se buscan los pacientes guardados en este teléfono.'),
          ),
        Expanded(
          child: q.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                      'Escribe al menos 3 letras del nombre o apellido, o los números del teléfono.'))
              : q.length < minimoBusqueda
                  ? const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('Escribe al menos 3 caracteres.'))
                  : _buscando
                      ? const Padding(
                          padding: EdgeInsets.all(16), child: Text('Buscando…'))
                      : _ids.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(16),
                              child: Text('No encontramos a nadie con «$q».'),
                            )
                          : ListView.builder(
                              itemCount: _ids.length,
                              itemBuilder: (c, i) {
                                final p = d.paciente(_ids[i]);
                                if (p == null) return const SizedBox.shrink();
                                final prox = d
                                    .citasDePaciente(p.id)
                                    .where((x) =>
                                        x.activa && x.inicio.isAfter(hoy))
                                    .firstOrNull;
                                final proxTxt = prox == null
                                    ? 'Sin cita próxima'
                                    : 'Próxima cita: ${diaLista(d.zona.local(prox.inicio))}, ${hora12(d.zona.local(prox.inicio))}';
                                return Semantics(
                                  label:
                                      '${p.nombreCompleto}, teléfono terminado en ${p.telefono.replaceAll(RegExp(r'\D'), '').split('').reversed.take(4).toList().reversed.join()}, ${proxTxt.toLowerCase()}',
                                  button: true,
                                  excludeSemantics: true,
                                  child: ListTile(
                                    minVerticalPadding: 12,
                                    title: Text(p.nombreCompleto),
                                    subtitle: Text(
                                        '${telefonoEnmascarado(p.telefono)}\n$proxTxt'),
                                    isThreeLine: true,
                                    trailing: p.esNuevo
                                        ? const ChipAgenda(
                                            'Paciente nuevo', Icons.fiber_new)
                                        : null,
                                    onTap: () {
                                      unawaited(Future.microtask(() => ref
                                          .read(syncServiceProvider)
                                          .retenerPaciente(p.id)));
                                      if (widget.elegir) {
                                        context.pop(p.id);
                                      } else {
                                        context.push('/pacientes/${p.id}');
                                      }
                                    },
                                  ),
                                );
                              },
                            ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48)),
              onPressed: () async {
                final id = await context.push<String>('/pacientes/nuevo');
                if (id != null && widget.elegir && context.mounted) {
                  context.pop(id);
                }
              },
              child: const Text('Nuevo paciente'),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Alta rápida y edición de datos básicos (AG-14…16). Sin sugerencias ni corrección del teclado.
class PacienteFormPage extends ConsumerStatefulWidget {
  const PacienteFormPage({super.key, this.pacienteId});
  final String? pacienteId;

  @override
  ConsumerState<PacienteFormPage> createState() => _PacienteFormPageState();
}

class _PacienteFormPageState extends ConsumerState<PacienteFormPage> {
  final _nombres = TextEditingController();
  final _apellidos = TextEditingController();
  final _telefono = TextEditingController();
  final _otro = TextEditingController();
  final _campana = TextEditingController();
  final _nota = TextEditingController();
  String? _origenId;
  bool? _whatsapp;
  DateTime? _nacimiento;
  bool _guardando = false;
  bool _iniciado = false;
  Map<String, String> _errores = {};
  String? _errorGeneral;
  Paciente? _original;

  @override
  void dispose() {
    for (final c in [_nombres, _apellidos, _telefono, _otro, _campana, _nota]) {
      c.dispose();
    }
    super.dispose();
  }

  void _iniciar(DatosAgenda d) {
    _iniciado = true;
    if (widget.pacienteId == null) return;
    final p = d.paciente(widget.pacienteId!);
    _original = p;
    if (p == null) return;
    _nombres.text = p.nombres;
    _apellidos.text = p.apellidos;
    _telefono.text = p.telefono
        .replaceAll(RegExp(r'\D'), '')
        .replaceFirst(RegExp(r'^502'), '');
    _origenId = p.origenId;
    _otro.text = p.origenTexto ?? '';
    _campana.text = p.campanaOrigen ?? '';
    _nota.text = p.nota ?? '';
    _whatsapp = p.aceptaWhatsapp;
    _nacimiento = p.fechaNacimiento == null
        ? null
        : DateTime.tryParse(p.fechaNacimiento!);
  }

  bool _validar(DatosAgenda d, DateTime hoy) {
    final e = <String, String>{};
    if (_nombres.text.trim().isEmpty) e['nombres'] = 'Escribe el nombre.';
    if (_nombres.text.trim().length > 80) {
      e['nombres'] = 'Máximo 80 caracteres.';
    }
    if (_apellidos.text.trim().isEmpty) e['apellidos'] = 'Escribe el apellido.';
    if (_telefono.text.isEmpty) {
      e['telefono'] = 'Escribe el teléfono.';
    } else if (!RegExp(r'^\d{8}$').hasMatch(_telefono.text)) {
      e['telefono'] = 'El teléfono debe tener 8 números.';
    }
    if (_origenId == null) e['origen'] = 'Elige cómo nos conoció.';
    final o = d.entrada(_origenId);
    if (o?.pideTexto == true && _otro.text.trim().isEmpty) {
      e['otro'] = 'Cuéntanos cómo nos conoció.';
    }
    if (_nacimiento != null && _nacimiento!.isAfter(hoy)) {
      e['nac'] = 'La fecha de nacimiento no puede ser futura.';
    }
    setState(() => _errores = e);
    return e.isEmpty;
  }

  Future<void> _guardar(DatosAgenda d, DateTime ahora) async {
    if (!_validar(d, ahora)) return;
    final cmd = ref.read(comandosProvider);
    final o = d.entrada(_origenId);
    setState(() {
      _guardando = true;
      _errorGeneral = null;
    });
    try {
      final nac = _nacimiento == null
          ? null
          : '${_nacimiento!.year}-${_nacimiento!.month.toString().padLeft(2, '0')}-${_nacimiento!.day.toString().padLeft(2, '0')}';
      if (_original == null) {
        // Posible repetido (AG-15): mismo teléfono o mismo nombre y apellido.
        final dup = ref.read(indiceBusquedaProvider).duplicados(
            telefono8: _telefono.text,
            nombres: _nombres.text,
            apellidos: _apellidos.text);
        var confirmado = false;
        if (dup.isNotEmpty) {
          final r = await _hojaDuplicado(d, dup);
          if (!mounted) return;
          if (r == null) {
            setState(() => _guardando = false);
            return;
          }
          if (r != '__nuevo') {
            context.pop(r);
            return;
          }
          confirmado = true;
        }
        final id = cmd.nuevoId();
        final res = await cmd.crearPaciente(
          id: id,
          nombres: _nombres.text,
          apellidos: _apellidos.text,
          telefono8: _telefono.text,
          origenId: _origenId!,
          origenTexto: o?.pideTexto == true ? _otro.text : null,
          fechaNacimiento: nac,
          campanaOrigen: _campana.text,
          aceptaWhatsapp: _whatsapp,
          nota: _nota.text,
          confirmarNoDuplicado: confirmado,
        );
        if (!mounted) return;
        if (res.estado == EstadoComando.rechazada) {
          setState(() {
            _guardando = false;
            _errorGeneral = res.codigo == 'POSIBLE_DUPLICADO'
                ? 'Ya hay alguien con el mismo teléfono o el mismo nombre. Revisa los datos.'
                : textoError(res.codigo);
          });
          return;
        }
        avisar(
            context,
            res.estado == EstadoComando.guardadaLocal
                ? 'Guardado en este teléfono. Se enviará cuando haya conexión.'
                : 'Paciente guardado.');
        context.pop(id);
      } else {
        final campos = <String, dynamic>{
          if (_original!.nombres != _nombres.text.trim())
            'nombres': _nombres.text.trim(),
          if (_original!.apellidos != _apellidos.text.trim())
            'apellidos': _apellidos.text.trim(),
          if (_original!.telefono != '+502${_telefono.text}')
            'telefono': '+502${_telefono.text}',
          if (_original!.origenId != _origenId) 'origenId': _origenId,
          if (o?.pideTexto == true &&
              (_original!.origenTexto ?? '') != _otro.text.trim())
            'origenTexto': _otro.text.trim(),
          if ((_original!.campanaOrigen ?? '') != _campana.text.trim())
            'campanaOrigen': _campana.text.trim(),
          if ((_original!.nota ?? '') != _nota.text.trim())
            'nota': _nota.text.trim(),
          if (_original!.aceptaWhatsapp != _whatsapp && _whatsapp != null)
            'aceptaWhatsapp': _whatsapp,
          if (_original!.fechaNacimiento != nac && nac != null)
            'fechaNacimiento': nac,
        };
        if (campos.isEmpty) {
          setState(() {
            _guardando = false;
            _errorGeneral = 'No hay cambios para guardar.';
          });
          return;
        }
        final res = await cmd.editarPaciente(_original!.id, campos);
        if (!mounted) return;
        if (res.estado == EstadoComando.rechazada) {
          setState(() {
            _guardando = false;
            _errorGeneral = res.codigo == 'VERSION_DESACTUALIZADA'
                ? 'Los datos cambiaron mientras los editabas. Cargamos la versión nueva; revisa y guarda de nuevo.'
                : textoError(res.codigo);
          });
          return;
        }
        avisar(
            context,
            res.estado == EstadoComando.guardadaLocal
                ? 'Guardado en este teléfono. Se enviará cuando haya conexión.'
                : 'Datos guardados.');
        context.pop();
      }
    } on ComandoInvalido catch (e) {
      setState(() {
        _guardando = false;
        _errorGeneral = textoError(e.codigo);
      });
    }
  }

  Future<String?> _hojaDuplicado(DatosAgenda d, List<String> ids) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Posible paciente repetido',
                    style: Theme.of(c).textTheme.titleLarge),
                const SizedBox(height: 8),
                const Text(
                    'Ya hay alguien con el mismo teléfono o el mismo nombre.'),
                for (final id in ids.take(5))
                  if (d.paciente(id) != null)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(d.paciente(id)!.nombreCompleto),
                      subtitle:
                          Text(telefonoEnmascarado(d.paciente(id)!.telefono)),
                      trailing: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 48)),
                          onPressed: () => Navigator.pop(c, id),
                          child: const Text('Usar a este paciente')),
                    ),
                TextButton(
                    onPressed: () => Navigator.pop(c, '__nuevo'),
                    child: const Text('Es otra persona, guardar')),
                TextButton(
                    onPressed: () => Navigator.pop(c),
                    child: const Text('Revisar los datos')),
              ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(datosAgendaProvider);
    final ahora = ref.watch(relojProvider)().toUtc();
    if (!_iniciado) _iniciar(d);
    final origenes = d.entradasDe('ORIGEN_PACIENTE');
    final o = d.entrada(_origenId);
    final editando = widget.pacienteId != null;
    // Sin sugerencias ni corrección: el teclado no debe aprender datos de pacientes (H-10).
    InputDecoration dec(String etiqueta, String? error,
            {String? ayuda, String? prefijo}) =>
        InputDecoration(
            labelText: etiqueta,
            errorText: error,
            helperText: ayuda,
            prefixText: prefijo);
    return Scaffold(
      appBar:
          AppBar(title: Text(editando ? 'Editar paciente' : 'Nuevo paciente')),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.all(16), children: [
              if (_errores.length > 3)
                Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: BannerMensaje('Revisa ${_errores.length} campos.',
                        tipo: TipoBanner.error)),
              TextField(
                key: const Key('nombres'),
                controller: _nombres,
                enableSuggestions: false,
                autocorrect: false,
                textCapitalization: TextCapitalization.words,
                maxLength: 80,
                autofocus: !editando,
                decoration: dec('Nombres (obligatorio)', _errores['nombres']),
              ),
              TextField(
                key: const Key('apellidos'),
                controller: _apellidos,
                enableSuggestions: false,
                autocorrect: false,
                textCapitalization: TextCapitalization.words,
                maxLength: 80,
                decoration:
                    dec('Apellidos (obligatorio)', _errores['apellidos']),
              ),
              TextField(
                key: const Key('telefono'),
                controller: _telefono,
                enableSuggestions: false,
                autocorrect: false,
                keyboardType: TextInputType.phone,
                maxLength: 8,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: dec('Teléfono (obligatorio)', _errores['telefono'],
                    ayuda: '8 números, sin el +502.', prefijo: '+502 '),
              ),
              DropdownButtonFormField<String>(
                value:
                    origenes.any((x) => x.id == _origenId) ? _origenId : null,
                decoration:
                    dec('¿Cómo nos conoció? (obligatorio)', _errores['origen']),
                items: [
                  for (final e in origenes)
                    DropdownMenuItem(value: e.id, child: Text(e.nombre))
                ],
                onChanged: (v) => setState(() => _origenId = v),
              ),
              if (origenes.isEmpty)
                const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                        'Todavía no se descargaron las opciones. Conéctate para continuar.')),
              if (o?.pideTexto == true)
                TextField(
                    controller: _otro,
                    enableSuggestions: false,
                    autocorrect: false,
                    maxLength: 80,
                    decoration: dec('¿Cuál?', _errores['otro'])),
              const SizedBox(height: 8),
              Text('¿Aceptas que le escribamos por WhatsApp?',
                  style: Theme.of(context).textTheme.bodyMedium),
              const SizedBox(height: 4),
              SegmentedButton<bool>(
                emptySelectionAllowed: true,
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: true, label: Text('Sí')),
                  ButtonSegment(value: false, label: Text('No'))
                ],
                selected: _whatsapp == null ? {} : {_whatsapp!},
                onSelectionChanged: (s) =>
                    setState(() => _whatsapp = s.isEmpty ? null : s.first),
              ),
              Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('Pregúntale al paciente antes de marcar «Sí».',
                      style: TextStyle(color: context.dc.textMuted))),
              ExpansionTile(
                title: const Text('Más datos (opcional)'),
                tilePadding: EdgeInsets.zero,
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(_nacimiento == null
                        ? 'Fecha de nacimiento'
                        : 'Nacimiento: ${fechaCorta(_nacimiento!)}'),
                    subtitle: _errores['nac'] == null
                        ? null
                        : Text(_errores['nac']!,
                            style: TextStyle(color: context.dc.warning)),
                    trailing: const Icon(Icons.event),
                    onTap: () async {
                      final r = await showDatePicker(
                          context: context,
                          initialDate: _nacimiento ?? DateTime(2000),
                          firstDate: DateTime(1900),
                          lastDate: DateTime.now(),
                          locale: const Locale('es', 'GT'));
                      if (r != null) setState(() => _nacimiento = r);
                    },
                  ),
                  TextField(
                      controller: _campana,
                      enableSuggestions: false,
                      autocorrect: false,
                      maxLength: 80,
                      decoration: dec('Campaña de origen', null,
                          ayuda:
                              'Si llegó por un anuncio o campaña, escríbela')),
                  TextField(
                      controller: _nota,
                      maxLength: 200,
                      maxLines: 2,
                      decoration: dec('Nota corta', null,
                          ayuda:
                              'Sin datos de salud. Solo algo práctico, como «prefiere llamadas».')),
                ],
              ),
              if (_errorGeneral != null)
                Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child:
                        BannerMensaje(_errorGeneral!, tipo: TipoBanner.error)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton(
              style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48)),
              onPressed: _guardando ? null : () => _guardar(d, ahora),
              child: Text(_guardando
                  ? 'Guardando…'
                  : editando
                      ? 'Guardar cambios'
                      : 'Guardar paciente'),
            ),
          ),
        ]),
      ),
    );
  }
}
