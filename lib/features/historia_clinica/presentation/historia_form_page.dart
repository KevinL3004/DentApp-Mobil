import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_error.dart';
import '../../../core/platform/pantalla_segura.dart';
import '../../../core/theme/app_colors.dart';
import '../../agenda/domain/modelos.dart';
import '../../agenda/presentation/widgets_agenda.dart';
import '../../agenda/data/agenda_providers.dart';
import '../../pacientes/domain/errores_expediente.dart';
import '../../pacientes/presentation/widgets_expediente.dart';
import '../data/historia_providers.dart';
import '../domain/historia.dart';

/// Crear o editar la historia (solo DOCTOR). El borrador vive en memoria; si el guardado falla
/// (sin red, 409, 422) se conserva en pantalla. No se escribe nada en disco.
class HistoriaFormPage extends ConsumerWidget {
  const HistoriaFormPage({super.key, required this.pacienteId});
  final String pacienteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(rolActualProvider) != Rol.doctor) {
      return Scaffold(
        appBar: AppBar(title: const Text('Historia clínica')),
        body: ListView(padding: const EdgeInsets.all(16), children: const [
          AvisoExpediente('Solo el doctor puede editar la historia.',
              tipo: TipoAviso.error)
        ]),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Historia clínica')),
      body: vistaAsync<HistoriaClinica?>(
        ref.watch(historiaProvider(pacienteId)),
        queVer: 'la historia',
        reintentar: () => ref.invalidate(historiaProvider(pacienteId)),
        datos: (h) => FormHistoria(pacienteId: pacienteId, inicial: h),
      ),
    );
  }
}

class FormHistoria extends ConsumerStatefulWidget {
  const FormHistoria(
      {super.key, required this.pacienteId, required this.inicial});
  final String pacienteId;
  final HistoriaClinica? inicial;

  @override
  ConsumerState<FormHistoria> createState() => _FormHistoriaState();
}

class _FormHistoriaState extends ConsumerState<FormHistoria> {
  late final Json _original =
      limpiarDatos(clonarDatos(widget.inicial?.datos ?? {}));
  late final Json _datos = clonarDatos(widget.inicial?.datos ?? {});
  late int _version = widget.inicial?.version ?? 0;
  late List<AlertaHistoria> _alertasBase = widget.inicial?.alertas ?? const [];
  final Map<String, bool> _agregar = {};
  final Set<String> _quitar = {};
  final _clave = GlobalKey<FormState>();
  bool _enviando = false;
  bool _errorVersion = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    PantallaSegura.activar();
  }

  @override
  void dispose() {
    PantallaSegura.desactivar();
    super.dispose();
  }

  bool get _sucio =>
      jsonEncode(limpiarDatos(_datos)) != jsonEncode(_original) ||
      _agregar.isNotEmpty ||
      _quitar.isNotEmpty;

  // ------------------------------------------------------------------ acceso a los datos del borrador

  Json _bloque(String clave) {
    final b = _datos[clave];
    if (b is Map<String, dynamic>) return b;
    return _datos[clave] = <String, dynamic>{};
  }

  Json _sub(Json padre, String clave) {
    final b = padre[clave];
    if (b is Map<String, dynamic>) return b;
    return padre[clave] = <String, dynamic>{};
  }

  void _cambio(VoidCallback f) => setState(f);

  // ------------------------------------------------------------------ guardar

  List<AlertaHistoria> get _alertasVigentes => [
        for (final a in _alertasBase)
          if (!(a.esManual && _quitar.contains(a.clave))) a,
        for (final e in _agregar.entries)
          if (!_alertasBase
              .any((a) => a.clave == e.key && !_quitar.contains(a.clave)))
            AlertaHistoria(e.key, 'MANUAL', e.value),
      ];

  Future<void> _guardar() async {
    if (_enviando) return;
    if (!(_clave.currentState?.validate() ?? false)) {
      setState(() => _error = 'Revisa los campos marcados.');
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
      _errorVersion = false;
    });
    final antes = _alertasBase.map((a) => a.clave).toSet();
    try {
      final r = await ref.read(historiaApiProvider).guardarHistoria(
            widget.pacienteId,
            versionEsperada: _version,
            datos: limpiarDatos(_datos),
            agregar: [
              for (final e in _agregar.entries)
                {'clave': e.key, 'visiblePaciente': e.value}
            ],
            quitar: _quitar.toList(),
          );
      ref.invalidate(historiaProvider(widget.pacienteId));
      if (!mounted) return;
      final despues = r.alertas.toSet();
      final cambiaron = r.alertas.isNotEmpty &&
          (despues.length != antes.length || !despues.containsAll(antes));
      avisar(
          context,
          cambiaron
              ? 'Historia guardada. Alertas actualizadas: ${r.alertas.map(textoAlerta).join(', ')}.'
              : 'Historia guardada.');
      context.pop();
    } catch (e) {
      final f = ApiFallo.desde(e);
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _errorVersion = esVersionDesactualizada(f);
        _error = _mensaje(f);
      });
    }
  }

  String _mensaje(ApiFallo f) {
    if (f.statusCode == 403) return 'Solo el doctor puede editar la historia.';
    if (f.statusCode == 422 && f.codigo == 'FORMULARIO_INVALIDO') {
      final rutas = <String>{
        for (final x in (f.detalle?['errores'] as List? ?? const []))
          if (x is Map && x['ruta'] is String)
            etiquetaRuta(x['ruta'] as String),
      };
      return rutas.isEmpty
          ? 'Revisa los campos marcados.'
          : 'Revisa los campos marcados: ${rutas.join(', ')}.';
    }
    return mensajeEscritura(
        f, const {'ALERTA_INVALIDA': 'Esa alerta no se puede agregar.'});
  }

  /// «Recargar»: trae la versión vigente del servidor y conserva el borrador (no lo sobrescribe).
  Future<void> _recargar() async {
    try {
      final h = await ref.refresh(historiaProvider(widget.pacienteId).future);
      if (!mounted) return;
      setState(() {
        _version = h?.version ?? 0;
        _alertasBase = h?.alertas ?? const [];
        _errorVersion = false;
        _error = null;
      });
      avisar(context,
          'Se cargó la versión $_version. Revisa tu borrador antes de guardar de nuevo.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = mensajeLectura(ApiFallo.desde(e), 'la historia'));
    }
  }

  Future<void> _salir() async {
    final ok = await confirmar(
        context, '¿Descartar cambios?', 'Se perderá lo que escribiste.',
        si: 'Descartar', no: 'Seguir editando');
    if (ok && mounted) context.pop();
  }

  // ------------------------------------------------------------------ construcción

  @override
  Widget build(BuildContext context) {
    final m = _bloque(seccionMotivo);
    final med = _sub(m, 'medicoCabecera');
    return PopScope(
      canPop: !_sucio || _enviando,
      onPopInvoked: (didPop) {
        if (!didPop) _salir();
      },
      child: Form(
        key: _clave,
        child: Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.all(16), children: [
              if (_error != null)
                AvisoExpediente(_error!,
                    tipo: TipoAviso.error,
                    textoAccion: _errorVersion ? 'Recargar' : null,
                    alAccion: _errorVersion ? _recargar : null),
              _Panel(titulo: 'Motivo de consulta', abierta: true, children: [
                _Texto(
                    etiqueta: 'Motivo de consulta',
                    valor: m['motivoConsulta'] as String?,
                    max: maxMotivo,
                    lineas: 3,
                    alCambiar: (v) => _cambio(() => m['motivoConsulta'] = v)),
                _Texto(
                    etiqueta: 'Médico de cabecera',
                    valor: med['nombre'] as String?,
                    max: maxMedicoNombre,
                    alCambiar: (v) => _cambio(() => med['nombre'] = v)),
                _Texto(
                  etiqueta: 'Teléfono del médico',
                  valor: med['telefono'] as String?,
                  max: maxMedicoTelefono,
                  teclado: TextInputType.phone,
                  alCambiar: (v) => _cambio(() => med['telefono'] = v),
                ),
              ]),
              _PanelAnt(
                  seccion: antecedentesMedicos,
                  datos: _datos,
                  bloque: _bloque,
                  cambio: _cambio,
                  extra: _extraMedicos),
              _PanelAnt(
                  seccion: alergias,
                  datos: _datos,
                  bloque: _bloque,
                  cambio: _cambio),
              _Panel(titulo: 'Medicamentos', children: _medicamentos()),
              _PanelAnt(
                  seccion: odontologicos,
                  datos: _datos,
                  bloque: _bloque,
                  cambio: _cambio,
                  extra: (b) => [
                        _Texto(
                            etiqueta: 'Última visita al dentista',
                            valor: b['ultimaVisita'] as String?,
                            max: maxUltimaVisita,
                            alCambiar: (v) =>
                                _cambio(() => b['ultimaVisita'] = v)),
                      ]),
              _Panel(titulo: 'Hábitos', children: _habitos()),
              _alertas(),
            ]),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(96, 48)),
                  onPressed: _enviando
                      ? null
                      : () => _sucio ? _salir() : context.pop(),
                  child: const Text('Cancelar'),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48)),
                    onPressed: _enviando ? null : _guardar,
                    child: Text(_enviando ? 'Guardando…' : 'Guardar historia'),
                  ),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  List<Widget> _extraMedicos(Json b) {
    final cancer =
        b['cancer'] is Map && (b['cancer'] as Map)['respuesta'] == 'SI';
    return [
      if (cancer)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Cáncer de cabeza o cuello'),
          value: b['cancerCabezaCuello'] == true,
          onChanged: (v) => _cambio(() => v
              ? b['cancerCabezaCuello'] = true
              : b.remove('cancerCabezaCuello')),
        ),
      _Texto(
          etiqueta: 'Cirugías previas',
          valor: b['cirugiasPrevias'] as String?,
          max: maxCirugias,
          lineas: 2,
          alCambiar: (v) => _cambio(() => b['cirugiasPrevias'] = v)),
      _Opciones(
        etiqueta: 'Embarazo',
        opciones: const {'SI': 'Sí', 'NO': 'No', 'NO_APLICA': 'No aplica'},
        valor: (b['embarazo'] as Map?)?['estado'] as String?,
        alCambiar: (v) => _cambio(() => v == null
            ? b.remove('embarazo')
            : _sub(b, 'embarazo')['estado'] = v),
      ),
      if ((b['embarazo'] as Map?)?['estado'] == 'SI')
        _Entero(
          etiqueta: 'Semanas de embarazo (1 a 45)',
          valor: (b['embarazo'] as Map)['semanas'] as int?,
          min: 1,
          max: 45,
          alCambiar: (v) => _cambio(() => v == null
              ? _sub(b, 'embarazo').remove('semanas')
              : _sub(b, 'embarazo')['semanas'] = v),
        ),
      _Opciones(
        etiqueta: 'Lactancia',
        opciones: const {'SI': 'Sí', 'NO': 'No', 'NO_APLICA': 'No aplica'},
        valor: (b['lactancia'] as Map?)?['estado'] as String?,
        alCambiar: (v) => _cambio(() => v == null
            ? b.remove('lactancia')
            : _sub(b, 'lactancia')['estado'] = v),
      ),
    ];
  }

  List<Widget> _medicamentos() {
    final b = _bloque(seccionMedicamentos);
    final lista = (b['lista'] as List?) ?? (b['lista'] = <dynamic>[]);
    return [
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final e in marcasMedicamentos.entries)
          FilterChip(
            label: Text(e.value),
            selected: b[e.key] == true,
            onSelected: (v) =>
                _cambio(() => v ? b[e.key] = true : b.remove(e.key)),
          ),
      ]),
      const SizedBox(height: 12),
      for (var i = 0; i < lista.length; i++) _filaMedicamento(lista, i),
      if (lista.length < maxMedicamentos)
        Align(
          alignment: Alignment.centerLeft,
          child: BotonOutline('Agregar medicamento',
              icono: Icons.add,
              alPulsar: () => _cambio(() => lista.add(<String, dynamic>{}))),
        ),
    ];
  }

  Widget _filaMedicamento(List lista, int i) {
    final m = lista[i] as Map<String, dynamic>;
    return Semantics(
      container: true,
      label: 'Medicamento ${i + 1}',
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _Texto(
              etiqueta: 'Medicamento ${i + 1}',
              valor: m['nombre'] as String?,
              max: maxMedNombre,
              alCambiar: (v) => _cambio(() => m['nombre'] = v)),
          Row(children: [
            Expanded(
                child: _Texto(
                    etiqueta: 'Dosis',
                    valor: m['dosis'] as String?,
                    max: maxMedDosis,
                    alCambiar: (v) => _cambio(() => m['dosis'] = v))),
            const SizedBox(width: 8),
            Expanded(
                child: _Texto(
                    etiqueta: 'Frecuencia',
                    valor: m['frecuencia'] as String?,
                    max: maxMedFrecuencia,
                    alCambiar: (v) => _cambio(() => m['frecuencia'] = v))),
          ]),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  foregroundColor: context.dc.error),
              onPressed: () => _cambio(() => lista.removeAt(i)),
              icon: const Icon(Icons.delete_outline),
              label: Text('Quitar medicamento ${i + 1}'),
            ),
          ),
        ]),
      ),
    );
  }

  List<Widget> _habitos() {
    final b = _bloque(seccionHabitos);
    final tabaco = _sub(b, 'tabaco');
    return [
      _Opciones(
        etiqueta: 'Tabaco',
        opciones: const {'NO': 'No', 'SI': 'Sí', 'EXFUMADOR': 'Exfumador'},
        valor: tabaco['estado'] as String?,
        alCambiar: (v) => _cambio(() {
          if (v == null) {
            b.remove('tabaco');
          } else {
            tabaco['estado'] = v;
            if (v != 'SI') tabaco.remove('cantidadDia');
          }
        }),
      ),
      if (tabaco['estado'] == 'SI')
        _Entero(
          etiqueta: 'Cantidad de tabaco al día (0 a 200)',
          valor: tabaco['cantidadDia'] as int?,
          min: 0,
          max: 200,
          alCambiar: (v) => _cambio(() => v == null
              ? tabaco.remove('cantidadDia')
              : tabaco['cantidadDia'] = v),
        ),
      _Texto(
          etiqueta: 'Alcohol',
          valor: b['alcohol'] as String?,
          max: maxAlcohol,
          alCambiar: (v) => _cambio(() => b['alcohol'] = v)),
      for (final a in habitosAnt.antecedentes)
        _FilaAntecedente(
            etiqueta: a.etiqueta,
            valor: _sub(b, a.clave),
            cambio: _cambio,
            alVaciar: () => b.remove(a.clave)),
      _Entero(
        etiqueta: 'Cepillados al día (0 a 10)',
        valor: b['cepilladosDia'] as int?,
        min: 0,
        max: 10,
        alCambiar: (v) => _cambio(() =>
            v == null ? b.remove('cepilladosDia') : b['cepilladosDia'] = v),
      ),
      _Opciones(
        etiqueta: 'Usa hilo dental',
        opciones: const {'SI': 'Sí', 'NO': 'No'},
        valor: b['hiloDental'] as String?,
        alCambiar: (v) => _cambio(
            () => v == null ? b.remove('hiloDental') : b['hiloDental'] = v),
      ),
      _Opciones(
        etiqueta: 'Consume azúcares con frecuencia',
        opciones: const {'SI': 'Sí', 'NO': 'No'},
        valor: b['azucaresFrecuentes'] as String?,
        alCambiar: (v) => _cambio(() => v == null
            ? b.remove('azucaresFrecuentes')
            : b['azucaresFrecuentes'] = v),
      ),
    ];
  }

  // ------------------------------------------------------------------ alertas manuales

  Widget _alertas() {
    final vigentes = _alertasVigentes;
    return _Panel(titulo: 'Alertas médicas', children: [
      const Text('Las alertas automáticas se recalculan al guardar.'),
      const SizedBox(height: 8),
      if (vigentes.isEmpty) const Text('Sin alertas registradas.'),
      for (final a in vigentes)
        Row(children: [
          Expanded(
              child: Text(
                  '${textoAlerta(a.clave)} · ${a.esManual ? 'Manual' : 'Automática'}${a.esManual && a.visiblePaciente ? ' · Visible para el paciente' : ''}')),
          if (a.esManual)
            TextButton(
              style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  foregroundColor: context.dc.error),
              onPressed: () => _cambio(() {
                if (_agregar.remove(a.clave) == null) _quitar.add(a.clave);
              }),
              child: Text('Quitar ${textoAlerta(a.clave)}'),
            ),
        ]),
      const SizedBox(height: 8),
      Align(
          alignment: Alignment.centerLeft,
          child: BotonOutline('Agregar alerta',
              icono: Icons.add, alPulsar: _dialogoAlerta)),
    ]);
  }

  Future<void> _dialogoAlerta() async {
    final existentes = _alertasVigentes.map((a) => a.clave).toSet();
    final disponibles = clavesAlertaManual.entries
        .where((e) => !existentes.contains(e.key))
        .toList();
    String? clave;
    var visible = false;
    final r = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          title: const Text('Agregar alerta'),
          content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  value: clave,
                  decoration: const InputDecoration(labelText: 'Alerta'),
                  items: [
                    for (final e in disponibles)
                      DropdownMenuItem(
                          value: e.key,
                          child: Text(e.value, overflow: TextOverflow.ellipsis))
                  ],
                  onChanged: (v) => setD(() => clave = v),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: visible,
                  onChanged: (v) => setD(() => visible = v ?? false),
                  title: const Text('Visible para el paciente'),
                ),
              ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancelar')),
            FilledButton(
                onPressed: clave == null ? null : () => Navigator.pop(c, true),
                child: const Text('Agregar')),
          ],
        ),
      ),
    );
    if (r == true && clave != null) {
      _cambio(() {
        _quitar.remove(clave);
        _agregar[clave!] = visible;
      });
    }
  }
}

// ---------------------------------------------------------------------------- piezas del formulario

class _Panel extends StatelessWidget {
  const _Panel(
      {required this.titulo, required this.children, this.abierta = false});
  final String titulo;
  final List<Widget> children;
  final bool abierta;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      color: c.surface,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: c.divider)),
      child: ExpansionTile(
        initiallyExpanded: abierta,
        maintainState:
            true, // los campos de una sección cerrada no pierden su texto
        shape: const Border(),
        collapsedShape: const Border(),
        title: Semantics(
            header: true,
            child: Text(titulo, style: Theme.of(context).textTheme.titleSmall)),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

typedef _Cambio = void Function(VoidCallback);

class _PanelAnt extends StatelessWidget {
  const _PanelAnt(
      {required this.seccion,
      required this.datos,
      required this.bloque,
      required this.cambio,
      this.extra});
  final SeccionHistoria seccion;
  final Json datos;
  final Json Function(String) bloque;
  final _Cambio cambio;
  final List<Widget> Function(Json bloque)? extra;

  @override
  Widget build(BuildContext context) {
    final b = bloque(seccion.clave);
    final si = cuantosSi(datos, seccion);
    return _Panel(
      titulo: si > 0 ? '${seccion.titulo} ($si con Sí)' : seccion.titulo,
      children: [
        for (final a in seccion.antecedentes)
          _FilaAntecedente(
            etiqueta: a.etiqueta,
            valor: (b[a.clave] is Map<String, dynamic>)
                ? b[a.clave] as Map<String, dynamic>
                : (b[a.clave] = <String, dynamic>{}),
            cambio: cambio,
            alVaciar: () => b.remove(a.clave),
          ),
        ...?extra?.call(b),
      ],
    );
  }
}

/// Sí / No / No sabe con detalle opcional cuando es Sí (`radiogroup` accesible por etiqueta).
class _FilaAntecedente extends StatelessWidget {
  const _FilaAntecedente(
      {required this.etiqueta,
      required this.valor,
      required this.cambio,
      required this.alVaciar});
  final String etiqueta;
  final Map<String, dynamic> valor;
  final _Cambio cambio;
  final VoidCallback alVaciar;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _Opciones(
        etiqueta: etiqueta,
        opciones: respuestas,
        valor: valor['respuesta'] as String?,
        alCambiar: (v) => cambio(() {
          if (v == null) {
            valor.clear();
          } else {
            valor['respuesta'] = v;
            if (v != 'SI') valor.remove('detalle');
          }
        }),
      ),
      if (valor['respuesta'] == 'SI')
        _Texto(
            etiqueta: 'Detalle de $etiqueta',
            valor: valor['detalle'] as String?,
            max: maxDetalle,
            alCambiar: (v) => cambio(() => valor['detalle'] = v)),
    ]);
  }
}

class _Opciones extends StatelessWidget {
  const _Opciones(
      {required this.etiqueta,
      required this.opciones,
      required this.valor,
      required this.alCambiar});
  final String etiqueta;
  final Map<String, String> opciones;
  final String? valor;
  final void Function(String? nuevo) alCambiar;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Semantics(
        container: true,
        label: etiqueta,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(etiqueta),
          const SizedBox(height: 4),
          SegmentedButton<String>(
            emptySelectionAllowed: true,
            showSelectedIcon: true,
            style: SegmentedButton.styleFrom(minimumSize: const Size(48, 48)),
            segments: [
              for (final e in opciones.entries)
                ButtonSegment(value: e.key, label: Text(e.value))
            ],
            selected: valor == null ? <String>{} : {valor!},
            onSelectionChanged: (s) => alCambiar(s.isEmpty ? null : s.first),
          ),
        ]),
      ),
    );
  }
}

class _Texto extends StatelessWidget {
  const _Texto(
      {required this.etiqueta,
      required this.valor,
      required this.max,
      required this.alCambiar,
      this.lineas = 1,
      this.teclado});
  final String etiqueta;
  final String? valor;
  final int max;
  final int lineas;
  final TextInputType? teclado;
  final void Function(String) alCambiar;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: TextFormField(
        initialValue: valor,
        maxLength: max,
        minLines: lineas,
        maxLines: lineas == 1 ? 1 : lineas + 2,
        keyboardType: teclado ??
            (lineas == 1 ? TextInputType.text : TextInputType.multiline),
        textCapitalization: TextCapitalization.sentences,
        // Texto clínico: sin sugerencias ni autocorrección del teclado (no se aprende de lo escrito).
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(labelText: etiqueta),
        onChanged: alCambiar,
      ),
    );
  }
}

class _Entero extends StatelessWidget {
  const _Entero(
      {required this.etiqueta,
      required this.valor,
      required this.min,
      required this.max,
      required this.alCambiar});
  final String etiqueta;
  final int? valor;
  final int min;
  final int max;
  final void Function(int?) alCambiar;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: TextFormField(
        initialValue: valor?.toString(),
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(3)
        ],
        decoration: InputDecoration(labelText: etiqueta),
        autovalidateMode: AutovalidateMode.onUserInteraction,
        validator: (v) {
          final t = (v ?? '').trim();
          if (t.isEmpty) return null;
          final n = int.tryParse(t);
          return n == null || n < min || n > max
              ? 'Debe estar entre $min y $max.'
              : null;
        },
        onChanged: (v) {
          final n = int.tryParse(v.trim());
          alCambiar(n != null && n >= min && n <= max ? n : null);
        },
      ),
    );
  }
}
