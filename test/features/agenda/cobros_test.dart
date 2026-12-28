import 'package:dentapp_mobile/features/agenda/domain/cobros.dart';
import 'package:dentapp_mobile/features/agenda/domain/formato.dart';
import 'package:dentapp_mobile/features/agenda/domain/modelos.dart';
import 'package:dentapp_mobile/features/agenda/domain/transiciones.dart';
import 'package:flutter_test/flutter_test.dart';

Cargo cargo(String id, String tipo, String monto, String estado) => Cargo({
      'id': id,
      'version': 1,
      'pacienteId': 'p',
      'tipo': tipo,
      'monto': monto,
      'estado': estado,
    });
Pago pago(String id, String cargoId, String monto, {bool anulado = false}) =>
    Pago({
      'id': id,
      'version': 1,
      'cargoId': cargoId,
      'monto': monto,
      'medio': 'EFECTIVO',
      'pagadoEn': '2026-12-10T15:00:00Z',
      if (anulado) 'anuladoEn': '2026-12-11T15:00:00Z',
    });

void main() {
  test('uuid v5 del cargo: vector compartido con el backend', () {
    expect(cargoIdDe('11111111-2222-4333-8444-555555555555'),
        '98b49816-653d-59e2-86c4-079917769840');
  });

  group('saldo con signo', () {
    test('positivo = debe, negativo = saldo a favor, 0 = al día', () {
      final c1 = cargo('c1', 'CANCELACION', '100.00', 'PENDIENTE');
      expect(saldoPaciente([c1], []), 10000);
      expect(textoSaldo(10000, quetzales), 'Debe Q 100.00');
      expect(saldoPaciente([c1], [pago('a', 'c1', '40.00')]), 6000);
      expect(saldoPaciente([c1], [pago('a', 'c1', '100.00')]), 0);
      expect(textoSaldo(0, quetzales), 'Al día');
      final s = saldoPaciente([c1], [pago('a', 'c1', '150.00')]);
      expect(s, -5000);
      expect(textoSaldo(s, quetzales), 'Saldo a favor Q 50.00');
    });

    test(
        'ANULADO, EXONERADO y RETENIDO (y sus pagos) no cuentan; un pago anulado tampoco',
        () {
      final cs = [
        cargo('a', 'ANTICIPO', '200.00', 'RETENIDO'),
        cargo('b', 'CANCELACION', '100.00', 'EXONERADO'),
        cargo('c', 'CANCELACION', '100.00', 'ANULADO'),
        cargo('d', 'CANCELACION', '100.00', 'PENDIENTE'),
      ];
      final ps = [
        pago('1', 'a', '200.00'),
        pago('2', 'd', '30.00', anulado: true)
      ];
      expect(saldoPaciente(cs, ps), 10000);
    });
  });

  test(
      'estado del cargo según pagos: parcial sigue pendiente, total pasa a pagado',
      () {
    final c = cargo('c1', 'ANTICIPO', '200.00', 'PENDIENTE');
    expect(estadoSegunPagos(c, [pago('a', 'c1', '50.00')]), 'PENDIENTE');
    expect(
        estadoSegunPagos(
            c, [pago('a', 'c1', '50.00'), pago('b', 'c1', '150.00')]),
        'PAGADO');
    expect(
        estadoSegunPagos(cargo('c1', 'ANTICIPO', '200.00', 'PAGADO'),
            [pago('a', 'c1', '50.00', anulado: true)]),
        'PENDIENTE');
    expect(estadoSegunPagos(cargo('x', 'ANTICIPO', '200.00', 'EXONERADO'), []),
        'EXONERADO');
  });

  test(
      'anticipo al perder la cita: sin pagos se anula; con pagos queda RETENIDO',
      () {
    final a = cargo('a', 'ANTICIPO', '200.00', 'PENDIENTE');
    expect(estadoAnticipoTrasPerderCita(a, []), 'ANULADO');
    expect(
        estadoAnticipoTrasPerderCita(a, [pago('1', 'a', '50.00')]), 'RETENIDO');
    expect(
        estadoAnticipoTrasPerderCita(cargo('a', 'ANTICIPO', '200.00', 'PAGADO'),
            [pago('1', 'a', '200.00')]),
        'RETENIDO');
    expect(
        estadoAnticipoTrasPerderCita(
            cargo('c', 'CANCELACION', '100.00', 'PENDIENTE'), []),
        isNull);
  });

  test(
      'requiere anticipo: nuevo sin anticipo vigente; ANULADO y RETENIDO no cuentan',
      () {
    expect(
        requiereAnticipo(pacienteNuevo: false, cargosDelPaciente: []), isFalse);
    expect(
        requiereAnticipo(pacienteNuevo: true, cargosDelPaciente: []), isTrue);
    expect(
        requiereAnticipo(
            pacienteNuevo: true,
            cargosDelPaciente: [cargo('a', 'ANTICIPO', '200.00', 'PENDIENTE')]),
        isFalse);
    expect(
        requiereAnticipo(
            pacienteNuevo: true,
            cargosDelPaciente: [cargo('a', 'ANTICIPO', '200.00', 'RETENIDO')]),
        isTrue);
    expect(
        requiereAnticipo(
            pacienteNuevo: true,
            cargosDelPaciente: [cargo('a', 'ANTICIPO', '200.00', 'ANULADO')]),
        isTrue);
  });

  test(
      'validar pago: monto, referencia obligatoria fuera de efectivo, fecha no futura',
      () {
    final ahora = DateTime.utc(2026, 12, 10, 15);
    String? v(
            {int monto = 100,
            String medio = 'EFECTIVO',
            String? ref,
            DateTime? en}) =>
        validarPago(
            monto: monto,
            medio: medio,
            referencia: ref,
            pagadoEn: en ?? ahora,
            ahora: ahora);
    expect(v(), isNull);
    expect(v(monto: 0), 'El monto debe ser mayor que cero.');
    expect(v(medio: 'TRANSFERENCIA'),
        'Escribe el número de referencia o de boleta.');
    expect(v(medio: 'TRANSFERENCIA', ref: 'ab 123'), isNull);
    expect(v(en: ahora.add(const Duration(hours: 1))),
        'La fecha del pago no puede ser futura.');
    expect(normalizarReferencia(' ab 12 c '), 'AB12C');
  });

  test('formatos de dinero y parseo', () {
    expect(quetzales(123450), 'Q 1,234.50');
    expect(quetzales(5), 'Q 0.05');
    expect(parseQuetzales('200.00'), 20000);
    expect(parseQuetzales('200.5'), 20050);
    expect(parseQuetzales('200.555'), isNull);
    expect(parseQuetzales('-1'), isNull);
    expect(montoApi(20050), '200.50');
  });

  test('formatos de hora y fecha es-GT', () {
    expect(hora12(DateTime(2026, 12, 10, 9)), '9:00 a. m.');
    expect(hora12(DateTime(2026, 12, 10, 12)), '12:00 p. m.');
    expect(hora12(DateTime(2026, 12, 10, 0, 5)), '12:05 a. m.');
    expect(fechaLarga(DateTime(2026, 12, 10)), 'jueves 10 de diciembre');
    expect(diaLista(DateTime(2026, 12, 10)), 'jue 10/12');
    expect(duracion(75), '1 h 15 min');
    expect(telefonoCompleto('+50255551234'), '+502 5555 1234');
    expect(telefonoEnmascarado('+50255551234'), '+502 ****-1234');
    expect(normalizar('María ÑANDÚ'), 'maria nandu');
  });

  group('acciones de la cita por rol, estado y hora', () {
    Cita cita(String estado, {String inicio = '2026-12-10T15:00:00Z'}) => Cita({
          'id': 'c',
          'version': 1,
          'pacienteId': 'p',
          'doctorId': 'd',
          'inicio': inicio,
          'fin': '2026-12-10T15:30:00Z',
          'duracionMin': 30,
          'estado': estado,
        });
    final antes = DateTime.utc(2026, 12, 10, 14);
    final enInicio = DateTime.utc(2026, 12, 10, 15, 5);
    final pasadaTolerancia = DateTime.utc(2026, 12, 10, 15, 20);

    test('AGENDADA antes del inicio: confirmar; sin atender ni no asistió', () {
      final a = accionesDeCita(cita('AGENDADA'), Rol.asistente, antes);
      expect(a.puede(Accion.confirmar), isTrue);
      expect(a.puede(Accion.atender), isFalse);
      expect(a.puede(Accion.noAsistio), isFalse);
      expect(a.atenderDesde, DateTime.utc(2026, 12, 10, 15));
      expect(a.noAsistioDesde, DateTime.utc(2026, 12, 10, 15, 15));
    });
    test(
        'CONFIRMADA no se confirma otra vez; desde el inicio se puede atender; no asistió tras 15 min',
        () {
      expect(
          accionesDeCita(cita('CONFIRMADA'), Rol.doctor, antes)
              .puede(Accion.confirmar),
          isFalse);
      final a = accionesDeCita(cita('CONFIRMADA'), Rol.doctor, enInicio);
      expect(a.puede(Accion.atender), isTrue);
      expect(a.puede(Accion.noAsistio), isFalse);
      expect(
          accionesDeCita(cita('CONFIRMADA'), Rol.doctor, pasadaTolerancia)
              .puede(Accion.noAsistio),
          isTrue);
    });
    test('estados finales: agendar nueva; corregir solo gestores', () {
      for (final e in ['ATENDIDA', 'NO_ASISTIO', 'CANCELADA']) {
        expect(
            accionesDeCita(cita(e), Rol.asistente, enInicio)
                .puede(Accion.corregirEstado),
            isFalse);
        expect(
            accionesDeCita(cita(e), Rol.encargada, enInicio)
                .puede(Accion.corregirEstado),
            isTrue);
        expect(
            accionesDeCita(cita(e), Rol.doctor, enInicio)
                .puede(Accion.agendarNueva),
            isTrue);
        expect(
            accionesDeCita(cita(e), Rol.doctor, enInicio).puede(Accion.editar),
            isFalse);
      }
    });
    test('tabla de transiciones y correcciones', () {
      expect(transicionValida('AGENDADA', 'CONFIRMADA'), isTrue);
      expect(transicionValida('ATENDIDA', 'AGENDADA'), isFalse);
      expect(transicionValida('CANCELADA', 'ATENDIDA'), isFalse);
      expect(correccionValida('ATENDIDA', 'AGENDADA'), isTrue);
      expect(correccionValida('CANCELADA', 'NO_ASISTIO'), isTrue);
      expect(correccionValida('AGENDADA', 'ATENDIDA'), isFalse);
      expect(correccionValida('ATENDIDA', 'ATENDIDA'), isFalse);
    });
  });
}
