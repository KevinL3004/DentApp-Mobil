import 'package:dentapp_mobile/core/network/api_error.dart';
import 'package:dentapp_mobile/features/inicio/data/inicio_api.dart';
import 'package:dentapp_mobile/features/inicio/domain/resumen_inicio.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fakes.dart';

Map<String, dynamic> resumenJson({bool finanzas = true}) => {
      'generadoEn': '2026-12-30T16:00:00.000Z',
      'usuario': {'nombre': 'Dra. Ana López', 'rol': 'DOCTOR'},
      'clinica': {'nombre': 'Clínica Sonrisas'},
      'hoy': {
        'fecha': '2026-12-30',
        'citasTotal': 13,
        'citasPendientes': 10,
        'citasAtendidas': 1,
        'citasNoAsistio': 1,
        'citasCanceladas': 1,
        'proximasCitas': [
          {
            'id': 'c1',
            'inicio': '2026-12-30T15:45:00.000Z',
            'hora': '09:45',
            'pacienteNombre': 'Lucía Gómez',
            'motivo': 'Limpieza',
            'estado': 'CONFIRMADA',
            'sillon': 'Sillón 1',
            'doctorNombre': 'Dra. Ana López',
          },
          {
            'id': 'c2',
            'inicio': '2026-12-30T21:30:00.000Z',
            'hora': '15:30',
            'pacienteNombre': 'Mario Pérez',
            'motivo': null,
            'estado': 'SOLICITADA',
            'sillon': null,
            'doctorNombre': 'Dr. Luis Gil',
          },
        ],
      },
      'pendientes': {
        'comprobantesPorRevisar': 1,
        'solicitudesAccesoPortal': 2,
        'citasPorAceptar': 0,
      },
      if (finanzas)
        'finanzas': {
          'cobradoHoy': '100.00',
          'cobradoMes': '1250.50',
          'saldoPendienteTotal': '230.00',
          'moneda': 'GTQ',
        },
      'pacientes': {'nuevosMes': 2, 'totalActivos': 6},
      'semana': [
        for (var i = 0; i < 7; i++)
          {'fecha': '2026-12-${30 + i > 31 ? '0${i - 1}' : 30 + i}', 'citas': i}
      ],
    };

void main() {
  group('ResumenInicio.desde', () {
    test('parsea el contrato completo con finanzas', () {
      final r = ResumenInicio.desde(resumenJson());
      expect(r.nombreUsuario, 'Dra. Ana López');
      expect(r.nombreClinica, 'Clínica Sonrisas');
      expect(r.hoy.fecha, DateTime.utc(2026, 12, 30));
      expect(r.hoy.citasTotal, 13);
      expect(r.hoy.citasNoAsistio, 1);
      expect(r.hoy.proximasCitas, hasLength(2));
      final c = r.hoy.proximasCitas.first;
      expect(c.hora, '9:45\u00a0a.\u00a0m.');
      expect(c.motivo, 'Limpieza');
      expect(c.sillon, 'Sillón 1');
      expect(r.hoy.proximasCitas.last.hora, '3:30\u00a0p.\u00a0m.');
      expect(r.hoy.proximasCitas.last.motivo, isNull);
      expect(r.hoy.proximasCitas.last.sillon, isNull);
      expect(r.pendientes.solicitudesAccesoPortal, 2);
      expect(r.finanzas!.cobradoHoyCentavos, 10000);
      expect(r.finanzas!.cobradoMesCentavos, 125050);
      expect(r.finanzas!.saldoPendienteCentavos, 23000);
      expect(r.finanzas!.moneda, 'GTQ');
      expect(r.pacientes.totalActivos, 6);
      expect(r.semana, hasLength(7));
      expect(r.semana[1].fecha, DateTime.utc(2026, 12, 31));
    });

    test('sin la clave finanzas, finanzas es null', () {
      expect(
          ResumenInicio.desde(resumenJson(finanzas: false)).finanzas, isNull);
    });

    test('finanzas null explícito también se trata como ausente', () {
      final j = resumenJson()..['finanzas'] = null;
      expect(ResumenInicio.desde(j).finanzas, isNull);
    });

    test('una forma inesperada falla en vez de inventar datos', () {
      final sinHoy = resumenJson()..remove('hoy');
      expect(() => ResumenInicio.desde(sinHoy), throwsA(isA<TypeError>()));
      final montoMalo = resumenJson();
      (montoMalo['finanzas'] as Map)['cobradoHoy'] = 'mucho';
      expect(() => ResumenInicio.desde(montoMalo),
          throwsA(isA<FormatException>()));
      final horaMala = resumenJson();
      ((horaMala['hoy'] as Map)['proximasCitas'] as List).first['hora'] =
          '9:45';
      expect(
          () => ResumenInicio.desde(horaMala), throwsA(isA<FormatException>()));
      final cuenta = resumenJson();
      (cuenta['hoy'] as Map)['citasTotal'] = '13';
      expect(() => ResumenInicio.desde(cuenta), throwsA(isA<TypeError>()));
    });
  });

  group('saludo', () {
    test('quita Dr./Dra. y variantes del nombre', () {
      expect(nombreParaSaludo('Dra. Ana López'), 'Ana López');
      expect(nombreParaSaludo('Dr. Luis Gil'), 'Luis Gil');
      expect(nombreParaSaludo('dra Ana'), 'Ana');
      expect(nombreParaSaludo('Doctora Ana Gil'), 'Ana Gil');
      expect(nombreParaSaludo('  Dr. Dr. Pedro '), 'Pedro');
      expect(nombreParaSaludo('Andrea Díaz'), 'Andrea Díaz',
          reason: 'no confunde "Dr" dentro de un nombre');
      expect(nombreParaSaludo('Drago Ruiz'), 'Drago Ruiz');
    });

    test('saludo según la hora y sin nombre si no queda ninguno', () {
      expect(saludo('Dra. Ana López', 8), 'Buenos días, Ana López');
      expect(saludo('Dra. Ana López', 12), 'Buenas tardes, Ana López');
      expect(saludo('Dra. Ana López', 18), 'Buenas tardes, Ana López');
      expect(saludo('Dra. Ana López', 19), 'Buenas noches, Ana López');
      expect(saludo('Dra. Ana López', 0), 'Buenos días, Ana López');
      expect(saludo('Dra.', 9), 'Buenos días');
      expect(saludo('   ', 9), 'Buenos días');
    });
  });

  group('InicioApi', () {
    late FakeAdapter adapter;
    late InicioApi api;
    setUp(() {
      adapter = FakeAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'http://x'))
        ..httpClientAdapter = adapter;
      api = InicioApi(dio);
    });

    test('devuelve el resumen parseado', () async {
      adapter.rutas['GET /inicio/resumen'] = (_) => json(200, resumenJson());
      final r = await api.resumen();
      expect(r.hoy.citasTotal, 13);
      expect(adapter.contar('GET /inicio/resumen'), 1);
    });

    Future<ApiFallo> fallo() async {
      try {
        await api.resumen();
      } on ApiFallo catch (f) {
        return f;
      }
      throw StateError('debía fallar');
    }

    test('sin red, 403, 429, 5xx y cuerpo inválido son ApiFallo', () async {
      adapter.rutas['GET /inicio/resumen'] = sinRed;
      expect((await fallo()).tipo, FalloTipo.sinRed);
      adapter.rutas['GET /inicio/resumen'] =
          (_) => json(403, errorJson(403, 'ACCESO_DENEGADO'));
      expect((await fallo()).tipo, FalloTipo.accesoDenegado);
      adapter.rutas['GET /inicio/resumen'] =
          (_) => json(429, errorJson(429, 'DEMASIADOS_INTENTOS'));
      expect((await fallo()).tipo, FalloTipo.demasiadosIntentos);
      adapter.rutas['GET /inicio/resumen'] =
          (_) => json(500, errorJson(500, 'ERROR_INTERNO'));
      expect((await fallo()).tipo, FalloTipo.servidor);
      adapter.rutas['GET /inicio/resumen'] = (_) => json(200, [1, 2]);
      expect((await fallo()).tipo, FalloTipo.servidor);
      adapter.rutas['GET /inicio/resumen'] = (_) => json(200, {'hoy': 'nada'});
      expect((await fallo()).tipo, FalloTipo.servidor);
    });
  });
}
