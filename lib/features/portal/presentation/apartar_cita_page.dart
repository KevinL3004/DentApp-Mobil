import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_error.dart';
import '../../../core/widgets/estado_vista.dart';
import '../../agenda/domain/formato.dart';
import '../../auth/auth_providers.dart' show relojProvider;
import '../../pacientes/domain/idempotencia.dart';
import '../../pacientes/presentation/widgets_expediente.dart';
import '../data/portal_datos.dart';
import '../data/portal_providers.dart';
import '../domain/errores_portal.dart';
import '../domain/modelos.dart';
import 'widgets_portal.dart';

/// Espacios libres de los próximos 30 días (hoy y los 29 siguientes, en la zona de la clínica).
final espaciosPortalProvider = FutureProvider.autoDispose
    .family<List<DiaEspacios>, ({String enlace, String? doctor})>((ref, k) {
  final zona = ref.watch(zonaPortalProvider);
  final hoy = zona.fechaLocal(ref.watch(relojProvider)());
  String iso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  return ref.watch(portalApiProvider).espacios(k.enlace,
      desde: iso(hoy),
      hasta: iso(hoy.add(const Duration(days: 29))),
      doctorId: k.doctor);
});

/// P6. Apartar una cita sin pagar, en 3 pasos: doctor, fecha y hora, confirmar. Se apartan sin
/// pagar pero **no** se confirman: hace falta pagar la reserva y subir el comprobante.
/// `opId` e `id` se generan al abrir el paso 3 y se reutilizan en los reintentos: un doble toque o un
/// reenvío tras un corte no duplica la cita. Cambiar o cancelar no existe aquí: se llama a la clínica.
class ApartarCitaPage extends ConsumerStatefulWidget {
  const ApartarCitaPage({super.key});

  @override
  ConsumerState<ApartarCitaPage> createState() => _ApartarCitaPageState();
}

class _ApartarCitaPageState extends ConsumerState<ApartarCitaPage>
    with EsperaFormulario {
  int _paso = 1;
  String? _doctorId; // null = cualquiera
  DiaEspacios? _dia;
  TramoPortal? _tramo;
  final _motivo = TextEditingController();
  final _opId = IdempotenciaOp();
  final _citaId = IdempotenciaOp();
  bool _enviando = false;
  String? _error;
  bool _errorLlamar = false;
  CitaPortal? _apartada;

  @override
  void dispose() {
    cancelarEspera();
    _motivo.dispose();
    super.dispose();
  }

  DateTime _fecha(String iso) {
    final d = DateTime.parse(iso);
    return DateTime(d.year, d.month, d.day);
  }

  Future<void> _apartar(String enlaceId) async {
    if (_enviando || enEspera || _tramo == null) return;
    final cuerpo = {
      'i': _tramo!.inicio.toIso8601String(),
      'd': _doctorId,
      'm': _motivo.text.trim(),
    };
    final opId = _opId.para(cuerpo);
    final id = _citaId.para(cuerpo);
    setState(() {
      _enviando = true;
      _error = null;
      _errorLlamar = false;
    });
    try {
      final cita = await ref.read(portalApiProvider).apartarCita(enlaceId,
          opId: opId,
          id: id,
          inicio: _tramo!.inicio,
          doctorId: _doctorId,
          motivo: _motivo.text.trim());
      if (!mounted) return;
      ref.invalidate(citasPortalProvider(enlaceId));
      setState(() {
        _enviando = false;
        _apartada = cita;
      });
    } on ApiFallo catch (f) {
      // Un 429 no se procesó: el reintento lleva el mismo opId. Un rechazo definitivo, uno nuevo.
      if (esRechazoDefinitivo(f)) {
        _opId.rechazada();
        _citaId.rechazada();
      }
      if (!mounted) return;
      if (f.codigo == 'HORARIO_NO_DISPONIBLE') {
        // Vuelve al paso 2 con los espacios recargados.
        ref.invalidate(espaciosPortalProvider);
        setState(() {
          _enviando = false;
          _paso = 2;
          _tramo = null;
          _error = mensajePortal(f, lectura: false);
        });
        _avisar(_error!);
        return;
      }
      setState(() {
        _enviando = false;
        _errorLlamar = f.codigo == 'LIMITE_CITAS';
        _error = f.statusCode == 404
            ? 'El portal de esta clínica no está disponible. Llama a la clínica.'
            : mensajePortal(f, lectura: false);
      });
      if (es429(f)) iniciarEspera(esperaDe(f));
      _avisar(_error!);
    }
  }

  void _avisar(String t) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  @override
  Widget build(BuildContext context) {
    final enlace = ref.watch(enlaceActivoProvider);
    if (enlace == null) {
      return const PortalPagina(
          titulo: 'Apartar cita',
          conAvisos: false,
          cuerpo: EstadoVista.vacio(
              mensaje: 'Elige primero una clínica en el inicio.'));
    }
    final id = enlace.enlaceId;
    return PortalPagina(
      titulo: 'Apartar cita',
      conAvisos: false,
      seguro: true,
      cuerpo: _apartada != null
          ? _Resultado(cita: _apartada!)
          : switch (_paso) {
              1 => _pasoDoctor(id),
              2 => _pasoFecha(id),
              _ => _pasoConfirmar(id),
            },
    );
  }

  Widget _encabezado(String titulo) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Paso $_paso de 3'),
          Semantics(
              header: true,
              child: Text(titulo,
                  style: Theme.of(context).textTheme.headlineSmall)),
        ]),
      );

  Widget _pasoDoctor(String id) {
    return vistaPortal(
      ref.watch(doctoresPortalProvider(id)),
      reintentar: () => ref.invalidate(doctoresPortalProvider(id)),
      datos: (doctores) =>
          ListView(padding: const EdgeInsets.all(16), children: [
        _encabezado('Elige el doctor'),
        Semantics(
          container: true,
          label: 'Doctor',
          child: Column(children: [
            RadioListTile<String?>(
              value: null,
              groupValue: _doctorId,
              title: const Text('Cualquiera'),
              onChanged: (v) => setState(() => _doctorId = v),
            ),
            for (final d in doctores)
              RadioListTile<String?>(
                value: d.id,
                groupValue: _doctorId,
                title: Text(d.nombre),
                onChanged: (v) => setState(() => _doctorId = v),
              ),
          ]),
        ),
        const SizedBox(height: 16),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: () => setState(() {
            _paso = 2;
            _dia = null;
            _tramo = null;
            _error = null;
          }),
          child: const Text('Siguiente'),
        ),
      ]),
    );
  }

  Widget _pasoFecha(String id) {
    final zona = ref.watch(zonaPortalProvider);
    final ahora = ref.watch(relojProvider)();
    final hoy = zona.fechaLocal(ahora);
    final espera = ref
        .watch(configuracionPortalProvider(id))
        .valueOrNull
        ?.anticipacionMinHoras;
    return vistaPortal(
      ref.watch(espaciosPortalProvider((enlace: id, doctor: _doctorId))),
      reintentar: () => ref.invalidate(espaciosPortalProvider),
      datos: (dias) {
        // Solo días que no pasaron; los vacíos se ven deshabilitados con su texto.
        final lista = [
          for (final d in dias)
            if (!_fecha(d.fecha)
                .isBefore(DateTime(hoy.year, hoy.month, hoy.day)))
              d
        ];
        final conEspacios = lista.where((d) => d.tramos.isNotEmpty).toList();
        return ListView(padding: const EdgeInsets.all(16), children: [
          _encabezado('Elige fecha y hora'),
          if (_error != null)
            AvisoExpediente(_error!, tipo: TipoAviso.advertencia),
          if (conEspacios.isEmpty) ...[
            const EstadoVista.vacio(
                mensaje:
                    'No hay horarios libres en los próximos 30 días. Llama a la clínica.',
                icono: Icons.event_busy_outlined),
            const Center(child: BotonLlamar()),
          ] else ...[
            if (espera != null && espera > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                    'Se aparta con al menos $espera ${espera == 1 ? 'hora' : 'horas'} de anticipación.'),
              ),
            const TituloSeccion('Día'),
            Semantics(
              container: true,
              label: 'Día',
              child: Column(children: [
                for (final d in lista)
                  ListTile(
                    minVerticalPadding: 12,
                    contentPadding: EdgeInsets.zero,
                    enabled: d.tramos.isNotEmpty,
                    selected: _dia?.fecha == d.fecha,
                    leading: Icon(_dia?.fecha == d.fecha
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked),
                    title: Text(diaConFecha(_fecha(d.fecha))),
                    subtitle:
                        d.tramos.isEmpty ? const Text('Sin horarios') : null,
                    onTap: d.tramos.isEmpty
                        ? null
                        : () => setState(() {
                              _dia = d;
                              _tramo = null;
                            }),
                  ),
              ]),
            ),
            if (_dia != null) ...[
              const SizedBox(height: 8),
              const TituloSeccion('Hora'),
              Semantics(
                container: true,
                label: 'Hora',
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final t in _dia!.tramos)
                    ChoiceChip(
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                      label: Text(hora12(zona.local(t.inicio))),
                      selected: _tramo?.inicio == t.inicio,
                      onSelected: (_) => setState(() => _tramo = t),
                    ),
                ]),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48)),
              onPressed: _tramo == null
                  ? null
                  : () => setState(() {
                        _paso = 3;
                        _error = null;
                      }),
              child: const Text('Siguiente'),
            ),
          ],
          TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => setState(() => _paso = 1),
              child: const Text('Atrás')),
        ]);
      },
    );
  }

  Widget _pasoConfirmar(String id) {
    final zona = ref.watch(zonaPortalProvider);
    final doctores = ref.watch(doctoresPortalProvider(id)).valueOrNull;
    String doctor = 'Cualquiera';
    if (_doctorId != null && doctores != null) {
      for (final d in doctores) {
        if (d.id == _doctorId) doctor = d.nombre;
      }
    }
    return vistaPortal(
      ref.watch(configuracionPortalProvider(id)),
      reintentar: () => ref.invalidate(configuracionPortalProvider(id)),
      datos: (cfg) {
        final l = zona.local(_tramo!.inicio);
        final monto = quetzales(cfg.montoAPagar);
        final aviso = cfg.montoAPagar == 0
            ? 'Tu cita queda apartada, no confirmada. La clínica la revisará y te avisará.'
            : cfg.esNuevo
                ? 'Tu cita queda apartada, no confirmada. Para confirmarla paga el anticipo de $monto y sube tu comprobante. El anticipo no se devuelve si cancelas o no te presentas; si asistes, se abona a tu cuenta. No se cobra dos veces.'
                : 'Tu cita queda apartada, no confirmada. Para confirmarla paga la reserva de $monto y sube tu comprobante. La reserva no se devuelve si cancelas o no te presentas; si asistes, se abona a tu cuenta.';
        return ListView(padding: const EdgeInsets.all(16), children: [
          _encabezado('Confirma tu cita'),
          if (_error != null)
            AvisoExpediente(_error!,
                tipo: enEspera ? TipoAviso.advertencia : TipoAviso.error),
          if (_errorLlamar) const Center(child: BotonLlamar()),
          TarjetaPlana(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text('Fecha: ${fechaCorta(l)}'),
                Text('Hora: ${hora12(l)}'),
                Text('Doctor: $doctor'),
              ])),
          TextField(
            controller: _motivo,
            maxLength: 120,
            readOnly: _enviando,
            decoration: const InputDecoration(
                labelText: 'Motivo (opcional)',
                helperText: 'No escribas datos de salud.'),
          ),
          const SizedBox(height: 12),
          AvisoExpediente(aviso, tipo: TipoAviso.advertencia),
          if ((cfg.mediosPago ?? '').trim().isNotEmpty) ...[
            const TituloSeccion('Medios de pago'),
            // Texto libre de la clínica: se muestra tal cual, sin enlaces ni formato.
            Text(cfg.mediosPago!),
            const SizedBox(height: 8),
          ],
          BotonLlamar(telefono: cfg.telefono),
          const SizedBox(height: 16),
          FilledButton(
            style:
                FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _enviando || enEspera ? null : () => _apartar(id),
            child: Text(_enviando ? 'Apartando…' : textoEspera('Apartar cita')),
          ),
          TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: _enviando ? null : () => setState(() => _paso = 2),
              child: const Text('Atrás')),
        ]);
      },
    );
  }
}

class _Resultado extends StatelessWidget {
  const _Resultado({required this.cita});
  final CitaPortal cita;

  @override
  Widget build(BuildContext context) {
    final conCobro = cita.cobro != null;
    return ListView(padding: const EdgeInsets.all(16), children: [
      AvisoExpediente(conCobro
          ? 'Tu cita quedó apartada. Falta pagar la reserva para confirmarla.'
          : 'Tu cita quedó apartada. La clínica te avisará cuando la confirme.'),
      if (conCobro) ...[
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: () => context.go('/portal/citas/${cita.id}/comprobante'),
          child: const Text('Subir comprobante ahora'),
        ),
        const SizedBox(height: 8),
      ],
      BotonOutline(conCobro ? 'Hacerlo después' : 'Ver mis citas',
          alPulsar: () => context.go('/portal/citas')),
    ]);
  }
}
