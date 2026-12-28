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
import '../../auth/auth_providers.dart';
import '../../pacientes/data/expediente_providers.dart';
import '../../pacientes/domain/idempotencia.dart';
import '../../pacientes/presentation/widgets_expediente.dart';
import '../../pagos/domain/abono.dart';
import '../../pagos/domain/errores_cuenta.dart';
import '../data/portal_admin_providers.dart';
import '../domain/errores_portal_admin.dart';
import '../domain/modelos_portal_admin.dart';

/// Revisar un comprobante subido por el paciente (diseño A4): imagen con zoom, datos editables y
/// «Validar y confirmar cita» (única acción rellena) o «Rechazar» con motivo. Solo en línea; la imagen
/// vive solo en memoria. Devuelve el texto del aviso al cerrarse (`null` si no hubo cambios).
class RevisarComprobantePage extends ConsumerStatefulWidget {
  const RevisarComprobantePage({super.key, required this.comprobanteId});
  final String comprobanteId;

  @override
  ConsumerState<RevisarComprobantePage> createState() =>
      _RevisarComprobantePageState();
}

class _RevisarComprobantePageState
    extends ConsumerState<RevisarComprobantePage> {
  final _clave = GlobalKey<FormState>();
  final _monto = TextEditingController();
  final _referencia = TextEditingController();
  final _op = IdempotenciaOp();
  MedioPago _medio = MedioPago.transferencia;
  DateTime?
      _fecha; // día local elegido; null = el del paciente (se envía el instante original)
  bool _iniciado = false;
  bool _enviando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    PantallaSegura.activar();
  }

  @override
  void dispose() {
    PantallaSegura.desactivar();
    _monto.dispose();
    _referencia.dispose();
    super.dispose();
  }

  ComprobantePendiente? get _comprobante => ref
      .read(bandejaPortalProvider)
      .comprobantes
      ?.where((x) => x.id == widget.comprobanteId)
      .firstOrNull;

  void _iniciar(ComprobantePendiente c) {
    if (_iniciado) return;
    _iniciado = true;
    _monto.text = montoApi(c.monto);
    _referencia.text = c.referencia;
    final m = medioDe(c.medio);
    _medio = m == MedioPago.efectivo ? MedioPago.transferencia : m;
  }

  DateTime _hoy() {
    final l = ref.read(zonaClinicaProvider).local(ref.read(relojProvider)());
    return DateTime(l.year, l.month, l.day);
  }

  /// El instante original del paciente, o el mediodía del día elegido (nunca en el futuro).
  String _pagadoEn(ComprobantePendiente c) {
    final f = _fecha;
    if (f == null) return c.pagadoEn.toIso8601String();
    final ahora = ref.read(relojProvider)().toUtc();
    final medio = ref
        .read(zonaClinicaProvider)
        .aUtc(DateTime(f.year, f.month, f.day), 12 * 60);
    return (medio.isAfter(ahora) ? ahora : medio).toIso8601String();
  }

  Future<void> _elegirFecha(ComprobantePendiente c) async {
    final zona = ref.read(zonaClinicaProvider);
    final actual = _fecha ??
        (() {
          final l = zona.local(c.pagadoEn);
          return DateTime(l.year, l.month, l.day);
        })();
    final hoy = _hoy();
    final f = await showDatePicker(
        context: context,
        initialDate: actual.isAfter(hoy) ? hoy : actual,
        firstDate: hoy.subtract(const Duration(days: maxDiasAtrasPago - 1)),
        lastDate: hoy,
        locale: const Locale('es', 'GT'));
    if (f != null) setState(() => _fecha = f);
  }

  void _cerrarResuelto() => context.pop(textoYaResuelto);

  Future<void> _validar(ComprobantePendiente c) async {
    if (_enviando || !(_clave.currentState?.validate() ?? false)) return;
    final centavos = validarMontoAbono(_monto.text).centavos!;
    final referencia = _referencia.text.trim();
    final pagadoEn = _pagadoEn(c);
    setState(() {
      _enviando = true;
      _error = null;
    });
    final opId = _op.para({
      'c': c.id,
      'v': c.version,
      'm': centavos,
      'f': pagadoEn,
      'k': _medio.api,
      'r': referencia
    });
    try {
      await ref.read(portalAdminApiProvider).validar(c.id,
          opId: opId,
          versionEsperada: c.version,
          montoCentavos: centavos,
          pagadoEn: pagadoEn,
          medio: _medio,
          referencia: referencia);
    } catch (e) {
      final f = ApiFallo.desde(e);
      // Un rechazo definitivo (4xx salvo 429, que no se procesó) exige un id nuevo en el siguiente intento.
      if (f.statusCode != null &&
          f.statusCode! < 500 &&
          f.tipo != FalloTipo.demasiadosIntentos) _op.rechazada();
      if (!mounted) return;
      if (yaResuelto(f)) return _cerrarResuelto();
      setState(() {
        _enviando = false;
        _error = mensajeValidarComprobante(f);
      });
      return;
    }
    if (mounted) context.pop('Comprobante validado. La cita quedó confirmada.');
  }

  Future<void> _rechazar(ComprobantePendiente c) async {
    final r = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _DialogoRechazar(comprobante: c));
    if (r == null || !mounted) return;
    context.pop(r);
  }

  @override
  Widget build(BuildContext context) {
    final c = _comprobante;
    if (c == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Comprobante')),
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Este comprobante ya no está pendiente.'),
            TextButton(
                onPressed: () => context.pop(), child: const Text('Volver')),
          ]),
        ),
      );
    }
    _iniciar(c);
    final colores = context.dc;
    final zona = ref.watch(zonaClinicaProvider);
    final fechaPago = _fecha ??
        (() {
          final l = zona.local(c.pagadoEn);
          return DateTime(l.year, l.month, l.day);
        })();
    final imagen = ref.watch(fotoProvider(c.archivoId));
    return Scaffold(
      appBar: AppBar(title: const Text('Revisar comprobante')),
      body: Form(
        key: _clave,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          if (_error != null) AvisoExpediente(_error!, tipo: TipoAviso.error),
          Text(c.paciente.nombreCompleto,
              style: Theme.of(context).textTheme.titleMedium),
          Text(
              'Cita: ${fechaCorta(zona.local(c.citaInicio))} · ${hora12(zona.local(c.citaInicio))}',
              style: TextStyle(color: colores.textMuted)),
          const SizedBox(height: 12),
          SizedBox(
            height: 260,
            child: imagen.when(
              loading: () => const EstadoVista.cargando(),
              error: (e, _) => EstadoVista.error(
                  mensaje: mensajeVerComprobante(ApiFallo.desde(e)),
                  alAccion: () => ref.invalidate(fotoProvider(c.archivoId))),
              data: (bytes) => bytes.isEmpty
                  ? const Center(child: Text('El comprobante está vacío.'))
                  : Semantics(
                      image: true,
                      label: 'Comprobante subido por el paciente',
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: InteractiveViewer(
                          maxScale: 5,
                          child: Image.memory(Uint8List.fromList(bytes),
                              fit: BoxFit.contain,
                              gaplessPlayback: true,
                              errorBuilder: (_, __, ___) => const Center(
                                  child:
                                      Text('No se pudo mostrar la imagen.'))),
                        ),
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 16),
          Text('Puedes corregir los datos antes de validar.',
              style: TextStyle(color: colores.textMuted)),
          const SizedBox(height: 8),
          TextFormField(
            controller: _monto,
            enabled: !_enviando,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))
            ],
            decoration: InputDecoration(
                labelText: 'Monto (Q)',
                helperText: 'Máximo ${quetzales(maxPagoCentavos)} por pago'),
            validator: (v) => validarMontoAbono(v ?? '').error,
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: Text('Fecha de pago: ${fechaCorta(fechaPago)}')),
            BotonOutline('Cambiar fecha',
                alPulsar: _enviando ? null : () => _elegirFecha(c)),
          ]),
          const SizedBox(height: 12),
          DropdownButtonFormField<MedioPago>(
            value: _medio,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Medio de pago'),
            items: [
              for (final m in mediosDeComprobante)
                DropdownMenuItem(value: m, child: Text(m.etiqueta))
            ],
            onChanged:
                _enviando ? null : (v) => setState(() => _medio = v ?? _medio),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _referencia,
            enabled: !_enviando,
            autocorrect: false,
            enableSuggestions: false,
            maxLength: 60,
            decoration: const InputDecoration(labelText: 'Referencia o boleta'),
            validator: (v) => validarReferencia(_medio, v ?? ''),
          ),
          const SizedBox(height: 16),
          // Única acción rellena de la pantalla.
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
            onPressed: _enviando ? null : () => _validar(c),
            child: Text(_enviando ? 'Validando…' : 'Validar y confirmar cita'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
                minimumSize: const Size(160, 48),
                foregroundColor: colores.error,
                side: BorderSide(color: colores.error)),
            onPressed: _enviando ? null : () => _rechazar(c),
            child: const Text('Rechazar'),
          ),
          TextButton(
              onPressed: _enviando ? null : () => context.pop(),
              child: const Text('Cerrar')),
        ]),
      ),
    );
  }
}

class _DialogoRechazar extends ConsumerStatefulWidget {
  const _DialogoRechazar({required this.comprobante});
  final ComprobantePendiente comprobante;

  @override
  ConsumerState<_DialogoRechazar> createState() => _DialogoRechazarState();
}

class _DialogoRechazarState extends ConsumerState<_DialogoRechazar> {
  MotivoRechazoComprobante? _motivo;
  String? _error;
  bool _enviando = false;

  Future<void> _rechazar() async {
    final m = _motivo;
    if (m == null) {
      setState(() => _error = 'Elige el motivo.');
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      await ref.read(portalAdminApiProvider).rechazar(widget.comprobante.id,
          versionEsperada: widget.comprobante.version, motivo: m);
    } catch (e) {
      final f = ApiFallo.desde(e);
      if (!mounted) return;
      if (yaResuelto(f)) {
        Navigator.pop(context, textoYaResuelto);
        return;
      }
      setState(() {
        _enviando = false;
        _error = mensajeRechazarComprobante(f);
      });
      return;
    }
    if (mounted) {
      Navigator.pop(context,
          'Comprobante rechazado. La cita sigue apartada y se avisó al paciente.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return AlertDialog(
      title: const Text('Rechazar comprobante'),
      content: SingleChildScrollView(
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                  'La cita sigue apartada y se avisa al paciente. Elige el motivo:'),
              if (_error != null)
                Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: AvisoExpediente(_error!, tipo: TipoAviso.error)),
              for (final m in MotivoRechazoComprobante.values)
                ListTile(
                  minVerticalPadding: 12,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                      _motivo == m
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      color: c.primary),
                  title: Text(m.etiqueta),
                  onTap: _enviando ? null : () => setState(() => _motivo = m),
                ),
            ]),
      ),
      actions: [
        TextButton(
            onPressed: _enviando ? null : () => Navigator.pop(context),
            child: const Text('Cancelar')),
        // Destructivo = relleno `error`, solo dentro del diálogo de confirmación.
        FilledButton(
          style: FilledButton.styleFrom(
              minimumSize: const Size(96, 48),
              backgroundColor: c.error,
              foregroundColor: c.onPrimary),
          onPressed: _enviando ? null : _rechazar,
          child: Text(_enviando ? 'Rechazando…' : 'Rechazar'),
        ),
      ],
    );
  }
}
