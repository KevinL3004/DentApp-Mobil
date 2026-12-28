import 'package:flutter/material.dart';

import '../../../core/db/local_db.dart';
import '../../../core/theme/app_theme.dart';

/// Se muestra antes de la app cuando los datos locales no se pueden leer (llave perdida o
/// canario inválido, H-09): informa cuántos cambios sin enviar se perderán y pide continuar.
class PantallaDescarte extends StatefulWidget {
  const PantallaDescarte(
      {super.key,
      required this.descarte,
      required this.alContinuar,
      this.themeMode = ThemeMode.system});

  final DescarteDatos descarte;
  final Future<void> Function() alContinuar;

  /// Preferencia de tema ya leída en `main()` (esta pantalla corre antes de Riverpod).
  final ThemeMode themeMode;

  @override
  State<PantallaDescarte> createState() => _PantallaDescarteState();
}

class _PantallaDescarteState extends State<PantallaDescarte> {
  bool _trabajando = false;
  String? _error;

  Future<void> _continuar() async {
    setState(() {
      _trabajando = true;
      _error = null;
    });
    try {
      await widget.alContinuar();
    } catch (_) {
      if (mounted) {
        setState(() {
          _trabajando = false;
          _error = 'No pudimos borrar los datos. Inténtalo de nuevo.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.descarte.operacionesPerdidas;
    return MaterialApp(
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: widget.themeMode,
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('No podemos leer los datos de este teléfono',
                    style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 12),
                Text(n == 0
                    ? 'Se descargarán de nuevo desde el servidor. No hay cambios sin enviar.'
                    : n == 1
                        ? 'Se perderá 1 cambio sin enviar de este teléfono. Lo demás se descargará de nuevo.'
                        : 'Se perderán $n cambios sin enviar de este teléfono. Lo demás se descargará de nuevo.'),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!)
                ],
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _trabajando ? null : _continuar,
                  child: Text(_trabajando ? 'Un momento…' : 'Continuar'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
