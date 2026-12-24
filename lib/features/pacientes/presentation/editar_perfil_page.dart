import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/platform/pantalla_segura.dart';
import '../../../core/network/api_error.dart';
import '../../agenda/domain/modelos.dart';
import '../../agenda/presentation/widgets_agenda.dart';
import '../../agenda/data/agenda_providers.dart';
import '../data/expediente_api.dart';
import '../data/expediente_providers.dart';
import '../domain/errores_expediente.dart';
import '../domain/idempotencia.dart';
import '../domain/perfil.dart';
import 'widgets_expediente.dart';

/// Edición de los datos adicionales del perfil (DPI, correo, ocupación, estado civil, municipio).
/// En línea: el borrador vive solo en la pantalla; si falla, se conserva para reintentar.
class EditarPerfilPage extends ConsumerWidget {
  const EditarPerfilPage({super.key, required this.pacienteId});
  final String pacienteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perfil = ref.watch(perfilProvider(pacienteId));
    return Scaffold(
      appBar: AppBar(title: const Text('Editar datos')),
      body: vistaAsync<PerfilPaciente>(
        perfil,
        queVer: 'el perfil',
        reintentar: () => ref.invalidate(perfilProvider(pacienteId)),
        datos: (p) => _FormPerfil(perfil: p),
      ),
    );
  }
}

class _FormPerfil extends ConsumerStatefulWidget {
  const _FormPerfil({required this.perfil});
  final PerfilPaciente perfil;

  @override
  ConsumerState<_FormPerfil> createState() => _FormPerfilState();
}

class _FormPerfilState extends ConsumerState<_FormPerfil> {
  late final PerfilPaciente _p = widget.perfil;
  late final bool _esGestor =
      (ref.read(rolActualProvider) ?? Rol.asistente).esGestor;
  late final AccesoDpi _accesoDpi =
      accesoDpi(esGestor: _esGestor, dpiActual: _p.dpi);
  late final _dpi = TextEditingController(
      text: _accesoDpi == AccesoDpi.editable ? (_p.dpi ?? '') : '');
  late final _correo = TextEditingController(text: _p.correo ?? '');
  late final _ocupacion = TextEditingController(text: _p.ocupacion ?? '');
  late final _municipio = TextEditingController();
  late String? _estadoCivil = _p.estadoCivil;
  late int _version = _p.version;
  final _clave = GlobalKey<FormState>();
  final _op = IdempotenciaOp();
  bool _enviando = false;
  bool _municipioInicial = false;
  List<Municipio>? _lista;
  String? _error;
  bool _errorVersion = false;
  Map<String, dynamic>? _duplicado;

  @override
  void initState() {
    super.initState();
    PantallaSegura.activar();
  }

  @override
  void dispose() {
    PantallaSegura.desactivar();
    _dpi.dispose();
    _correo.dispose();
    _ocupacion.dispose();
    _municipio.dispose();
    super.dispose();
  }

  bool get _sucio => _cambios().isNotEmpty;

  /// Código del municipio según el texto del campo: vacío = sin municipio; si no coincide con la lista, null y [_municipioInvalido].
  String? _codigoMunicipio() {
    final lista = _lista;
    if (lista == null) {
      return _p.municipioCodigo; // la lista aún no cargó: no se toca
    }
    final t = _municipio.text.trim();
    if (t.isEmpty) return null;
    return lista.where((m) => m.etiqueta == t).firstOrNull?.codigo;
  }

  bool get _municipioInvalido =>
      _lista != null &&
      _municipio.text.trim().isNotEmpty &&
      _codigoMunicipio() == null;

  /// Solo lo que cambió respecto a lo cargado (nunca se reenvía un campo igual).
  Map<String, dynamic> _cambios() {
    final c = <String, dynamic>{};
    if (_accesoDpi != AccesoDpi.soloLectura) {
      final txt = _dpi.text.trim();
      final antes = _accesoDpi == AccesoDpi.editable ? (_p.dpi ?? '') : '';
      if (txt != antes.trim()) {
        c['dpi'] = txt.isEmpty ? null : (normalizarDpi(txt) ?? txt);
      }
    }
    final correo = _correo.text.trim().toLowerCase();
    if (correo != (_p.correo ?? '')) {
      c['correo'] = correo.isEmpty ? null : correo;
    }
    final ocup = _ocupacion.text.trim();
    if (ocup != (_p.ocupacion ?? '')) {
      c['ocupacion'] = ocup.isEmpty ? null : ocup;
    }
    if (_estadoCivil != _p.estadoCivil) c['estadoCivil'] = _estadoCivil;
    if (!_municipioInvalido && _codigoMunicipio() != _p.municipioCodigo) {
      c['municipioCodigo'] = _codigoMunicipio();
    }
    return c;
  }

  Future<void> _guardar() async {
    if (_enviando) return;
    if (!(_clave.currentState?.validate() ?? false) || _municipioInvalido) {
      setState(() {});
      return;
    }
    final cambios = _cambios();
    if (cambios.isEmpty) {
      if (mounted) context.pop();
      return;
    }
    if (cambios.containsKey('dpi') && cambios['dpi'] == null) {
      final ok = await confirmar(
          context, '¿Quitar el DPI?', 'El paciente quedará sin DPI registrado.',
          si: 'Quitar DPI');
      if (!ok) return;
    }
    setState(() {
      _enviando = true;
      _error = null;
      _errorVersion = false;
      _duplicado = null;
    });
    final opId = _op.para({'v': _version, ...cambios});
    try {
      await ref.read(expedienteApiProvider).editarPerfil(_p.id,
          opId: opId, versionEsperada: _version, cambios: cambios);
      ref.invalidate(perfilProvider(_p.id));
      if (!mounted) return;
      avisar(context, 'Datos guardados.');
      context.pop();
    } catch (e) {
      final f = ApiFallo.desde(e);
      if (f.statusCode != null && f.statusCode! < 500) _op.rechazada();
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _errorVersion = esVersionDesactualizada(f);
        if (f.statusCode == 409 && f.codigo == 'DPI_DUPLICADO') {
          final p = f.detalle?['paciente'];
          _duplicado =
              p is Map ? Map<String, dynamic>.from(p) : <String, dynamic>{};
          _error = null;
        } else {
          _error = mensajeEscritura(f, const {
            'DPI_INVALIDO': 'El DPI no es válido.',
            'MUNICIPIO_INVALIDO': 'Elige un municipio válido.',
            'TUTOR_REQUERIDO':
                'Un menor de edad necesita al menos un tutor. Agrégalo primero.',
          });
        }
      });
    }
  }

  /// «Recargar»: toma la versión vigente del servidor y conserva lo que escribiste.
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
          'Se actualizó la versión. Revisa tu texto y guarda de nuevo.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = mensajeLectura(ApiFallo.desde(e), 'el perfil'));
    }
  }

  Future<void> _salir() async {
    final ok = await confirmar(
        context, '¿Descartar cambios?', 'Se perderá lo que escribiste.',
        si: 'Descartar', no: 'Seguir editando');
    if (ok && mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final municipios = ref.watch(municipiosProvider);
    final lista = municipios.valueOrNull;
    _lista = lista;
    if (lista != null && !_municipioInicial) {
      _municipioInicial = true;
      _municipio.text = lista
              .where((m) => m.codigo == _p.municipioCodigo)
              .firstOrNull
              ?.etiqueta ??
          '';
    }
    return PopScope(
      canPop: !_sucio || _enviando,
      onPopInvoked: (didPop) {
        if (!didPop) _salir();
      },
      child: Form(
        key: _clave,
        onChanged: () => setState(() {}),
        child: ListView(padding: const EdgeInsets.all(16), children: [
          if (_error != null)
            AvisoExpediente(_error!,
                tipo: TipoAviso.error,
                textoAccion: _errorVersion ? 'Recargar' : null,
                alAccion: _errorVersion ? _recargar : null),
          if (_duplicado != null)
            AvisoExpediente(
              'Ya existe un paciente con este DPI: ${_duplicado!['nombres'] ?? ''} ${_duplicado!['apellidos'] ?? ''}.'
                  .replaceAll('  ', ' '),
              tipo: TipoAviso.error,
              textoAccion:
                  _duplicado!['id'] is String ? 'Abrir ese expediente' : null,
              alAccion: _duplicado!['id'] is String
                  ? () => context.go('/pacientes/${_duplicado!['id']}/datos')
                  : null,
            ),
          _campoDpi(),
          const SizedBox(height: 16),
          TextFormField(
            controller: _correo,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(labelText: 'Correo (opcional)'),
            validator: (v) => validarCorreo(v ?? ''),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _ocupacion,
            maxLength: 80,
            textCapitalization: TextCapitalization.sentences,
            decoration:
                const InputDecoration(labelText: 'Ocupación (opcional)'),
            validator: (v) => validarOcupacion(v ?? ''),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String?>(
            value: _estadoCivil,
            decoration: const InputDecoration(labelText: 'Estado civil'),
            items: [
              const DropdownMenuItem<String?>(
                  value: null, child: Text('Sin especificar')),
              for (final e in estadosCiviles.entries)
                DropdownMenuItem<String?>(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) => setState(() => _estadoCivil = v),
          ),
          const SizedBox(height: 16),
          _campoMunicipio(municipios, lista),
          const SizedBox(height: 24),
          FilledButton(
            style:
                FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _enviando ? null : _guardar,
            child: Text(_enviando ? 'Guardando…' : 'Guardar'),
          ),
          const SizedBox(height: 8),
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed:
                _enviando ? null : () => _sucio ? _salir() : context.pop(),
            child: const Text('Cancelar'),
          ),
        ]),
      ),
    );
  }

  Widget _campoDpi() {
    switch (_accesoDpi) {
      case AccesoDpi.soloLectura:
        return InputDecorator(
          decoration: const InputDecoration(
            labelText: 'DPI',
            helperText:
                'Solo el doctor y la encargada ven o cambian el DPI completo.',
            helperMaxLines: 2,
          ),
          child: Semantics(
            label:
                'DPI terminado en ${RegExp(r'(\d{4})$').firstMatch(_p.dpi ?? '')?.group(1) ?? ''}',
            excludeSemantics: true,
            child: Text(_p.dpi ?? ''),
          ),
        );
      case AccesoDpi.ocultoParaIngresar:
      case AccesoDpi.editable:
        return TextFormField(
          controller: _dpi,
          keyboardType: TextInputType.number,
          autocorrect: false,
          enableSuggestions: false,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[\d\s-]')),
            LengthLimitingTextInputFormatter(20)
          ],
          decoration: InputDecoration(
            labelText: 'DPI (13 dígitos)',
            helperText: _accesoDpi == AccesoDpi.ocultoParaIngresar
                ? 'Puedes registrarlo porque el paciente aún no tiene DPI.'
                : null,
            helperMaxLines: 2,
          ),
          validator: (v) {
            final t = (v ?? '').trim();
            if (t.isEmpty) return null;
            return normalizarDpi(t) == null
                ? 'El DPI debe tener 13 dígitos.'
                : null;
          },
        );
    }
  }

  Widget _campoMunicipio(
      AsyncValue<List<Municipio>> municipios, List<Municipio>? lista) {
    if (municipios.hasError && lista == null) {
      return AvisoExpediente('No se pudo cargar la lista de municipios.',
          tipo: TipoAviso.error,
          textoAccion: 'Reintentar',
          alAccion: () => ref.invalidate(municipiosProvider));
    }
    if (lista == null) {
      return const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Text('Cargando municipios…'));
    }
    return LayoutBuilder(
      builder: (context, c) => DropdownMenu<String>(
        controller: _municipio,
        width: c.maxWidth,
        label: const Text('Municipio'),
        enableFilter: true,
        requestFocusOnTap: true,
        menuHeight: 280,
        dropdownMenuEntries: [
          for (final m in lista)
            DropdownMenuEntry<String>(value: m.codigo, label: m.etiqueta)
        ],
        onSelected: (_) => setState(() {}),
        errorText:
            _municipioInvalido ? 'Elige un municipio de la lista.' : null,
      ),
    );
  }
}
