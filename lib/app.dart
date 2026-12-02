import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/auth_controller.dart';

class DentApp extends ConsumerStatefulWidget {
  const DentApp({super.key});

  @override
  ConsumerState<DentApp> createState() => _DentAppState();
}

class _DentAppState extends ConsumerState<DentApp> {
  @override
  void initState() {
    super.initState();
    // Arranque: decide entre login y agenda (UX-2).
    Future.microtask(() => ref.read(authControllerProvider.notifier).iniciar());
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'DentApp',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      routerConfig: ref.watch(routerProvider),
      locale: const Locale('es', 'GT'),
      supportedLocales: const [Locale('es', 'GT'), Locale('es')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
    );
  }
}
