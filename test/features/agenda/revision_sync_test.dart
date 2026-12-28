import 'dart:convert';

import 'package:dentapp_mobile/core/network/api_error.dart';
import 'package:dentapp_mobile/features/agenda/data/almacen_agenda.dart';
import 'package:dentapp_mobile/features/agenda/data/comandos.dart';
import 'package:dentapp_mobile/features/agenda/data/sync_service.dart';
import 'package:dentapp_mobile/features/agenda/domain/modelos.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/agenda_harness.dart';
import '../../support/fakes.dart';

const _uuid = '11111111-2222-4333-8444-555555555555';

Map<String, dynamic> _pagina(
        {String cursor = 'e1:1',
        bool hayMas = false,
        Map<String, dynamic> extra = const {}}) =>
    {
      'cursor': cursor,
      'hayMas': hayMas,
      'servidorAhora': '2026-12-10T14:00:00Z',
      ...extra
    };

void main() {
  late AgendaHarness h;
  setUp(() {
    h = AgendaHarness()..instalarRutas();
    h.sembrarBase();
    h.sembrarCita();
  });

  Future<void> sinEnviar(Future<ResultadoComando> Function() f) async {
    final previo = h.falloPush;
    h.falloPush = (o) => sinRed(o);
    await f();
    h.falloPush = previo;
  }

  group('B1: el cuerpo de una operación no cambia entre reintentos', () {
    test('sinRed, cursorBase y realizadaEn son idénticos en cada reenvío',
        () async {
      h.falloPush = (o) => sinRed(o);
      await h.cmd.atenderCita('cita1'); // intento inmediato falla
      await h.sync.empujar(forzar: true); // segundo intento falla
      h.ahora = h.ahora.add(const Duration(hours: 1));
      await h.sync.empujar(forzar: true); // tercero falla
      h.falloPush = null;
      await h.sync.empujar(forzar: true); // cuarto llega
      expect(h.lotes, hasLength(4));
      final cuerpos = [
        for (final l in h.lotes) jsonEncode((l['operaciones'] as List).single)
      ];
      expect(cuerpos.toSet(), hasLength(1),
          reason: 'el hash del servidor exige el mismo contenido');
    });

    test(
        'el estado de reintento vive en campos aparte (intentos y proximoIntento)',
        () async {
      h.falloPush = (o) => sinRed(o);
      await h.cmd.atenderCita('cita1');
      final op = h.almacen.operaciones().single;
      expect(op.sinRed, isFalse); // se encoló con red: no se reescribe
      expect(op.intentos, 1);
      expect(op.proximoIntento, isNotNull);
    });
  });

  group('I1: disparadores de sincronización', () {
    test('en primer plano y con sesión hay pull periódico cada 2 minutos',
        () async {
      h.adapter.rutas['GET /sync/cambios'] = (_) => json(200, _pagina());
      h.almacen
          .guardarEstado(EstadoSync(cursor: 'e1:1', rolDatos: 'ASISTENTE'));
      h.sync.iniciarPrimerPlano();
      final t = h.temporizadores.vivos.single;
      expect(t.periodico, isTrue);
      expect(t.espera, const Duration(minutes: 2));
      h.temporizadores.disparar(soloPeriodicos: true);
      await esperarHasta(() => h.adapter.contar('GET /sync/cambios') >= 1);
      expect(h.adapter.contar('GET /sync/cambios'), 1);
      h.sync.detenerPrimerPlano();
      expect(h.temporizadores.vivos, isEmpty);
    });

    test('sin sesión el temporizador periódico no sincroniza', () async {
      final sin = AgendaHarness(conSesion: false)..instalarRutas();
      sin.adapter.rutas['GET /sync/cambios'] = (_) => json(200, _pagina());
      sin.sync.iniciarPrimerPlano();
      sin.temporizadores.disparar(soloPeriodicos: true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(sin.adapter.peticiones, isEmpty);
    });

    test(
        'al fallar un envío se programa el reintento para cuando venza proximoIntento',
        () async {
      h.falloPush = (o) => json(503, {'codigo': 'REINTENTAR'});
      await h.cmd.atenderCita('cita1');
      final op = h.almacen.operaciones().single;
      final t = h.temporizadores.vivos.single;
      expect(t.periodico, isFalse);
      expect(t.espera, op.proximoIntento!.difference(h.ahora));
      h.falloPush = null;
      h.adapter.rutas['GET /sync/cambios'] = (_) => json(200, _pagina());
      h.almacen
          .guardarEstado(EstadoSync(cursor: 'e1:1', rolDatos: 'ASISTENTE'));
      h.ahora = h.ahora.add(const Duration(minutes: 1));
      h.temporizadores.disparar(soloUnicos: true);
      await esperarHasta(() => h.almacen.operaciones().isEmpty);
      expect(h.almacen.operaciones(), isEmpty);
    });
  });

  group('I2: ventana diaria', () {
    test(
        'parte el hueco en tramos de <= 62 días y procesa también cargos y pagos',
        () async {
      h.almacen.guardarEstado(EstadoSync(
        cursor: 'e1:1', rolDatos: 'ASISTENTE',
        ventanaHasta: DateTime.utc(2027, 3, 20), // hoy + 100 d
        ultimaVentana: DateTime.utc(2026, 12, 9),
      ));
      final rangos = <(DateTime, DateTime)>[];
      h.adapter.rutas['GET /agenda/citas'] = (o) {
        final d = DateTime.parse(o.queryParameters['desde'] as String),
            a = DateTime.parse(o.queryParameters['hasta'] as String);
        rangos.add((d, a));
        return json(200, {
          'citas': [],
          'pacientes': [],
          'cargos': [
            {
              'id': 'cg${rangos.length}',
              'pacienteId': 'pac1',
              'tipo': 'ANTICIPO',
              'monto': '200.00',
              'estado': 'PENDIENTE',
              'version': 1
            }
          ],
          'pagos': [
            {
              'id': 'pg${rangos.length}',
              'cargoId': 'cg1',
              'monto': '50.00',
              'medio': 'EFECTIVO',
              'pagadoEn': '2026-12-09T15:00:00Z',
              'version': 1
            }
          ],
        });
      };
      await h.sync.refrescarVentana();
      expect(rangos.length, greaterThanOrEqualTo(2));
      for (final r in rangos) {
        expect(r.$2.difference(r.$1).inDays, lessThanOrEqualTo(62));
      }
      for (var i = 1; i < rangos.length; i++) {
        expect(rangos[i].$1, rangos[i - 1].$2,
            reason: 'sin huecos entre tramos');
      }
      expect(h.almacen.leer(Col.cargo, 'cg1'), isNotNull);
      expect(h.almacen.leer(Col.pago, 'pg1'), isNotNull);
    });

    test('un hueco muy grande hace la carga inicial en vez de muchas llamadas',
        () async {
      h.almacen.guardarEstado(EstadoSync(
          cursor: 'e1:1',
          rolDatos: 'ASISTENTE',
          ventanaHasta: DateTime.utc(2025, 1, 1),
          ultimaVentana: DateTime.utc(2026, 12, 9)));
      h.adapter.rutas['GET /sync/inicial'] =
          (_) => json(200, _pagina(cursor: 'e2:5'));
      await h.sync.refrescarVentana();
      expect(h.adapter.contar('GET /sync/inicial'), 1);
      expect(h.adapter.contar('GET /agenda/citas'), 0);
    });

    test(
        'RANGO_INVALIDO no se traga en silencio: el ciclo falla y queda el último fallo',
        () async {
      h.almacen.guardarEstado(EstadoSync(
          cursor: 'e1:1',
          rolDatos: 'ASISTENTE',
          ventanaHasta: DateTime.utc(2026, 12, 20),
          ultimaVentana: DateTime.utc(2026, 12, 9)));
      h.adapter.rutas['GET /sync/cambios'] = (_) => json(200, _pagina());
      h.adapter.rutas['GET /agenda/citas'] =
          (_) => json(422, {'statusCode': 422, 'codigo': 'RANGO_INVALIDO'});
      expect(await h.sync.sincronizar(), isFalse);
      expect(h.sync.ultimoFallo?.codigo, 'RANGO_INVALIDO');
    });

    test(
        'un fallo de red en la ventana no cuenta como error (se reintenta mañana)',
        () async {
      h.almacen.guardarEstado(EstadoSync(
          cursor: 'e1:1',
          rolDatos: 'ASISTENTE',
          ventanaHasta: DateTime.utc(2026, 12, 20),
          ultimaVentana: DateTime.utc(2026, 12, 9)));
      h.adapter.rutas['GET /sync/cambios'] = (_) => json(200, _pagina());
      h.adapter.rutas['GET /agenda/citas'] = (o) => sinRed(o);
      await h.sync.sincronizar();
      expect(h.sync.ultimoFallo?.tipo, isNot(FalloTipo.desconocido));
    });
  });

  group('I3: reaplicar un conflicto', () {
    Future<ConflictoSync> conflicto(
        List<Future<ResultadoComando> Function()> ops,
        {String codigo = 'VERSION_DESACTUALIZADA'}) async {
      for (final o in ops) {
        await sinEnviar(o);
      }
      h.responde = (op) =>
          {'opId': op['opId'], 'resultado': 'RECHAZADA', 'codigo': codigo};
      h.falloPush = null;
      await h.sync.empujar(forzar: true);
      h.responde = (op) => {'opId': op['opId'], 'resultado': 'APLICADA'};
      return h.almacen.conflictos().single;
    }

    test('aplica toda la lista en orden con la versión actual', () async {
      final c = await conflicto([
        () => h.cmd.confirmarCita('cita1', asistira: true, medio: 'LLAMADA'),
        () => h.cmd.atenderCita('cita1'),
      ]);
      h.falloPush = (o) => sinRed(o);
      final r = await h.cmd.reaplicar(c);
      expect(r.aplicadas, 2);
      expect(r.error, isNull);
      expect(h.almacen.operaciones().map((o) => o.tipo),
          ['CITA_CONFIRMAR', 'CITA_ATENDER']);
      expect(h.almacen.conflictos(), isEmpty);
    });

    test('conserva quitar sillón, fuera de horario y sobrecupo', () async {
      h.rol = Rol.encargada;
      final c = await conflicto([
        () => h.cmd.editarCita('cita1',
            quitarSillon: true, sobrecupoMotivo: 'urgencia'),
        () => h.cmd.reprogramarCita('cita1',
            inicio: DateTime.utc(2026, 12, 14, 15),
            confirmarFueraDeHorario: true),
      ]);
      h.falloPush = (o) => sinRed(o);
      await h.cmd.reaplicar(c);
      final ops = h.almacen.operaciones();
      expect(ops[0].datos.containsKey('sillonId'), isTrue);
      expect(ops[0].datos['sillonId'], isNull);
      expect(ops[0].datos['sobrecupo'], {'motivo': 'urgencia'});
      expect(ops[1].datos['confirmarFueraDeHorario'], isTrue);
    });

    test('un tipo no reaplicable (CITA_CREAR) no ofrece reaplicar', () async {
      final c = await conflicto([
        () => h.cmd.crearCita(
            id: 'nueva',
            pacienteId: 'pac1',
            doctorId: 'doc1',
            inicio: DateTime.utc(2026, 12, 14, 15),
            duracionMin: 30),
      ], codigo: 'SOLAPE_DOCTOR');
      expect(h.cmd.esReaplicable(c), isFalse);
      final r = await h.cmd.reaplicar(c);
      expect(r.aplicadas, 0);
      expect(r.noReaplicables, ['CITA_CREAR']);
      expect(h.almacen.conflictos(), hasLength(1)); // no se pierde el conflicto
    });

    test('ComandoInvalido (rol sin permiso) se captura y queda el conflicto',
        () async {
      h.rol = Rol.encargada;
      final c = await conflicto([
        () =>
            h.cmd.corregirEstado('cita1', estadoNuevo: 'CANCELADA', motivo: 'x')
      ]);
      h.rol = Rol.asistente;
      final r = await h.cmd.reaplicar(c);
      expect(r.error, 'ACCION_NO_PERMITIDA');
      expect(r.aplicadas, 0);
      expect(h.almacen.conflictos(), hasLength(1));
    });
  });

  group('I4 y M6: resultados desconocidos y rechazos del lote', () {
    test(
        'un resultado desconocido se reintenta con espera y no se reenvía en bucle',
        () async {
      h.falloPush = null;
      h.responde = (op) => {'opId': op['opId'], 'resultado': 'ALGO_NUEVO'};
      await sinEnviar(() => h.cmd.atenderCita('cita1'));
      h.lotes.clear();
      await h.sync.empujar(forzar: true);
      expect(h.lotes, hasLength(1));
      final op = h.almacen.operaciones().single;
      expect(op.intentos, greaterThan(0));
      expect(op.proximoIntento, isNotNull);
      expect(h.almacen.conflictos(), isEmpty);
    });

    test('ERROR_INTERNO es reintento con espera, no conflicto', () async {
      await sinEnviar(() => h.cmd.atenderCita('cita1'));
      final antes = h.almacen.operaciones().single.intentos;
      h.responde = (op) => {
            'opId': op['opId'],
            'resultado': 'RECHAZADA',
            'codigo': 'ERROR_INTERNO'
          };
      await h.sync.empujar(forzar: true);
      expect(h.almacen.conflictos(), isEmpty);
      final op = h.almacen.operaciones().single;
      expect(op.intentos, antes + 1);
      expect(op.proximoIntento, isNotNull);
    });

    test(
        'un 4xx de lote no reintentable pasa la operación a conflicto tras 3 rechazos',
        () async {
      await sinEnviar(() => h.cmd.atenderCita('cita1'));
      h.falloPush =
          (o) => json(422, {'statusCode': 422, 'codigo': 'LOTE_INVALIDO'});
      for (var i = 0; i < 2; i++) {
        await expectLater(
            h.sync.empujar(forzar: true), throwsA(isA<ApiFallo>()));
        expect(h.almacen.operaciones(), hasLength(1));
      }
      await h.sync.empujar(forzar: true);
      expect(h.almacen.operaciones(), isEmpty);
      expect(h.almacen.conflictos().single.codigo, 'LOTE_INVALIDO');
      expect(Cita(h.almacen.leer(Col.cita, 'cita1')!).estado,
          'AGENDADA'); // se deshizo lo optimista
    });

    test(
        'la sesión inválida o la baja de cuenta nunca cuentan como rechazo de la operación',
        () async {
      await sinEnviar(() => h.cmd.atenderCita('cita1'));
      for (final codigo in ['SESION_INVALIDA', 'CUENTA_DESACTIVADA']) {
        h.falloPush = (o) => json(401, {'statusCode': 401, 'codigo': codigo});
        for (var i = 0; i < 5; i++) {
          await expectLater(
              h.sync.empujar(forzar: true), throwsA(isA<ApiFallo>()));
        }
      }
      expect(h.almacen.operaciones(), hasLength(1));
      expect(h.almacen.conflictos(), isEmpty);
    });
  });

  group('I5: borrado coordinado con el trabajo en vuelo', () {
    test('detener espera el envío en curso y después no envía nada', () async {
      await sinEnviar(() => h.cmd.atenderCita('cita1'));
      final envio = h.sync.empujar(forzar: true);
      await h.sync.detener();
      await envio;
      h.lotes.clear();
      await h.sync.empujar(forzar: true);
      expect(h.lotes, isEmpty);
      expect(await h.sync.sincronizar(), isFalse);
    });

    test(
        'con los datos borrados un comando no dice "guardado": lanza y no encola',
        () async {
      h.almacen.disponibleFlag = false;
      expect(
          () => h.cmd.atenderCita('cita1'),
          throwsA(isA<ComandoInvalido>()
              .having((e) => e.codigo, 'codigo', 'DATOS_BORRADOS')));
    });

    test(
        'si se borran a mitad de un comando el resultado no es "guardadaLocal"',
        () async {
      h.falloPush = (o) {
        h.almacen.disponibleFlag = false; // la baja llegó mientras se enviaba
        return sinRed(o);
      };
      expect(() => h.cmd.atenderCita('cita1'), throwsA(isA<ComandoInvalido>()));
    });
  });

  group('B5, B6, B7: datos del servidor y llamadas', () {
    test('B5: ids que no son UUID se ignoran (paciente, cita, cargo)',
        () async {
      final h = AgendaHarness(idsEstrictos: true)..instalarRutas();
      h.almacen
          .guardarEstado(EstadoSync(cursor: 'e1:1', rolDatos: 'ASISTENTE'));
      h.adapter.rutas['GET /sync/cambios'] = (_) => json(
          200,
          _pagina(extra: {
            'citas': [
              {...h.cuerpoCitaServidor(version: 9), 'id': 'no-es-uuid'},
              {...h.cuerpoCitaServidor(version: 9), 'id': _uuid}
            ],
            'pacientes': [
              {'id': '../../x', 'version': 1}
            ],
          }));
      await h.sync.descargar();
      expect(h.almacen.leer(Col.cita, 'no-es-uuid'), isNull);
      expect(h.almacen.leer(Col.cita, _uuid), isNotNull);
      expect(h.almacen.leer(Col.paciente, '../../x'), isNull);
    });

    test('B7: un servidor que siempre dice hayMas corta en un tope de páginas',
        () async {
      h.almacen
          .guardarEstado(EstadoSync(cursor: 'e1:1', rolDatos: 'ASISTENTE'));
      h.adapter.rutas['GET /sync/cambios'] =
          (_) => json(200, _pagina(hayMas: true));
      await expectLater(h.sync.descargar(), throwsA(isA<ApiFallo>()));
      expect(h.adapter.contar('GET /sync/cambios'),
          lessThanOrEqualTo(maxPaginasPull));
    });

    test('B7: Retry-After enorme se limita a 1 hora', () async {
      h.falloPush = (o) =>
          ResponseBody.fromString('{"codigo":"REINTENTAR"}', 503, headers: {
            'retry-after': ['999999'],
            Headers.contentTypeHeader: [Headers.jsonContentType],
          });
      await h.cmd.atenderCita('cita1');
      final op = h.almacen.operaciones().single;
      expect(op.proximoIntento!.difference(h.ahora), const Duration(hours: 1));
    });

    test(
        'B7: una respuesta con forma inesperada es un fallo de sincronización, no una excepción de tipos',
        () async {
      h.almacen
          .guardarEstado(EstadoSync(cursor: 'e1:1', rolDatos: 'ASISTENTE'));
      h.adapter.rutas['GET /sync/cambios'] =
          (_) => json(200, ['no', 'es', 'un', 'objeto']);
      await expectLater(h.sync.descargar(), throwsA(isA<ApiFallo>()));
      h.falloPush = null;
      h.responde = (op) => {'opId': op['opId'], 'resultado': 'APLICADA'};
      h.adapter.rutas['POST /sync/operaciones'] =
          (_) => json(200, {'resultados': 5});
      await h.cmd.atenderCita('cita1');
      expect(h.almacen.operaciones(),
          hasLength(1)); // sigue pendiente, sin excepción
    });

    test('B6: todas las llamadas de agenda llevan X-Dispositivo-Id', () async {
      h.almacen.guardarEstado(EstadoSync(
          cursor: 'e1:1',
          rolDatos: 'ASISTENTE',
          ventanaHasta: DateTime.utc(2026, 12, 20),
          ultimaVentana: DateTime.utc(2026, 12, 9)));
      h.adapter.rutas['GET /agenda/citas'] = (_) =>
          json(200, {'citas': [], 'pacientes': [], 'cargos': [], 'pagos': []});
      h.adapter.rutas['GET /pacientes'] = (_) => json(200, <dynamic>[]);
      h.adapter.rutas['GET /pacientes/p1/ficha'] = (_) => json(200, {});
      h.adapter.rutas['POST /sync/incidentes'] = (_) => sinCuerpo(204);
      await h.sync.refrescarVentana();
      await h.sync.api.buscarPacientes('ana');
      await h.sync.api.ficha('p1');
      await h.sync.api.incidente({'tipo': 'X'});
      for (final p
          in h.adapter.peticiones.where((p) => p.path != '/sync/operaciones')) {
        expect(p.headers['X-Dispositivo-Id'], 'dispositivo-1', reason: p.path);
      }
    });
  });
}
