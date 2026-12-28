import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'core/config/env.dart';
import 'core/db/local_db.dart';
import 'core/storage/primera_ejecucion.dart';
import 'core/storage/secure_storage.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/tema_provider.dart';
import 'core/time/zona.dart';
import 'features/agenda/data/sync_service.dart' show claveIncidentePendiente;
import 'features/agenda/presentation/pantalla_descarte.dart';
import 'features/auth/auth_providers.dart';
import 'features/auth/data/token_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    Env.validar(depuracion: kDebugMode);
  } on StateError catch (e) {
    // Falla cerrado con un mensaje claro: no se abre la app con una API insegura.
    runApp(_ErrorConfiguracion(e.message));
    return;
  }
  await initializeDateFormatting('es_GT');
  Zona.inicializar();
  // Application Support: no es visible al usuario. Ojo: en iOS SÍ entra en los
  // respaldos salvo que se marque `isExcludedFromBackup` (pendiente, código nativo).
  final base = await getApplicationSupportDirectory();
  const seguro = SecureStorage();
  final tema = await leerTema(seguro); // antes de pintar: sin parpadeo de tema
  await verificarPrimeraEjecucionSegura(base, TokenStore(seguro),
      seguro: seguro);
  final apertura = await LocalDb.abrir(base, seguro);
  final descarte = apertura.descarte;
  if (descarte != null) {
    // Falla cerrado: se informa cuántos cambios se pierden y, al continuar, se borra todo y
    // queda la marca del incidente para enviarla al servidor (auditoría) cuando haya red.
    runApp(PantallaDescarte(
      descarte: descarte,
      themeMode: tema,
      alContinuar: () async {
        // Un borrado a medias (BORRADO_PENDIENTE) no es una llave perdida: no se reporta como tal.
        if (descarte.motivo != 'BORRADO_PENDIENTE') {
          await seguro.write(
            claveIncidentePendiente,
            jsonEncode({
              'tipo': 'DATOS_LOCALES_DESCARTADOS',
              'motivo': descarte.motivo,
              'operacionesPerdidas': descarte.operacionesPerdidas,
            }),
          );
        }
        await apertura.db.borrarTodo();
        _abrirApp(apertura.db, tema);
      },
    ));
    return;
  }
  _abrirApp(apertura.db, tema);
}

void _abrirApp(LocalDb db, ThemeMode tema) {
  runApp(ProviderScope(
    overrides: [
      localDbProvider.overrideWithValue(db),
      temaInicialProvider.overrideWithValue(tema)
    ],
    child: const DentApp(),
  ));
}

class _ErrorConfiguracion extends StatelessWidget {
  const _ErrorConfiguracion(this.mensaje);

  final String mensaje;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Error de configuración: $mensaje',
                textAlign: TextAlign.center),
          ),
        ),
      ),
    );
  }
}
