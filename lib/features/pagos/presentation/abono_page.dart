import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_error.dart';
import '../../../core/platform/pantalla_segura.dart';
import '../../../core/theme/app_colors.dart';
import '../../agenda/data/agenda_providers.dart';
import '../../agenda/domain/formato.dart';
import '../../agenda/presentation/widgets_agenda.dart';
import '../../auth/auth_providers.dart';
import '../../pacientes/data/expediente_providers.dart';
import '../../pacientes/domain/idempotencia.dart';
import '../../pacientes/presentation/widgets_expediente.dart';
import '../data/cuenta_providers.dart';
import '../data/selector_imagen.dart';
import '../domain/abono.dart';
import '../domain/errores_cuenta.dart';

/// Registrar un abono (sin cargo concreto) con comprobante opcional (cámara o galería, JPEG/PNG).
/// Cualquier rol del personal puede; el único tope es [maxPagoCentavos] por pago. Solo en línea.
///
/// El comprobante se sube después de registrar el abono (el servidor lo adjunta a un pago ya
/// existente). Si la subida falla, el abono ya quedó registrado: «Reintentar comprobante» solo
/// reenvía la imagen y nunca vuelve a registrar el abono.
class AbonoPage extends ConsumerStatefulWidget {
  const AbonoPage({super.key, required this.pacienteId});
  final String pacienteId;

  @override
  ConsumerState<AbonoPage> createState() => _AbonoPageState();
}

class _AbonoPageState extends ConsumerState<AbonoPage> {
  final _clave = GlobalKey<FormState>();
  final _monto = TextEditingController();
  final _referencia = TextEditingController();
  final _op = IdempotenciaOp();
  MedioPago _medio = MedioPago.efectivo;
  DateTime? _fecha; // día local de la clínica (solo y/m/d)
  List<int>? _imagen;
  String? _errorImagen;
  String? _error;
  String? _errorComprobante;
  bool _enviando = false;

  /// Id del pago ya registrado: a partir de aquí el formulario queda cerrado.
  String? _pagoId;

  /// Instante enviado, fijo por día elegido: un reintento debe llevar exactamente el mismo cuerpo.
  (String, String)? _instanteFijo;

  @override
  void initState() {
    super.initState();
    PantallaSegura.activar();
  }

  @override
  void dispose() {
    PantallaSegura.desactivar();
    _imagen =
        null; // el comprobante solo vive en memoria mientras el formulario esté abierto
    _monto.dispose();
    _referencia.dispose();
    super.dispose();
  }

  DateTime get _hoy {
    final l = ref.read(zonaClinicaProvider).local(ref.read(relojProvider)());
    return DateTime(l.year, l.month, l.day);
  }

  DateTime get _fechaEfectiva => _fecha ?? _hoy;

  bool get _registrado => _pagoId != null;

  bool get _sucio =>
      !_registrado &&
      (_monto.text.trim().isNotEmpty ||
          _referencia.text.trim().isNotEmpty ||
          _imagen != null);

  String _iso(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Hoy: la hora actual. Otro día: mediodía de la clínica (nunca en el futuro).
  String _pagadoEn() {
    final dia = _iso(_fechaEfectiva);
    if (_instanteFijo?.$1 != dia) {
      final zona = ref.read(zonaClinicaProvider);
      final ahora = ref.read(relojProvider)().toUtc();
      final instante = dia == _iso(_hoy)
          ? ahora
          : zona.aUtc(
              DateTime(_fechaEfectiva.year, _fechaEfectiva.month,
                  _fechaEfectiva.day),
              12 * 60);
      _instanteFijo = (dia, instante.toIso8601String());
    }
    return _instanteFijo!.$2;
  }

  Future<void> _elegirFecha() async {
    final hoy = _hoy;
    final f = await showDatePicker(
        context: context,
        initialDate: _fechaEfectiva,
        firstDate: hoy.subtract(const Duration(days: maxDiasAtrasPago - 1)),
        lastDate: hoy,
        locale: const Locale('es', 'GT'));
    if (f != null) setState(() => _fecha = f);
  }

  Future<void> _elegirImagen(OrigenImagen origen) async {
    setState(() => _errorImagen = null);
    try {
      final img = await ref.read(selectorImagenProvider).elegir(origen);
      if (img == null || !mounted) return;
      final e = errorComprobante(img.bytes);
      setState(() {
        if (e != null) {
          _errorImagen = e;
        } else {
          _imagen = img.bytes;
          _errorComprobante = null;
        }
      });
    } on PermisoImagenDenegado catch (p) {
      if (!mounted) return;
      setState(() => _errorImagen = p.origen == OrigenImagen.camara
          ? 'Permite el acceso a la cámara en los ajustes del teléfono para fotografiar el comprobante.'
          : 'Permite el acceso a las fotos en los ajustes del teléfono para elegir el comprobante.');
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorImagen = 'No se pudo obtener la imagen.');
    }
  }

  Future<void> _guardar() async {
    if (_enviando) return;
    if (!_registrado && !(_clave.currentState?.validate() ?? false)) return;
    setState(() {
      _enviando = true;
      _error = null;
      _errorComprobante = null;
    });
    final api = ref.read(cuentaApiProvider);
    var id = _pagoId;
    if (id == null) {
      final centavos = validarMontoAbono(_monto.text).centavos!;
      final referencia = _referencia.text.trim();
      final pagadoEn = _pagadoEn();
      id = _op.para({
        'p': widget.pacienteId,
        'm': centavos,
        'f': pagadoEn,
        'k': _medio.api,
        'r': referencia,
      });
      try {
        await api.registrarAbono(widget.pacienteId,
            id: id,
            centavos: centavos,
            pagadoEn: pagadoEn,
            medio: _medio,
            referencia: referencia);
      } catch (e) {
        final f = ApiFallo.desde(e);
        // Un 429 no llegó a procesarse: el reintento conserva el mismo opId y el mismo instante.
        if (f.statusCode != null &&
            f.statusCode! < 500 &&
            f.tipo != FalloTipo.demasiadosIntentos) {
          _op.rechazada();
          _instanteFijo = null;
        }
        if (!mounted) return;
        setState(() {
          _enviando = false;
          _error = mensajeAbono(f);
        });
        return;
      }
      // El abono ya existe: el saldo cambió aunque el comprobante falle.
      ref.invalidate(estadoCuentaProvider(widget.pacienteId));
      ref.invalidate(perfilProvider(widget.pacienteId));
      if (!mounted) return;
      setState(() => _pagoId = id);
    }
    final imagen = _imagen;
    if (imagen != null) {
      try {
        await api.subirComprobante(id, imagen, tipoImagen(imagen)!);
      } catch (e) {
        final f = ApiFallo.desde(e);
        if (!mounted) return;
        setState(() {
          _enviando = false;
          _errorComprobante =
              'El abono quedó registrado, pero no se pudo adjuntar el comprobante. ${mensajeComprobante(f)}';
        });
        return;
      }
    }
    if (!mounted) return;
    context.pop(true);
  }

  Future<void> _salir() async {
    final ok = await confirmar(
        context, '¿Descartar el abono?', 'Se perderá lo que escribiste.',
        si: 'Descartar', no: 'Seguir editando');
    if (ok && mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final bloqueado = _enviando || _registrado;
    return PopScope(
      canPop: !_sucio || _enviando,
      onPopInvoked: (didPop) {
        if (!didPop) _salir();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Registrar abono')),
        body: Form(
          key: _clave,
          onChanged: () => setState(() {}),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            if (_error != null) AvisoExpediente(_error!, tipo: TipoAviso.error),
            if (_errorComprobante != null)
              AvisoExpediente(_errorComprobante!, tipo: TipoAviso.error),
            if (_registrado && _errorComprobante == null)
              const AvisoExpediente('Abono registrado.'),
            TextFormField(
              controller: _monto,
              enabled: !bloqueado,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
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
              Expanded(
                  child: Text('Fecha de pago: ${fechaCorta(_fechaEfectiva)}')),
              BotonOutline('Cambiar fecha',
                  alPulsar: bloqueado ? null : _elegirFecha),
            ]),
            const SizedBox(height: 12),
            DropdownButtonFormField<MedioPago>(
              value: _medio,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Medio de pago'),
              items: [
                for (final m in MedioPago.values)
                  DropdownMenuItem(value: m, child: Text(m.etiqueta)),
              ],
              onChanged: bloqueado
                  ? null
                  : (v) => setState(() => _medio = v ?? _medio),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _referencia,
              enabled: !bloqueado,
              autocorrect: false,
              enableSuggestions: false,
              maxLength: 60,
              decoration: InputDecoration(
                  labelText: _medio.exigeReferencia
                      ? 'Referencia o boleta'
                      : 'Referencia (opcional)'),
              validator: (v) => validarReferencia(_medio, v ?? ''),
            ),
            const SizedBox(height: 8),
            const TituloSeccion('Comprobante (opcional)'),
            Text(
                'La cámara se usa solo para fotografiar el comprobante. JPEG o PNG, hasta 5 MB.',
                style: TextStyle(color: c.textMuted)),
            const SizedBox(height: 8),
            if (_errorImagen != null)
              AvisoExpediente(_errorImagen!, tipo: TipoAviso.error),
            if (_imagen != null)
              Semantics(
                image: true,
                label: 'Vista previa del comprobante',
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(Uint8List.fromList(_imagen!),
                      height: 180,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      errorBuilder: (_, __, ___) => Container(
                          height: 180,
                          alignment: Alignment.center,
                          color: c.surfaceAlt,
                          child: const Text(
                              'No se pudo mostrar la vista previa.'))),
                ),
              ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              BotonOutline('Tomar foto',
                  icono: Icons.photo_camera_outlined,
                  alPulsar: bloqueado
                      ? null
                      : () => _elegirImagen(OrigenImagen.camara)),
              BotonOutline('Elegir de la galería',
                  icono: Icons.photo_library_outlined,
                  alPulsar: bloqueado
                      ? null
                      : () => _elegirImagen(OrigenImagen.galeria)),
              if (_imagen != null && !_registrado)
                TextButton(
                    onPressed:
                        bloqueado ? null : () => setState(() => _imagen = null),
                    child: const Text('Quitar imagen')),
            ]),
            const SizedBox(height: 24),
            // Única acción rellena de la pantalla.
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
              onPressed: _enviando ? null : _guardar,
              child: Text(_enviando
                  ? 'Guardando…'
                  : _registrado
                      ? 'Reintentar comprobante'
                      : 'Registrar abono'),
            ),
            const SizedBox(height: 8),
            if (_registrado)
              TextButton(
                  onPressed: _enviando ? null : () => context.pop(true),
                  child: const Text('Terminar sin comprobante'))
            else
              TextButton(
                  onPressed: _enviando
                      ? null
                      : () => _sucio ? _salir() : context.pop(),
                  child: const Text('Cancelar')),
          ]),
        ),
      ),
    );
  }
}
