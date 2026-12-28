import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_error.dart';
import '../../../core/platform/pantalla_segura.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/estado_vista.dart';
import '../../agenda/domain/formato.dart';
import '../../pacientes/data/expediente_providers.dart';
import '../../pacientes/domain/idempotencia.dart';
import '../../pacientes/presentation/widgets_expediente.dart';
import '../data/cuenta_providers.dart';
import '../data/selector_imagen.dart';
import '../domain/abono.dart';
import '../domain/errores_cuenta.dart';
import '../domain/estado_cuenta.dart';

/// Acciones por fila de pago del estado de cuenta. Todas usan el `pagoId` que manda el servidor
/// (nunca la posición de la fila ni el monto) y solo existen en línea: nada se guarda en disco.

/// Ver el comprobante de un pago. Los bytes viven solo en memoria mientras la pantalla está abierta.
class ComprobantePagoPage extends ConsumerStatefulWidget {
  const ComprobantePagoPage({super.key, required this.archivoId});
  final String archivoId;

  @override
  ConsumerState<ComprobantePagoPage> createState() =>
      _ComprobantePagoPageState();
}

class _ComprobantePagoPageState extends ConsumerState<ComprobantePagoPage> {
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

  @override
  Widget build(BuildContext context) {
    final imagen = ref.watch(fotoProvider(widget.archivoId));
    return Scaffold(
      appBar: AppBar(title: const Text('Comprobante')),
      body: imagen.when(
        loading: () => const EstadoVista.cargando(),
        error: (e, _) => EstadoVista.error(
            mensaje: mensajeVerComprobante(ApiFallo.desde(e)),
            alAccion: () => ref.invalidate(fotoProvider(widget.archivoId))),
        data: (bytes) => bytes.isEmpty
            ? const Center(child: Text('El comprobante está vacío.'))
            : Semantics(
                image: true,
                label: 'Comprobante del pago',
                child: InteractiveViewer(
                  maxScale: 5,
                  child: Center(
                    child: Image.memory(Uint8List.fromList(bytes),
                        fit: BoxFit.contain,
                        gaplessPlayback: true,
                        errorBuilder: (_, __, ___) => const Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('No se pudo mostrar la imagen.'))),
                  ),
                ),
              ),
      ),
    );
  }
}

/// Adjuntar (o, solo gestores, reemplazar) el comprobante de un pago ya registrado.
/// Cámara o galería, JPEG/PNG ≤ 5 MB. El servidor conserva el comprobante anterior como evidencia.
class AdjuntarComprobantePage extends ConsumerStatefulWidget {
  const AdjuntarComprobantePage(
      {super.key, required this.pacienteId, required this.pagoId});
  final String pacienteId;
  final String pagoId;

  @override
  ConsumerState<AdjuntarComprobantePage> createState() =>
      _AdjuntarComprobantePageState();
}

class _AdjuntarComprobantePageState
    extends ConsumerState<AdjuntarComprobantePage> {
  List<int>? _imagen;
  String? _errorImagen;
  String? _error;
  bool _enviando = false;

  @override
  void initState() {
    super.initState();
    PantallaSegura.activar();
  }

  @override
  void dispose() {
    PantallaSegura.desactivar();
    _imagen =
        null; // el comprobante solo vive en memoria mientras la pantalla esté abierta
    super.dispose();
  }

  Future<void> _elegir(OrigenImagen origen) async {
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
          _error = null;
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

  Future<void> _subir() async {
    final imagen = _imagen;
    if (imagen == null || _enviando) return;
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      await ref
          .read(cuentaApiProvider)
          .subirComprobante(widget.pagoId, imagen, tipoImagen(imagen)!);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = mensajeComprobante(ApiFallo.desde(e));
      });
      return;
    }
    if (mounted) context.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return Scaffold(
      appBar: AppBar(title: const Text('Adjuntar comprobante')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (_error != null) AvisoExpediente(_error!, tipo: TipoAviso.error),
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
                  height: 220,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: (_, __, ___) => Container(
                      height: 220,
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
              alPulsar: _enviando ? null : () => _elegir(OrigenImagen.camara)),
          BotonOutline('Elegir de la galería',
              icono: Icons.photo_library_outlined,
              alPulsar: _enviando ? null : () => _elegir(OrigenImagen.galeria)),
        ]),
        const SizedBox(height: 24),
        // Única acción rellena de la pantalla.
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
          onPressed: _enviando || _imagen == null ? null : _subir,
          child: Text(_enviando ? 'Subiendo…' : 'Adjuntar comprobante'),
        ),
        const SizedBox(height: 8),
        TextButton(
            onPressed: _enviando ? null : () => context.pop(false),
            child: const Text('Cancelar')),
      ]),
    );
  }
}

/// Resultado del diálogo de anulación: el pago se anuló, o la fila estaba vieja y hay que recargar.
enum ResultadoAnulacion { anulado, filaVieja }

/// Diálogo «Anular pago» (solo DOCTOR/ENCARGADA; el servidor lo vuelve a comprobar). Pide el motivo
/// (obligatorio, ≤ 200) y envía `versionEsperada = pagoVersion` con un `opId` estable: un reintento
/// tras un fallo sin respuesta lleva el mismo id y no anula dos veces.
Future<ResultadoAnulacion?> dialogoAnularPago(
    BuildContext context, MovimientoCuenta pago, String fechaTexto) {
  return showDialog<ResultadoAnulacion>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DialogoAnularPago(pago: pago, fechaTexto: fechaTexto));
}

class _DialogoAnularPago extends ConsumerStatefulWidget {
  const _DialogoAnularPago({required this.pago, required this.fechaTexto});
  final MovimientoCuenta pago;
  final String fechaTexto;

  @override
  ConsumerState<_DialogoAnularPago> createState() => _DialogoAnularPagoState();
}

class _DialogoAnularPagoState extends ConsumerState<_DialogoAnularPago> {
  final _motivo = TextEditingController();
  final _op = IdempotenciaOp();
  String? _error;
  bool _enviando = false;

  @override
  void dispose() {
    _motivo.dispose();
    super.dispose();
  }

  Future<void> _anular() async {
    final motivo = _motivo.text.trim();
    if (motivo.length < 3) {
      setState(() => _error = 'Escribe el motivo (mínimo 3 letras).');
      return;
    }
    final p = widget.pago;
    setState(() {
      _enviando = true;
      _error = null;
    });
    final opId = _op.para({'p': p.pagoId, 'v': p.pagoVersion, 'm': motivo});
    try {
      await ref.read(cuentaApiProvider).anularPago(p.pagoId!,
          opId: opId, versionEsperada: p.pagoVersion!, motivo: motivo);
    } catch (e) {
      final f = ApiFallo.desde(e);
      // Un rechazo definitivo (4xx salvo 429, que no se procesó) exige un id nuevo en el siguiente intento.
      if (f.statusCode != null &&
          f.statusCode! < 500 &&
          f.tipo != FalloTipo.demasiadosIntentos) {
        _op.rechazada();
      }
      if (!mounted) return;
      if (filaDePagoVieja(f)) {
        Navigator.pop(context, ResultadoAnulacion.filaVieja);
        return;
      }
      setState(() {
        _enviando = false;
        _error = mensajeAnularPago(f);
      });
      return;
    }
    if (mounted) Navigator.pop(context, ResultadoAnulacion.anulado);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.pago;
    return AlertDialog(
      title: const Text('Anular pago'),
      content: SingleChildScrollView(
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  'Pago de ${quetzales(p.monto)} del ${widget.fechaTexto}. El pago quedará anulado y el saldo se recalculará.'),
              const SizedBox(height: 12),
              if (_error != null)
                AvisoExpediente(_error!, tipo: TipoAviso.error),
              TextField(
                controller: _motivo,
                enabled: !_enviando,
                maxLength: 200,
                decoration: const InputDecoration(
                    labelText: 'Motivo (obligatorio)',
                    helperText: 'Solo la razón, sin datos de salud.'),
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
              backgroundColor: context.dc.error,
              foregroundColor: context.dc.onPrimary),
          onPressed: _enviando ? null : _anular,
          child: Text(_enviando ? 'Anulando…' : 'Anular pago'),
        ),
      ],
    );
  }
}
