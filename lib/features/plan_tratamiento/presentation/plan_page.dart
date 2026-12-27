import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_error.dart';
import '../../../core/platform/pantalla_segura.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/estado_vista.dart';
import '../../agenda/data/agenda_providers.dart';
import '../../agenda/domain/formato.dart';
import '../../agenda/presentation/widgets_agenda.dart';
import '../../auth/auth_providers.dart';
import '../../historia_clinica/presentation/notas_tab.dart' show fechaNota;
import '../../pacientes/data/expediente_providers.dart';
import '../../pacientes/domain/errores_expediente.dart';
import '../../pacientes/domain/idempotencia.dart';
import '../../pacientes/presentation/widgets_expediente.dart';
import '../../pagos/data/cuenta_providers.dart';
import '../../pagos/domain/estado_cuenta.dart';
import '../data/plan_providers.dart';
import '../domain/errores_plan.dart';
import '../domain/plan.dart';
import '../domain/reglas_plan.dart';
import 'plan_tab.dart' show EtiquetaEstadoPlan;

/// Detalle de un plan: líneas con su estado, totales y «Marcar como realizada».
/// El plan sale de la lista ya cargada en memoria (sin otra petición). Solo en línea.
class PlanPage extends ConsumerStatefulWidget {
  const PlanPage({super.key, required this.pacienteId, required this.planId});
  final String pacienteId;
  final String planId;

  @override
  ConsumerState<PlanPage> createState() => _PlanPageState();
}

class _PlanPageState extends ConsumerState<PlanPage> {
  /// Un `opId` por línea: un reintento sin respuesta reenvía el mismo y no duplica el cargo.
  final Map<String, IdempotenciaOp> _ops = {};
  String? _enviando; // id de la línea en curso
  String? _error;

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

  void _refrescar() {
    ref.invalidate(planesProvider(widget.pacienteId));
    // El cargo nuevo cambia el saldo del estado de cuenta y el resumen del perfil.
    ref.invalidate(estadoCuentaProvider(widget.pacienteId));
    ref.invalidate(perfilProvider(widget.pacienteId));
  }

  Future<void> _realizar(PlanTratamiento plan, LineaPlan linea) async {
    if (_enviando != null) return;
    final datos = await showDialog<DatosRealizar>(
        context: context,
        builder: (_) => _DialogoRealizar(plan: plan, linea: linea));
    if (datos == null || !mounted) return;
    final op = _ops.putIfAbsent(linea.id, IdempotenciaOp.new);
    final cuerpo = {
      'p': plan.id,
      'v': plan.version,
      'l': linea.id,
      'f': datos.fecha,
      'd': datos.realizadaPorId,
    };
    setState(() {
      _enviando = linea.id;
      _error = null;
    });
    try {
      await ref.read(planApiProvider).realizarLinea(plan.id, linea.id,
          opId: op.para(cuerpo),
          versionEsperada: plan.version,
          realizadaEn: datos.fecha,
          realizadaPorId: datos.realizadaPorId);
      _ops.remove(linea.id);
      _refrescar();
      if (!mounted) return;
      setState(() => _enviando = null);
      avisar(context,
          'Tratamiento marcado como realizado. Se generó un cargo de ${quetzales(linea.montoCobrar)}.');
    } catch (e) {
      final f = ApiFallo.desde(e);
      // Un 429 no llegó a procesarse: el reintento conserva el mismo opId.
      if (f.statusCode != null &&
          f.statusCode! < 500 &&
          f.tipo != FalloTipo.demasiadosIntentos) {
        op.rechazada();
      }
      if (planDesactualizado(f)) _refrescar();
      if (!mounted) return;
      setState(() {
        _enviando = null;
        _error = mensajeRealizar(f);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final planes = ref.watch(planesProvider(widget.pacienteId));
    void reintentar() => ref.invalidate(planesProvider(widget.pacienteId));
    return Scaffold(
      appBar: AppBar(title: const Text('Plan de tratamiento')),
      body: planes.when(
        skipLoadingOnRefresh: true,
        loading: () => const EstadoVista.cargando(),
        error: (e, _) {
          final f = ApiFallo.desde(e);
          return esSinRed(f)
              ? SinConexionExpediente('el plan', alReintentar: reintentar)
              : EstadoVista.error(
                  mensaje: mensajeLecturaPlan(f), alAccion: reintentar);
        },
        data: (lista) {
          final plan = lista.where((p) => p.id == widget.planId).firstOrNull;
          if (plan == null) {
            return const EstadoVista.vacio(
                mensaje:
                    'No encontramos este plan. Puede que ya no esté disponible.');
          }
          return _Detalle(
            plan: plan,
            error: _error,
            enviando: _enviando,
            alRealizar: (l) => _realizar(plan, l),
          );
        },
      ),
    );
  }
}

class _Detalle extends ConsumerWidget {
  const _Detalle(
      {required this.plan,
      required this.error,
      required this.enviando,
      required this.alRealizar});
  final PlanTratamiento plan;
  final String? error;
  final String? enviando;
  final void Function(LineaPlan) alRealizar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dc;
    final zona = ref.watch(zonaClinicaProvider);
    final vence = plan.venceEn;
    return ListView(padding: const EdgeInsets.all(16), children: [
      if (error != null) AvisoExpediente(error!, tipo: TipoAviso.error),
      Row(children: [
        Expanded(
            child: Semantics(
                header: true,
                child: Text('Dr. ${plan.doctorNombre}',
                    style: Theme.of(context).textTheme.titleLarge))),
        EtiquetaEstadoPlan(plan.estado),
      ]),
      if (vence != null && planAbierto(plan))
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('Vence ${fechaCorta(zona.local(vence))}',
              style: TextStyle(color: c.textMuted)),
        ),
      const SizedBox(height: 12),
      if (plan.estado == EstadoPlan.propuesto)
        const AvisoExpediente(
            'Este plan aún no está aceptado. Acéptalo en la web para poder marcar tratamientos como realizados.'),
      if (plan.estado == EstadoPlan.vencido)
        const AvisoExpediente(
            'Este plan venció. Pide al doctor o a la encargada que lo reactive en la web.',
            tipo: TipoAviso.advertencia),
      if (plan.estado == EstadoPlan.rechazado)
        const AvisoExpediente('El paciente rechazó este plan.'),
      const TituloSeccion('Tratamientos'),
      if (plan.lineas.isEmpty)
        Text('Este plan no tiene tratamientos.',
            style: TextStyle(color: c.textMuted)),
      for (final l in plan.lineas)
        _TarjetaLinea(
          plan: plan,
          linea: l,
          enviando: enviando == l.id,
          bloqueado: enviando != null,
          alRealizar: () => alRealizar(l),
        ),
      const SizedBox(height: 4),
      _Totales(plan.totales),
      const SizedBox(height: 8),
      Text(
          'Crear o editar el plan, cambiar precios y descargar el PDF se hace en la versión web.',
          style: TextStyle(color: c.textMuted)),
    ]);
  }
}

class _TarjetaLinea extends StatelessWidget {
  const _TarjetaLinea(
      {required this.plan,
      required this.linea,
      required this.enviando,
      required this.bloqueado,
      required this.alRealizar});
  final PlanTratamiento plan;
  final LineaPlan linea;
  final bool enviando;
  final bool bloqueado;
  final VoidCallback alRealizar;

  String get _estado => switch (linea.estado) {
        EstadoLinea.pendiente => 'Pendiente',
        EstadoLinea.realizada => linea.realizadaEn == null
            ? 'Realizada'
            : 'Realizada el ${fechaNota(linea.realizadaEn!)}',
        EstadoLinea.quitada => 'Quitada del plan',
        EstadoLinea.desconocido => 'Estado desconocido',
      };

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final quitada = linea.estado == EstadoLinea.quitada;
    final muted = TextStyle(color: c.textMuted);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: c.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: c.divider)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(linea.nombre,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  decoration: quitada ? TextDecoration.lineThrough : null)),
          if (linea.piezas.isNotEmpty)
            Text('Piezas: ${linea.piezas.join(', ')}', style: muted),
          if (linea.fechaProgramada != null &&
              linea.estado == EstadoLinea.pendiente)
            Text('Programada: ${fechaNota(linea.fechaProgramada!)}',
                style: muted),
          const SizedBox(height: 4),
          Text('A cobrar ${quetzales(linea.montoCobrar)}',
              style: const TextStyle(fontWeight: FontWeight.w600)),
          if (linea.descuento > 0)
            Text(
                'Precio ${quetzales(linea.precio)} · Descuento ${quetzales(linea.descuento)}',
                style: muted),
          const SizedBox(height: 4),
          Text(_estado),
          if (puedeRealizarLinea(plan, linea)) ...[
            const SizedBox(height: 8),
            BotonOutline(enviando ? 'Guardando…' : 'Marcar como realizada',
                alPulsar: bloqueado ? null : alRealizar),
          ],
        ]),
      ),
    );
  }
}

class _Totales extends StatelessWidget {
  const _Totales(this.t);
  final TotalesPlan t;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    Widget fila(String e, String v, {bool fuerte = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Expanded(child: Text(e)),
            Text(v,
                style: TextStyle(
                    fontWeight: fuerte ? FontWeight.w600 : FontWeight.normal,
                    fontFeatures: const [FontFeature.tabularFigures()])),
          ]),
        );
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        decoration: BoxDecoration(
            color: c.surface,
            border: Border.all(color: c.divider),
            borderRadius: BorderRadius.circular(12)),
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            initiallyExpanded: true,
            title:
                Text('Totales', style: Theme.of(context).textTheme.titleMedium),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            children: [
              fila('Total', quetzales(t.total)),
              fila('Descuento', quetzales(t.descuento)),
              fila('Realizado', quetzales(t.realizado)),
              fila('Pendiente por realizar', quetzales(t.pendientePorRealizar)),
              fila('Pagado', quetzales(t.pagado)),
              fila('Saldo', etiquetaSaldo(t.saldo, quetzales), fuerte: true),
            ],
          ),
        ),
      ),
    );
  }
}

class DatosRealizar {
  const DatosRealizar(this.fecha, this.realizadaPorId);

  /// `YYYY-MM-DD` en la zona de la clínica.
  final String fecha;

  /// Solo si es distinto del doctor tratante.
  final String? realizadaPorId;
}

String _iso(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class _DialogoRealizar extends ConsumerStatefulWidget {
  const _DialogoRealizar({required this.plan, required this.linea});
  final PlanTratamiento plan;
  final LineaPlan linea;

  @override
  ConsumerState<_DialogoRealizar> createState() => _DialogoRealizarState();
}

class _DialogoRealizarState extends ConsumerState<_DialogoRealizar> {
  late final DateTime _hoy = () {
    final l = ref.read(zonaClinicaProvider).local(ref.read(relojProvider)());
    return DateTime(l.year, l.month, l.day);
  }();
  late DateTime _fecha = _hoy;
  late String _doctorId = widget.plan.doctorId;

  Future<void> _elegirFecha() async {
    final creado = widget.plan.creadoEn == null
        ? null
        : ref.read(zonaClinicaProvider).local(widget.plan.creadoEn!);
    final desde = creado == null
        ? DateTime(_hoy.year - 1, _hoy.month, _hoy.day)
        : DateTime(creado.year, creado.month, creado.day);
    final f = await showDatePicker(
        context: context,
        initialDate: _fecha,
        firstDate: desde.isAfter(_hoy) ? _hoy : desde,
        lastDate: _hoy,
        locale: const Locale('es', 'GT'));
    if (f != null) setState(() => _fecha = f);
  }

  @override
  Widget build(BuildContext context) {
    // Los doctores salen de `/planes/opciones` (como en la web), no del caché de la agenda. Mientras
    // carga o si falla solo se ofrece el doctor del plan: marcar la línea no depende de la lista.
    final doctores =
        ref.watch(opcionesPlanProvider).valueOrNull?.doctores ?? const [];
    final opciones = <String, String>{
      widget.plan.doctorId: widget.plan.doctorNombre,
      for (final d in doctores) d.id: d.nombre,
    };
    return AlertDialog(
      title: const Text('Marcar como realizada'),
      content: SingleChildScrollView(
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.linea.nombre,
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              Text('Fecha de realización: ${fechaCorta(_fecha)}'),
              const SizedBox(height: 4),
              Align(
                  alignment: Alignment.centerLeft,
                  child: BotonOutline('Cambiar fecha', alPulsar: _elegirFecha)),
              if (opciones.length > 1) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: _doctorId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Realizada por'),
                  items: [
                    for (final e in opciones.entries)
                      DropdownMenuItem(
                          value: e.key, child: Text('Dr. ${e.value}')),
                  ],
                  onChanged: (v) => setState(() => _doctorId = v ?? _doctorId),
                ),
              ],
              const SizedBox(height: 12),
              Text(
                  'Se generará un cargo de ${quetzales(widget.linea.montoCobrar)}.'),
            ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar')),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(96, 48)),
          onPressed: () => Navigator.pop(
              context,
              DatosRealizar(_iso(_fecha),
                  _doctorId == widget.plan.doctorId ? null : _doctorId)),
          child: const Text('Marcar como realizada'),
        ),
      ],
    );
  }
}
