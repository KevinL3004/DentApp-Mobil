import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/tema_provider.dart';
import 'features/agenda/data/agenda_providers.dart';
import 'features/auth/auth_controller.dart';
import 'features/bloqueo/bloqueo_controller.dart';
import 'features/bloqueo/bloqueo_providers.dart';
import 'features/portal/data/inactividad_portal.dart';
import 'features/portal/data/portal_auth_controller.dart';
import 'features/portal/presentation/aviso_inactividad_portal.dart';

class DentApp extends ConsumerStatefulWidget {
  const DentApp({super.key});

  @override
  ConsumerState<DentApp> createState() => _DentAppState();
}

class _DentAppState extends ConsumerState<DentApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.read(
        inactividadPortalProvider); // cierre del portal a los 30 min sin uso
    // Arranque: decide entre login y agenda (UX-2).
    Future.microtask(() async {
      await ref
          .read(bloqueoControllerProvider.notifier)
          .iniciar(); // el bloqueo va antes (H-10)
      await ref
          .read(portalAuthControllerProvider.notifier)
          .iniciar(); // sesión de paciente (M2)
      await ref.read(authControllerProvider.notifier).iniciar();
      ref
          .read(syncServiceProvider)
          .iniciarPrimerPlano(); // pull cada 2 min en primer plano
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Al volver a primer plano se intenta renovar sin bloquear la UI (UX-2).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Capa opaca de marca mientras la app no está activa: tapa la vista previa en "recientes".
    final cubierta = ref.read(cubiertaProvider.notifier);
    switch (state) {
      case AppLifecycleState.inactive:
        cubierta.state = true;
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        cubierta.state = true;
        ref.read(bloqueoControllerProvider.notifier).alPausar();
        ref.read(inactividadPortalProvider.notifier).alSegundoPlano();
        ref.read(syncServiceProvider).detenerPrimerPlano();
      case AppLifecycleState.resumed:
        ref
            .read(inactividadPortalProvider.notifier)
            .alPrimerPlano(); // 30 min o más: cierra ya
        unawaited(ref
            .read(bloqueoControllerProvider.notifier)
            .alReanudar()
            .then((_) => cubierta.state = false));
        unawaited(
            ref.read(authControllerProvider.notifier).renovarEnSegundoPlano());
        // Al volver a primer plano: sincroniza ya y reanuda el pull periódico.
        final sync = ref.read(syncServiceProvider);
        if (ref.read(authControllerProvider).autenticada) {
          unawaited(sync.sincronizar());
        }
        sync.iniciarPrimerPlano();
      case AppLifecycleState.detached:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Al cerrarse una sesión (personal o paciente) no deben quedar comprobantes decodificados en memoria.
    void vaciarImagenes(bool? antes, bool ahora) {
      if (antes == true && !ahora) {
        PaintingBinding.instance.imageCache
          ..clear()
          ..clearLiveImages();
      }
    }

    ref.listen(
        authControllerProvider.select((a) => a.autenticada), vaciarImagenes);
    ref.listen(portalAuthControllerProvider.select((a) => a.autenticada),
        vaciarImagenes);
    return MaterialApp.router(
      title: 'DentApp',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ref.watch(temaProvider),
      routerConfig: ref.watch(routerProvider),
      locale: const Locale('es', 'GT'),
      supportedLocales: const [Locale('es', 'GT'), Locale('es')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) => Listener(
        // Cualquier toque cuenta como actividad del portal (no mira ni guarda lo que se toca).
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) =>
            ref.read(inactividadPortalProvider.notifier).registrarActividad(),
        child: Stack(
          children: [
            child ?? const SizedBox.shrink(),
            if (ref.watch(inactividadPortalProvider.select((e) => e.aviso)))
              const AvisoInactividadPortal(),
            if (ref.watch(cubiertaProvider)) const _CapaDeMarca(),
          ],
        ),
      ),
    );
  }
}

/// Capa opaca (logo sobre el fondo de marca) que se pinta al pasar a segundo plano.
class _CapaDeMarca extends StatelessWidget {
  const _CapaDeMarca();

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final base =
        TextStyle(fontSize: 32, color: c.text, decoration: TextDecoration.none);
    return Positioned.fill(
      child: ColoredBox(
        color: c.bg,
        child: Center(
          child: Text.rich(TextSpan(children: [
            TextSpan(
                text: 'Dent',
                style: base.copyWith(fontWeight: FontWeight.w700)),
            TextSpan(text: 'App', style: base.copyWith(color: c.primary)),
          ])),
        ),
      ),
    );
  }
}
