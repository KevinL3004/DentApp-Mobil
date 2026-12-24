import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_error.dart';
import '../../../core/platform/pantalla_segura.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/estado_vista.dart';
import '../../agenda/data/agenda_providers.dart';
import '../../agenda/domain/formato.dart';
import '../../agenda/domain/modelos.dart';
import '../../pacientes/data/expediente_providers.dart';
import '../../pacientes/domain/errores_expediente.dart';
import '../../pacientes/presentation/widgets_expediente.dart';
import '../data/historia_providers.dart';
import '../domain/historia.dart';

/// Pestaña Historia: lectura para todo el personal; el DOCTOR crea o edita. Solo en línea.
class HistoriaTab extends ConsumerStatefulWidget {
  const HistoriaTab({super.key, required this.pacienteId});
  final String pacienteId;

  @override
  ConsumerState<HistoriaTab> createState() => _HistoriaTabState();
}

class _HistoriaTabState extends ConsumerState<HistoriaTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  Future<void> _editar() async {
    await context.push('/pacientes/${widget.pacienteId}/historia/editar');
    ref.invalidate(historiaProvider(widget.pacienteId));
    ref.invalidate(
        perfilProvider(widget.pacienteId)); // las alertas pueden haber cambiado
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final id = widget.pacienteId;
    final esDoctor = ref.watch(rolActualProvider) == Rol.doctor;
    return vistaAsync<HistoriaClinica?>(
      ref.watch(historiaProvider(id)),
      queVer: 'la historia',
      reintentar: () => ref.invalidate(historiaProvider(id)),
      datos: (h) {
        if (h == null) {
          return ListView(padding: const EdgeInsets.all(16), children: [
            const SizedBox(height: 24),
            const EstadoVista.vacio(
                mensaje: 'Todavía no hay historia clínica.',
                icono: Icons.description_outlined),
            if (esDoctor)
              Center(child: BotonOutline('Crear historia', alPulsar: _editar))
            else
              const Center(child: Text('Solo el doctor edita la historia.')),
          ]);
        }
        return ListView(padding: const EdgeInsets.all(16), children: [
          Text(_encabezado(h, ref),
              style: TextStyle(color: context.dc.textMuted)),
          const SizedBox(height: 8),
          if (esDoctor)
            Wrap(spacing: 8, runSpacing: 8, children: [
              BotonOutline('Editar historia',
                  icono: Icons.edit_outlined, alPulsar: _editar),
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () =>
                    context.push('/pacientes/$id/historia/versiones'),
                child: const Text('Historial de versiones'),
              ),
            ])
          else
            const AvisoExpediente('Solo el doctor edita la historia.'),
          const SizedBox(height: 12),
          HistoriaLectura(historia: h),
        ]);
      },
    );
  }

  String _encabezado(HistoriaClinica h, WidgetRef ref) {
    final f = h.actualizadoEn;
    final fecha =
        f == null ? '' : fechaCorta(ref.read(zonaClinicaProvider).local(f));
    final por = h.actualizadoPor;
    return 'Actualizada${fecha.isEmpty ? '' : ' el $fecha'}${por == null ? '' : ' por $por'} · versión ${h.version}';
  }
}

/// Historia en solo lectura (pestaña y versiones anteriores): alertas y las seis secciones.
class HistoriaLectura extends StatefulWidget {
  const HistoriaLectura({super.key, required this.historia});
  final HistoriaClinica historia;

  @override
  State<HistoriaLectura> createState() => _HistoriaLecturaState();
}

class _HistoriaLecturaState extends State<HistoriaLectura> {
  // Sin capturas de pantalla mientras se ve la historia (Android; iOS pendiente).
  @override
  void initState() {
    super.initState();
    PantallaSegura.activar();
  }

  @override
  void dispose() {
    PantallaSegura.desactivar();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.historia;
    final d = h.datos;
    final alertas = h.alertas;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (alertas.isNotEmpty)
        Semantics(
          container: true,
          label: 'Alertas médicas',
          child: AvisoExpediente(
            'Alertas médicas: ${alertas.map((a) => '${textoAlerta(a.clave)}${a.esManual ? ' (manual)' : ' (automática)'}').join(' · ')}',
            tipo: TipoAviso.advertencia,
          ),
        ),
      _Seccion(titulo: 'Motivo de consulta', lineas: _lineasMotivo(d)),
      _Seccion(
          titulo: antecedentesMedicos.titulo,
          lineas: _lineasAnt(d, antecedentesMedicos, extra: _extraMedicos(d)),
          si: cuantosSi(d, antecedentesMedicos)),
      _Seccion(
          titulo: alergias.titulo,
          lineas: _lineasAnt(d, alergias),
          si: cuantosSi(d, alergias)),
      _Seccion(titulo: 'Medicamentos', lineas: _lineasMedicamentos(d)),
      _Seccion(
          titulo: odontologicos.titulo,
          lineas: _lineasAnt(d, odontologicos, extra: _extraOdonto(d)),
          si: cuantosSi(d, odontologicos)),
      _Seccion(
          titulo: habitosAnt.titulo,
          lineas: _lineasHabitos(d),
          si: cuantosSi(d, habitosAnt)),
    ]);
  }

  static Map<String, dynamic> _b(Json d, String clave) => d[clave] is Map
      ? Map<String, dynamic>.from(d[clave] as Map)
      : <String, dynamic>{};

  static List<String> _lineasMotivo(Json d) {
    final m = _b(d, seccionMotivo);
    final med = m['medicoCabecera'] is Map
        ? Map<String, dynamic>.from(m['medicoCabecera'] as Map)
        : <String, dynamic>{};
    return [
      if ((m['motivoConsulta'] as String?)?.isNotEmpty ?? false)
        'Motivo: ${m['motivoConsulta']}',
      if ((med['nombre'] as String?)?.isNotEmpty ?? false)
        'Médico de cabecera: ${med['nombre']}',
      if ((med['telefono'] as String?)?.isNotEmpty ?? false)
        'Teléfono del médico: ${med['telefono']}',
    ];
  }

  static List<String> _lineasAnt(Json d, SeccionHistoria s,
      {List<String> extra = const []}) {
    final b = _b(d, s.clave);
    return [
      for (final a in s.antecedentes)
        if (textoRespuesta(b[a.clave]) != null)
          '${a.etiqueta}: ${textoRespuesta(b[a.clave])}',
      ...extra,
    ];
  }

  static List<String> _extraMedicos(Json d) {
    final b = _b(d, seccionMedicos);
    String? estado(Object? o) => o is Map
        ? {'SI': 'Sí', 'NO': 'No', 'NO_APLICA': 'No aplica'}[o['estado']]
        : null;
    final emb = b['embarazo'];
    final lac = b['lactancia'];
    return [
      if (b['cancerCabezaCuello'] == true) 'Cáncer de cabeza o cuello: Sí',
      if ((b['cirugiasPrevias'] as String?)?.isNotEmpty ?? false)
        'Cirugías previas: ${b['cirugiasPrevias']}',
      if (estado(emb) != null)
        'Embarazo: ${estado(emb)}${emb is Map && emb['semanas'] != null ? ' (${emb['semanas']} semanas)' : ''}',
      if (estado(lac) != null) 'Lactancia: ${estado(lac)}',
    ];
  }

  static List<String> _extraOdonto(Json d) {
    final u = _b(d, seccionOdonto)['ultimaVisita'];
    return [if (u is String && u.isNotEmpty) 'Última visita al dentista: $u'];
  }

  static List<String> _lineasMedicamentos(Json d) {
    final b = _b(d, seccionMedicamentos);
    return [
      for (final e in marcasMedicamentos.entries)
        if (b[e.key] == true) '${e.value}: Sí',
      for (final m in (b['lista'] as List? ?? const []))
        if (m is Map)
          [m['nombre'], m['dosis'], m['frecuencia']]
              .where((x) => x is String && x.isNotEmpty)
              .join(' · '),
    ];
  }

  static List<String> _lineasHabitos(Json d) {
    final b = _b(d, seccionHabitos);
    final t = b['tabaco'] is Map
        ? Map<String, dynamic>.from(b['tabaco'] as Map)
        : <String, dynamic>{};
    final tabaco =
        {'NO': 'No', 'SI': 'Sí', 'EXFUMADOR': 'Exfumador'}[t['estado']];
    return [
      if (tabaco != null)
        'Tabaco: $tabaco${t['cantidadDia'] != null ? ' (${t['cantidadDia']} al día)' : ''}',
      if ((b['alcohol'] as String?)?.isNotEmpty ?? false)
        'Alcohol: ${b['alcohol']}',
      ..._lineasAnt(d, habitosAnt),
      if (b['cepilladosDia'] != null)
        'Cepillados al día: ${b['cepilladosDia']}',
      if (b['hiloDental'] != null)
        'Hilo dental: ${b['hiloDental'] == 'SI' ? 'Sí' : 'No'}',
      if (b['azucaresFrecuentes'] != null)
        'Azúcares frecuentes: ${b['azucaresFrecuentes'] == 'SI' ? 'Sí' : 'No'}',
    ];
  }
}

class _Seccion extends StatelessWidget {
  const _Seccion({required this.titulo, required this.lineas, this.si});
  final String titulo;
  final List<String> lineas;
  final int? si;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    // El número de «Sí» va en el texto del encabezado, no solo por color.
    final encabezado = si != null && si! > 0 ? '$titulo ($si con Sí)' : titulo;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      color: c.surface,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: c.divider)),
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        title: Semantics(
            header: true,
            child: Text(encabezado,
                style: Theme.of(context).textTheme.titleSmall)),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (lineas.isEmpty)
            Text('Sin datos registrados.',
                style: TextStyle(color: c.textMuted)),
          for (final l in lineas)
            Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(l)),
        ],
      ),
    );
  }
}

// ----------------------------------------------------------------------------- versiones (solo DOCTOR)

final versionesProvider = FutureProvider.autoDispose.family(
    (ref, String pacienteId) =>
        ref.watch(historiaApiProvider).versiones(pacienteId));

final versionHistoriaProvider = FutureProvider.autoDispose.family(
  (ref, ({String pacienteId, int version}) k) =>
      ref.watch(historiaApiProvider).version(k.pacienteId, k.version),
);

class VersionesHistoriaPage extends ConsumerWidget {
  const VersionesHistoriaPage({super.key, required this.pacienteId});
  final String pacienteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final zona = ref.watch(zonaClinicaProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Historial de versiones')),
      body: ref.watch(versionesProvider(pacienteId)).when(
            loading: () => const EstadoVista.cargando(),
            error: (e, _) {
              final f = ApiFallo.desde(e);
              if (esSinRed(f)) {
                return SinConexionExpediente('el historial',
                    alReintentar: () =>
                        ref.invalidate(versionesProvider(pacienteId)));
              }
              final msg = f.statusCode == 403
                  ? 'Solo el doctor puede ver el historial.'
                  : mensajeLectura(f, 'el historial');
              return EstadoVista.error(
                  mensaje: msg,
                  alAccion: f.statusCode == 403
                      ? null
                      : () => ref.invalidate(versionesProvider(pacienteId)));
            },
            data: (lista) => lista.isEmpty
                ? const EstadoVista.vacio(
                    mensaje: 'Aún no hay versiones anteriores.')
                : ListView(padding: const EdgeInsets.all(16), children: [
                    for (final v in lista)
                      ListTile(
                        minVerticalPadding: 12,
                        title: Text('Versión ${v.version}'),
                        subtitle: Text(
                            '${v.creadoEn == null ? '' : fechaCorta(zona.local(v.creadoEn!))}${v.autor == null ? '' : ' · ${v.autor}'}'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.push(
                            '/pacientes/$pacienteId/historia/versiones/${v.version}'),
                      ),
                  ]),
          ),
    );
  }
}

class VersionHistoriaPage extends ConsumerWidget {
  const VersionHistoriaPage(
      {super.key, required this.pacienteId, required this.version});
  final String pacienteId;
  final int version;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final k = (pacienteId: pacienteId, version: version);
    return Scaffold(
      appBar: AppBar(title: Text('Versión $version')),
      body: vistaAsync<HistoriaClinica>(
        ref.watch(versionHistoriaProvider(k)),
        queVer: 'esta versión',
        reintentar: () => ref.invalidate(versionHistoriaProvider(k)),
        datos: (h) => ListView(padding: const EdgeInsets.all(16), children: [
          const AvisoExpediente('Versión anterior (solo lectura).'),
          HistoriaLectura(historia: h),
        ]),
      ),
    );
  }
}
