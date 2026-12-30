import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:table_calendar/table_calendar.dart';

import '../../../core/theme/app_colors.dart';
import '../../auth/auth_controller.dart';
import '../../auth/auth_providers.dart';
import '../../auth/presentation/widgets/auth_widgets.dart';
import '../data/agenda_datos.dart';
import '../data/agenda_providers.dart';
import '../data/sync_service.dart';
import '../domain/errores.dart' show textoError;
import '../domain/espacios.dart';
import '../domain/formato.dart';
import '../domain/lista_dia.dart';
import '../domain/modelos.dart';
import '../../portal_admin/data/portal_admin_providers.dart';
import 'celda_dia.dart';
import 'widgets_agenda.dart';

const _claveVista = 'agenda_vista';

/// Pantalla inicial: calendario (Mes / 2 semanas / Semana) y lista del día (AG-01…09).
/// Una sola lista que se desplaza (UA-1). Todo se calcula con los datos locales.
class AgendaPage extends ConsumerStatefulWidget {
  const AgendaPage({super.key});

  @override
  ConsumerState<AgendaPage> createState() => _AgendaPageState();
}

class _AgendaPageState extends ConsumerState<AgendaPage>
    with WidgetsBindingObserver {
  CalendarFormat _formato = CalendarFormat.week; // por defecto Semana (UA-1)
  /// Día enfocado del calendario. Sale del reloj inyectado (`relojProvider`) y de la zona de la
  /// clínica, nunca de `DateTime.now()` (las pruebas y "hoy" deben ser deterministas).
  late DateTime _enfocado;
  DateTime? _seleccionado;
  String? _doctor; // null = Todos
  bool _doctorInicializado = false;
  Timer? _tic;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _enfocado = _hoyLocal();
    _cargarVista();
    // Sincroniza al abrir y refresca la hora de referencia cada minuto.
    Future.microtask(
        () => unawaited(ref.read(syncServiceProvider).sincronizar()));
    // Insignia del portal (solo con red, solo en memoria): un fallo no se muestra aquí.
    Future.microtask(() {
      if (mounted) unawaited(ref.read(bandejaPortalProvider.notifier).cargar());
    });
    _tic = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  /// Al volver a primer plano se refresca la insignia del portal (una sola petición, solo en memoria).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      unawaited(ref.read(bandejaPortalProvider.notifier).cargar());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tic?.cancel();
    super.dispose();
  }

  Future<void> _cargarVista() async {
    try {
      final v = await ref.read(almacenSeguroProvider).read(_claveVista);
      final f = CalendarFormat.values.where((x) => x.name == v).firstOrNull;
      if (f != null && mounted) setState(() => _formato = f);
    } catch (_) {}
  }

  Future<void> _guardarVista(CalendarFormat f) async {
    try {
      await ref.read(almacenSeguroProvider).write(_claveVista, f.name);
    } catch (_) {}
  }

  DateTime _hoyLocal() => ref
      .read(datosAgendaProvider)
      .zona
      .fechaLocal(ref.read(relojProvider)().toUtc());

  DateTime _soloFecha(DateTime d) => DateTime.utc(d.year, d.month, d.day);

  @override
  Widget build(BuildContext context) {
    final datos = ref.watch(datosAgendaProvider);
    final rol = ref.watch(rolActualProvider) ?? Rol.asistente;
    final usuario = ref.watch(authControllerProvider.select((s) => s.usuario));
    final sinConexion =
        ref.watch(authControllerProvider.select((s) => s.sinConexion));
    final pend = ref.watch(pendientesProvider);
    final ahora = ref.watch(relojProvider)().toUtc();
    final zona = datos.zona;
    final hoy = zona.fechaLocal(ahora);
    final sel = _seleccionado ?? hoy;
    // El DOCTOR entra filtrado en su propia agenda (AG-06).
    if (!_doctorInicializado) {
      _doctorInicializado = true;
      if (rol == Rol.doctor && usuario != null) _doctor = usuario.id;
    }
    final vacia = datos.clinica.j.isEmpty && datos.horarioClinica.isEmpty;
    final dia = construirDia(datos, sel, doctorId: _doctor, ahora: ahora);
    final alertas = ref.watch(alertasProvider);
    final portalPendientes =
        ref.watch(bandejaPortalProvider.select((b) => b.pendientes));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Agenda'),
        actions: [
          IconButton(
            tooltip: 'Inicio',
            icon: const Icon(Icons.home_outlined),
            onPressed: () => context.go('/inicio'),
          ),
          IconButton(
            tooltip:
                'Alertas, ${alertas.isEmpty ? 'ninguna sin atender' : '${alertas.length} sin atender'}',
            icon: Badge(
              isLabelVisible: alertas.isNotEmpty,
              label: Text(alertas.length > 9 ? '9+' : '${alertas.length}'),
              child: const Icon(Icons.notifications_none),
            ),
            onPressed: () => context.push('/agenda/alertas'),
          ),
          IconButton(
            tooltip:
                'Portal de pacientes, ${portalPendientes == 0 ? 'nada pendiente' : '$portalPendientes pendientes'}',
            icon: Badge(
              isLabelVisible: portalPendientes > 0,
              label: Text(portalPendientes > 9 ? '9+' : '$portalPendientes'),
              child: const Icon(Icons.public),
            ),
            onPressed: () => context.push('/agenda/portal'),
          ),
          IconButton(
            tooltip: 'Mi cuenta',
            icon: const Icon(Icons.account_circle),
            onPressed: () => context.push('/cuenta'),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push(
            '/agenda/citas/nueva?${_doctor != null ? 'doctor=$_doctor&' : ''}fecha=${fechaIso(sel)}'),
        icon: const Icon(Icons.add),
        label: const Text('Nueva cita'),
      ),
      body: SafeArea(
        child: vacia
            ? Column(children: [
                Padding(
                    padding: const EdgeInsets.all(16),
                    child: _BarraEnvio(
                        sinConexion: sinConexion,
                        pendientes: pend.operaciones)),
                Expanded(child: _PrimeraDescarga(sinConexion: sinConexion)),
              ])
            : CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      // 12 + 4: el calendario usa 12 a cada lado (casilla de 48 dp en 360 dp de ancho,
                      // área táctil mínima); el resto del encabezado conserva sus 16.
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 4),
                              child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    _BuscadorFalso(
                                        onTap: () =>
                                            context.push('/agenda/buscar')),
                                    const SizedBox(height: 8),
                                    _BarraEnvio(
                                        sinConexion: sinConexion,
                                        pendientes: pend.operaciones),
                                    _AvisoDispositivos(),
                                    _selector(),
                                    _encabezado(
                                        zona.fechaLocal(_enfocado) == _enfocado
                                            ? _enfocado
                                            : _soloFecha(_enfocado),
                                        hoy),
                                    _chipDoctor(datos, usuario?.id, rol),
                                  ]),
                            ),
                            _calendario(datos, hoy, sel, ahora),
                          ]),
                    ),
                  ),
                  SliverToBoxAdapter(child: _encabezadoDia(sel, hoy, dia, rol)),
                  ..._lista(datos, dia, sel, rol, ahora),
                  const SliverToBoxAdapter(child: SizedBox(height: 88)),
                ],
              ),
      ),
    );
  }

  Widget _selector() => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: SegmentedButton<CalendarFormat>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: CalendarFormat.month, label: Text('Mes')),
            ButtonSegment(
                value: CalendarFormat.twoWeeks, label: Text('2 semanas')),
            ButtonSegment(value: CalendarFormat.week, label: Text('Semana')),
          ],
          selected: {_formato},
          onSelectionChanged: (s) {
            setState(() => _formato = s.first);
            _guardarVista(s.first);
            final nombre = {
              CalendarFormat.month: 'Mes',
              CalendarFormat.twoWeeks: '2 semanas',
              CalendarFormat.week: 'Semana'
            }[s.first];
            SemanticsService.announce(
                'Vista: $nombre', Directionality.of(context));
          },
        ),
      );

  Widget _encabezado(DateTime enfocado, DateTime hoy) {
    final inicioSemana =
        enfocado.subtract(Duration(days: enfocado.weekday - 1));
    final titulo = _formato == CalendarFormat.month
        ? mesAnio(enfocado)
        : rangoSemana(
            inicioSemana,
            inicioSemana
                .add(Duration(days: _formato == CalendarFormat.week ? 6 : 13)));
    final paso = _formato == CalendarFormat.month
        ? 30
        : (_formato == CalendarFormat.week ? 7 : 14);
    return Row(children: [
      IconButton(
        tooltip: 'Periodo anterior',
        icon: const Icon(Icons.chevron_left),
        onPressed: () => setState(() => _enfocado = _mover(-paso)),
      ),
      Expanded(
          child: Semantics(
              header: true,
              child: Text(titulo,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium))),
      IconButton(
        tooltip: 'Periodo siguiente',
        icon: const Icon(Icons.chevron_right),
        onPressed: () => setState(() => _enfocado = _mover(paso)),
      ),
      TextButton(
        onPressed: () => setState(() {
          _enfocado = hoy;
          _seleccionado = hoy;
        }),
        child: const Text('Hoy'),
      ),
      IconButton(
          tooltip: 'Cómo leer el calendario',
          icon: const Icon(Icons.help_outline),
          onPressed: _leyenda),
    ]);
  }

  DateTime _mover(int dias) {
    if (_formato == CalendarFormat.month) {
      return DateTime(_enfocado.year, _enfocado.month + (dias > 0 ? 1 : -1), 1);
    }
    return _enfocado.add(Duration(days: dias));
  }

  void _leyenda() {
    hojaInferior<void>(context,
        titulo: 'Cómo leer el calendario',
        cuerpo: (c) =>
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('El número es la cantidad de citas del día.'),
              const SizedBox(height: 8),
              const Text('○ Quedan espacios libres.'),
              const Text('● No quedan espacios libres.'),
              const Text('⊘ Cerrado o bloqueado.'),
              const SizedBox(height: 16),
              FilledButton(
                  style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48)),
                  onPressed: () => Navigator.pop(c),
                  child: const Text('Entendido')),
            ]));
  }

  Widget _chipDoctor(DatosAgenda datos, String? miId, Rol rol) {
    final nombre = _doctor == null
        ? 'Todos'
        : (_doctor == miId ? 'Mi agenda' : datos.nombreDoctor(_doctor!));
    return Align(
      alignment: Alignment.centerLeft,
      child: ActionChip(
        avatar: const Icon(Icons.arrow_drop_down),
        label: Text('Doctor: $nombre'),
        onPressed: () async {
          final r = await hojaInferior<String>(context,
              titulo: 'Ver agenda de',
              cuerpo: (c) => RadioGroupLista(
                    valor: _doctor ?? '__todos',
                    opciones: [
                      if (rol == Rol.doctor && miId != null)
                        ('Mi agenda', miId),
                      ('Todos los doctores', '__todos'),
                      for (final d in datos.doctores)
                        if (d.id != miId || rol != Rol.doctor) (d.nombre, d.id),
                    ],
                  ));
          if (r != null) setState(() => _doctor = r == '__todos' ? null : r);
        },
      ),
    );
  }

  Widget _calendario(
      DatosAgenda datos, DateTime hoy, DateTime sel, DateTime ahora) {
    final z = datos.zona;
    final base = DateTime.utc(_enfocado.year, _enfocado.month, _enfocado.day);
    final desde = z.inicioDelDiaUtc(base.subtract(const Duration(days: 45)));
    final hasta = z.inicioDelDiaUtc(base.add(const Duration(days: 46)));
    final citas = datos.citasEntre(desde, hasta);
    final memo = <DateTime, DiaVista>{};
    DiaVista resumen(DateTime d) {
      final f = DateTime.utc(d.year, d.month, d.day);
      return memo.putIfAbsent(f, () {
        final i = z.inicioDelDiaUtc(f),
            j = z.inicioDelDiaUtc(f.add(const Duration(days: 1)));
        return construirDia(datos, f,
            doctorId: _doctor,
            ahora: ahora,
            citasDelDia: [
              for (final c in citas)
                if (!c.inicio.isBefore(i) && c.inicio.isBefore(j)) c
            ]);
      });
    }

    final escala = MediaQuery.textScalerOf(context).scale(1);
    // table_calendar 3.1.3 fija la etiqueta de cada celda ("jueves, 10 de diciembre de 2026") y
    // excluye lo que haya dentro; por eso la ocupación se anuncia en este resumen semántico.
    final lunes = DateTime.utc(_enfocado.year, _enfocado.month, _enfocado.day)
        .subtract(Duration(days: _enfocado.weekday - 1));
    final resumenSemana = [
      for (var i = 0; i < 7; i++)
        etiquetaDia(lunes.add(Duration(days: i)), hoy,
            resumen(lunes.add(Duration(days: i)))),
    ].join('; ');
    final cal = TableCalendar<void>(
      locale: 'es_GT',
      firstDay: DateTime.utc(2020),
      lastDay: DateTime.utc(2035),
      focusedDay: _enfocado,
      calendarFormat: _formato,
      startingDayOfWeek: StartingDayOfWeek.monday,
      headerVisible: false,
      availableGestures: AvailableGestures.horizontalSwipe,
      rowHeight: (_formato == CalendarFormat.month ? 52.0 : 56.0) *
          (escala > 1 ? escala.clamp(1, 1.8) : 1),
      daysOfWeekHeight: 28,
      selectedDayPredicate: (d) =>
          d.year == sel.year && d.month == sel.month && d.day == sel.day,
      onDaySelected: (s, f) => setState(() {
        _seleccionado = DateTime.utc(s.year, s.month, s.day);
        _enfocado = f;
      }),
      onPageChanged: (f) => _enfocado = f,
      onFormatChanged: (_) {},
      calendarBuilders: CalendarBuilders(
        dowBuilder: (c, d) => Center(
            child: Text('LMXJVSD'[d.weekday - 1],
                style: TextStyle(color: context.dc.textMuted))),
        defaultBuilder: (c, d, f) => _celda(d, hoy, sel, resumen(d), false),
        todayBuilder: (c, d, f) => _celda(d, hoy, sel, resumen(d), false),
        selectedBuilder: (c, d, f) => _celda(d, hoy, sel, resumen(d), false),
        outsideBuilder: (c, d, f) => _celda(d, hoy, sel, resumen(d), true),
      ),
    );
    return Column(children: [
      Semantics(
          container: true,
          label: 'Ocupación de los días de la semana: $resumenSemana',
          child: const SizedBox(width: double.infinity, height: 1)),
      cal,
    ]);
  }

  /// Celda: número del día + citas + símbolo (○ libre, ● lleno, ⊘ cerrado), sin depender del color (UA-2).
  static (IconData, String) _simbolo(DiaVista v) => switch (v.estado) {
        EstadoDia.cerrado => (Icons.block, 'cerrado'),
        EstadoDia.bloqueado => (
            Icons.block,
            'bloqueado${v.motivoCierre != null ? ', ${v.motivoCierre}' : ''}'
          ),
        _ => v.hayLibres
            ? (Icons.circle_outlined, 'quedan espacios libres')
            : (Icons.circle, 'lleno'),
      };

  /// "jueves 10 de diciembre, hoy, 1 cita, quedan espacios libres" (spec §3.2).
  static String etiquetaDia(DateTime d, DateTime hoy, DiaVista v) {
    final esHoy =
        d.year == hoy.year && d.month == hoy.month && d.day == hoy.day;
    final n = v.citasActivas;
    return '${fechaLarga(d)}${esHoy ? ', hoy' : ''}, ${n == 0 ? 'sin citas' : n == 1 ? '1 cita' : '$n citas'}, ${_simbolo(v).$2}';
  }

  Widget _celda(
      DateTime d, DateTime hoy, DateTime sel, DiaVista v, bool fuera) {
    return CeldaDia(
      dia: d.day,
      etiqueta: etiquetaDia(d, hoy, v),
      icono: _simbolo(v).$1,
      citas: v.citasActivas,
      esHoy: d.year == hoy.year && d.month == hoy.month && d.day == hoy.day,
      seleccionado:
          d.year == sel.year && d.month == sel.month && d.day == sel.day,
      fuera: fuera,
    );
  }

  Widget _encabezadoDia(DateTime sel, DateTime hoy, DiaVista dia, Rol rol) {
    final esHoy = sel == hoy;
    final resumen = dia.estado == EstadoDia.cerrado
        ? 'Clínica cerrada'
        : dia.estado == EstadoDia.bloqueado
            ? 'Bloqueado${dia.motivoCierre != null ? ' · ${dia.motivoCierre}' : ''}'
            : '${dia.citasActivas == 0 ? 'Sin citas' : dia.citasActivas == 1 ? '1 cita' : '${dia.citasActivas} citas'}'
                '${dia.hayLibres ? ' · con espacios libres' : ''}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
      child: Row(children: [
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(
                header: true,
                child: Text(fechaLarga(sel) + (esHoy ? ' (hoy)' : ''),
                    style: Theme.of(context).textTheme.titleLarge)),
            Semantics(
                liveRegion: true,
                child: Text(resumen,
                    style: TextStyle(color: context.dc.textMuted))),
          ]),
        ),
        if (rol.esGestor)
          PopupMenuButton<String>(
            tooltip: 'Más opciones del día',
            onSelected: (_) =>
                context.push('/agenda/bloqueos/nuevo?fecha=${fechaIso(sel)}'),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'bloquear', child: Text('Bloquear horario'))
            ],
          ),
      ]),
    );
  }

  List<Widget> _lista(
      DatosAgenda datos, DiaVista dia, DateTime sel, Rol rol, DateTime ahora) {
    final z = datos.zona;
    if (dia.estado == EstadoDia.cerrado) {
      return [
        const SliverToBoxAdapter(
            child: Padding(
                padding: EdgeInsets.all(16),
                child: BannerMensaje('La clínica está cerrada este día.')))
      ];
    }
    if (dia.items.isEmpty) {
      return [
        const SliverToBoxAdapter(
            child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('No hay citas este día.')))
      ];
    }
    return [
      SliverList.separated(
        itemCount: dia.items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (c, i) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: switch (dia.items[i]) {
            ItemCita(:final cita) => _TarjetaCita(cita: cita, datos: datos),
            ItemLibre(:final tramo, :final doctorIds) => _TarjetaLibre(
                tramo: tramo,
                doctorIds: doctorIds,
                datos: datos,
                esGestor: rol.esGestor,
                alTocar: () => context.push(
                    '/agenda/citas/nueva?inicio=${tramo.inicio.toIso8601String()}${doctorIds.length == 1 ? '&doctor=${doctorIds.first}' : ''}'),
                alBloquear: () => context.push(
                    '/agenda/bloqueos/nuevo?inicio=${tramo.inicio.toIso8601String()}&fin=${tramo.fin.toIso8601String()}'),
              ),
            ItemBloqueo(:final bloqueo) => _TarjetaBloqueo(
                bloqueo: bloqueo,
                datos: datos,
                esGestor: rol.esGestor,
                alTocar: rol.esGestor
                    ? () => context.push('/agenda/bloqueos/${bloqueo.id}')
                    : null),
            ItemPausa(:final tramo) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  Icon(Icons.free_breakfast_outlined,
                      color: context.dc.textMuted, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                        'Pausa de ${rangoHoras(z.local(tramo.inicio), z.local(tramo.fin)).replaceFirst(' a ', ' a ')}',
                        style: TextStyle(color: context.dc.textMuted)),
                  ),
                ]),
              ),
          },
        ),
      ),
    ];
  }
}

String fechaIso(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class RadioGroupLista extends StatelessWidget {
  const RadioGroupLista(
      {super.key, required this.valor, required this.opciones});
  final String valor;
  final List<(String, String)> opciones;
  @override
  Widget build(BuildContext context) => Column(children: [
        for (final o in opciones)
          ListTile(
            minVerticalPadding: 12,
            leading: Icon(
                o.$2 == valor
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: context.dc.primary),
            title: Text(o.$1),
            selected: o.$2 == valor,
            onTap: () => Navigator.pop(context, o.$2),
          ),
      ]);
}

class _PrimeraDescarga extends StatelessWidget {
  const _PrimeraDescarga({required this.sinConexion});
  final bool sinConexion;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(
                sinConexion
                    ? Icons.cloud_off_outlined
                    : Icons.cloud_download_outlined,
                size: 48,
                color: context.dc.primary),
            const SizedBox(height: 16),
            Text(
                sinConexion
                    ? 'Necesitas internet para cargar la agenda por primera vez.'
                    : 'Preparando tu agenda',
                style: Theme.of(context).textTheme.titleMedium,
                textAlign: TextAlign.center),
            if (!sinConexion)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                    'Estamos descargando la agenda de tu clínica. Solo pasa la primera vez.',
                    textAlign: TextAlign.center),
              ),
          ]),
        ),
      );
}

class _BuscadorFalso extends StatelessWidget {
  const _BuscadorFalso({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Buscar paciente por nombre o teléfono',
        excludeSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
                color: context.dc.surface,
                border: Border.all(color: context.dc.border),
                borderRadius: BorderRadius.circular(12)),
            child: const Row(children: [
              Icon(Icons.search),
              SizedBox(width: 8),
              Text('Buscar paciente')
            ]),
          ),
        ),
      );
}

/// Aviso cuando la cuenta ya está en 10 teléfonos (422 `DEMASIADOS_DISPOSITIVOS`): texto claro para la persona.
class _AvisoDispositivos extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncServiceProvider);
    return StreamBuilder<EstadoEnvio>(
      stream: sync.estadoEnvio.stream,
      builder: (c, _) => sync.ultimoFallo?.codigo == 'DEMASIADOS_DISPOSITIVOS'
          ? Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: BannerMensaje(textoError('DEMASIADOS_DISPOSITIVOS'),
                  tipo: TipoBanner.error),
            )
          : const SizedBox.shrink(),
    );
  }
}

/// Barra de estado de envío (spec §1.3).
class _BarraEnvio extends ConsumerWidget {
  const _BarraEnvio({required this.sinConexion, required this.pendientes});
  final bool sinConexion;
  final int pendientes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncServiceProvider);
    final cambios = pendientes == 1 ? '1 cambio' : '$pendientes cambios';
    if (sinConexion) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: BannerMensaje(pendientes == 0
            ? 'Sin conexión. Trabajas con los datos guardados en este teléfono.'
            : 'Sin conexión. Hay ${pendientes == 1 ? '1 cambio guardado' : '$pendientes cambios guardados'} solo en este teléfono.'),
      );
    }
    if (pendientes == 0) return const SizedBox.shrink();
    return StreamBuilder<EstadoEnvio>(
      stream: sync.estadoEnvio.stream,
      builder: (c, snap) {
        final enviando = snap.data == EstadoEnvio.enviando;
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(children: [
            BannerMensaje(enviando
                ? 'Enviando $cambios…'
                : 'No se pudieron enviar $cambios. Lo intentaremos de nuevo.'),
            if (enviando) const LinearProgressIndicator(),
            if (!enviando)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                    onPressed: () =>
                        unawaited(sync.sincronizarForzado(forzar: true)),
                    child: const Text('Reintentar ahora')),
              ),
          ]),
        );
      },
    );
  }
}

class _TarjetaCita extends StatelessWidget {
  const _TarjetaCita({required this.cita, required this.datos});
  final Cita cita;
  final DatosAgenda datos;

  @override
  Widget build(BuildContext context) {
    final z = datos.zona;
    final p = datos.paciente(cita.pacienteId);
    final nombre = p?.nombreCompleto ?? 'Paciente';
    final doctor = datos.nombreDoctor(cita.doctorId);
    final sillon = datos.sillon(cita.sillonId)?.nombre;
    final cargos = datos.cargosDeCita(cita.id);
    final anticipo = cargos
        .where((c) =>
            (c.tipo == 'ANTICIPO' || c.tipo == 'RESERVA') &&
            c.estado == 'PENDIENTE' &&
            !c.aplicadoComoAbono)
        .firstOrNull;
    final tipoAnticipo = anticipo?.tipo == 'RESERVA' ? 'reserva' : 'anticipo';
    final cobro = [
      for (final c in datos.cargosDePaciente(cita.pacienteId))
        if (c.tipo == 'CANCELACION' && c.estado == 'PENDIENTE') c
    ].firstOrNull;
    final final_ = cita.esFinal;
    final ini = z.local(cita.inicio), fin = z.local(cita.fin);
    final (_, estadoTxt) = estadoVisual(cita.estado);
    final etiqueta =
        'Cita de ${rangoHoras(ini, fin)}, $nombre, con $doctor${sillon != null ? ', $sillon' : ''}, ${estadoTxt.toLowerCase()}'
        '${anticipo != null ? ', $tipoAnticipo pendiente de ${quetzales(anticipo.monto)}' : ''}${cita.pendiente ? ', pendiente de enviar' : ''}. Toca para ver el detalle.';
    return Semantics(
      label: etiqueta,
      button: true,
      excludeSemantics: true,
      child: Material(
        color: final_ ? context.dc.bg : context.dc.surface,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: context.dc.divider)),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => context.push('/agenda/citas/${cita.id}'),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 72,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(hora12(ini),
                          style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                              color: final_
                                  ? context.dc.textMuted
                                  : context.dc.text)),
                      Text(hora12(fin),
                          style: TextStyle(
                              fontSize: 12, color: context.dc.textMuted)),
                    ]),
              ),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(nombre,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                              color: final_
                                  ? context.dc.textMuted
                                  : context.dc.text)),
                      Text(
                          '$doctor${sillon != null ? ' · $sillon' : ''} · ${duracion(cita.duracionMin)}',
                          style: TextStyle(color: context.dc.textMuted)),
                      if (cita.motivo != null && cita.motivo!.isNotEmpty)
                        Text(cita.motivo!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: context.dc.textMuted)),
                      const SizedBox(height: 6),
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        ChipEstado(cita.estado),
                        ...marcasCita(cita).take(2),
                        if (p?.esNuevo == true && !final_)
                          const ChipAgenda('Paciente nuevo', Icons.fiber_new),
                        if (anticipo != null)
                          ChipAgenda(
                              '${anticipo.tipo == 'RESERVA' ? 'Reserva' : 'Anticipo'} pendiente ${quetzales(anticipo.monto)}',
                              Icons.payments_outlined,
                              alerta: true),
                        if (cobro != null)
                          ChipAgenda(
                              'Cobro pendiente ${quetzales(cobro.monto)}',
                              Icons.payments_outlined,
                              alerta: true),
                      ]),
                    ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _TarjetaLibre extends StatelessWidget {
  const _TarjetaLibre(
      {required this.tramo,
      required this.doctorIds,
      required this.datos,
      required this.esGestor,
      required this.alTocar,
      required this.alBloquear});
  final Intervalo tramo;
  final List<String> doctorIds;
  final DatosAgenda datos;
  final bool esGestor;
  final VoidCallback alTocar;
  final VoidCallback alBloquear;

  @override
  Widget build(BuildContext context) {
    final z = datos.zona;
    final ini = z.local(tramo.inicio), fin = z.local(tramo.fin);
    final nombres = [for (final id in doctorIds) datos.nombreDoctor(id)];
    final quienes = nombres.length <= 2
        ? nombres.join(' y ')
        : '${nombres.length} doctores';
    final dur = duracion(tramo.fin.difference(tramo.inicio).inMinutes);
    return Semantics(
      label:
          'Espacio libre de ${rangoHoras(ini, fin)}, $quienes. Toca para agendar una cita.',
      button: true,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: alTocar,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
              border: Border.all(color: context.dc.textMuted),
              borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            Icon(Icons.circle_outlined, size: 18, color: context.dc.textMuted),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${rangoHoras(ini, fin)} · Libre ($dur)'),
                    Text(doctorIds.length > 1 ? 'Libre: $quienes' : quienes,
                        style: TextStyle(
                            color: context.dc.textMuted, fontSize: 13)),
                  ]),
            ),
            if (esGestor)
              PopupMenuButton<String>(
                tooltip: 'Más opciones del espacio',
                onSelected: (_) => alBloquear(),
                itemBuilder: (_) => const [
                  PopupMenuItem(
                      value: 'b', child: Text('Bloquear este espacio'))
                ],
              ),
          ]),
        ),
      ),
    );
  }
}

class _TarjetaBloqueo extends StatelessWidget {
  const _TarjetaBloqueo(
      {required this.bloqueo,
      required this.datos,
      required this.esGestor,
      this.alTocar});
  final Bloqueo bloqueo;
  final DatosAgenda datos;
  final bool esGestor;
  final VoidCallback? alTocar;
  @override
  Widget build(BuildContext context) {
    final z = datos.zona;
    final alcance = bloqueo.doctorId == null
        ? 'Toda la clínica'
        : datos.nombreDoctor(bloqueo.doctorId!);
    final texto =
        'Bloqueado de ${rangoHoras(z.local(bloqueo.inicio), z.local(bloqueo.fin))} · ${bloqueo.etiqueta}';
    return Semantics(
      label: '$texto. $alcance.',
      excludeSemantics: true,
      button: alTocar != null,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: alTocar,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              color: context.dc.bg,
              border: Border.all(color: context.dc.divider),
              borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            Icon(Icons.lock_outline, color: context.dc.textMuted),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(texto),
                    Text(alcance,
                        style: TextStyle(color: context.dc.textMuted)),
                    if (bloqueo.conflicto)
                      const Padding(
                          padding: EdgeInsets.only(top: 4),
                          child: ChipAgenda(
                              'Conflicto de horario', Icons.event_busy,
                              alerta: true)),
                    if (bloqueo.pendiente)
                      const Padding(
                          padding: EdgeInsets.only(top: 4),
                          child: ChipAgenda('Pendiente de enviar',
                              Icons.cloud_upload_outlined,
                              primario: true)),
                  ]),
            ),
          ]),
        ),
      ),
    );
  }
}
