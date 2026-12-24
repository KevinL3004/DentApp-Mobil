import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_error.dart';
import '../../../core/platform/pantalla_segura.dart';
import '../../agenda/data/agenda_providers.dart';
import '../../agenda/domain/modelos.dart';
import '../../agenda/presentation/widgets_agenda.dart';
import '../../auth/auth_providers.dart';
import '../../pacientes/domain/errores_expediente.dart';
import '../../pacientes/domain/idempotencia.dart';
import '../../pacientes/presentation/widgets_expediente.dart';
import '../data/historia_providers.dart';
import '../domain/nota.dart';
import 'notas_tab.dart' show fechaNota;

/// Nueva nota o edición de una existente (≤ 24 h). Solo el DOCTOR. «Compartida» no se elige aquí:
/// se comparte con el comando explícito de la lista. Devuelve la [Nota] guardada con `pop`.
class NotaFormPage extends ConsumerStatefulWidget {
  const NotaFormPage({super.key, required this.pacienteId, this.nota});
  final String pacienteId;
  final Nota? nota;

  @override
  ConsumerState<NotaFormPage> createState() => _NotaFormPageState();
}

class _NotaFormPageState extends ConsumerState<NotaFormPage> {
  late final _comentario =
      TextEditingController(text: widget.nota?.comentario ?? '');
  late final _piezas =
      TextEditingController(text: widget.nota?.piezas.join(', ') ?? '');
  late final _sistolica =
      TextEditingController(text: widget.nota?.sistolica?.toString() ?? '');
  late final _diastolica =
      TextEditingController(text: widget.nota?.diastolica?.toString() ?? '');
  late final _pulso =
      TextEditingController(text: widget.nota?.pulso?.toString() ?? '');
  late Visibilidad _vis = widget.nota?.visibilidad ?? Visibilidad.equipo;
  late String _fecha = widget.nota?.fechaAtencion ?? _hoy();
  late int _version = widget.nota?.version ?? 1;
  final _clave = GlobalKey<FormState>();
  final _op = IdempotenciaOp();
  bool _enviando = false;
  bool _errorVersion = false;
  String? _error;

  bool get _esEdicion => widget.nota != null;

  String _hoy() {
    final l = ref.read(zonaClinicaProvider).local(ref.read(relojProvider)());
    return '${l.year}-${l.month.toString().padLeft(2, '0')}-${l.day.toString().padLeft(2, '0')}';
  }

  @override
  void initState() {
    super.initState();
    PantallaSegura.activar();
  }

  @override
  void dispose() {
    PantallaSegura.desactivar();
    for (final c in [_comentario, _piezas, _sistolica, _diastolica, _pulso]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _sucio {
    final n = widget.nota;
    if (n == null) {
      return _comentario.text.trim().isNotEmpty ||
          _piezas.text.trim().isNotEmpty ||
          _sistolica.text.isNotEmpty ||
          _diastolica.text.isNotEmpty ||
          _pulso.text.isNotEmpty;
    }
    return _comentario.text.trim() != n.comentario ||
        _piezas.text.trim() != n.piezas.join(', ') ||
        _vis != n.visibilidad;
  }

  Future<void> _elegirFecha() async {
    final base = DateTime.tryParse(_fecha) ?? DateTime.now();
    final hoy = DateTime.tryParse(_hoy()) ?? base;
    final f = await showDatePicker(
        context: context,
        initialDate: base.isAfter(hoy) ? hoy : base,
        firstDate: DateTime(hoy.year - 5),
        lastDate: hoy,
        locale: const Locale('es', 'GT'));
    if (f != null) {
      setState(() => _fecha =
          '${f.year}-${f.month.toString().padLeft(2, '0')}-${f.day.toString().padLeft(2, '0')}');
    }
  }

  Future<void> _guardar() async {
    if (_enviando) return;
    if (!(_clave.currentState?.validate() ?? false)) return;
    final piezas = parsearPiezas(_piezas.text)!;
    final api = ref.read(historiaApiProvider);
    setState(() {
      _enviando = true;
      _error = null;
      _errorVersion = false;
    });
    try {
      final Nota n;
      final comentario = _comentario.text.trim();
      if (_esEdicion) {
        final o = widget.nota!;
        final cambiaPiezas = piezas.join(',') != o.piezas.join(',');
        final cambiaVis = _vis != o.visibilidad;
        if (comentario == o.comentario && !cambiaPiezas && !cambiaVis) {
          if (!mounted) return;
          setState(() => _enviando = false);
          avisar(context, 'No hay cambios que guardar.');
          return;
        }
        n = await api.editarNota(
          o.id,
          versionEsperada: _version,
          comentario: comentario != o.comentario ? comentario : null,
          piezas: cambiaPiezas ? piezas : null,
          visibilidad: cambiaVis ? _vis : null,
        );
      } else {
        final cuerpo = {
          'f': _fecha,
          'c': comentario,
          'p': piezas,
          's': _sistolica.text,
          'd': _diastolica.text,
          'u': _pulso.text,
          'v': _vis.name
        };
        n = await api.crearNota(
          widget.pacienteId,
          id: _op.para(cuerpo),
          fechaAtencion: _fecha,
          comentario: comentario,
          piezas: piezas,
          sistolica: int.tryParse(_sistolica.text.trim()),
          diastolica: int.tryParse(_diastolica.text.trim()),
          pulso: int.tryParse(_pulso.text.trim()),
          visibilidad: _vis,
        );
      }
      if (!mounted) return;
      avisar(context, 'Nota guardada.');
      context.pop(n);
    } catch (e) {
      final f = ApiFallo.desde(e);
      if (f.statusCode != null && f.statusCode! < 500) _op.rechazada();
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _errorVersion = esVersionDesactualizada(f);
        _ultimaVersion = versionActualDe(f);
        _error = _mensaje(f);
      });
    }
  }

  String _mensaje(ApiFallo f) {
    if (f.statusCode == 403) return 'Solo el doctor puede escribir notas.';
    if (f.statusCode == 409 && f.codigo == 'NOTA_NO_EDITABLE') {
      return f.detalle?['motivo'] == 'COMPARTIDA'
          ? 'Deja de compartir la nota para editarla.'
          : 'Ya pasaron 24 horas. Agrega una adenda.';
    }
    return mensajeEscritura(f, const {
      'PIEZA_INVALIDA': 'Pieza no válida. Usa numeración FDI (11–48, 51–85).',
      'CITA_NO_VALIDA': 'Elige una cita atendida de este paciente.',
      'VISIBILIDAD_INVALIDA': 'Esa visibilidad no se puede elegir aquí.',
      'FECHA_INVALIDA': 'La fecha de atención no es válida.',
    });
  }

  /// «Recargar» (409 por versión): toma la versión vigente y conserva el texto escrito.
  void _recargar() {
    setState(() {
      if (_ultimaVersion != null) _version = _ultimaVersion!;
      _errorVersion = false;
      _error = null;
    });
    avisar(
        context, 'Se actualizó la versión. Revisa tu texto y guarda de nuevo.');
  }

  int? _ultimaVersion;

  Future<void> _salir() async {
    final ok = await confirmar(
        context, '¿Descartar cambios?', 'Se perderá lo que escribiste.',
        si: 'Descartar', no: 'Seguir editando');
    if (ok && mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final esDoctor = ref.watch(rolActualProvider) == Rol.doctor;
    if (!esDoctor) {
      return Scaffold(
        appBar: AppBar(title: const Text('Nota')),
        body: ListView(padding: const EdgeInsets.all(16), children: const [
          AvisoExpediente('Solo el doctor puede escribir notas.',
              tipo: TipoAviso.error)
        ]),
      );
    }
    return PopScope(
      canPop: !_sucio || _enviando,
      onPopInvoked: (didPop) {
        if (!didPop) _salir();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(_esEdicion ? 'Editar nota' : 'Nueva nota')),
        body: Form(
          key: _clave,
          onChanged: () => setState(() {}),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            if (_error != null)
              AvisoExpediente(_error!,
                  tipo: TipoAviso.error,
                  textoAccion: _errorVersion ? 'Recargar' : null,
                  alAccion: _errorVersion ? _recargar : null),
            if (!_esEdicion)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(children: [
                  Expanded(
                      child: Text('Fecha de atención: ${fechaNota(_fecha)}')),
                  BotonOutline('Cambiar fecha',
                      alPulsar: _enviando ? null : _elegirFecha),
                ]),
              ),
            TextFormField(
              controller: _piezas,
              keyboardType: TextInputType.text,
              autocorrect: false,
              enableSuggestions: false,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[\d,\s]'))
              ],
              decoration: const InputDecoration(
                  labelText: 'Piezas (FDI)', helperText: 'Ej.: 16, 26'),
              validator: (v) => parsearPiezas(v ?? '') == null
                  ? 'Pieza no válida. Usa numeración FDI (11–48, 51–85).'
                  : null,
            ),
            if (!_esEdicion) ...[
              const SizedBox(height: 12),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                    child: _numero(_sistolica, 'Presión alta',
                        validar: (_) =>
                            validarPresion(_sistolica.text, _diastolica.text))),
                const SizedBox(width: 8),
                Expanded(child: _numero(_diastolica, 'Presión baja')),
                const SizedBox(width: 8),
                Expanded(
                    child: _numero(_pulso, 'Pulso',
                        validar: (v) => validarPulso(v ?? ''))),
              ]),
            ],
            const SizedBox(height: 12),
            TextFormField(
              controller: _comentario,
              maxLength: maxComentarioNota,
              minLines: 5,
              maxLines: 12,
              keyboardType: TextInputType.multiline,
              textCapitalization: TextCapitalization.sentences,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                  labelText: 'Comentario', alignLabelWithHint: true),
              validator: (v) => validarComentario(v ?? ''),
            ),
            const SizedBox(height: 8),
            Semantics(header: true, child: const Text('Visibilidad')),
            if (_vis == Visibilidad.compartida)
              const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                      'Nota compartida con el paciente. Deja de compartirla desde la lista para cambiar su visibilidad.'))
            else
              for (final o in const [
                Visibilidad.equipo,
                Visibilidad.soloDoctores
              ])
                RadioListTile<Visibilidad>(
                  contentPadding: EdgeInsets.zero,
                  value: o,
                  groupValue: _vis,
                  title: Text(textoVisibilidad(o)),
                  onChanged: _enviando
                      ? null
                      : (v) => setState(() => _vis = v ?? _vis),
                ),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48)),
              onPressed: _enviando ? null : _guardar,
              child: Text(_enviando ? 'Guardando…' : 'Guardar nota'),
            ),
            const SizedBox(height: 8),
            TextButton(
              style:
                  TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed:
                  _enviando ? null : () => _sucio ? _salir() : context.pop(),
              child: const Text('Cancelar'),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _numero(TextEditingController c, String etiqueta,
          {String? Function(String?)? validar}) =>
      TextFormField(
        controller: c,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(3)
        ],
        decoration: InputDecoration(labelText: etiqueta, errorMaxLines: 4),
        validator: validar,
      );
}
