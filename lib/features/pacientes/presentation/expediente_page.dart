import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/platform/pantalla_segura.dart';
import '../../../core/theme/app_colors.dart';
import '../../agenda/data/agenda_datos.dart';
import '../../agenda/domain/cobros.dart';
import '../../agenda/domain/formato.dart';
import '../../auth/auth_providers.dart';
import '../../historia_clinica/presentation/historia_tab.dart';
import '../../historia_clinica/presentation/notas_tab.dart';
import '../data/expediente_providers.dart';
import '../domain/perfil.dart';
import 'citas_tab.dart';
import 'datos_tab.dart';
import 'foto_paciente.dart';
import 'widgets_expediente.dart';

/// Pestañas del expediente, en orden. La ruta `/pacientes/:id/<clave>` abre la pestaña indicada.
const pestanasExpediente = [
  'datos',
  'historia',
  'notas',
  'citas',
  'plan',
  'cuenta'
];

/// Expediente del paciente: cabecera + pestañas Datos, Historia, Notas, Citas, Plan y Cuenta.
/// Plan y Cuenta son «Próximamente» (otro bloque). Las pantallas clínicas son solo en línea.
class ExpedientePage extends ConsumerStatefulWidget {
  const ExpedientePage({super.key, required this.pacienteId, this.pestana});
  final String pacienteId;
  final String? pestana;

  @override
  ConsumerState<ExpedientePage> createState() => _ExpedientePageState();
}

class _ExpedientePageState extends ConsumerState<ExpedientePage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;

  @override
  void initState() {
    super.initState();
    PantallaSegura.activar(); // alertas médicas y DPI en la cabecera
    final i = pestanasExpediente.indexOf(widget.pestana ?? 'datos');
    _tabs = TabController(
        length: pestanasExpediente.length,
        vsync: this,
        initialIndex: i < 0 ? 0 : i);
  }

  @override
  void dispose() {
    PantallaSegura.desactivar();
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.pacienteId;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Expediente'),
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: const [
            Tab(text: 'Datos'),
            Tab(text: 'Historia'),
            Tab(text: 'Notas'),
            Tab(text: 'Citas'),
            Tab(text: 'Plan'),
            Tab(text: 'Cuenta'),
          ],
        ),
      ),
      body: NestedScrollView(
        headerSliverBuilder: (_, __) =>
            [SliverToBoxAdapter(child: CabeceraExpediente(pacienteId: id))],
        body: TabBarView(
          controller: _tabs,
          children: [
            DatosTab(pacienteId: id),
            HistoriaTab(pacienteId: id),
            NotasTab(pacienteId: id),
            CitasTab(pacienteId: id),
            const _Proximamente('Plan de tratamiento'),
            const _Proximamente('Estado de cuenta'),
          ],
        ),
      ),
    );
  }
}

class _Proximamente extends StatelessWidget {
  const _Proximamente(this.titulo);
  final String titulo;
  @override
  Widget build(BuildContext context) => Center(
      child: Text('$titulo: próximamente.',
          style: TextStyle(color: context.dc.textMuted, fontSize: 16)));
}

/// Nombre, edad, celular, saldo de agenda y franja de alertas médicas.
/// Los datos básicos salen del caché de la agenda (sirven sin red); el resto, del perfil en línea.
class CabeceraExpediente extends ConsumerWidget {
  const CabeceraExpediente({super.key, required this.pacienteId});
  final String pacienteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dc;
    final d = ref.watch(datosAgendaProvider);
    final local = d.paciente(pacienteId);
    final perfil = ref.watch(perfilProvider(pacienteId)).valueOrNull;
    final nombre =
        perfil?.nombreCompleto ?? local?.nombreCompleto ?? 'Paciente';
    final telefono = perfil?.telefono ?? local?.telefono;
    final hoy = d.zona.local(ref.watch(relojProvider)());
    final edad = perfil?.edad ??
        edadDe(perfil?.fechaNacimiento ?? local?.fechaNacimiento, hoy);
    final cargos = d.cargosDePaciente(pacienteId);
    final alertas = perfil?.alertas ?? const <String>[];
    final linea = [
      if (edad != null) '$edad años',
      if (telefono != null && telefono.isNotEmpty) telefonoCompleto(telefono),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          FotoPaciente(archivoId: perfil?.fotoArchivoId, nombre: nombre),
          const SizedBox(width: 12),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Semantics(
                  header: true,
                  child: Text(nombre,
                      style: Theme.of(context).textTheme.titleLarge)),
              if (linea.isNotEmpty)
                Text(linea, style: TextStyle(color: c.textMuted)),
              if (cargos.isNotEmpty)
                Text(
                    'Cobros de agenda: ${textoSaldo(saldoPaciente(cargos, d.pagos()), quetzales)}',
                    style: TextStyle(color: c.textMuted)),
            ]),
          ),
        ]),
        if (alertas.isNotEmpty) ...[
          const SizedBox(height: 8),
          Semantics(
            container: true,
            label: 'Alertas médicas',
            child: AvisoExpediente(
                'Alertas médicas: ${alertas.map(etiquetaAlerta).join(' · ')}',
                tipo: TipoAviso.advertencia),
          ),
        ],
      ]),
    );
  }
}
