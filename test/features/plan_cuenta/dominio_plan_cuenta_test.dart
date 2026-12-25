import 'package:dentapp_mobile/core/network/api_error.dart';
import 'package:dentapp_mobile/features/agenda/domain/formato.dart';
import 'package:dentapp_mobile/features/agenda/domain/modelos.dart';
import 'package:dentapp_mobile/features/pagos/domain/abono.dart';
import 'package:dentapp_mobile/features/pagos/domain/dinero.dart';
import 'package:dentapp_mobile/features/pagos/domain/errores_cuenta.dart';
import 'package:dentapp_mobile/features/pagos/domain/estado_cuenta.dart';
import 'package:dentapp_mobile/features/plan_tratamiento/domain/errores_plan.dart';
import 'package:dentapp_mobile/features/plan_tratamiento/domain/plan.dart';
import 'package:dentapp_mobile/features/plan_tratamiento/domain/reglas_plan.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> lineaJson(
        {String estado = 'PENDIENTE', String id = 'l1'}) =>
    {
      'id': id,
      'nombre': 'Resina oclusal',
      'piezas': [16],
      'fechaProgramada': null,
      'precio': '350.00',
      'descuento': '50.00',
      'montoCobrar': '300.00',
      'estado': estado,
      'realizadaEn': estado == 'REALIZADA' ? '2026-12-05' : null,
    };

Map<String, dynamic> planJson(
        {String estado = 'ACEPTADO', List<Map<String, dynamic>>? lineas}) =>
    {
      'id': 'p1',
      'estado': estado,
      'version': 7,
      'doctorTratante': {'id': 'doc1', 'nombre': 'Ruiz', 'colegiado': '123'},
      'creadoEn': '2026-12-01T15:00:00.000Z',
      'venceEn': '2027-06-01T15:00:00.000Z',
      'lineas': lineas ?? [lineaJson()],
      'totales': {
        'total': '350.00',
        'descuento': '50.00',
        'realizado': '0.00',
        'pendientePorRealizar': '300.00',
        'pagado': '100.00',
        'saldo': '-25.50',
      },
    };

void main() {
  group('dinero en centavos enteros', () {
    test('parsea el texto del API sin usar double', () {
      expect(centavosDeApi('450.00'), 45000);
      expect(centavosDeApi('450'), 45000);
      expect(centavosDeApi('0.05'), 5);
      expect(centavosDeApi('12.5'), 1250);
      expect(centavosDeApi('-50.00'), -5000);
      expect(centavosDeApi('1250000.00'), 125000000);
    });
    test('rechaza lo que no es un monto', () {
      for (final v in [
        '',
        'abc',
        '1,200.00',
        '1.234',
        '--1',
        null,
        12.5,
        '12.'
      ]) {
        expect(centavosDeApi(v), isNull, reason: '$v');
      }
    });
    test('formato Q con separador de miles', () {
      expect(quetzales(125000), 'Q${nbsp}1,250.00');
      expect(quetzales(-2550), '-Q${nbsp}25.50');
    });
  });

  group('plan: lectura del contrato', () {
    test('mapea plan, líneas y totales (totales los da el servidor)', () {
      final p = PlanTratamiento.desde(planJson());
      expect(p.estado, EstadoPlan.aceptado);
      expect(p.version, 7);
      expect(p.doctorNombre, 'Ruiz');
      expect(p.lineas.single.montoCobrar, 30000);
      expect(p.lineas.single.piezas, [16]);
      expect(p.totales.pagado, 10000);
      expect(p.totales.saldo, -2550);
      expect(p.venceEn, DateTime.utc(2027, 6, 1, 15));
    });
    test('estados desconocidos no rompen', () {
      final p = PlanTratamiento.desde(
          planJson(estado: 'NUEVO', lineas: [lineaJson(estado: 'OTRA')]));
      expect(p.estado, EstadoPlan.desconocido);
      expect(p.lineas.single.estado, EstadoLinea.desconocido);
    });
    test('un monto ilegible rechaza la respuesta (no se inventa)', () {
      final j = planJson();
      (j['totales'] as Map)['saldo'] = 'mucho';
      expect(() => PlanTratamiento.desde(j), throwsFormatException);
    });
  });

  group('plan: reglas por estado y rol', () {
    PlanTratamiento plan(String e, [String l = 'PENDIENTE']) =>
        PlanTratamiento.desde(
            planJson(estado: e, lineas: [lineaJson(estado: l)]));

    test('solo se realiza una línea PENDIENTE de un plan ACEPTADO', () {
      for (final e in ['PROPUESTO', 'RECHAZADO', 'VENCIDO', 'COMPLETADO']) {
        final p = plan(e);
        expect(puedeRealizarLinea(p, p.lineas.first), isFalse, reason: e);
      }
      final ok = plan('ACEPTADO');
      expect(puedeRealizarLinea(ok, ok.lineas.first), isTrue);
      final hecha = plan('ACEPTADO', 'REALIZADA');
      expect(puedeRealizarLinea(hecha, hecha.lineas.first), isFalse);
      final quitada = plan('ACEPTADO', 'QUITADA');
      expect(puedeRealizarLinea(quitada, quitada.lineas.first), isFalse);
    });

    test(
        'las líneas solo se editan en PROPUESTO o ACEPTADO y mientras están pendientes',
        () {
      expect(
          lineaEditable(EstadoPlan.propuesto, EstadoLinea.pendiente), isTrue);
      expect(lineaEditable(EstadoPlan.aceptado, EstadoLinea.pendiente), isTrue);
      for (final e in [
        EstadoPlan.vencido,
        EstadoPlan.rechazado,
        EstadoPlan.completado
      ]) {
        expect(lineaEditable(e, EstadoLinea.pendiente), isFalse);
      }
      expect(
          lineaEditable(EstadoPlan.aceptado, EstadoLinea.realizada), isFalse);
    });

    test(
        'precio o descuento: solo doctor y encargada, y con motivo de 3+ letras',
        () {
      expect(puedeCambiarPrecio(Rol.doctor), isTrue);
      expect(puedeCambiarPrecio(Rol.encargada), isTrue);
      expect(puedeCambiarPrecio(Rol.asistente), isFalse);
      expect(motivoPrecioValido(null), isFalse);
      expect(motivoPrecioValido('  ab '), isFalse);
      expect(motivoPrecioValido('Convenio'), isTrue);
    });

    test('un plan abierto muestra vencimiento; uno cerrado no', () {
      expect(planAbierto(plan('PROPUESTO')), isTrue);
      expect(planAbierto(plan('ACEPTADO')), isTrue);
      expect(planAbierto(plan('VENCIDO')), isFalse);
    });
  });

  group('abono: monto, tope y referencia', () {
    test('el tope es Q 20,000 por pago (igual para todos los roles)', () {
      expect(validarMontoAbono('20000').centavos, 2000000);
      expect(validarMontoAbono('20000.00').centavos, 2000000);
      expect(validarMontoAbono('20000.01').error,
          'El monto máximo por pago es ${quetzales(2000000)}.');
      expect(validarMontoAbono('1').centavos, 100);
      expect(validarMontoAbono('0.01').centavos, 1);
    });
    test('vacío, cero y formatos inválidos', () {
      expect(validarMontoAbono('').error, 'Ingresa el monto.');
      expect(validarMontoAbono('0').error, 'Ingresa un monto mayor que cero.');
      expect(
          validarMontoAbono('0.00').error, 'Ingresa un monto mayor que cero.');
      expect(validarMontoAbono('12.345').error, isNotNull);
      expect(validarMontoAbono('-5').error, isNotNull);
      expect(validarMontoAbono('1e3').error, isNotNull);
    });
    test('referencia obligatoria salvo en efectivo', () {
      expect(validarReferencia(MedioPago.efectivo, ''), isNull);
      for (final m in [
        MedioPago.transferencia,
        MedioPago.deposito,
        MedioPago.tarjeta,
        MedioPago.otro
      ]) {
        expect(validarReferencia(m, ' '), 'Ingresa la referencia o boleta.');
        expect(validarReferencia(m, 'AB123'), isNull);
      }
      expect(validarReferencia(MedioPago.efectivo, 'x' * 61), isNotNull);
    });
    test('los medios coinciden con el enum del backend', () {
      expect([for (final m in MedioPago.values) m.api],
          ['EFECTIVO', 'TRANSFERENCIA', 'DEPOSITO', 'TARJETA', 'OTRO']);
    });
  });

  group('comprobante: JPEG o PNG hasta 5 MB', () {
    const jpeg = [0xFF, 0xD8, 0xFF, 0xE0, 1, 2];
    const png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0];
    test('detecta el tipo por los bytes, no por la extensión', () {
      expect(tipoImagen(jpeg), 'image/jpeg');
      expect(tipoImagen(png), 'image/png');
      expect(tipoImagen([0x47, 0x49, 0x46, 0x38, 0x39]), isNull); // GIF
      expect(tipoImagen(const [0x25, 0x50, 0x44, 0x46]), isNull); // PDF
      expect(tipoImagen(const []), isNull);
    });
    test('valida tipo y tamaño', () {
      expect(errorComprobante(jpeg), isNull);
      expect(errorComprobante(png), isNull);
      expect(errorComprobante(const [1, 2, 3]),
          'Solo se admiten imágenes JPEG o PNG.');
      expect(errorComprobante(const []), 'No se pudo leer la imagen.');
      final grande = [...jpeg, ...List.filled(maxBytesComprobante, 0)];
      expect(errorComprobante(grande), 'La imagen supera los 5 MB.');
      final justo = [
        ...jpeg,
        ...List.filled(maxBytesComprobante - jpeg.length, 0)
      ];
      expect(errorComprobante(justo), isNull);
    });
  });

  group('estado de cuenta: lectura y textos', () {
    Map<String, dynamic> mov(
            String tipo, String estado, String monto, String acum,
            {String? cargoTipo, Map<String, dynamic>? motivos, String? cub}) =>
        {
          'fecha': '2026-12-05T15:00:00.000Z',
          'tipo': tipo,
          'cargoTipo': cargoTipo,
          'estado': estado,
          'monto': monto,
          'saldoAcumulado': acum,
          if (cub != null) 'cubiertoPorAbono': cub,
          if (motivos != null) 'motivos': motivos,
        };

    test('mapea movimientos, saldo con signo y retenido solo si viene', () {
      final e = EstadoCuenta.desde({
        'movimientos': [
          mov('CARGO', 'PENDIENTE', '200.00', '200.00',
              cargoTipo: 'TRATAMIENTO', cub: '50.00'),
          mov('ABONO', 'VIGENTE', '250.00', '-50.00'),
        ],
        'saldo': '-50.00',
        'retenido': '200.00',
      });
      expect(e.saldo, -5000);
      expect(e.retenido, 20000);
      expect(e.movimientos.first.cubiertoPorAbono, 5000);
      expect(e.movimientos.last.saldoAcumulado, -5000);
      expect(EstadoCuenta.desde({'movimientos': [], 'saldo': '0.00'}).retenido,
          isNull);
    });
    test('motivos solo si el servidor los manda', () {
      final m = MovimientoCuenta.desde(mov('CARGO', 'ANULADO', '10.00', '0.00',
          cargoTipo: 'ANTICIPO', motivos: {'anulacion': 'Error de captura'}));
      expect(m.motivos, {'anulacion': 'Error de captura'});
      expect(
          MovimientoCuenta.desde(mov('PAGO', 'VIGENTE', '1.00', '0.00'))
              .motivos,
          isEmpty);
    });
    test('conceptos y estados en español; lo desconocido se muestra tal cual',
        () {
      String c(String t, [String? ct]) =>
          conceptoMovimiento(MovimientoCuenta.desde(
              mov(t, 'VIGENTE', '1.00', '0.00', cargoTipo: ct)));
      expect(c('CARGO', 'TRATAMIENTO'), 'Tratamiento');
      expect(c('CARGO', 'ANTICIPO'), 'Anticipo');
      expect(c('CARGO', 'RESERVA'), 'Reserva');
      expect(c('CARGO', 'CANCELACION'), 'Cobro por cancelación');
      expect(c('CARGO'), 'Cargo');
      expect(c('PAGO', 'TRATAMIENTO'), 'Pago de tratamiento');
      expect(c('ABONO'), 'Abono a cuenta');
      expect(etiquetaEstadoMovimiento('RETENIDO'), 'Retenido');
      expect(etiquetaEstadoMovimiento('APLICADO_COMO_ABONO'),
          'Aplicado como abono');
      expect(etiquetaEstadoMovimiento('NUEVO_ESTADO'), 'NUEVO_ESTADO');
    });
    test('saldo: Debe, A favor o sin saldo (texto, no solo color)', () {
      expect(etiquetaSaldo(45000, quetzales), 'Debe Q${nbsp}450.00');
      expect(etiquetaSaldo(-5000, quetzales), 'A favor Q${nbsp}50.00');
      expect(etiquetaSaldo(0, quetzales), 'Sin saldo pendiente');
    });
    test('respuesta con fecha ilegible se rechaza', () {
      expect(
          () => MovimientoCuenta.desde(
              {...mov('CARGO', 'PENDIENTE', '1.00', '1.00'), 'fecha': 'ayer'}),
          throwsFormatException);
    });
  });

  group('errores del backend en español según su código', () {
    ApiFallo f(int s, String c) =>
        ApiFallo(FalloTipo.desconocido, statusCode: s, codigo: c);

    test('realizar línea', () {
      expect(mensajeRealizar(f(409, 'PLAN_NO_ACEPTADO')),
          contains('no está aceptado'));
      expect(mensajeRealizar(f(409, 'LINEA_NO_PENDIENTE')),
          contains('ya no está pendiente'));
      expect(mensajeRealizar(f(409, 'VERSION_DESACTUALIZADA')),
          contains('Otra persona modificó'));
      expect(mensajeRealizar(f(409, 'TRANSICION_INVALIDA')),
          contains('cambió de estado'));
      expect(mensajeRealizar(f(422, 'MONTO_INVALIDO')),
          contains('máximo permitido'));
      expect(mensajeRealizar(f(422, 'FECHA_INVALIDA')), contains('fecha'));
      expect(
          mensajeRealizar(
              const ApiFallo(FalloTipo.accesoDenegado, statusCode: 403)),
          'Tu rol no permite esta acción.');
      expect(mensajeRealizar(const ApiFallo(FalloTipo.sinRed)),
          contains('No se pudo guardar'));
      expect(
          mensajeRealizar(const ApiFallo(FalloTipo.servidor, statusCode: 500)),
          'No se pudo guardar. Intenta de nuevo.');
    });
    test('qué errores piden recargar el plan', () {
      for (final c in [
        'VERSION_DESACTUALIZADA',
        'LINEA_NO_PENDIENTE',
        'PLAN_NO_ACEPTADO',
        'TRANSICION_INVALIDA'
      ]) {
        expect(planDesactualizado(f(409, c)), isTrue, reason: c);
      }
      expect(planDesactualizado(f(422, 'MONTO_INVALIDO')), isFalse);
    });
    test('abono', () {
      expect(mensajeAbono(f(409, 'REFERENCIA_DUPLICADA')),
          'Ya existe un pago con esa referencia.');
      expect(mensajeAbono(f(422, 'REFERENCIA_REQUERIDA')),
          'Ingresa la referencia o boleta.');
      expect(mensajeAbono(f(422, 'MONTO_INVALIDO')),
          contains('Q${nbsp}20,000.00'));
      expect(mensajeAbono(f(422, 'PAGO_MONTO_MAXIMO')),
          contains('Q${nbsp}20,000.00'));
      expect(mensajeAbono(f(422, 'FECHA_PAGO_INVALIDA')),
          contains('fecha del pago'));
      expect(
          mensajeAbono(
              const ApiFallo(FalloTipo.demasiadosIntentos, statusCode: 429)),
          'Demasiados intentos. Espera un momento.');
      expect(
          mensajeAbono(const ApiFallo(FalloTipo.noEncontrado, statusCode: 404)),
          contains('No encontramos'));
    });
    test('comprobante', () {
      expect(mensajeComprobante(f(422, 'ARCHIVO_TIPO_NO_PERMITIDO')),
          'Solo se admiten imágenes JPEG o PNG.');
      expect(mensajeComprobante(f(413, 'ARCHIVO_MUY_GRANDE')),
          'La imagen supera los 5 MB.');
      expect(mensajeComprobante(f(413, 'X')), 'La imagen supera los 5 MB.');
      expect(mensajeComprobante(f(503, 'ARCHIVOS_NO_DISPONIBLES')),
          contains('no está disponible'));
      expect(mensajeComprobante(f(403, 'ACCION_NO_PERMITIDA')),
          contains('Tu rol no permite'));
      expect(mensajeComprobante(f(409, 'TRANSICION_INVALIDA')),
          contains('anulado'));
    });
  });
}
