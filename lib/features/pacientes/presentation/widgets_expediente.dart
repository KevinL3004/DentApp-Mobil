import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_error.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/estado_vista.dart';
import '../domain/errores_expediente.dart';

enum TipoAviso { info, advertencia, error }

/// Aviso con icono + texto (nunca solo color). Los errores se anuncian a los lectores de pantalla.
class AvisoExpediente extends StatelessWidget {
  const AvisoExpediente(this.texto,
      {super.key, this.tipo = TipoAviso.info, this.textoAccion, this.alAccion});
  final String texto;
  final TipoAviso tipo;
  final String? textoAccion;
  final VoidCallback? alAccion;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final (fondo, borde, icono) = switch (tipo) {
      TipoAviso.info => (c.surfaceAlt, c.divider, Icons.info_outline),
      TipoAviso.advertencia => (
          c.warningBg,
          c.warning,
          Icons.warning_amber_outlined
        ),
      TipoAviso.error => (c.errorBg, c.error, Icons.error_outline),
    };
    return Semantics(
      container: true,
      liveRegion: tipo == TipoAviso.error,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: fondo,
            border: Border.all(color: borde),
            borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ExcludeSemantics(
                child: Icon(icono,
                    size: 20, color: borde == c.divider ? c.textMuted : borde)),
            const SizedBox(width: 8),
            Expanded(child: Text(texto, style: TextStyle(color: c.text))),
          ]),
          if (alAccion != null && textoAccion != null) ...[
            const SizedBox(height: 8),
            OutlinedButton(
                style:
                    OutlinedButton.styleFrom(minimumSize: const Size(120, 48)),
                onPressed: alAccion,
                child: Text(textoAccion!)),
          ],
        ]),
      ),
    );
  }
}

/// Estado «Necesitas conexión para ver …» con Reintentar (PE-17).
class SinConexionExpediente extends StatelessWidget {
  const SinConexionExpediente(this.queVer, {super.key, this.alReintentar});
  final String queVer;
  final VoidCallback? alReintentar;

  @override
  Widget build(BuildContext context) => EstadoVista.vacio(
        mensaje: textoSinConexion(queVer),
        icono: Icons.cloud_off_outlined,
        textoAccion: alReintentar == null ? null : 'Reintentar',
        alAccion: alReintentar,
      );
}

/// Muestra carga / sin conexión / error / datos de un `AsyncValue` (una sola vez por pantalla).
Widget vistaAsync<T>(
  AsyncValue<T> v, {
  required String queVer,
  required VoidCallback reintentar,
  required Widget Function(T datos) datos,
}) {
  return v.when(
    skipLoadingOnRefresh: false,
    loading: () => const EstadoVista.cargando(),
    error: (e, _) {
      final f = ApiFallo.desde(e);
      if (esSinRed(f)) {
        return SinConexionExpediente(queVer, alReintentar: reintentar);
      }
      return EstadoVista.error(
          mensaje: mensajeLectura(f, queVer), alAccion: reintentar);
    },
    data: datos,
  );
}

/// Título de sección accesible (encabezado semántico).
class TituloSeccion extends StatelessWidget {
  const TituloSeccion(this.texto, {super.key});
  final String texto;
  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(texto, style: Theme.of(context).textTheme.titleMedium),
        ),
      );
}

/// Botón normal de la pantalla: outline, alto táctil de 48.
class BotonOutline extends StatelessWidget {
  const BotonOutline(this.texto,
      {super.key, required this.alPulsar, this.icono});
  final String texto;
  final VoidCallback? alPulsar;
  final IconData? icono;

  @override
  Widget build(BuildContext context) {
    final estilo = OutlinedButton.styleFrom(minimumSize: const Size(120, 48));
    return icono == null
        ? OutlinedButton(style: estilo, onPressed: alPulsar, child: Text(texto))
        : OutlinedButton.icon(
            style: estilo,
            onPressed: alPulsar,
            icon: Icon(icono),
            label: Text(texto));
  }
}

/// Edad en años cumplidos a partir de `YYYY-MM-DD` y la fecha de hoy.
int? edadDe(String? nacimiento, DateTime hoy) {
  final n = DateTime.tryParse(nacimiento ?? '');
  if (n == null) return null;
  var e = hoy.year - n.year;
  if (hoy.month < n.month || (hoy.month == n.month && hoy.day < n.day)) e--;
  return e < 0 ? null : e;
}
