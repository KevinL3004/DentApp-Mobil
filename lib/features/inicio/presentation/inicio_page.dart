import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_error.dart';
import '../../../core/platform/pantalla_segura.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/estado_vista.dart';
import '../../agenda/data/agenda_datos.dart';
import '../../agenda/domain/formato.dart';
import '../../agenda/presentation/widgets_agenda.dart';
import '../../auth/auth_controller.dart';
import '../../auth/auth_providers.dart' show relojProvider;
import '../../pacientes/domain/errores_expediente.dart';
import '../../pacientes/presentation/widgets_expediente.dart';
import '../data/inicio_providers.dart';
import '../domain/resumen_inicio.dart';

/// Pantalla de entrada del personal: bienvenida y resumen (nombres de pacientes y cifras de cobro, por eso
/// lleva FLAG_SECURE). **Solo con red y solo en memoria**: no hay caché del resumen (minimización de datos);
/// sin conexión se ofrece ir a la agenda local, que sí funciona sin red.
class InicioPage extends ConsumerStatefulWidget {
  const InicioPage({super.key});

  @override
  ConsumerState<InicioPage> createState() => _InicioPageState();
}

class _InicioPageState extends ConsumerState<InicioPage> {
  @override
  void initState() {
    super.initState();
    PantallaSegura.activar();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _cargar();
    });
  }

  @override
  void dispose() {
    PantallaSegura.desactivar();
    super.dispose();
  }

  Future<void> _cargar() =>
      ref.read(inicioControllerProvider.notifier).cargar();

  @override
  Widget build(BuildContext context) {
    // Al volver la red (la sesión se renovó) se recarga solo, sin esperar a que la persona reintente.
    ref.listen(authControllerProvider.select((s) => s.sinConexion),
        (antes, ahora) {
      if (antes == true && !ahora) _cargar();
    });
    final estado = ref.watch(inicioControllerProvider);
    final r = estado.resumen;
    final Widget cuerpo;
    if (r == null) {
      final e = estado.error;
      cuerpo = e == null
          ? const EstadoVista.cargando(mensaje: 'Cargando tu resumen…')
          : _ErrorSinDatos(error: e, alReintentar: _cargar);
    } else {
      cuerpo = RefreshIndicator(
        onRefresh: _cargar,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: _Contenido(
                    resumen: r, error: estado.error, alReintentar: _cargar),
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Inicio'), actions: [
        IconButton(
            tooltip: 'Actualizar',
            icon: const Icon(Icons.refresh),
            onPressed: estado.cargando ? null : _cargar),
        IconButton(
            tooltip: 'Agenda',
            icon: const Icon(Icons.calendar_month_outlined),
            onPressed: () => context.go('/agenda')),
        IconButton(
            tooltip: 'Mi cuenta',
            icon: const Icon(Icons.account_circle),
            onPressed: () => context.push('/cuenta')),
      ]),
      body: SafeArea(child: cuerpo),
    );
  }
}

/// Error al cargar sin ningún resumen previo. Sin conexión ofrece la agenda local.
class _ErrorSinDatos extends StatelessWidget {
  const _ErrorSinDatos({required this.error, required this.alReintentar});
  final ApiFallo error;
  final Future<void> Function() alReintentar;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final sinRed = esSinRed(error);
    final mensaje = sinRed
        ? 'Sin conexión. Para ver tu resumen necesitas internet. Tu agenda guardada en este teléfono sigue disponible.'
        : (error.tipo == FalloTipo.accesoDenegado
            ? 'Tu rol no permite ver este resumen.'
            : (error.tipo == FalloTipo.demasiadosIntentos
                ? 'Demasiados intentos. Espera un momento y vuelve a intentar.'
                : 'No se pudo cargar el resumen. Revisa tu conexión e inténtalo de nuevo.'));
    return RefreshIndicator(
      onRefresh: alReintentar,
      child: LayoutBuilder(
        builder: (context, caja) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: caja.maxHeight),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Semantics(
                  liveRegion: true,
                  container: true,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ExcludeSemantics(
                        child: Icon(
                            sinRed ? Icons.wifi_off : Icons.error_outline,
                            size: 40,
                            color: sinRed ? c.textMuted : c.error),
                      ),
                      const SizedBox(height: 16),
                      Text(mensaje,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 16, color: c.text)),
                      const SizedBox(height: 16),
                      if (sinRed)
                        BotonOutline('Ir a la agenda',
                            icono: Icons.calendar_month_outlined,
                            alPulsar: () => context.go('/agenda')),
                      const SizedBox(height: 8),
                      TextButton(
                        style: TextButton.styleFrom(
                            minimumSize: const Size(120, 48)),
                        onPressed: alReintentar,
                        child: const Text('Reintentar'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Contenido extends ConsumerWidget {
  const _Contenido(
      {required this.resumen, required this.error, required this.alReintentar});
  final ResumenInicio resumen;
  final ApiFallo? error;
  final Future<void> Function() alReintentar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dc;
    final zona = ref.watch(datosAgendaProvider).zona;
    final hora = zona.local(ref.watch(relojProvider)().toUtc()).hour;
    final r = resumen;
    final f = r.finanzas;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Semantics(
        header: true,
        container: true,
        child: Text(saludo(r.nombreUsuario, hora),
            style: Theme.of(context).textTheme.headlineSmall),
      ),
      const SizedBox(height: 4),
      Text('${r.nombreClinica} · ${fechaLarga(r.hoy.fecha)}',
          style: TextStyle(color: c.textMuted)),
      const SizedBox(height: 16),
      if (error != null)
        AvisoExpediente(
            esSinRed(error!)
                ? 'Sin conexión. Mostrando lo último que se cargó.'
                : 'No se pudo actualizar. Mostrando lo último que se cargó.',
            tipo: TipoAviso.advertencia,
            textoAccion: 'Reintentar',
            alAccion: alReintentar),
      _CitasDeHoy(hoy: r.hoy),
      _Pendientes(p: r.pendientes),
      if (f != null) _Finanzas(f: f),
      _Pacientes(p: r.pacientes),
      if (r.semana.isNotEmpty) _Semana(semana: r.semana),
    ]);
  }
}

/// Tarjeta con título; si [alTocar] viene, toda ella es un botón con alto táctil de al menos 48.
class _Tarjeta extends StatelessWidget {
  const _Tarjeta({required this.titulo, required this.hijo, this.alTocar});
  final String titulo;
  final Widget hijo;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final contenido = Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Semantics(
              header: true,
              container: true,
              child:
                  Text(titulo, style: Theme.of(context).textTheme.titleMedium),
            ),
          ),
          if (alTocar != null)
            ExcludeSemantics(
                child: Icon(Icons.chevron_right, color: c.textMuted)),
        ]),
        const SizedBox(height: 12),
        hijo,
      ]),
    );
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: c.surface,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: c.divider)),
      child: alTocar == null
          ? contenido
          : InkWell(onTap: alTocar, child: contenido),
    );
  }
}

class _CitasDeHoy extends StatelessWidget {
  const _CitasDeHoy({required this.hoy});
  final HoyInicio hoy;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return _Tarjeta(
      titulo: 'Citas de hoy',
      hijo: hoy.citasTotal == 0
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                ExcludeSemantics(
                    child: Icon(Icons.event_available_outlined,
                        color: c.textMuted)),
                const SizedBox(width: 8),
                Expanded(
                    child: Text('No hay citas para hoy',
                        style: TextStyle(color: c.textMuted))),
              ]),
              const SizedBox(height: 12),
              BotonOutline('Agendar una cita',
                  icono: Icons.add,
                  alPulsar: () => context.push('/agenda/citas/nueva')),
            ])
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 24, runSpacing: 12, children: [
                _Cifra(hoy.citasPendientes, 'Pendientes'),
                _Cifra(hoy.citasAtendidas, 'Atendidas'),
                _Cifra(hoy.citasNoAsistio, 'No asistieron'),
                _Cifra(hoy.citasCanceladas, 'Canceladas'),
              ]),
              if (hoy.proximasCitas.isNotEmpty) ...[
                const SizedBox(height: 16),
                Semantics(
                    header: true,
                    container: true,
                    child: Text('Próximas citas',
                        style: Theme.of(context).textTheme.titleSmall)),
                for (final x in hoy.proximasCitas) _FilaCita(cita: x),
              ],
              const SizedBox(height: 8),
              TextButton(
                style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    foregroundColor: c.primary),
                onPressed: () => context.go('/agenda'),
                child: const Text('Ver agenda completa'),
              ),
            ]),
    );
  }
}

class _Cifra extends StatelessWidget {
  const _Cifra(this.valor, this.etiqueta);
  final int valor;
  final String etiqueta;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: '$etiqueta: $valor',
      excludeSemantics: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('$valor', style: Theme.of(context).textTheme.titleLarge),
        Text(etiqueta,
            style: TextStyle(fontSize: 13, color: context.dc.textMuted)),
      ]),
    );
  }
}

class _FilaCita extends StatelessWidget {
  const _FilaCita({required this.cita});
  final ProximaCitaInicio cita;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final detalle = [
      if (cita.motivo != null) cita.motivo!,
      cita.doctorNombre,
      if (cita.sillon != null) cita.sillon!,
    ].join(' · ');
    return InkWell(
      onTap: () => context.push('/agenda/citas/${cita.id}'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${cita.hora} · ${cita.pacienteNombre}',
                style: TextStyle(fontWeight: FontWeight.w600, color: c.text)),
            Text(detalle, style: TextStyle(fontSize: 13, color: c.textMuted)),
            const SizedBox(height: 4),
            Wrap(children: [ChipEstado(cita.estado)]),
          ]),
        ),
      ),
    );
  }
}

class _Pendientes extends StatelessWidget {
  const _Pendientes({required this.p});
  final PendientesInicio p;

  @override
  Widget build(BuildContext context) {
    void abrir() => context.push('/agenda/portal');
    return _Tarjeta(
      titulo: 'Pendientes por atender',
      hijo: Column(children: [
        _FilaPendiente(
            'Comprobantes por revisar', p.comprobantesPorRevisar, abrir),
        _FilaPendiente('Solicitudes de acceso al portal',
            p.solicitudesAccesoPortal, abrir),
        _FilaPendiente('Citas por aceptar', p.citasPorAceptar, abrir),
      ]),
    );
  }
}

class _FilaPendiente extends StatelessWidget {
  const _FilaPendiente(this.etiqueta, this.cantidad, this.alTocar);
  final String etiqueta;
  final int cantidad;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final alDia = cantidad == 0;
    return Semantics(
      label: '$etiqueta: ${alDia ? 'al día' : cantidad}',
      button: true,
      excludeSemantics: true,
      onTap: alTocar,
      child: InkWell(
        onTap: alTocar,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(children: [
            Expanded(child: Text(etiqueta, style: TextStyle(color: c.text))),
            const SizedBox(width: 12),
            if (alDia) ...[
              Icon(Icons.check_circle_outline, size: 18, color: c.success),
              const SizedBox(width: 4),
              Text('Al día', style: TextStyle(color: c.textMuted)),
            ] else
              Text('$cantidad',
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(color: c.warning)),
          ]),
        ),
      ),
    );
  }
}

class _Finanzas extends StatelessWidget {
  const _Finanzas({required this.f});
  final FinanzasInicio f;

  String _m(int centavos) => f.moneda == 'GTQ'
      ? quetzales(centavos)
      : '${montoApi(centavos)}$nbsp${f.moneda}';

  @override
  Widget build(BuildContext context) {
    return _Tarjeta(
      titulo: 'Finanzas',
      hijo: Column(children: [
        _Dato('Cobrado hoy', _m(f.cobradoHoyCentavos)),
        _Dato('Cobrado este mes', _m(f.cobradoMesCentavos)),
        _Dato('Saldo pendiente de cobro', _m(f.saldoPendienteCentavos)),
      ]),
    );
  }
}

class _Pacientes extends StatelessWidget {
  const _Pacientes({required this.p});
  final PacientesInicio p;

  @override
  Widget build(BuildContext context) {
    return _Tarjeta(
      titulo: 'Pacientes',
      alTocar: () => context.push('/agenda/buscar'),
      hijo: Column(children: [
        _Dato('Pacientes activos', '${p.totalActivos}'),
        _Dato('Nuevos este mes', '${p.nuevosMes}'),
      ]),
    );
  }
}

/// Etiqueta a la izquierda y valor a la derecha; con texto grande el valor baja de línea.
class _Dato extends StatelessWidget {
  const _Dato(this.etiqueta, this.valor);
  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return Semantics(
      container: true,
      label: '$etiqueta: $valor',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 2,
            children: [
              Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Text(etiqueta, style: TextStyle(color: c.textMuted))),
              Text(valor,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(color: c.text)),
            ]),
      ),
    );
  }
}

const _letrasDia = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];

/// Gráfico de barras de 7 días sin librería, con alternativa en tabla (no depende de ver el gráfico).
class _Semana extends StatefulWidget {
  const _Semana({required this.semana});
  final List<DiaSemanaInicio> semana;

  @override
  State<_Semana> createState() => _SemanaState();
}

class _SemanaState extends State<_Semana> {
  bool _tabla = false;
  static const _altoMaximo = 72.0;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final dias = widget.semana;
    final maximo = dias.fold<int>(0, (m, d) => d.citas > m ? d.citas : m);
    final resumen = 'Citas de la semana: ${[
      for (final d in dias) '${fechaLarga(d.fecha)} ${d.citas}'
    ].join(', ')}';
    return _Tarjeta(
      titulo: 'Citas de la semana',
      hijo: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (_tabla)
          for (final d in dias) _Dato(fechaLarga(d.fecha), '${d.citas}')
        else
          Semantics(
            container: true,
            label: resumen,
            excludeSemantics: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < dias.length; i++)
                  Expanded(
                    child: _Barra(
                      citas: dias[i].citas,
                      alto: maximo == 0
                          ? 2
                          : 2 + (_altoMaximo - 2) * dias[i].citas / maximo,
                      etiqueta: i == 0
                          ? 'hoy'
                          : _letrasDia[dias[i].fecha.weekday - 1],
                      esHoy: i == 0,
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        TextButton(
          style: TextButton.styleFrom(
              minimumSize: const Size(48, 48), foregroundColor: c.primary),
          onPressed: () => setState(() => _tabla = !_tabla),
          child: Text(_tabla ? 'Ver como gráfico' : 'Ver como tabla'),
        ),
      ]),
    );
  }
}

class _Barra extends StatelessWidget {
  const _Barra(
      {required this.citas,
      required this.alto,
      required this.etiqueta,
      required this.esHoy});
  final int citas;
  final double alto;
  final String etiqueta;
  final bool esHoy;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final estilo = TextStyle(
        fontSize: 13,
        fontWeight: esHoy ? FontWeight.w700 : FontWeight.w400,
        color: esHoy ? c.primary : c.text);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      FittedBox(fit: BoxFit.scaleDown, child: Text('$citas', style: estilo)),
      const SizedBox(height: 4),
      Container(
        height: alto,
        width: 20,
        decoration: BoxDecoration(
            color: esHoy ? c.primary : c.textMuted,
            borderRadius: BorderRadius.circular(4)),
      ),
      const SizedBox(height: 4),
      FittedBox(fit: BoxFit.scaleDown, child: Text(etiqueta, style: estilo)),
    ]);
  }
}
