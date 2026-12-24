import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/platform/pantalla_segura.dart';
import '../../../core/network/api_error.dart';
import '../../../core/theme/app_colors.dart';
import '../../agenda/domain/modelos.dart';
import '../../agenda/presentation/widgets_agenda.dart';
import '../../agenda/data/agenda_providers.dart';
import '../data/expediente_providers.dart';
import '../domain/errores_expediente.dart';
import '../domain/perfil.dart';
import 'widgets_expediente.dart';

/// Tutores del paciente (≤ 3). El servidor reemplaza la lista completa, así que la pantalla envía
/// siempre todos. Un menor no puede quedar sin tutor.
class TutoresPage extends ConsumerWidget {
  const TutoresPage({super.key, required this.pacienteId});
  final String pacienteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perfil = ref.watch(perfilProvider(pacienteId));
    return Scaffold(
      appBar: AppBar(title: const Text('Tutores')),
      body: vistaAsync<PerfilPaciente>(
        perfil,
        queVer: 'los tutores',
        reintentar: () => ref.invalidate(perfilProvider(pacienteId)),
        datos: (p) => _FormTutores(perfil: p),
      ),
    );
  }
}

class _BorradorTutor {
  _BorradorTutor(Tutor t)
      : id = t.id,
        nombre = TextEditingController(text: t.nombre),
        celular = TextEditingController(
            text: t.celular.startsWith('+502')
                ? t.celular.substring(4)
                : t.celular),
        dpi = TextEditingController(text: t.dpi ?? ''),
        parentesco = t.parentesco;
  _BorradorTutor.nuevo()
      : id = null,
        nombre = TextEditingController(),
        celular = TextEditingController(),
        dpi = TextEditingController(),
        parentesco = 'MADRE';

  final String? id;
  final TextEditingController nombre;
  final TextEditingController celular;
  final TextEditingController dpi;
  String parentesco;

  void dispose() {
    nombre.dispose();
    celular.dispose();
    dpi.dispose();
  }
}

class _FormTutores extends ConsumerStatefulWidget {
  const _FormTutores({required this.perfil});
  final PerfilPaciente perfil;

  @override
  ConsumerState<_FormTutores> createState() => _FormTutoresState();
}

class _FormTutoresState extends ConsumerState<_FormTutores> {
  late final PerfilPaciente _p = widget.perfil;
  late final bool _esGestor =
      (ref.read(rolActualProvider) ?? Rol.asistente).esGestor;
  late final List<_BorradorTutor> _tutores = [
    for (final t in _p.tutores) _BorradorTutor(t)
  ];
  late int _version = _p.version;
  bool _enviando = false;
  bool _errorVersion = false;
  String? _error;

  /// El servidor enmascara el DPI de los tutores para la asistente y borra el DPI de un tutor si no
  /// se reenvía: por eso la asistente no edita tutores que ya tienen DPI (fail secure).
  bool get _bloqueado =>
      !_esGestor && _p.tutores.any((t) => (t.dpi ?? '').isNotEmpty);

  @override
  void initState() {
    super.initState();
    PantallaSegura.activar();
  }

  @override
  void dispose() {
    PantallaSegura.desactivar();
    for (final t in _tutores) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> _guardar() async {
    if (_enviando) return;
    final cuerpo = <Map<String, dynamic>>[];
    for (final t in _tutores) {
      final e = validarTutor(
          nombre: t.nombre.text, celular: t.celular.text, dpi: t.dpi.text);
      if (e != null) return setState(() => _error = e);
      final dpi = normalizarDpi(t.dpi.text);
      cuerpo.add({
        if (t.id != null) 'id': t.id,
        'nombre': t.nombre.text.trim(),
        'parentesco': t.parentesco,
        'celular': normalizarCelular(t.celular.text),
        if (dpi != null) 'dpi': dpi,
      });
    }
    if (cuerpo.isEmpty && _p.esMenor) {
      return setState(
          () => _error = 'Un menor de edad necesita al menos un tutor.');
    }
    setState(() {
      _enviando = true;
      _error = null;
      _errorVersion = false;
    });
    try {
      await ref
          .read(expedienteApiProvider)
          .guardarTutores(_p.id, versionEsperada: _version, tutores: cuerpo);
      ref.invalidate(perfilProvider(_p.id));
      if (!mounted) return;
      avisar(context, 'Tutores guardados.');
      context.pop();
    } catch (e) {
      final f = ApiFallo.desde(e);
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _errorVersion = esVersionDesactualizada(f);
        _error = mensajeEscritura(f, const {
          'TUTOR_REQUERIDO': 'Un menor de edad necesita al menos un tutor.',
          'DPI_INVALIDO': 'El DPI de un tutor no es válido.',
          'TELEFONO_INVALIDO': 'El celular de un tutor no es válido.',
        });
      });
    }
  }

  Future<void> _recargar() async {
    try {
      final nuevo = await ref.refresh(perfilProvider(_p.id).future);
      if (!mounted) return;
      setState(() {
        _version = nuevo.version;
        _errorVersion = false;
        _error = null;
      });
      avisar(context,
          'Se actualizó la versión. Revisa los tutores y guarda de nuevo.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = mensajeLectura(ApiFallo.desde(e), 'los tutores'));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_bloqueado) {
      return ListView(padding: const EdgeInsets.all(16), children: const [
        AvisoExpediente(
            'Los tutores con DPI solo los edita el doctor o la encargada.',
            tipo: TipoAviso.advertencia),
      ]);
    }
    return ListView(padding: const EdgeInsets.all(16), children: [
      if (_error != null)
        AvisoExpediente(_error!,
            tipo: TipoAviso.error,
            textoAccion: _errorVersion ? 'Recargar' : null,
            alAccion: _errorVersion ? _recargar : null),
      if (_tutores.isEmpty)
        const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text('Sin tutores registrados.')),
      for (var i = 0; i < _tutores.length; i++) _tarjeta(i),
      if (_tutores.length < maxTutores)
        BotonOutline('Agregar tutor',
            icono: Icons.add,
            alPulsar: _enviando
                ? null
                : () => setState(() => _tutores.add(_BorradorTutor.nuevo())))
      else
        const Text('Máximo 3 tutores.'),
      const SizedBox(height: 24),
      FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: _enviando ? null : _guardar,
        child: Text(_enviando ? 'Guardando…' : 'Guardar'),
      ),
      const SizedBox(height: 8),
      TextButton(
        style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: _enviando ? null : () => context.pop(),
        child: const Text('Cancelar'),
      ),
    ]);
  }

  Widget _tarjeta(int i) {
    final t = _tutores[i];
    return Semantics(
      container: true,
      label: 'Tutor ${i + 1}',
      child: Card(
        margin: const EdgeInsets.only(bottom: 12),
        elevation: 0,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Tutor ${i + 1}',
                style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            TextField(
              controller: t.nombre,
              maxLength: 120,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Nombre'),
            ),
            DropdownButtonFormField<String>(
              value: t.parentesco,
              decoration: const InputDecoration(labelText: 'Parentesco'),
              items: [
                for (final e in parentescos.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value))
              ],
              onChanged: (v) =>
                  setState(() => t.parentesco = v ?? t.parentesco),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: t.celular,
              keyboardType: TextInputType.phone,
              autocorrect: false,
              enableSuggestions: false,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[\d\s+-]')),
                LengthLimitingTextInputFormatter(16)
              ],
              decoration:
                  const InputDecoration(labelText: 'Celular (8 dígitos)'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: t.dpi,
              keyboardType: TextInputType.number,
              autocorrect: false,
              enableSuggestions: false,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[\d\s-]')),
                LengthLimitingTextInputFormatter(20)
              ],
              decoration: const InputDecoration(
                  labelText: 'DPI del tutor (opcional, 13 dígitos)'),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    foregroundColor: context.dc.error),
                onPressed: _enviando
                    ? null
                    : () => setState(() => _tutores.removeAt(i).dispose()),
                icon: const Icon(Icons.delete_outline),
                label: Text('Quitar tutor ${i + 1}'),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
