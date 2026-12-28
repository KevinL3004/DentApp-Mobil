import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Estados comunes de pantalla (spec UI §8): vacío, carga y error con un único patrón visual.
/// Icono + texto siempre (nunca solo color) y región viva para lectores de pantalla.
class EstadoVista extends StatelessWidget {
  const EstadoVista.vacio({
    super.key,
    required this.mensaje,
    this.icono = Icons.inbox_outlined,
    this.textoAccion,
    this.alAccion,
  }) : _tipo = _Tipo.vacio;

  const EstadoVista.cargando({super.key, this.mensaje = 'Cargando…'})
      : _tipo = _Tipo.carga,
        icono = Icons.hourglass_empty,
        textoAccion = null,
        alAccion = null;

  const EstadoVista.error({
    super.key,
    required this.mensaje,
    this.textoAccion = 'Reintentar',
    this.alAccion,
  })  : _tipo = _Tipo.error,
        icono = Icons.error_outline;

  final _Tipo _tipo;
  final String mensaje;
  final IconData icono;
  final String? textoAccion;
  final VoidCallback? alAccion;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final esError = _tipo == _Tipo.error;
    final Widget grafico = switch (_tipo) {
      _Tipo.carga => SizedBox(
          width: 32,
          height: 32,
          child: CircularProgressIndicator(strokeWidth: 3, color: c.primary)),
      _ => Icon(icono, size: 40, color: esError ? c.error : c.textMuted),
    };
    final cuerpo = Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(child: grafico),
          const SizedBox(height: 16),
          Text(mensaje,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: c.text)),
          if (alAccion != null && textoAccion != null) ...[
            const SizedBox(height: 16),
            // Acción normal de la pantalla: outline (el relleno es de la acción principal).
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(160, 48)),
              onPressed: alAccion,
              child: Text(textoAccion!),
            ),
          ],
        ],
      ),
    );
    return Semantics(
      liveRegion: _tipo != _Tipo.vacio,
      container: true,
      child: Center(
        child: esError
            ? Container(
                margin: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: c.errorBg,
                  border: Border.all(color: c.error),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: cuerpo,
              )
            : cuerpo,
      ),
    );
  }
}

enum _Tipo { vacio, carga, error }
