import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_error.dart';
import '../../../core/widgets/estado_vista.dart';
import '../../agenda/data/agenda_datos.dart';
import '../../agenda/domain/formato.dart';
import '../../agenda/domain/mensajes.dart';
import '../../agenda/domain/modelos.dart';
import '../../agenda/presentation/aviso_page.dart';
import '../../agenda/presentation/widgets_agenda.dart';
import '../data/expediente_providers.dart';
import '../domain/errores_expediente.dart';
import '../domain/perfil.dart';
import 'widgets_expediente.dart';

/// Pestaña Datos: perfil en línea (DPI, correo, tutores, resumen) y, siempre, los datos básicos
/// del caché de la agenda. Sin red muestra solo lo básico con el aviso correspondiente.
class DatosTab extends ConsumerStatefulWidget {
  const DatosTab({super.key, required this.pacienteId});
  final String pacienteId;

  @override
  ConsumerState<DatosTab> createState() => _DatosTabState();
}

class _DatosTabState extends ConsumerState<DatosTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  String _fecha(String iso) {
    final f = DateTime.tryParse(iso);
    return f == null ? iso : fechaCorta(f);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final id = widget.pacienteId;
    final d = ref.watch(datosAgendaProvider);
    final local = d.paciente(id);
    final perfil = ref.watch(perfilProvider(id));
    return ListView(padding: const EdgeInsets.all(16), children: [
      perfil.when(
        skipLoadingOnRefresh: false,
        loading: () => const Padding(
            padding: EdgeInsets.all(24), child: EstadoVista.cargando()),
        error: (e, _) => _ErrorPerfil(
            ApiFallo.desde(e), () => ref.invalidate(perfilProvider(id))),
        data: (p) => _PerfilEnLinea(perfil: p, fecha: _fecha),
      ),
      if (local != null) ...[
        _Contacto(local),
        TarjetaSeccion(titulo: 'Datos de agenda', children: [
          if (local.fechaNacimiento != null && !perfil.hasValue)
            FilaDato('Fecha de nacimiento', _fecha(local.fechaNacimiento!)),
          if (d.entrada(local.origenId) != null)
            FilaDato(
                'Cómo nos conoció',
                d.entrada(local.origenId)!.pideTexto &&
                        (local.origenTexto ?? '').isNotEmpty
                    ? '${d.entrada(local.origenId)!.nombre}: ${local.origenTexto}'
                    : d.entrada(local.origenId)!.nombre),
          if ((local.campanaOrigen ?? '').isNotEmpty)
            FilaDato('Campaña', local.campanaOrigen!),
          if ((local.nota ?? '').isNotEmpty) FilaDato('Nota', local.nota!),
          if (local.creadoEn != null)
            FilaDato(
                'Registrado el', fechaCorta(d.zona.local(local.creadoEn!))),
          const SizedBox(height: 8),
          BotonOutline('Editar datos básicos',
              icono: Icons.edit_outlined,
              alPulsar: () => context.push('/pacientes/$id/editar')),
        ]),
      ],
    ]);
  }
}

class _ErrorPerfil extends StatelessWidget {
  const _ErrorPerfil(this.fallo, this.reintentar);
  final ApiFallo fallo;
  final VoidCallback reintentar;
  @override
  Widget build(BuildContext context) {
    if (esSinRed(fallo)) {
      return Column(children: [
        const AvisoExpediente('Sin conexión: mostrando datos básicos.'),
        AvisoExpediente(
            '${textoSinConexion('las alertas y el resumen')} Los datos del teléfono se muestran abajo.',
            textoAccion: 'Reintentar',
            alAccion: reintentar),
      ]);
    }
    return AvisoExpediente(mensajeLectura(fallo, 'el perfil'),
        tipo: TipoAviso.error, textoAccion: 'Reintentar', alAccion: reintentar);
  }
}

class _PerfilEnLinea extends ConsumerWidget {
  const _PerfilEnLinea({required this.perfil, required this.fecha});
  final PerfilPaciente perfil;
  final String Function(String) fecha;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = perfil;
    final municipios = ref.watch(municipiosProvider).valueOrNull;
    final muni = p.municipioCodigo == null
        ? null
        : municipios?.where((m) => m.codigo == p.municipioCodigo).firstOrNull;
    final dpi = p.dpi;
    final ultimos =
        dpi == null ? null : RegExp(r'(\d{4})$').firstMatch(dpi)?.group(1);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (p.faltaFechaNacimiento)
        AvisoExpediente('Falta la fecha de nacimiento.',
            textoAccion: 'Agregar',
            alAccion: () => context.push('/pacientes/${p.id}/editar')),
      if (p.esMenor && p.tutores.isEmpty)
        AvisoExpediente('Un menor de edad necesita al menos un tutor.',
            tipo: TipoAviso.advertencia,
            textoAccion: 'Agregar tutor',
            alAccion: () => context.push('/pacientes/${p.id}/tutores')),
      TarjetaSeccion(titulo: 'Datos personales', children: [
        if (p.fechaNacimiento != null)
          FilaDato('Fecha de nacimiento', fecha(p.fechaNacimiento!)),
        Semantics(
          label: dpi == null
              ? 'DPI sin registrar'
              : (ultimos != null && dpi.contains('•')
                  ? 'DPI terminado en $ultimos'
                  : null),
          excludeSemantics: dpi != null && dpi.contains('•'),
          child:
              FilaDato('DPI', dpi == null ? 'Sin registrar' : dpiLegible(dpi)),
        ),
        FilaDato(
            'Correo', (p.correo ?? '').isEmpty ? 'Sin registrar' : p.correo!),
        FilaDato('Ocupación',
            (p.ocupacion ?? '').isEmpty ? 'Sin registrar' : p.ocupacion!),
        FilaDato(
            'Estado civil', estadosCiviles[p.estadoCivil] ?? 'Sin registrar'),
        FilaDato(
            'Municipio',
            muni?.etiqueta ??
                (p.municipioCodigo == null
                    ? 'Sin registrar'
                    : 'Código ${p.municipioCodigo}')),
        const SizedBox(height: 8),
        BotonOutline('Editar datos adicionales', icono: Icons.edit_outlined,
            alPulsar: () async {
          await context.push('/pacientes/${p.id}/perfil/editar');
          ref.invalidate(perfilProvider(p.id));
        }),
      ]),
      if (p.esMenor || p.tutores.isNotEmpty)
        TarjetaSeccion(titulo: 'Tutores', children: [
          if (p.tutores.isEmpty) const Text('Sin tutores registrados.'),
          for (final t in p.tutores)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                  '${t.nombre} · ${parentescos[t.parentesco] ?? t.parentesco} · ${telefonoCompleto(t.celular)}'),
            ),
          const SizedBox(height: 8),
          BotonOutline('Editar tutores', icono: Icons.edit_outlined,
              alPulsar: () async {
            await context.push('/pacientes/${p.id}/tutores');
            ref.invalidate(perfilProvider(p.id));
          }),
        ]),
      TarjetaSeccion(titulo: 'Resumen', children: [
        FilaDato('Saldo', textoSaldoApi(p.saldo)),
        FilaDato('Planes activos', '${p.planesActivos}'),
      ]),
    ]);
  }
}

class _Contacto extends ConsumerWidget {
  const _Contacto(this.p);
  final Paciente p;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return TarjetaSeccion(titulo: 'Contacto', children: [
      Semantics(
          label: 'Teléfono ${telefonoAgrupado(p.telefono)}',
          child: Text('Teléfono: ${telefonoCompleto(p.telefono)}')),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        BotonOutline('Llamar', icono: Icons.call, alPulsar: () async {
          final u = enlaceLlamada(p.telefono);
          if (u == null) return avisar(context, 'Teléfono no válido.');
          if (!await ref.read(lanzadorProvider)(u) && context.mounted) {
            avisar(context,
                'No se pudo abrir el teléfono. Marca el número a mano: ${telefonoCompleto(p.telefono)}.');
          }
        }),
        BotonOutline('WhatsApp', icono: Icons.chat, alPulsar: () async {
          final u = enlaceWhatsapp(p.telefono, '');
          if (u == null) return avisar(context, 'Teléfono no válido.');
          if (!await ref.read(lanzadorProvider)(u) && context.mounted) {
            avisar(context,
                'No se pudo abrir WhatsApp. Instálalo o llama al paciente.');
          }
        }),
      ]),
      const SizedBox(height: 8),
      Text(
          'Acepta mensajes por WhatsApp: ${p.aceptaWhatsapp == null ? 'Sin preguntar' : p.aceptaWhatsapp! ? 'Sí' : 'No'}'),
    ]);
  }
}
