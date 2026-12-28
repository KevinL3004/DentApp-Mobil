import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_colors.dart';
import '../../auth/presentation/widgets/auth_widgets.dart';
import '../data/agenda_datos.dart';
import '../data/agenda_providers.dart';
import '../domain/formato.dart';
import '../domain/mensajes.dart';
import 'hojas_cita.dart';
import 'widgets_agenda.dart';

/// Abre un enlace fuera de la app (WhatsApp o marcador). Se reemplaza en pruebas.
final lanzadorProvider = Provider<Future<bool> Function(Uri)>(
    (_) => (uri) => launchUrl(uri, mode: LaunchMode.externalApplication));

/// Avisar al paciente por WhatsApp o llamada tras cancelar o reprogramar (§6.2, AG-57).
class AvisarPage extends ConsumerStatefulWidget {
  const AvisarPage({super.key, required this.citaId});
  final String citaId;

  @override
  ConsumerState<AvisarPage> createState() => _AvisarPageState();
}

class _AvisarPageState extends ConsumerState<AvisarPage>
    with WidgetsBindingObserver {
  String? _medioEnCurso; // WHATSAPP | LLAMADA mientras se está en la otra app
  bool _preguntando = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Al volver a la app se pregunta "¿Ya avisaste?" (sí → NOTIFICADO; no → sigue PENDIENTE).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _medioEnCurso != null &&
        !_preguntando) {
      unawaited(_preguntar());
    }
  }

  Future<void> _preguntar() async {
    _preguntando = true;
    final medio = _medioEnCurso!;
    _medioEnCurso = null;
    final d = ref.read(datosAgendaProvider);
    final cita = d.cita(widget.citaId);
    final p = cita == null ? null : d.paciente(cita.pacienteId);
    final sin = medio == 'WHATSAPP' && p?.aceptaWhatsapp != true;
    final si = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        title: Text('¿Ya avisaste a ${p?.nombres ?? 'el paciente'}?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Todavía no')),
          FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(96, 48)),
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Sí, ya avisé')),
        ],
      ),
    );
    _preguntando = false;
    if (!mounted) return;
    if (si == true) {
      await ejecutarYAvisar(
          context,
          ref,
          () => ref.read(comandosProvider).avisarCita(widget.citaId,
              medio: medio, sinConsentimientoWhatsapp: sin),
          exito: 'Aviso registrado.');
      if (mounted) context.pop();
    } else {
      avisar(context, 'Quedó pendiente. Lo verás en las alertas.');
    }
  }

  Future<void> _abrir(Uri? uri, String medio, String errorTexto) async {
    if (uri == null) {
      avisar(context, 'Teléfono no válido.');
      return;
    }
    final ok = await ref.read(lanzadorProvider)(uri);
    if (!mounted) return;
    if (!ok) {
      avisar(context, errorTexto);
      return;
    }
    _medioEnCurso = medio;
  }

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(datosAgendaProvider);
    final cita = d.cita(widget.citaId);
    final p = cita == null ? null : d.paciente(cita.pacienteId);
    if (cita == null || p == null) {
      return Scaffold(
          appBar: AppBar(title: const Text('Avisar al paciente')),
          body: const Center(child: Text('No encontramos esta cita.')));
    }
    final cobro = d
        .cargosDeCita(cita.id)
        .where((c) => c.tipo == 'CANCELACION' && c.estado == 'PENDIENTE')
        .firstOrNull;
    final msg = mensajeAviso(
        cita: cita,
        clinica: d.clinica,
        zona: d.zona,
        cobroCentavos: cobro?.monto);
    final tel = p.telefono;
    return Scaffold(
      appBar: AppBar(title: const Text('Avisar al paciente')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Titulo('Avisar a ${p.nombres}'),
        const SizedBox(height: 4),
        const Text('Mandamos el mensaje por WhatsApp o lo llamas. Tú decides.'),
        const SizedBox(height: 12),
        if (p.aceptaWhatsapp != true && p.aceptaWhatsapp == false)
          BannerMensaje(
              '${p.nombres} no aceptó mensajes por WhatsApp. Es mejor llamarle.',
              tipo: TipoBanner.aviso),
        const SizedBox(height: 12),
        Semantics(
          container: true,
          label: 'Mensaje que se enviará',
          child: Card(
              color: context.dc.surface,
              child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: SelectableText(msg))),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          icon: const Icon(Icons.chat),
          label: const Text('Enviar por WhatsApp'),
          onPressed: () => _abrir(enlaceWhatsapp(tel, msg), 'WHATSAPP',
              'No se pudo abrir WhatsApp. Instálalo o llama al paciente.'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          style:
              OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          icon: const Icon(Icons.call),
          label: const Text('Llamar'),
          onPressed: () => _abrir(enlaceLlamada(tel), 'LLAMADA',
              'No se pudo abrir el teléfono. Marca el número a mano: ${telefonoCompleto(tel)}.'),
        ),
        TextButton(
            onPressed: () => context.pop(),
            child: const Text('Avisar después')),
      ]),
    );
  }
}
