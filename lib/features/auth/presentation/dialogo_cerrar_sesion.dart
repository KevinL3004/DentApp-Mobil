import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/datos_locales.dart';
import '../auth_controller.dart';
import '../auth_providers.dart';

/// Pide confirmación (P9) y, si se confirma, cierra la sesión. Tras cerrar, el
/// router lleva a login con el aviso que corresponda.
Future<void> confirmarYCerrarSesion(BuildContext context, WidgetRef ref,
    {bool todas = false}) async {
  // Se toman antes del await: el widget que llama puede desmontarse mientras tanto.
  final auth = ref.read(authControllerProvider.notifier);
  final sincronizacion = ref.read(sincronizacionProvider);
  final confirmado = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) =>
        DialogoCerrarSesion(sincronizacion: sincronizacion, todas: todas),
  );
  if (confirmado == true) {
    await auth.cerrarSesion(todas: todas);
  }
}

class DialogoCerrarSesion extends StatefulWidget {
  const DialogoCerrarSesion(
      {super.key, required this.sincronizacion, this.todas = false});

  final Sincronizacion sincronizacion;
  final bool todas;

  @override
  State<DialogoCerrarSesion> createState() => _DialogoCerrarSesionState();
}

class _DialogoCerrarSesionState extends State<DialogoCerrarSesion> {
  bool _cargando = true;
  bool _sincronizando = false;
  int? _pendientes; // null = hay cambios pero no se sabe cuántos
  bool _hayPendientes = false;
  bool _entiendo = false;
  String? _errorSync;

  @override
  void initState() {
    super.initState();
    _contar();
  }

  Future<void> _contar() async {
    int? n;
    try {
      n = await widget.sincronizacion.cambiosPendientes();
    } catch (_) {
      n = null;
    }
    if (!mounted) return;
    setState(() {
      _pendientes = n;
      _hayPendientes = n == null || n > 0;
      _cargando = false;
    });
  }

  Future<void> _esperarYSincronizar() async {
    setState(() {
      _sincronizando = true;
      _errorSync = null;
    });
    bool ok;
    try {
      ok = await widget.sincronizacion.sincronizar();
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    // Un fallo solo del pull (nada que enviar) no impide cerrar: lo que importa es que no queden
    // cambios sin enviar (S4).
    if (!ok) {
      int? quedan;
      try {
        quedan = await widget.sincronizacion.cambiosPendientes();
      } catch (_) {
        quedan = null;
      }
      if (!mounted) return;
      if (quedan == 0) ok = true;
    }
    if (!ok) {
      setState(() {
        _sincronizando = false;
        _errorSync =
            'No se pudieron enviar los cambios. Revisa tu internet e inténtalo de nuevo.';
      });
      return;
    }
    setState(() => _sincronizando = false);
    await _contar();
  }

  @override
  Widget build(BuildContext context) {
    if (_cargando) {
      return const AlertDialog(
        content: Row(children: [
          CircularProgressIndicator(),
          SizedBox(width: 16),
          Text('Cargando…')
        ]),
      );
    }
    if (!_hayPendientes) {
      return AlertDialog(
        title: Text(widget.todas
            ? '¿Cerrar sesión en todos los dispositivos?'
            : '¿Cerrar sesión?'),
        content: Text(
          '${widget.todas ? 'Incluye este teléfono. ' : ''}'
          'Se borrarán los datos guardados en este teléfono. Para volver a ver tu agenda necesitarás internet.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 48),
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cerrar sesión'),
          ),
        ],
      );
    }
    final cuantos =
        _pendientes == null ? 'cambios sin enviar' : '$_pendientes cambios';
    return AlertDialog(
      title: const Text('Tienes cambios sin enviar'),
      content: SingleChildScrollView(
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  'Hay $cuantos guardados solo en este teléfono. Si cierras sesión ahora, se perderán.'),
              if (_sincronizando)
                Semantics(
                  liveRegion: true,
                  child: const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Row(children: [
                      SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2)),
                      SizedBox(width: 12),
                      Text('Enviando cambios…'),
                    ]),
                  ),
                ),
              if (_errorSync != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_errorSync!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _entiendo,
                onChanged: _sincronizando
                    ? null
                    : (v) => setState(() => _entiendo = v ?? false),
                title: Text(_pendientes == null
                    ? 'Entiendo que perderé los cambios'
                    : 'Entiendo que perderé $_pendientes cambios'),
              ),
            ]),
      ),
      actions: [
        TextButton(
          onPressed:
              _sincronizando ? null : () => Navigator.pop(context, false),
          child: const Text('Cancelar'),
        ),
        TextButton(
          style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error),
          onPressed: _entiendo && !_sincronizando
              ? () => Navigator.pop(context, true)
              : null,
          child: const Text('Cerrar sesión y perder los cambios'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(96, 48)),
          autofocus: true,
          onPressed: _sincronizando ? null : _esperarYSincronizar,
          child: const Text('Esperar y sincronizar'),
        ),
      ],
    );
  }
}
