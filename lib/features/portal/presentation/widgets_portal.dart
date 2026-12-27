import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_error.dart';
import '../../../core/platform/pantalla_segura.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/estado_vista.dart';
import '../../agenda/presentation/aviso_page.dart' show lanzadorProvider;
import '../../pacientes/presentation/widgets_expediente.dart';
import '../data/portal_providers.dart';
import '../domain/errores_portal.dart';
import '../domain/modelos.dart';

/// Avisos del paciente. `autoDispose`: solo en memoria mientras se mira alguna pantalla del portal.
final avisosPortalProvider =
    FutureProvider.autoDispose<List<NotificacionPortal>>(
        (ref) => ref.watch(notificacionesPortalProvider).listar());

/// Mantiene `FLAG_SECURE` (Android) mientras la pantalla esté abierta: sin capturas ni grabación.
class PantallaProtegida extends StatefulWidget {
  const PantallaProtegida({super.key, required this.child});
  final Widget child;

  @override
  State<PantallaProtegida> createState() => _PantallaProtegidaState();
}

class _PantallaProtegidaState extends State<PantallaProtegida> {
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
  Widget build(BuildContext context) => widget.child;
}

/// Teléfono de la clínica con la que se trabaja (el del enlace activo), si se conoce.
final telefonoClinicaProvider = Provider<String?>(
    (ref) => ref.watch(enlaceActivoProvider)?.clinicaTelefono);

/// Botón «Llamar» a la clínica (3.2.6: siempre en el mismo lugar). No se muestra sin teléfono válido.
class BotonLlamar extends ConsumerWidget {
  const BotonLlamar({super.key, this.telefono, this.compacto = false});
  final String? telefono;
  final bool compacto;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tel =
        telefonoParaLlamar(telefono ?? ref.watch(telefonoClinicaProvider));
    if (tel == null) return const SizedBox.shrink();
    void llamar() =>
        unawaited(ref.read(lanzadorProvider)(Uri.parse('tel:$tel')));
    if (compacto) {
      return TextButton.icon(
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
        onPressed: llamar,
        icon: const Icon(Icons.call_outlined),
        label: const Text('Llamar'),
      );
    }
    return BotonOutline('Llamar a la clínica',
        icono: Icons.call_outlined, alPulsar: llamar);
  }
}

/// Marco de toda pantalla del portal: encabezado propio (nunca el menú del personal), cuerpo de 16 px,
/// «Llamar» siempre visible, campana de avisos y, en las cuatro pantallas raíz, la barra inferior.
class PortalPagina extends ConsumerStatefulWidget {
  const PortalPagina({
    super.key,
    required this.titulo,
    required this.cuerpo,
    this.indice,
    this.seguro = false,
    this.conMarca = false,
    this.acciones = const [],
    this.conAvisos = true,
  });

  final String titulo;
  final Widget cuerpo;

  /// 0 Inicio, 1 Citas, 2 Mi información, 3 Cuenta; `null` en pantallas secundarias.
  final int? indice;

  /// Pantallas con datos clínicos o financieros: `FLAG_SECURE`.
  final bool seguro;
  final bool conMarca;
  final List<Widget> acciones;
  final bool conAvisos;

  @override
  ConsumerState<PortalPagina> createState() => _PortalPaginaState();
}

class _PortalPaginaState extends ConsumerState<PortalPagina>
    with WidgetsBindingObserver {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.conAvisos) _arrancarSondeo();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  /// Sondeo cada 2 min con la app en primer plano; un fallo es silencioso (sin alerta).
  void _arrancarSondeo() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(minutes: 2),
        (_) => ref.invalidate(avisosPortalProvider));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!widget.conAvisos) return;
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(avisosPortalProvider);
      _arrancarSondeo();
    } else if (state == AppLifecycleState.paused) {
      _timer?.cancel();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final base = Theme.of(context);
    // Texto de 16 px como mínimo en el portal (español simple y legible, NFR-05).
    final tema = base.copyWith(
      textTheme: base.textTheme.copyWith(
        bodyMedium: base.textTheme.bodyLarge?.copyWith(fontSize: 16),
        bodySmall: base.textTheme.bodyMedium?.copyWith(fontSize: 14),
      ),
    );
    final enlace = ref.watch(enlaceActivoProvider);
    final nuevos = widget.conAvisos
        ? ref
                .watch(avisosPortalProvider)
                .valueOrNull
                ?.where((n) => !n.leida)
                .length ??
            0
        : 0;
    final scaffold = Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: widget.indice == null,
        title: widget.conMarca
            ? Semantics(
                header: true,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(TextSpan(children: [
                        const TextSpan(
                            text: 'Dent',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        TextSpan(
                            text: 'App', style: TextStyle(color: c.primary)),
                      ])),
                      if (enlace != null)
                        Text(enlace.clinicaNombre,
                            style: TextStyle(fontSize: 14, color: c.textMuted)),
                    ]),
              )
            : Text(widget.titulo),
        actions: [
          ...widget.acciones,
          BotonLlamar(compacto: true, telefono: enlace?.clinicaTelefono),
          if (widget.conAvisos)
            IconButton(
              tooltip: nuevos == 0 ? 'Avisos' : 'Avisos, $nuevos nuevos',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: () => context.push('/portal/avisos'),
              icon: Badge(
                isLabelVisible: nuevos > 0,
                label: Text('$nuevos'),
                child: const Icon(Icons.notifications_outlined),
              ),
            ),
        ],
      ),
      body: SafeArea(child: widget.cuerpo),
      bottomNavigationBar: widget.indice == null
          ? null
          : NavigationBar(
              selectedIndex: widget.indice!,
              onDestinationSelected: (i) => context.go(const [
                '/portal',
                '/portal/citas',
                '/portal/mis-datos',
                '/portal/mi-cuenta'
              ][i]),
              destinations: const [
                NavigationDestination(
                    icon: Icon(Icons.home_outlined),
                    selectedIcon: Icon(Icons.home),
                    label: 'Inicio'),
                NavigationDestination(
                    icon: Icon(Icons.event_outlined),
                    selectedIcon: Icon(Icons.event),
                    label: 'Citas'),
                NavigationDestination(
                    icon: Icon(Icons.assignment_ind_outlined),
                    selectedIcon: Icon(Icons.assignment_ind),
                    label: 'Mi información'),
                NavigationDestination(
                    icon: Icon(Icons.person_outline),
                    selectedIcon: Icon(Icons.person),
                    label: 'Cuenta'),
              ],
            ),
    );
    return Theme(
      data: tema,
      child: widget.seguro ? PantallaProtegida(child: scaffold) : scaffold,
    );
  }
}

/// Aviso `warning` con cuenta regresiva y botón «Reintentar» deshabilitado hasta que pase la espera
/// (429). Sin `Retry-After`, 30 s. La cuenta se anuncia a lectores de pantalla (`aria-live=polite`).
class EsperaTras429 extends StatefulWidget {
  const EsperaTras429(
      {super.key, required this.espera, required this.alReintentar});
  final Duration espera;
  final VoidCallback alReintentar;

  @override
  State<EsperaTras429> createState() => _EsperaTras429State();
}

class _EsperaTras429State extends State<EsperaTras429> {
  late int _restan = widget.espera.inSeconds.clamp(1, 3600);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _restan--);
      if (_restan <= 0) t.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final listo = _restan <= 0;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      const AvisoExpediente(texto429, tipo: TipoAviso.advertencia),
      Semantics(
        liveRegion: true,
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(minimumSize: const Size(160, 48)),
          onPressed: listo ? widget.alReintentar : null,
          child: Text(listo ? 'Reintentar' : 'Reintentar en $_restan s'),
        ),
      ),
    ]);
  }
}

/// Carga / sin red / 429 / error / datos de un `AsyncValue` del portal, con los textos del portal.
Widget vistaPortal<T>(
  AsyncValue<T> v, {
  required VoidCallback reintentar,
  required Widget Function(T datos) datos,
}) {
  return v.when(
    skipLoadingOnRefresh: false,
    loading: () => const EstadoVista.cargando(),
    error: (e, _) => errorPortal(ApiFallo.desde(e), reintentar),
    data: datos,
  );
}

/// Estado de error de una lectura: sin red, 429 con espera, o mensaje con «Reintentar».
Widget errorPortal(ApiFallo f, VoidCallback reintentar) {
  if (esSinRed(f)) {
    return EstadoVista.vacio(
      mensaje: textoSinRed,
      icono: Icons.cloud_off_outlined,
      textoAccion: 'Reintentar',
      alAccion: reintentar,
    );
  }
  if (es429(f)) {
    return Center(
        child: Padding(
            padding: const EdgeInsets.all(16),
            child:
                EsperaTras429(espera: esperaDe(f), alReintentar: reintentar)));
  }
  final sinAccion = f.statusCode == 403 || f.statusCode == 404;
  return EstadoVista.error(
      mensaje: mensajePortal(f), alAccion: sinAccion ? null : reintentar);
}

/// Cuenta atrás de un envío tras 429 para formularios: guarda el instante hasta el que se bloquea.
mixin EsperaFormulario<T extends StatefulWidget> on State<T> {
  Timer? _timerEspera;
  int esperaRestante = 0;

  bool get enEspera => esperaRestante > 0;

  void iniciarEspera(Duration d) {
    _timerEspera?.cancel();
    setState(() => esperaRestante = d.inSeconds.clamp(1, 3600));
    _timerEspera = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => esperaRestante--);
      if (esperaRestante <= 0) t.cancel();
    });
  }

  void cancelarEspera() => _timerEspera?.cancel();

  /// Texto del botón de envío mientras dura la espera.
  String textoEspera(String normal) =>
      enEspera ? '$normal (espera $esperaRestante s)' : normal;
}

/// Encabezado semántico de sección dentro de una lista.
class SeccionPortal extends StatelessWidget {
  const SeccionPortal(this.titulo, {super.key});
  final String titulo;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 4),
        child: TituloSeccion(titulo),
      );
}

/// Tarjeta plana (borde `divider`, sin sombra).
class TarjetaPlana extends StatelessWidget {
  const TarjetaPlana(
      {super.key, required this.child, this.onTap, this.etiqueta});
  final Widget child;
  final VoidCallback? onTap;
  final String? etiqueta;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final tarjeta = Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border.all(color: c.divider),
        borderRadius: BorderRadius.circular(12),
      ),
      child: onTap == null
          ? Padding(padding: const EdgeInsets.all(16), child: child)
          : InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onTap,
              child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: child)),
            ),
    );
    return etiqueta == null
        ? tarjeta
        : Semantics(container: true, label: etiqueta, child: tarjeta);
  }
}
