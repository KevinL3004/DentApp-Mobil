import 'package:dentapp_mobile/core/time/zona.dart';
import 'package:dentapp_mobile/features/agenda/data/almacen_agenda.dart';
import 'package:dentapp_mobile/features/agenda/domain/alertas.dart';
import 'package:dentapp_mobile/features/agenda/domain/cobros.dart';
import 'package:dentapp_mobile/features/agenda/domain/espacios.dart';
import 'package:dentapp_mobile/features/agenda/domain/modelos.dart';
import 'package:dentapp_mobile/features/agenda/domain/transiciones.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/agenda_harness.dart';
import '../../support/fakes.dart';

Cita _cita(String estado,
        {String inicio = '2026-12-11T15:00:00Z',
        Map<String, dynamic> extra = const {}}) =>
    Cita({
      'id': 'c',
      'version': 1,
      'pacienteId': 'p',
      'doctorId': 'd',
      'inicio': inicio,
      'fin': DateTime.parse(inicio)
          .add(const Duration(minutes: 30))
          .toIso8601String(),
      'duracionMin': 30,
      'estado': estado,
      ...extra,
    });

void main() {
  group('SOLICITADA (cita pedida desde el portal)', () {
    test('es activa: ocupa el espacio (modelo y espacios)', () {
      expect(_cita('SOLICITADA').activa, isTrue);
      expect(_cita('SOLICITADA').esFinal, isFalse);
      final e = _cita('SOLICITADA').esp;
      expect(e.activa, isTrue);
      expect(
          CitaEsp(
                  doctorId: 'd',
                  inicio: e.inicio,
                  fin: e.fin,
                  estado: 'CANCELADA')
              .activa,
          isFalse);
    });

    test('canal PORTAL se reconoce; sin canal es del personal', () {
      expect(
          _cita('SOLICITADA', extra: {'canal': 'PORTAL'}).esDePortal, isTrue);
      expect(_cita('AGENDADA').esDePortal, isFalse);
    });

    test(
        'acciones: solo aceptar sin pago, rechazar y editar, para todos los roles',
        () {
      // Aunque la hora ya pasó: una SOLICITADA nunca cambia sola ni admite atender/no asistió.
      final ahora = DateTime.utc(2026, 12, 20);
      for (final rol in Rol.values) {
        final a = accionesDeCita(_cita('SOLICITADA'), rol, ahora);
        expect(a.disponibles,
            {Accion.aceptarSinPago, Accion.rechazarSolicitud, Accion.editar},
            reason: '$rol');
        expect(a.atenderDesde, isNull);
        expect(a.noAsistioDesde, isNull);
      }
    });

    test('una cita normal nunca ofrece aceptar ni rechazar solicitud', () {
      for (final e in [
        'AGENDADA',
        'CONFIRMADA',
        'ATENDIDA',
        'NO_ASISTIO',
        'CANCELADA'
      ]) {
        final a =
            accionesDeCita(_cita(e), Rol.doctor, DateTime.utc(2026, 12, 12));
        expect(a.puede(Accion.aceptarSinPago), isFalse, reason: e);
        expect(a.puede(Accion.rechazarSolicitud), isFalse, reason: e);
      }
    });

    test('no se puede corregir un estado final hacia SOLICITADA', () {
      for (final d in ['ATENDIDA', 'NO_ASISTIO', 'CANCELADA']) {
        expect(correccionValida(d, 'SOLICITADA'), isFalse, reason: d);
        expect(correccionValida(d, 'AGENDADA'), isTrue, reason: d);
      }
      expect(correccionValida('SOLICITADA', 'CANCELADA'), isFalse);
    });
  });

  group('RESERVA y datos del servidor desconocidos', () {
    Cargo cargo(String tipo, String estado,
            {Map<String, dynamic> extra = const {}, String monto = '200.00'}) =>
        Cargo({
          'id': tipo,
          'pacienteId': 'p',
          'citaId': 'c',
          'tipo': tipo,
          'monto': monto,
          'estado': estado,
          ...extra
        });

    test('un tipo u origen que el móvil no conoce no rompe el modelo', () {
      final g =
          cargo('TRATAMIENTO', 'PENDIENTE', extra: {'origen': 'ALGO_NUEVO'});
      expect(g.tipo, 'TRATAMIENTO');
      expect(g.origen, 'ALGO_NUEVO');
      expect(
          cargo('RESERVA', 'PENDIENTE', extra: {'origen': 'RESERVA_PORTAL'})
              .monto,
          20000);
    });

    test(
        'el pago de un abono sin cargo (cargoId nulo) se lee sin fallar y no suma a ningún cargo',
        () {
      final p = Pago({
        'id': 'a',
        'cargoId': null,
        'monto': '50.00',
        'medio': 'EFECTIVO',
        'pagadoEn': '2026-12-10T15:00:00Z'
      });
      expect(p.cargoId, '');
      expect(pagado([p], 'x'), 0);
    });

    test('el monto de reserva sale de la clínica (200.00 por defecto)', () {
      expect(ClinicaCfg({'nombre': 'X'}).montoReserva, 20000);
      expect(ClinicaCfg({'montoReserva': '350.00'}).montoReserva, 35000);
    });

    test('el saldo local ignora lo aplicado como abono (y sus pagos)', () {
      final aplicado = cargo('RESERVA', 'PAGADO',
          extra: {'aplicadoComoAbonoEn': '2026-12-10T15:00:00Z'});
      final pago = Pago({
        'id': 'a',
        'cargoId': 'RESERVA',
        'monto': '200.00',
        'medio': 'EFECTIVO',
        'pagadoEn': '2026-12-10T15:00:00Z'
      });
      expect(saldoPaciente([aplicado], [pago]), 0);
      expect(saldoPaciente([cargo('RESERVA', 'PENDIENTE')], []), 20000);
    });

    test(
        'la alerta de cobro pendiente cubre la RESERVA de una cita SOLICITADA y no la aplicada como abono',
        () {
      Zona.inicializar();
      List<Alerta> calcular(List<Cargo> cargos) => calcularAlertas(
            ahora: DateTime.utc(2026, 12, 10, 14),
            zona: Zona.de(Zona.guatemala),
            rol: Rol.asistente,
            citas: [_cita('SOLICITADA')],
            pacientes: [
              Paciente({'id': 'p', 'nombres': 'Ana', 'apellidos': 'Pérez'})
            ],
            cargos: cargos,
            pagos: const [],
            bloqueos: const [],
            usuarios: const [],
            sillones: const [],
            horarioClinica: [
              for (var i = 1; i <= 5; i++)
                DiaHorario(
                    dia: i,
                    abierto: true,
                    apertura: 480,
                    cierre: 1020,
                    pausaInicio: 720,
                    pausaFin: 780),
              const DiaHorario(dia: 6, abierto: false),
              const DiaHorario(dia: 7, abierto: false)
            ],
            horariosDoctor: const {},
            conflictosSync: 0,
            conflictosSyncDetalle: const [],
            clinica: ClinicaCfg({}),
          );
      final pendiente = calcular([cargo('RESERVA', 'PENDIENTE')])
          .where((x) => x.tipo == TipoAlerta.anticipoPendiente)
          .toList();
      expect(pendiente, hasLength(1));
      expect(pendiente.first.titulo, 'Reserva pendiente: Ana Pérez');
      expect(
          calcular([
            cargo('RESERVA', 'PENDIENTE',
                extra: {'aplicadoComoAbonoEn': '2026-12-10T15:00:00Z'})
          ]).where((x) => x.tipo == TipoAlerta.anticipoPendiente),
          isEmpty);
    });
  });

  group(
      'la regla de cobro se aplica en los comandos locales (misma regla que el servidor)',
      () {
    late AgendaHarness h;
    setUp(() {
      h = AgendaHarness(rol: Rol.encargada, rolActual: 'ASISTENTE_ENCARGADA')
        ..instalarRutas();
      h.sembrarBase();
      h.sembrarCita(estado: 'CONFIRMADA');
      h.falloPush =
          (o) => sinRed(o); // todo queda en la bandeja: se prueba solo lo local
    });

    void reserva(
        {String estado = 'PENDIENTE',
        String tipo = 'RESERVA',
        bool conPago = false}) {
      h.almacen.guardar(Col.cargo, {
        'id': 'res',
        'pacienteId': 'pac1',
        'citaId': 'cita1',
        'tipo': tipo,
        'origen': tipo == 'RESERVA' ? 'RESERVA_PORTAL' : 'PACIENTE_NUEVO',
        'monto': '200.00',
        'montoSugerido': '200.00',
        'estado': estado,
        'version': 1,
      });
      if (conPago) {
        h.almacen.guardar(Col.pago, {
          'id': 'pg',
          'cargoId': 'res',
          'pacienteId': 'pac1',
          'monto': '200.00',
          'medio': 'TRANSFERENCIA',
          'pagadoEn': '2026-12-10T15:00:00Z',
          'version': 1,
        });
      }
    }

    Doc res() => h.almacen.leer(Col.cargo, 'res')!;
    List<Cargo> canc() => [
          for (final d in h.almacen.listar(Col.cargo)) Cargo(d)
        ].where((c) => c.tipo == 'CANCELACION').toList();

    test('paciente cancela con RESERVA pagada: RETENIDO y sin CANCELACION',
        () async {
      reserva(estado: 'PAGADO', conPago: true);
      await h.cmd.cancelarCita('cita1',
          canceladaPorClinica: false, motivoCancelacionId: 'm1');
      expect(res()['estado'], 'RETENIDO');
      expect(canc(), isEmpty);
    });

    test(
        'paciente cancela con RESERVA sin pagar: ANULADA (por la cita) y se genera CANCELACION',
        () async {
      reserva();
      await h.cmd.cancelarCita('cita1',
          canceladaPorClinica: false, motivoCancelacionId: 'm1');
      expect(res()['estado'], 'ANULADO');
      expect(res()['anuladoPorCita'], true);
      expect(canc(), hasLength(1));
    });

    test(
        'la clínica cancela: RESERVA pagada queda como saldo a favor; sin pagar se anula; sin CANCELACION',
        () async {
      reserva(estado: 'PAGADO', conPago: true);
      await h.cmd.cancelarCita('cita1',
          canceladaPorClinica: true, motivoCancelacionId: 'm1');
      expect(res()['estado'], 'PAGADO');
      expect(res()['aplicadoComoAbonoEn'], isNotNull);
      expect(canc(), isEmpty);
      // Y el saldo local ya no la cuenta.
      expect(
          saldoPaciente(
              [Cargo(res())], [Pago(h.almacen.leer(Col.pago, 'pg')!)]),
          0);
    });

    test('la clínica cancela con RESERVA sin pagar: ANULADA y sin cobro',
        () async {
      reserva();
      await h.cmd.cancelarCita('cita1',
          canceladaPorClinica: true, motivoCancelacionId: 'm1');
      expect(res()['estado'], 'ANULADO');
      expect(canc(), isEmpty);
    });

    test(
        'no asistió con RESERVA pagada: RETENIDO sin CANCELACION; con ANTICIPO pagado: RETENIDO y con CANCELACION',
        () async {
      reserva(estado: 'PAGADO', conPago: true);
      await h.cmd.noAsistio('cita1');
      expect(res()['estado'], 'RETENIDO');
      expect(canc(), isEmpty);

      final h2 =
          AgendaHarness(rol: Rol.encargada, rolActual: 'ASISTENTE_ENCARGADA')
            ..instalarRutas();
      h2.sembrarBase();
      h2.sembrarCita(estado: 'CONFIRMADA');
      h2.falloPush = (o) => sinRed(o);
      h2.almacen.guardar(Col.cargo, {
        'id': 'res',
        'pacienteId': 'pac1',
        'citaId': 'cita1',
        'tipo': 'ANTICIPO',
        'monto': '200.00',
        'estado': 'PAGADO',
        'version': 1
      });
      h2.almacen.guardar(Col.pago, {
        'id': 'pg',
        'cargoId': 'res',
        'pacienteId': 'pac1',
        'monto': '200.00',
        'medio': 'EFECTIVO',
        'pagadoEn': '2026-12-10T15:00:00Z',
        'version': 1
      });
      await h2.cmd.noAsistio('cita1');
      expect(h2.almacen.leer(Col.cargo, 'res')!['estado'], 'RETENIDO');
      expect(
          h2.almacen.listar(Col.cargo).where((d) => d['tipo'] == 'CANCELACION'),
          hasLength(1));
    });

    test(
        'reprogramar como cancelación: el ANTICIPO queda igual y hay CANCELACION; la RESERVA pagada se retiene sin CANCELACION',
        () async {
      reserva(tipo: 'ANTICIPO', estado: 'PAGADO', conPago: true);
      await h.cmd.reprogramarCita('cita1',
          inicio: DateTime.utc(2026, 12, 12, 15), cuentaComoCancelacion: true);
      expect(res()['estado'], 'PAGADO');
      expect(canc(), hasLength(1));

      final h2 =
          AgendaHarness(rol: Rol.encargada, rolActual: 'ASISTENTE_ENCARGADA')
            ..instalarRutas();
      h2.sembrarBase();
      h2.sembrarCita(estado: 'CONFIRMADA');
      h2.falloPush = (o) => sinRed(o);
      h2.almacen.guardar(Col.cargo, {
        'id': 'res',
        'pacienteId': 'pac1',
        'citaId': 'cita1',
        'tipo': 'RESERVA',
        'monto': '200.00',
        'estado': 'PAGADO',
        'version': 1
      });
      h2.almacen.guardar(Col.pago, {
        'id': 'pg',
        'cargoId': 'res',
        'pacienteId': 'pac1',
        'monto': '200.00',
        'medio': 'TRANSFERENCIA',
        'pagadoEn': '2026-12-10T15:00:00Z',
        'version': 1
      });
      await h2.cmd.reprogramarCita('cita1',
          inicio: DateTime.utc(2026, 12, 12, 15), cuentaComoCancelacion: true);
      expect(h2.almacen.leer(Col.cargo, 'res')!['estado'], 'RETENIDO');
      expect(
          h2.almacen.listar(Col.cargo).where((d) => d['tipo'] == 'CANCELACION'),
          isEmpty);
    });

    test(
        'corregir CANCELADA -> AGENDADA devuelve la RESERVA retenida (PAGADO) y la anulada por la cita (PENDIENTE)',
        () async {
      h.sembrarCita(estado: 'CANCELADA');
      reserva(estado: 'RETENIDO', conPago: true);
      await h.cmd.corregirEstado('cita1',
          estadoNuevo: 'AGENDADA', motivo: 'Error de captura');
      expect(res()['estado'], 'PAGADO');

      h.sembrarCita(estado: 'CANCELADA', version: 5);
      h.almacen.guardar(
          Col.cargo, {...res(), 'estado': 'ANULADO', 'anuladoPorCita': true});
      h.almacen.guardar(Col.pago, {
        ...h.almacen.leer(Col.pago, 'pg')!,
        'anuladoEn': '2026-12-10T16:00:00Z'
      });
      await h.cmd
          .corregirEstado('cita1', estadoNuevo: 'AGENDADA', motivo: 'Otra vez');
      expect(res()['estado'], 'PENDIENTE');
      expect(res()['anuladoPorCita'], false);
    });

    test(
        'un ANULADO por decisión de alguien (sin la marca) no se restaura al corregir',
        () async {
      h.sembrarCita(estado: 'CANCELADA');
      reserva(estado: 'ANULADO');
      await h.cmd.corregirEstado('cita1',
          estadoNuevo: 'AGENDADA', motivo: 'Error de captura');
      expect(res()['estado'], 'ANULADO');
    });

    test('salir de CANCELADA por la clínica limpia aplicadoComoAbonoEn',
        () async {
      h.sembrarCita(estado: 'CANCELADA');
      reserva(estado: 'PAGADO', conPago: true);
      h.almacen.guardar(
          Col.cargo, {...res(), 'aplicadoComoAbonoEn': '2026-12-10T16:00:00Z'});
      await h.cmd.corregirEstado('cita1',
          estadoNuevo: 'CONFIRMADA', motivo: 'Error de captura');
      expect(res()['aplicadoComoAbonoEn'], isNull);
    });
  });
}
