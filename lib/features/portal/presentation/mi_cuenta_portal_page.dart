import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_error.dart';
import '../../../core/theme/app_colors.dart';
import '../../auth/presentation/widgets/auth_widgets.dart' show anunciar;
import '../../legal/presentation/enlaces_legales.dart';
import '../../pacientes/presentation/widgets_expediente.dart';
import '../data/portal_auth_controller.dart';
import '../data/portal_providers.dart';
import '../domain/errores_portal.dart';
import '../domain/formatos_portal.dart';
import '../domain/modelos.dart';
import 'widgets_portal.dart';

final sesionesPortalProvider =
    FutureProvider.autoDispose<List<SesionPortalInfo>>(
        (ref) => ref.watch(portalApiProvider).sesiones());

/// P13. Cuenta: apariencia, datos de acceso, contraseña, sesiones, eliminar la cuenta y cerrar sesión.
/// `FLAG_SECURE`: se teclean contraseñas y se ven datos de contacto. El tema se guarda solo en el
/// dispositivo (`dentapp.tema`) y no se borra al cerrar sesión.
class MiCuentaPortalPage extends ConsumerWidget {
  const MiCuentaPortalPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PortalPagina(
      titulo: 'Cuenta',
      indice: 3,
      seguro: true,
      cuerpo: vistaPortal(
        ref.watch(cuentaPortalProvider),
        reintentar: () => ref.invalidate(cuentaPortalProvider),
        datos: (cuenta) =>
            ListView(padding: const EdgeInsets.all(16), children: [
          Semantics(
            header: true,
            child: Text('${cuenta.nombres} ${cuenta.apellidos}'.trim(),
                style: Theme.of(context).textTheme.headlineSmall),
          ),
          const SizedBox(height: 12),
          _Opcion(
              icono: Icons.palette_outlined,
              texto: 'Apariencia',
              alPulsar: () => context.push('/portal/mi-cuenta/apariencia')),
          _Opcion(
              icono: Icons.phone_android_outlined,
              texto: 'Mis datos de acceso',
              detalle: [cuenta.celular, cuenta.correo]
                  .whereType<String>()
                  .join(' · '),
              alPulsar: () => _editarAcceso(context, ref, cuenta)),
          _Opcion(
              icono: Icons.lock_outline,
              texto: 'Contraseña',
              alPulsar: () => context.push('/portal/mi-cuenta/password')),
          _Opcion(
              icono: Icons.devices_outlined,
              texto: 'Sesiones',
              alPulsar: () => context.push('/portal/mi-cuenta/sesiones')),
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  foregroundColor: context.dc.error,
                  side: BorderSide(color: context.dc.error)),
              onPressed: () => _eliminar(context, ref),
              child: const Text('Eliminar mi cuenta'),
            ),
            BotonOutline('Cerrar sesión', icono: Icons.logout,
                alPulsar: () async {
              await ref
                  .read(portalAuthControllerProvider.notifier)
                  .cerrarSesion();
            }),
          ]),
          const SizedBox(height: 16),
          const EnlacesLegales(),
        ]),
      ),
    );
  }

  Future<void> _editarAcceso(
      BuildContext context, WidgetRef ref, CuentaPortal cuenta) async {
    final ok = await showDialog<bool>(
        context: context, builder: (_) => const _DialogoAcceso());
    if (ok == true) {
      ref.invalidate(cuentaPortalProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            duration: Duration(seconds: 5),
            content: Text('Datos de acceso actualizados.')));
      }
    }
  }

  Future<void> _eliminar(BuildContext context, WidgetRef ref) async {
    await showDialog<bool>(
        context: context, builder: (_) => const _DialogoEliminar());
  }
}

class _Opcion extends StatelessWidget {
  const _Opcion(
      {required this.icono,
      required this.texto,
      required this.alPulsar,
      this.detalle});
  final IconData icono;
  final String texto;
  final String? detalle;
  final VoidCallback alPulsar;

  @override
  Widget build(BuildContext context) => TarjetaPlana(
        onTap: alPulsar,
        child: Row(children: [
          Icon(icono, color: context.dc.primary),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(texto, style: Theme.of(context).textTheme.titleMedium),
                if ((detalle ?? '').isNotEmpty)
                  Text(detalle!, style: TextStyle(color: context.dc.textMuted)),
              ])),
          const Icon(Icons.chevron_right),
        ]),
      );
}

/// Cambiar celular y/o correo de acceso: pide la contraseña actual (3 cambios al día).
class _DialogoAcceso extends ConsumerStatefulWidget {
  const _DialogoAcceso();

  @override
  ConsumerState<_DialogoAcceso> createState() => _DialogoAccesoState();
}

class _DialogoAccesoState extends ConsumerState<_DialogoAcceso>
    with EsperaFormulario {
  final _form = GlobalKey<FormState>();
  final _celular = TextEditingController();
  final _correo = TextEditingController();
  final _password = TextEditingController();
  bool _enviando = false;
  String? _error;

  @override
  void dispose() {
    cancelarEspera();
    _celular.dispose();
    _correo.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    if (_enviando || enEspera) return;
    if (_celular.text.trim().isEmpty && _correo.text.trim().isEmpty) {
      setState(() => _error = 'Escribe el celular o el correo nuevo.');
      return;
    }
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      await ref.read(portalApiProvider).actualizarCuenta(
            passwordActual: _password.text,
            celular: _celular.text.trim().isEmpty
                ? null
                : '+502${_celular.text.trim()}',
            correo: _correo.text.trim().isEmpty ? null : _correo.text.trim(),
          );
      if (mounted) Navigator.of(context).pop(true);
    } on ApiFallo catch (f) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = mensajePortal(f, lectura: false);
        _password.clear();
      });
      if (es429(f)) iniciarEspera(esperaDe(f));
      anunciar(context, _error!);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PantallaProtegida(
      child: AlertDialog(
        title: const Text('Mis datos de acceso'),
        content: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (_error != null)
                AvisoExpediente(_error!, tipo: TipoAviso.error),
              TextFormField(
                controller: _celular,
                keyboardType: TextInputType.number,
                maxLength: 8,
                validator: (v) {
                  final t = (v ?? '').trim();
                  return t.isEmpty || RegExp(r'^\d{8}$').hasMatch(t)
                      ? null
                      : 'Escribe los 8 dígitos.';
                },
                decoration: const InputDecoration(
                    labelText: 'Celular nuevo',
                    prefixText: '+502 ',
                    counterText: ''),
              ),
              TextFormField(
                controller: _correo,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                enableSuggestions: false,
                validator: (v) {
                  final t = (v ?? '').trim();
                  return t.isEmpty ||
                          RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t)
                      ? null
                      : 'Revisa el correo: parece incompleto.';
                },
                decoration: const InputDecoration(labelText: 'Correo nuevo'),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _password,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                validator: (v) => (v == null || v.isEmpty)
                    ? 'Escribe tu contraseña actual.'
                    : null,
                decoration:
                    const InputDecoration(labelText: 'Contraseña actual'),
              ),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed:
                  _enviando ? null : () => Navigator.of(context).pop(false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: _enviando || enEspera ? null : _guardar,
              child: Text(_enviando ? 'Guardando…' : textoEspera('Guardar'))),
        ],
      ),
    );
  }
}

/// Eliminar la cuenta (PP-17): borra el acceso al portal y los avisos; el expediente clínico se
/// conserva en la clínica. Pide la contraseña; el botón relleno `error` solo vive en este diálogo.
class _DialogoEliminar extends ConsumerStatefulWidget {
  const _DialogoEliminar();

  @override
  ConsumerState<_DialogoEliminar> createState() => _DialogoEliminarState();
}

class _DialogoEliminarState extends ConsumerState<_DialogoEliminar>
    with EsperaFormulario {
  final _password = TextEditingController();
  bool _enviando = false;
  String? _error;

  @override
  void dispose() {
    cancelarEspera();
    _password.dispose();
    super.dispose();
  }

  Future<void> _eliminar() async {
    if (_enviando || enEspera) return;
    if (_password.text.isEmpty) {
      setState(() => _error = 'Escribe tu contraseña.');
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      await ref
          .read(portalAuthControllerProvider.notifier)
          .eliminarCuenta(_password.text);
      // La sesión se cerró: el router lleva al acceso y allí se ve «Tu cuenta fue eliminada.».
      if (mounted) Navigator.of(context).pop(true);
    } on ApiFallo catch (f) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _password.clear();
        _error = f.tipo == FalloTipo.credencialesInvalidas ||
                f.tipo == FalloTipo.passwordActualIncorrecta
            ? 'La contraseña no es correcta.'
            : mensajePortal(f, lectura: false);
      });
      if (es429(f)) iniciarEspera(esperaDe(f));
      anunciar(context, _error!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return PantallaProtegida(
      child: AlertDialog(
        title: const Text('Eliminar mi cuenta'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const AvisoExpediente(
                'Se borrará tu acceso al portal y tus avisos. El expediente clínico se conserva en la clínica.',
                tipo: TipoAviso.advertencia),
            if (_error != null) AvisoExpediente(_error!, tipo: TipoAviso.error),
            TextField(
              controller: _password,
              obscureText: true,
              enableSuggestions: false,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Contraseña'),
            ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed:
                  _enviando ? null : () => Navigator.of(context).pop(false),
              child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: c.error, foregroundColor: c.onPrimary),
            onPressed: _enviando || enEspera ? null : _eliminar,
            child: Text(
                _enviando ? 'Eliminando…' : textoEspera('Eliminar mi cuenta')),
          ),
        ],
      ),
    );
  }
}

/// Sesiones abiertas del paciente: cerrar una o todas.
class SesionesPortalPage extends ConsumerWidget {
  const SesionesPortalPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final zona = ref.watch(zonaPortalProvider);
    return PortalPagina(
      titulo: 'Sesiones',
      conAvisos: false,
      seguro: true,
      cuerpo: vistaPortal(
        ref.watch(sesionesPortalProvider),
        reintentar: () => ref.invalidate(sesionesPortalProvider),
        datos: (lista) =>
            ListView(padding: const EdgeInsets.all(16), children: [
          for (final s in lista)
            TarjetaPlana(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.cliente == 'WEB' ? 'Web' : 'Móvil',
                        style: Theme.of(context).textTheme.titleMedium),
                    if ((s.dispositivo ?? '').isNotEmpty) Text(s.dispositivo!),
                    if (s.creadoEn != null)
                      Text('Desde ${fechaDe(zona, s.creadoEn!)}',
                          style: TextStyle(color: context.dc.textMuted)),
                    if (s.actual) const Text('Esta sesión'),
                    const SizedBox(height: 8),
                    BotonOutline(
                        s.actual ? 'Cerrar esta sesión' : 'Cerrar otra sesión',
                        alPulsar: () async {
                      if (s.actual) {
                        await ref
                            .read(portalAuthControllerProvider.notifier)
                            .cerrarSesion();
                        return;
                      }
                      try {
                        await ref.read(portalApiProvider).cerrarSesion(s.id);
                      } on ApiFallo {
                        // Ya estaba cerrada o falló: la lista se vuelve a pedir.
                      }
                      ref.invalidate(sesionesPortalProvider);
                    }),
                  ]),
            ),
          if (lista.length > 1)
            BotonOutline('Cerrar todas',
                alPulsar: () => ref
                    .read(portalAuthControllerProvider.notifier)
                    .cerrarSesion(todas: true)),
        ]),
      ),
    );
  }
}
