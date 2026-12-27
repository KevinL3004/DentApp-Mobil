import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/env.dart';
import '../../agenda/presentation/aviso_page.dart' show lanzadorProvider;

/// URLs legales ya validadas (`null` = no disponible). Se reemplaza en pruebas.
class ConfigEnlacesLegales {
  const ConfigEnlacesLegales({this.privacidad, this.terminos});

  /// Resuelve las URLs del entorno; en release solo `https`.
  factory ConfigEnlacesLegales.desdeEntorno({
    String privacidadUrl = Env.privacidadUrl,
    String terminosUrl = Env.terminosUrl,
    bool depuracion = kDebugMode,
  }) =>
      ConfigEnlacesLegales(
        privacidad: Env.urlLegalValida(privacidadUrl, depuracion: depuracion),
        terminos: Env.urlLegalValida(terminosUrl, depuracion: depuracion),
      );

  final Uri? privacidad;
  final Uri? terminos;
}

final enlacesLegalesProvider =
    Provider<ConfigEnlacesLegales>((_) => ConfigEnlacesLegales.desdeEntorno());

/// Accesos visibles a la política de privacidad y a los términos (requisito de Google Play).
/// Se abren en el navegador externo con `lanzadorProvider`; sin URL https válida el botón queda
/// deshabilitado y lo dice. Si el sistema no puede abrirlo, avisa y muestra la dirección.
class EnlacesLegales extends ConsumerWidget {
  const EnlacesLegales({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfg = ref.watch(enlacesLegalesProvider);
    return Wrap(
      alignment: WrapAlignment.center,
      children: [
        _Enlace('Política de privacidad', cfg.privacidad),
        _Enlace('Términos de uso', cfg.terminos),
      ],
    );
  }
}

class _Enlace extends ConsumerWidget {
  const _Enlace(this.texto, this.uri);
  final String texto;
  final Uri? uri;

  Future<void> _abrir(BuildContext context, WidgetRef ref, Uri destino) async {
    final mensajes = ScaffoldMessenger.maybeOf(context);
    var abierto = false;
    try {
      abierto = await ref.read(lanzadorProvider)(destino);
    } catch (e) {
      debugPrint('No se pudo abrir el enlace legal: ${e.runtimeType}');
    }
    if (!abierto) {
      mensajes?.showSnackBar(SnackBar(
          content: Text(
              'No pudimos abrir el enlace. Cópialo en tu navegador: $destino')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final destino = uri;
    return Semantics(
      link: destino != null,
      child: TextButton(
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
        onPressed: destino == null ? null : () => _abrir(context, ref, destino),
        child: Text(destino == null ? '$texto (no disponible)' : texto),
      ),
    );
  }
}
