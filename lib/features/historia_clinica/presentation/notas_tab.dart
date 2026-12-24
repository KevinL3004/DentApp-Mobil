import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_error.dart';
import '../../../core/platform/pantalla_segura.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/estado_vista.dart';
import '../../agenda/data/agenda_providers.dart';
import '../../agenda/domain/formato.dart';
import '../../agenda/domain/modelos.dart';
import '../../agenda/presentation/widgets_agenda.dart';
import '../../auth/auth_controller.dart';
import '../../auth/auth_providers.dart';
import '../../pacientes/domain/errores_expediente.dart';
import '../../pacientes/domain/idempotencia.dart';
import '../../pacientes/presentation/widgets_expediente.dart';
import '../data/historia_providers.dart';
import '../domain/nota.dart';

/// `YYYY-MM-DD` a `dd/mm/aaaa`.
String fechaNota(String iso) {
  final p = iso.split('-');
  return p.length == 3 ? '${p[2]}/${p[1]}/${p[0]}' : iso;
}

IconData iconoVisibilidad(Visibilidad v) => switch (v) {
      Visibilidad.equipo => Icons.groups_outlined,
      Visibilidad.soloDoctores => Icons.lock_outline,
      Visibilidad.compartida => Icons.visibility_outlined,
    };

/// Pestaña Notas: lista cronológica con filtros y paginación por cursor. Solo en línea;
/// E y A leen, el DOCTOR autor escribe. La lista vive en memoria y se descarta al salir.
class NotasTab extends ConsumerStatefulWidget {
  const NotasTab({super.key, required this.pacienteId});
  final String pacienteId;

  @override
  ConsumerState<NotasTab> createState() => _NotasTabState();
}

class _NotasTabState extends ConsumerState<NotasTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  List<NotaConAdendas> _items = const [];
  String? _cursor;
  bool _cargando = true;
  bool _cargandoMas = false;
  ApiFallo? _fallo;
  String? _aviso;
  bool _avisoVersion = false;
  int? _pieza;
  String? _doctorId;
  String? _errorPieza;
  final Map<String, Autor> _autores = {};
  final _piezaCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    PantallaSegura.activar();
    _cargar();
  }

  @override
  void dispose() {
    PantallaSegura.desactivar();
    _piezaCtrl.dispose();
    super.dispose();
  }

  int _peticion = 0;

  Future<void> _cargar({bool mas = false}) async {
    if (mas ? _cargandoMas : false) return;
    final mia = mas ? _peticion : ++_peticion;
    setState(() {
      if (mas) {
        _cargandoMas = true;
      } else {
        _cargando = true;
        _fallo = null;
      }
    });
    try {
      final p = await ref.read(historiaApiProvider).notas(widget.pacienteId,
          pieza: _pieza, doctorId: _doctorId, cursor: mas ? _cursor : null);
      if (!mounted || mia != _peticion) return;
      setState(() {
        _items = mas ? [..._items, ...p.items] : p.items;
        _cursor = p.siguienteCursor;
        _cargando = false;
        _cargandoMas = false;
        for (final i in p.items) {
          _autores[i.nota.autor.id] = i.nota.autor;
        }
      });
    } catch (e) {
      final f = ApiFallo.desde(e);
      if (!mounted || mia != _peticion) return;
      if (mas && f.tipo == FalloTipo.cursorInvalido) return _cargar();
      setState(() {
        _fallo = f;
        _cargando = false;
        _cargandoMas = false;
      });
    }
  }

  void _filtrarPieza() {
    final t = _piezaCtrl.text.trim();
    if (t.isEmpty) {
      setState(() {
        _errorPieza = null;
        _pieza = null;
      });
      _cargar();
      return;
    }
    final l = parsearPiezas(t);
    if (l == null || l.length != 1) {
      setState(
          () => _errorPieza = 'Usa una pieza FDI válida (11 a 48, 51 a 85).');
      return;
    }
    setState(() => _errorPieza = null);
    _pieza = l.first;
    _cargar();
  }

  void _quitarFiltros() {
    _piezaCtrl.clear();
    setState(() {
      _pieza = null;
      _doctorId = null;
      _errorPieza = null;
    });
    _cargar();
  }

  void _reemplazarNota(Nota n) => setState(() {
        _items = [for (final i in _items) i.nota.id == n.id ? i.conNota(n) : i];
        _aviso = null;
      });

  /// Muestra el error de un comando sobre una nota. Si la lista quedó vieja, la recarga.
  void _falla(ApiFallo f) {
    String texto;
    var recargar = false;
    if (f.statusCode == 409 &&
        (f.codigo == 'YA_COMPARTIDA' || f.codigo == 'NO_COMPARTIDA')) {
      texto =
          'La nota ya estaba ${f.codigo == 'YA_COMPARTIDA' ? 'compartida' : 'sin compartir'}. Actualizamos la lista.';
      recargar = true;
    } else if (f.statusCode == 409 && f.codigo == 'NOTA_NO_EDITABLE') {
      texto = f.detalle?['motivo'] == 'COMPARTIDA'
          ? 'Deja de compartir la nota para editarla.'
          : 'Ya pasaron 24 horas. Agrega una adenda.';
      recargar = true;
    } else if (f.statusCode == 403) {
      texto = 'Solo el autor puede compartir esta nota.';
    } else {
      texto = mensajeEscritura(f);
    }
    setState(() {
      _aviso = texto;
      _avisoVersion = esVersionDesactualizada(f);
    });
    if (recargar) _cargar();
  }

  Future<void> _nueva() async {
    final r =
        await context.push<Nota>('/pacientes/${widget.pacienteId}/notas/nueva');
    if (r != null) _cargar();
  }

  Future<void> _editar(Nota n) async {
    final r = await context
        .push<Nota>('/pacientes/${widget.pacienteId}/notas/editar', extra: n);
    if (r != null) _reemplazarNota(r);
  }

  Future<void> _visibilidad(Nota n) async {
    final v = await showModalBottomSheet<Visibilidad>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final o in const [Visibilidad.equipo, Visibilidad.soloDoctores])
            ListTile(
              minVerticalPadding: 12,
              leading: Icon(iconoVisibilidad(o)),
              title: Text(textoVisibilidad(o)),
              trailing: n.visibilidad == o ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(c, o),
            ),
        ]),
      ),
    );
    if (v == null || v == n.visibilidad) return;
    try {
      _reemplazarNota(await ref
          .read(historiaApiProvider)
          .editarNota(n.id, versionEsperada: n.version, visibilidad: v));
    } catch (e) {
      _falla(ApiFallo.desde(e));
    }
  }

  Future<void> _compartir(Nota n, {required bool compartir}) async {
    final ok = await confirmar(
      context,
      compartir ? 'Compartir con el paciente' : 'Dejar de compartir',
      compartir
          ? 'Esta nota será visible para el paciente en su portal. ¿Compartirla?'
          : 'La nota volverá a ser solo para doctores.',
      si: compartir ? 'Compartir' : 'Dejar de compartir',
    );
    if (!ok || !mounted) return;
    try {
      final api = ref.read(historiaApiProvider);
      _reemplazarNota(compartir
          ? await api.compartir(n.id, versionEsperada: n.version)
          : await api.dejarDeCompartir(n.id, versionEsperada: n.version));
      if (mounted) {
        avisar(
            context,
            compartir
                ? 'Nota compartida con el paciente.'
                : 'La nota dejó de compartirse.');
      }
    } catch (e) {
      _falla(ApiFallo.desde(e));
    }
  }

  Future<void> _adenda(NotaConAdendas it) async {
    final a = await showDialog<Adenda>(
      context: context,
      barrierDismissible: false,
      builder: (_) => DialogoAdenda(notaId: it.nota.id),
    );
    if (a == null || !mounted) return;
    final yo = ref.read(authControllerProvider).usuario;
    final conAutor = Adenda(
        id: a.id,
        autor: Autor(yo?.id ?? '', yo?.nombre),
        texto: a.texto,
        visibilidad: a.visibilidad,
        creadoEn: a.creadoEn);
    setState(() => _items = [
          for (final i in _items)
            i.nota.id == it.nota.id ? i.conAdenda(conAutor) : i
        ]);
    avisar(context, 'Adenda guardada.');
  }

  Future<void> _compartirAdenda(NotaConAdendas it, Adenda a,
      {required bool compartir}) async {
    final ok = await confirmar(
      context,
      compartir ? 'Compartir adenda' : 'Dejar de compartir adenda',
      compartir
          ? 'Esta adenda será visible para el paciente en su portal (solo si la nota también está compartida). ¿Compartirla?'
          : 'La adenda volverá a ser solo para doctores.',
      si: compartir ? 'Compartir' : 'Dejar de compartir',
    );
    if (!ok || !mounted) return;
    try {
      final r = await ref
          .read(historiaApiProvider)
          .compartirAdenda(a.id, compartir: compartir);
      if (!mounted) return;
      final nueva = Adenda(
          id: a.id,
          autor: a.autor,
          texto: a.texto,
          visibilidad: r.visibilidad,
          creadoEn: a.creadoEn);
      setState(() => _items = [
            for (final i in _items)
              i.nota.id == it.nota.id ? i.conAdenda(nueva) : i
          ]);
    } catch (e) {
      _falla(ApiFallo.desde(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final esDoctor = ref.watch(rolActualProvider) == Rol.doctor;
    final yo = ref.watch(authControllerProvider).usuario?.id;
    final ahora = ref.watch(relojProvider)();
    final filtrando = _pieza != null || _doctorId != null;
    if (_cargando) return const EstadoVista.cargando();
    if (_fallo != null && _items.isEmpty) {
      return esSinRed(_fallo!)
          ? SinConexionExpediente('las notas', alReintentar: _cargar)
          : EstadoVista.error(
              mensaje: mensajeLectura(_fallo!, 'las notas'), alAccion: _cargar);
    }
    return ListView(padding: const EdgeInsets.all(16), children: [
      if (_aviso != null)
        AvisoExpediente(_aviso!,
            tipo: TipoAviso.error,
            textoAccion: _avisoVersion ? 'Recargar' : null,
            alAccion: _avisoVersion
                ? () {
                    setState(() => _aviso = null);
                    _cargar();
                  }
                : null),
      if (esDoctor)
        Align(
            alignment: Alignment.centerLeft,
            child:
                BotonOutline('Nueva nota', icono: Icons.add, alPulsar: _nueva)),
      const SizedBox(height: 8),
      _filtros(),
      const SizedBox(height: 8),
      if (_items.isEmpty)
        filtrando
            ? EstadoVista.vacio(
                mensaje: 'Ninguna nota coincide con los filtros.',
                textoAccion: 'Quitar filtros',
                alAccion: _quitarFiltros)
            : const EstadoVista.vacio(
                mensaje: 'Todavía no hay notas.', icono: Icons.notes_outlined),
      for (final it in _items)
        _TarjetaNota(
          item: it,
          ahora: ahora,
          puedeActuar: esDoctor && it.nota.autor.id == yo,
          yo: yo,
          alEditar: () => _editar(it.nota),
          alAdenda: () => _adenda(it),
          alVisibilidad: () => _visibilidad(it.nota),
          alCompartir: (c) => _compartir(it.nota, compartir: c),
          alCompartirAdenda: (a, c) => _compartirAdenda(it, a, compartir: c),
        ),
      if (_cursor != null)
        Center(
            child: BotonOutline(_cargandoMas ? 'Cargando…' : 'Cargar más',
                alPulsar: _cargandoMas ? null : () => _cargar(mas: true))),
      if (_fallo != null && _items.isNotEmpty)
        AvisoExpediente(mensajeLectura(_fallo!, 'las notas'),
            tipo: TipoAviso.error,
            textoAccion: 'Reintentar',
            alAccion: _cargar),
    ]);
  }

  Widget _filtros() {
    final autores = _autores.values.toList();
    return Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: 160,
            child: TextField(
              controller: _piezaCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(2)
              ],
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                  labelText: 'Pieza (FDI)',
                  errorText: _errorPieza,
                  errorMaxLines: 2),
              onSubmitted: (_) => _filtrarPieza(),
            ),
          ),
          if (autores.length > 1 || _doctorId != null)
            SizedBox(
              width: 200,
              child: DropdownButtonFormField<String?>(
                isExpanded: true,
                value: _doctorId,
                decoration: const InputDecoration(labelText: 'Doctor'),
                items: [
                  const DropdownMenuItem<String?>(
                      value: null, child: Text('Todos')),
                  for (final a in autores)
                    DropdownMenuItem<String?>(
                        value: a.id,
                        child: Text(a.texto, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) {
                  setState(() => _doctorId = v);
                  _cargar();
                },
              ),
            ),
          if (_pieza != null || _doctorId != null)
            TextButton(
                onPressed: _quitarFiltros, child: const Text('Quitar filtros')),
        ]);
  }
}

class _TarjetaNota extends ConsumerWidget {
  const _TarjetaNota({
    required this.item,
    required this.ahora,
    required this.puedeActuar,
    required this.yo,
    required this.alEditar,
    required this.alAdenda,
    required this.alVisibilidad,
    required this.alCompartir,
    required this.alCompartirAdenda,
  });
  final NotaConAdendas item;
  final DateTime ahora;
  final bool puedeActuar;
  final String? yo;
  final VoidCallback alEditar;
  final VoidCallback alAdenda;
  final VoidCallback alVisibilidad;
  final void Function(bool compartir) alCompartir;
  final void Function(Adenda a, bool compartir) alCompartirAdenda;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dc;
    final n = item.nota;
    final zona = ref.watch(zonaClinicaProvider);
    final compartida = n.visibilidad == Visibilidad.compartida;
    final editable = n.editable(ahora);
    final hasta = n.editableHasta == null ? null : zona.local(n.editableHasta!);
    final signos = [
      if (n.sistolica != null && n.diastolica != null)
        'Presión ${n.sistolica}/${n.diastolica}',
      if (n.pulso != null) 'Pulso ${n.pulso}',
    ].join(' · ');
    return Semantics(
      container: true,
      label: 'Nota del ${fechaNota(n.fechaAtencion)}, ${n.autor.texto}',
      child: Card(
        margin: const EdgeInsets.only(bottom: 12),
        elevation: 0,
        color: c.surface,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: c.divider)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${fechaNota(n.fechaAtencion)} · ${n.autor.texto}',
                style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            Row(children: [
              ExcludeSemantics(
                  child: Icon(iconoVisibilidad(n.visibilidad),
                      size: 16, color: c.textMuted)),
              const SizedBox(width: 4),
              Flexible(
                  child: Text(textoVisibilidad(n.visibilidad),
                      style: TextStyle(color: c.textMuted))),
            ]),
            if (n.piezas.isNotEmpty)
              Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('Piezas: ${n.piezas.join(', ')}')),
            if (signos.isNotEmpty)
              Padding(
                  padding: const EdgeInsets.only(top: 4), child: Text(signos)),
            const SizedBox(height: 8),
            Text(n.comentario),
            for (final a in item.adendas)
              _FilaAdenda(
                  adenda: a,
                  puedeActuar: puedeActuar && a.autor.id == yo,
                  alCompartir: (x) => alCompartirAdenda(a, x)),
            if (puedeActuar) ...[
              const SizedBox(height: 12),
              Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (editable)
                      BotonOutline('Editar',
                          icono: Icons.edit_outlined, alPulsar: alEditar),
                    BotonOutline('Agregar adenda',
                        icono: Icons.add_comment_outlined, alPulsar: alAdenda),
                    PopupMenuButton<String>(
                      tooltip: 'Más acciones',
                      constraints:
                          const BoxConstraints(minWidth: 48, minHeight: 48),
                      onSelected: (v) => switch (v) {
                        'visibilidad' => alVisibilidad(),
                        'compartir' => alCompartir(true),
                        _ => alCompartir(false),
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(
                            value: 'visibilidad',
                            enabled: !compartida,
                            child: const Text('Cambiar visibilidad')),
                        if (compartida)
                          const PopupMenuItem(
                              value: 'dejar', child: Text('Dejar de compartir'))
                        else
                          const PopupMenuItem(
                              value: 'compartir',
                              child: Text('Compartir con el paciente')),
                      ],
                    ),
                  ]),
              if (editable && hasta != null && !compartida)
                Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                        'Editable hasta ${fechaCorta(hasta).substring(0, 5)} ${hora12(hasta)}',
                        style: TextStyle(color: c.textMuted))),
              if (compartida)
                Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                        'Primero deja de compartirla para editarla o cambiar su visibilidad.',
                        style: TextStyle(color: c.textMuted))),
            ],
          ]),
        ),
      ),
    );
  }
}

class _FilaAdenda extends ConsumerWidget {
  const _FilaAdenda(
      {required this.adenda,
      required this.puedeActuar,
      required this.alCompartir});
  final Adenda adenda;
  final bool puedeActuar;
  final void Function(bool compartir) alCompartir;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dc;
    final f = adenda.creadoEn == null
        ? ''
        : fechaCorta(ref.watch(zonaClinicaProvider).local(adenda.creadoEn!));
    final compartida = adenda.visibilidad == Visibilidad.compartida;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.only(left: 12),
      decoration: BoxDecoration(
          border: Border(left: BorderSide(color: c.divider, width: 3))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Adenda${f.isEmpty ? '' : ' del $f'} · ${adenda.autor.texto}',
            style: TextStyle(color: c.textMuted)),
        Row(children: [
          ExcludeSemantics(
              child: Icon(iconoVisibilidad(adenda.visibilidad),
                  size: 16, color: c.textMuted)),
          const SizedBox(width: 4),
          Flexible(
              child: Text(textoVisibilidad(adenda.visibilidad),
                  style: TextStyle(color: c.textMuted))),
        ]),
        const SizedBox(height: 4),
        Text(adenda.texto),
        if (puedeActuar)
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => alCompartir(!compartida),
            child: Text(
                compartida ? 'Dejar de compartir adenda' : 'Compartir adenda'),
          ),
      ]),
    );
  }
}

/// Diálogo para agregar una adenda. Hace el envío él mismo: si falla, el texto se conserva y
/// el reintento usa el mismo `id` (idempotente) mientras el contenido no cambie.
class DialogoAdenda extends ConsumerStatefulWidget {
  const DialogoAdenda({super.key, required this.notaId});
  final String notaId;

  @override
  ConsumerState<DialogoAdenda> createState() => _DialogoAdendaState();
}

class _DialogoAdendaState extends ConsumerState<DialogoAdenda> {
  final _texto = TextEditingController();
  final _op = IdempotenciaOp();
  Visibilidad _vis = Visibilidad.equipo;
  bool _enviando = false;
  String? _error;

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    final t = _texto.text.trim();
    if (t.isEmpty) {
      return setState(() => _error = 'Escribe el texto de la adenda.');
    }
    if (t.length > maxTextoAdenda) {
      return setState(() => _error = 'Máximo $maxTextoAdenda caracteres.');
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    final id = _op.para({'t': t, 'v': _vis.name, 'n': widget.notaId});
    try {
      final a = await ref
          .read(historiaApiProvider)
          .crearAdenda(widget.notaId, id: id, texto: t, visibilidad: _vis);
      if (mounted) Navigator.pop(context, a);
    } catch (e) {
      final f = ApiFallo.desde(e);
      if (f.statusCode != null && f.statusCode! < 500) _op.rechazada();
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = mensajeEscritura(f);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Agregar adenda'),
      scrollable: true,
      content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null) AvisoExpediente(_error!, tipo: TipoAviso.error),
            TextField(
              controller: _texto,
              maxLength: maxTextoAdenda,
              minLines: 3,
              maxLines: 6,
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.sentences,
              decoration:
                  const InputDecoration(labelText: 'Texto de la adenda'),
            ),
            for (final o in const [
              Visibilidad.equipo,
              Visibilidad.soloDoctores
            ])
              RadioListTile<Visibilidad>(
                contentPadding: EdgeInsets.zero,
                value: o,
                groupValue: _vis,
                title: Text(textoVisibilidad(o)),
                onChanged:
                    _enviando ? null : (v) => setState(() => _vis = v ?? _vis),
              ),
            const Text(
                'En el portal solo se ve si la nota también está compartida.'),
          ]),
      actions: [
        TextButton(
            onPressed: _enviando ? null : () => Navigator.pop(context),
            child: const Text('Cancelar')),
        FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(96, 48)),
            onPressed: _enviando ? null : _guardar,
            child: Text(_enviando ? 'Guardando…' : 'Guardar adenda')),
      ],
    );
  }
}
