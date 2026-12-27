import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_error.dart';
import '../../../core/theme/app_colors.dart';
import '../../agenda/domain/formato.dart';
import '../../auth/auth_providers.dart' show relojProvider;
import '../../auth/presentation/widgets/auth_widgets.dart' show anunciar;
import '../../pacientes/presentation/widgets_expediente.dart';
import '../../pagos/data/cuenta_providers.dart' show selectorImagenProvider;
import '../../pagos/data/selector_imagen.dart';
import '../../pagos/domain/abono.dart';
import '../data/portal_datos.dart';
import '../data/portal_providers.dart';
import '../domain/errores_portal.dart';
import '../domain/formatos_portal.dart';
import '../domain/modelos.dart';
import 'registro_portal_page.dart' show fechaIso;
import 'widgets_portal.dart';

/// Medios que el paciente puede declarar (nunca efectivo: el comprobante es de un depósito o transferencia).
const mediosComprobante = [
  MedioPago.transferencia,
  MedioPago.deposito,
  MedioPago.tarjeta,
  MedioPago.otro
];

/// P8. Subir el comprobante de pago de una cita apartada. `FLAG_SECURE`: puede mostrar datos bancarios.
/// La foto vive solo en memoria de esta pantalla (se suelta al salir); el selector borra los temporales
/// que crea y quita el EXIF/GPS (`quitarMetadatos`). Un 429 reintenta con los mismos datos.
class ComprobantePortalPage extends ConsumerStatefulWidget {
  const ComprobantePortalPage({super.key, required this.citaId});
  final String citaId;

  @override
  ConsumerState<ComprobantePortalPage> createState() =>
      _ComprobantePortalPageState();
}

class _ComprobantePortalPageState extends ConsumerState<ComprobantePortalPage>
    with EsperaFormulario {
  final _form = GlobalKey<FormState>();
  final _monto = TextEditingController();
  final _referencia = TextEditingController();
  MedioPago _medio = MedioPago.transferencia;
  DateTime? _fecha;
  Uint8List? _imagen;
  String? _errorImagen;
  String? _error;
  bool _montoInicial = false;
  bool _enviando = false;
  double _progreso = 0;
  CancelToken? _cancelar;

  @override
  void dispose() {
    cancelarEspera();
    _cancelar?.cancel();
    _imagen =
        null; // el comprobante solo vive en memoria mientras la pantalla esté abierta
    _monto.dispose();
    _referencia.dispose();
    super.dispose();
  }

  DateTime get _hoy {
    final l = ref.read(zonaPortalProvider).local(ref.read(relojProvider)());
    return DateTime(l.year, l.month, l.day);
  }

  DateTime get _fechaEfectiva => _fecha ?? _hoy;

  /// Hoy: la hora actual; otro día: mediodía de la clínica (nunca en el futuro).
  String _pagadoEn() {
    final zona = ref.read(zonaPortalProvider);
    final f = _fechaEfectiva;
    if (fechaIso(f) == fechaIso(_hoy)) {
      return ref.read(relojProvider)().toUtc().toIso8601String();
    }
    return zona
        .aUtc(DateTime(f.year, f.month, f.day), 12 * 60)
        .toIso8601String();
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

  Future<void> _enviar(String enlaceId) async {
    if (_enviando || enEspera) return;
    if (_imagen == null) {
      setState(() => _errorImagen = 'Elige o toma la foto del comprobante.');
    }
    final ok = _form.currentState?.validate() ?? false;
    if (!ok || _imagen == null) return;
    final centavos = validarMontoAbono(_monto.text).centavos!;
    final bytes = _imagen!;
    setState(() {
      _enviando = true;
      _error = null;
      _progreso = 0;
      _cancelar = CancelToken();
    });
    try {
      await ref.read(portalApiProvider).subirComprobante(
          enlaceId, widget.citaId,
          bytes: bytes,
          mime: tipoImagen(bytes)!,
          monto: montoApi(centavos),
          pagadoEn: _pagadoEn(),
          medio: _medio.api,
          referencia: _referencia.text.trim(),
          cancelar: _cancelar, alProgreso: (p) {
        if (mounted) setState(() => _progreso = p);
      });
      if (!mounted) return;
      ref.invalidate(citasPortalProvider(enlaceId));
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          duration: Duration(seconds: 5),
          content: Text(
              'Recibimos tu comprobante. La clínica lo revisará y te avisaremos.')));
      context.go('/portal/citas');
    } on ApiFallo catch (f) {
      if (!mounted) return;
      if (f.codigo == 'COMPROBANTE_EN_REVISION' ||
          f.codigo == 'CITA_NO_ADMITE_COMPROBANTE') {
        ref.invalidate(citasPortalProvider(enlaceId));
      }
      // La subida cancelada por la persona no es un error.
      final cancelada = _cancelar?.isCancelled ?? false;
      setState(() {
        _enviando = false;
        _error = cancelada ? null : mensajePortal(f, lectura: false);
      });
      if (!cancelada) {
        if (es429(f)) iniciarEspera(esperaDe(f));
        anunciar(context, _error!);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final enlace = ref.watch(enlaceActivoProvider);
    final c = context.dc;
    return PortalPagina(
      titulo: 'Subir comprobante',
      seguro: true,
      conAvisos: false,
      cuerpo: enlace == null
          ? const SizedBox.shrink()
          : vistaPortal(
              ref.watch(citasPortalProvider(enlace.enlaceId)),
              reintentar: () =>
                  ref.invalidate(citasPortalProvider(enlace.enlaceId)),
              datos: (citas) {
                final cita = citas
                    .where((x) => x.id == widget.citaId)
                    .cast<CitaPortal?>()
                    .firstOrNull;
                final ahora = ref.read(relojProvider)();
                if (cita == null || !cita.puedeSubirComprobante(ahora)) {
                  return ListView(padding: const EdgeInsets.all(16), children: [
                    const AvisoExpediente(
                        'Esta cita ya no necesita comprobante.'),
                    BotonOutline('Ver mis citas',
                        alPulsar: () => context.go('/portal/citas')),
                  ]);
                }
                if (!_montoInicial) {
                  _montoInicial = true;
                  if (cita.cobro != null) {
                    _monto.text = montoApi(cita.cobro!.monto);
                  }
                }
                final cfg = ref
                    .watch(configuracionPortalProvider(enlace.enlaceId))
                    .valueOrNull;
                return _formulario(enlace.enlaceId, cita, cfg, c);
              },
            ),
    );
  }

  Widget _formulario(String enlaceId, CitaPortal cita, ConfiguracionPortal? cfg,
      DentappColors c) {
    final zona = ref.watch(zonaPortalProvider);
    final bloqueado = _enviando;
    return Form(
      key: _form,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        if (_error != null)
          AvisoExpediente(_error!,
              tipo: enEspera ? TipoAviso.advertencia : TipoAviso.error),
        TarjetaPlana(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Cita: ${fechaHoraDe(zona, cita.inicio)}'),
          if (cita.cobro != null)
            Text(
                '${cita.cobro!.tipo == 'ANTICIPO' ? 'Anticipo' : 'Reserva'}: ${quetzales(cita.cobro!.monto)}'),
        ])),
        if ((cfg?.mediosPago ?? '').trim().isNotEmpty) ...[
          const TituloSeccion('Medios de pago'),
          Text(cfg!.mediosPago!),
          const SizedBox(height: 8),
        ],
        BotonLlamar(telefono: cfg?.telefono),
        const TituloSeccion('Foto del comprobante'),
        Text('JPG o PNG, hasta 5 MB.', style: TextStyle(color: c.textMuted)),
        const SizedBox(height: 8),
        if (_errorImagen != null)
          AvisoExpediente(_errorImagen!, tipo: TipoAviso.error),
        if (_imagen != null)
          Semantics(
            image: true,
            label: 'Vista previa de tu comprobante',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.memory(_imagen!,
                  height: 180,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: (_, __, ___) => Container(
                      height: 180,
                      alignment: Alignment.center,
                      color: c.surfaceAlt,
                      child:
                          const Text('No se pudo mostrar la vista previa.'))),
            ),
          ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          BotonOutline('Tomar foto',
              icono: Icons.photo_camera_outlined,
              alPulsar:
                  bloqueado ? null : () => _elegirImagen(OrigenImagen.camara)),
          BotonOutline('Elegir de la galería',
              icono: Icons.photo_library_outlined,
              alPulsar:
                  bloqueado ? null : () => _elegirImagen(OrigenImagen.galeria)),
          if (_imagen != null)
            TextButton(
                onPressed:
                    bloqueado ? null : () => setState(() => _imagen = null),
                child: const Text('Quitar imagen')),
        ]),
        const SizedBox(height: 16),
        TextFormField(
          controller: _monto,
          enabled: !bloqueado,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))
          ],
          decoration: const InputDecoration(labelText: 'Monto (Q)'),
          validator: (v) => validarMontoAbono(v ?? '').error,
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
              child: Text('Fecha del pago: ${fechaCorta(_fechaEfectiva)}')),
          BotonOutline('Cambiar fecha',
              alPulsar: bloqueado ? null : _elegirFecha),
        ]),
        const SizedBox(height: 12),
        DropdownButtonFormField<MedioPago>(
          value: _medio,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Medio de pago'),
          items: [
            for (final m in mediosComprobante)
              DropdownMenuItem(value: m, child: Text(m.etiqueta)),
          ],
          onChanged:
              bloqueado ? null : (v) => setState(() => _medio = v ?? _medio),
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _referencia,
          enabled: !bloqueado,
          autocorrect: false,
          enableSuggestions: false,
          maxLength: 60,
          decoration: const InputDecoration(labelText: 'Número de referencia'),
          validator: (v) => (v ?? '').trim().isEmpty
              ? 'Escribe el número de referencia o boleta.'
              : null,
        ),
        if (_enviando) ...[
          Semantics(
            liveRegion: true,
            label: 'Enviando ${(_progreso * 100).round()} por ciento',
            child: LinearProgressIndicator(
                value: _progreso == 0 ? null : _progreso),
          ),
          Text('Enviando… ${(_progreso * 100).round()} %'),
          TextButton(
              onPressed: () => _cancelar?.cancel(),
              child: const Text('Cancelar envío')),
        ],
        const SizedBox(height: 16),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: _enviando || enEspera ? null : () => _enviar(enlaceId),
          child:
              Text(_enviando ? 'Enviando…' : textoEspera('Enviar comprobante')),
        ),
        if (!_enviando)
          TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => context.pop(),
              child: const Text('Cancelar')),
      ]),
    );
  }
}
