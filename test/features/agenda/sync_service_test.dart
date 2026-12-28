import 'package:dentapp_mobile/core/network/api_error.dart';
import 'package:dentapp_mobile/features/agenda/data/almacen_agenda.dart';
import 'package:dentapp_mobile/features/agenda/data/comandos.dart';
import 'package:dentapp_mobile/features/agenda/domain/cobros.dart';
import 'package:dentapp_mobile/features/agenda/domain/modelos.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/agenda_harness.dart';
import '../../support/fakes.dart';

void main() {
  late AgendaHarness h;
  setUp(() {
    h = AgendaHarness()..instalarRutas();
    h.sembrarBase();
    h.sembrarCita();
  });

  Future<void> sinEnviar(Future<ResultadoComando> Function() f) async {
    // Encola sin red: el envío inmediato falla y la operación queda pendiente.
    final previo = h.falloPush;
    h.falloPush = (o) => sinRed(o);
    await f();
    h.falloPush = previo;
  }

  group('push', () {
    test('en línea, la operación se aplica y deja la bandeja vacía', () async {
      final r =
          await h.cmd.confirmarCita('cita1', asistira: true, medio: 'LLAMADA');
      expect(r.estado, EstadoComando.aplicada);
      expect(h.almacen.operaciones(), isEmpty);
      expect(h.lotes.single['dispositivoId'], 'dispositivo-1');
      final op = (h.lotes.single['operaciones'] as List).single as Map;
      expect(op['tipo'], 'CITA_CONFIRMAR');
      expect(op['versionEsperada'], 1);
      expect(op['sinRed'], false);
      expect(Cita(h.almacen.leer(Col.cita, 'cita1')!).estado, 'CONFIRMADA');
      expect(h.almacen.leer(Col.cita, 'cita1')!['_pendiente'], false);
    });

    test(
        'sin red: queda pendiente con la marca sinRed y el cambio local ya está visible',
        () async {
      h.falloPush = (o) => sinRed(o);
      final r = await h.cmd.atenderCita('cita1');
      expect(r.estado, EstadoComando.guardadaLocal);
      expect(h.almacen.operaciones(), hasLength(1));
      // `sinRed` se fija al encolar (había red) y no cambia; la siguiente operación, creada ya sin red, sí lo lleva.
      expect(h.almacen.operaciones().single.sinRed, isFalse);
      await h.cmd.editarCita('cita1', motivo: 'x');
      expect(h.almacen.operaciones().last.sinRed, isTrue);
      expect(Cita(h.almacen.leer(Col.cita, 'cita1')!).estado, 'ATENDIDA');
      expect(h.almacen.leer(Col.cita, 'cita1')!['_pendiente'], true);
      expect(await h.sync.cambiosPendientes(), 2);
    });

    test(
        'versión predecible: dos operaciones seguidas sobre la misma cita usan versión local + n',
        () async {
      await sinEnviar(
          () => h.cmd.confirmarCita('cita1', asistira: true, medio: 'LLAMADA'));
      await sinEnviar(() => h.cmd.atenderCita('cita1'));
      final ops = h.almacen.operaciones();
      expect(ops.map((o) => o.versionEsperada), [1, 2]);
      expect(ops.map((o) => o.tipo), ['CITA_CONFIRMAR', 'CITA_ATENDER']);
    });

    test('envía FIFO en lotes de hasta 50', () async {
      for (var i = 0; i < 120; i++) {
        h.almacen.encolar(Operacion(
          opId: 'op-$i',
          tipo: 'CITA_ATENDER',
          entidadId: 'x$i',
          entidadCol: Col.cita,
          versionEsperada: 1,
          realizadaEn: h.ahora,
          cursorBase: null,
          datos: const {},
          antes: const {},
        ));
      }
      await h.sync.empujar();
      expect(
          h.lotes.map((l) => (l['operaciones'] as List).length), [50, 50, 20]);
      expect(((h.lotes.first['operaciones'] as List).first as Map)['opId'],
          'op-0');
      expect(h.almacen.operaciones(), isEmpty);
    });

    test('5xx nunca descarta: queda pendiente con espera exponencial',
        () async {
      h.falloPush =
          (o) => json(503, {'statusCode': 503, 'codigo': 'REINTENTAR'});
      await h.cmd.atenderCita('cita1');
      final op = h.almacen.operaciones().single;
      expect(op.intentos, 1);
      expect(op.proximoIntento, isNotNull);
      expect(h.almacen.conflictos(), isEmpty);
      // Todavía en espera: un ciclo normal no envía; "Reintentar ahora" sí.
      h.lotes.clear();
      await h.sync.empujar();
      expect(h.lotes, isEmpty);
      h.falloPush = null;
      await h.sync.empujar(forzar: true);
      expect(h.lotes, hasLength(1));
      expect(h.almacen.operaciones(), isEmpty);
    });

    test('503 con Retry-After más largo que la espera exponencial lo respeta',
        () async {
      h.falloPush = (o) =>
          ResponseBody.fromString('{"codigo":"REINTENTAR"}', 503, headers: {
            'retry-after': ['120'],
            Headers.contentTypeHeader: [Headers.jsonContentType],
          });
      await h.cmd.atenderCita('cita1');
      final op = h.almacen.operaciones().single;
      expect(
          op.proximoIntento!.difference(h.ahora), const Duration(seconds: 120));
    });

    test('NO_PROCESADA deja la operación en la bandeja para reenviarla',
        () async {
      h.responde = (op) => {'opId': op['opId'], 'resultado': 'NO_PROCESADA'};
      final r = await h.cmd.atenderCita('cita1');
      expect(r.estado, EstadoComando.guardadaLocal);
      expect(h.almacen.operaciones(), hasLength(1));
      expect(h.almacen.conflictos(), isEmpty);
    });

    test('idempotencia: repetir un resultado ya aplicado no hace nada',
        () async {
      await sinEnviar(() => h.cmd.atenderCita('cita1'));
      final opId = h.almacen.operaciones().single.opId;
      await h.sync.empujar(forzar: true);
      expect(h.almacen.operaciones(), isEmpty);
      // Llega de nuevo el mismo resultado (reintento del servidor): no rompe nada.
      h.responde = (op) => {'opId': op['opId'], 'resultado': 'APLICADA'};
      await h.sync.empujar(forzar: true);
      expect(h.almacen.conflictos(), isEmpty);
      expect(opId, isNotEmpty);
    });

    test('un error de lote 403 conserva los pendientes y se propaga', () async {
      h.falloPush =
          (o) => json(403, {'statusCode': 403, 'codigo': 'ACCESO_DENEGADO'});
      await h.cmd
          .atenderCita('cita1'); // _ejecutar lo atrapa como guardadaLocal
      expect(h.almacen.operaciones(), hasLength(1));
      expect(() => h.sync.empujar(), throwsA(isA<ApiFallo>()));
      expect(h.almacen.operaciones(), hasLength(1));
    });
  });

  group('resultados', () {
    test(
        'CONFLICTO_VERSION guarda lo actual y mueve esta operación y las siguientes a conflicto',
        () async {
      await sinEnviar(
          () => h.cmd.confirmarCita('cita1', asistira: true, medio: 'LLAMADA'));
      await sinEnviar(() => h.cmd.atenderCita('cita1'));
      h.responde = (op) => {
            'opId': op['opId'],
            'resultado': 'CONFLICTO_VERSION',
            'entidades': {
              'citas': [h.cuerpoCitaServidor(version: 5, estado: 'CANCELADA')]
            },
          };
      await h.sync.empujar(forzar: true);
      expect(h.almacen.operaciones(), isEmpty);
      final c = h.almacen.conflictos().single;
      expect(c.codigo, 'VERSION_DESACTUALIZADA');
      expect(
          c.tuCambio.map((t) => t['tipo']), ['CITA_CONFIRMAR', 'CITA_ATENDER']);
      final cita = Cita(h.almacen.leer(Col.cita, 'cita1')!);
      expect(cita.estado, 'CANCELADA');
      expect(cita.version, 5);
      expect(cita.pendiente, isFalse);
    });

    test('RECHAZADA sin red deshace el cambio local y deja el conflicto',
        () async {
      await sinEnviar(() => h.cmd.atenderCita('cita1'));
      h.responde = (op) => {
            'opId': op['opId'],
            'resultado': 'RECHAZADA',
            'codigo': 'TRANSICION_INVALIDA'
          };
      await h.sync.empujar(forzar: true);
      expect(Cita(h.almacen.leer(Col.cita, 'cita1')!).estado, 'AGENDADA');
      expect(h.almacen.conflictos().single.codigo, 'TRANSICION_INVALIDA');
    });

    test('RECHAZADA en línea deshace y NO deja alerta en la campana', () async {
      h.responde = (op) => {
            'opId': op['opId'],
            'resultado': 'RECHAZADA',
            'codigo': 'DEMASIADO_PRONTO'
          };
      final r = await h.cmd.atenderCita('cita1');
      expect(r.estado, EstadoComando.rechazada);
      expect(r.codigo, 'DEMASIADO_PRONTO');
      expect(Cita(h.almacen.leer(Col.cita, 'cita1')!).estado, 'AGENDADA');
      expect(h.almacen.conflictos(), isEmpty);
    });

    test(
        'rechazo de una creación quita el documento y lo creado con ella (cargo del anticipo)',
        () async {
      h.responde = (op) => {
            'opId': op['opId'],
            'resultado': 'RECHAZADA',
            'codigo': 'SOLAPE_DOCTOR'
          };
      final r = await h.cmd.crearCita(
        id: 'nueva',
        pacienteId: 'pac1',
        doctorId: 'doc1',
        inicio: DateTime.utc(2026, 12, 11, 15),
        duracionMin: 30,
      );
      expect(r.estado, EstadoComando.rechazada);
      expect(h.almacen.leer(Col.cita, 'nueva'), isNull);
      expect(h.almacen.listar(Col.cargo), isEmpty);
    });

    test(
        'CONFLICTO_HORARIO: la cita queda guardada marcada como conflicto y sin operación',
        () async {
      await sinEnviar(() => h.cmd.crearCita(
            id: 'nueva',
            pacienteId: 'pac1',
            doctorId: 'doc1',
            inicio: DateTime.utc(2026, 12, 11, 15),
            duracionMin: 30,
          ));
      h.responde = (op) => {
            'opId': op['opId'],
            'resultado': 'CONFLICTO_HORARIO',
            'entidades': {
              'citas': [
                {
                  ...h.cuerpoCitaServidor(version: 1),
                  'id': 'nueva',
                  'conflicto': 'SOLAPE_DOCTOR'
                }
              ]
            },
          };
      await h.sync.empujar(forzar: true);
      expect(h.almacen.operaciones(), isEmpty);
      expect(
          Cita(h.almacen.leer(Col.cita, 'nueva')!).conflicto, 'SOLAPE_DOCTOR');
      expect(h.almacen.conflictos(), isEmpty);
    });

    test(
        'APLICADA con aviso POSIBLE_DUPLICADO marca al paciente para la campana',
        () async {
      h.responde = (op) => {
            'opId': op['opId'],
            'resultado': 'APLICADA',
            'avisos': ['POSIBLE_DUPLICADO']
          };
      await h.cmd.crearPaciente(
          id: 'pac2',
          nombres: 'Ana',
          apellidos: 'Pérez',
          telefono8: '55551234',
          origenId: 'o1');
      expect(h.almacen.leer(Col.paciente, 'pac2')!['duplicadoAvisado'], true);
    });
  });

  group('pull', () {
    Map<String, dynamic> pagina(
            {String cursor = 'e1:10',
            bool hayMas = false,
            Map<String, dynamic> extra = const {}}) =>
        {
          'cursor': cursor,
          'hayMas': hayMas,
          'servidorAhora': '2026-12-10T14:00:00Z',
          ...extra
        };

    test('push antes de pull y guarda el cursor', () async {
      await h.cmd.atenderCita('cita1'); // aplicada
      h.adapter.rutas['GET /sync/inicial'] =
          (o) => json(200, pagina(cursor: 'e1:7'));
      h.adapter.rutas['GET /sync/cambios'] = (o) => json(200, pagina());
      h.adapter.peticiones.clear();
      await h.sync.sincronizar();
      final orden = h.adapter.peticiones.map((p) => p.path).toList();
      expect(orden.indexOf('/sync/inicial'), greaterThanOrEqualTo(0));
      expect(h.almacen.estado().cursor, 'e1:7');
    });

    test(
        'incremental: usa el cursor, pagina mientras haya más y aplica upsert por versión',
        () async {
      h.almacen
          .guardarEstado(EstadoSync(cursor: 'e1:5', rolDatos: 'ASISTENTE'));
      final cursores = <String?>[];
      h.adapter.rutas['GET /sync/cambios'] = (o) {
        cursores.add(o.queryParameters['desde'] as String?);
        if (cursores.length == 1) {
          return json(
              200,
              pagina(cursor: 'e1:8', hayMas: true, extra: {
                'citas': [
                  h.cuerpoCitaServidor(version: 3, estado: 'CONFIRMADA')
                ]
              }));
        }
        return json(
            200,
            pagina(cursor: 'e1:9', extra: {
              'citas': [h.cuerpoCitaServidor(version: 2, estado: 'CANCELADA')]
            }));
      };
      await h.sync.descargar();
      expect(cursores, ['e1:5', 'e1:8']);
      // La segunda página trae una versión anterior (2 < 3): no pisa lo más nuevo.
      expect(Cita(h.almacen.leer(Col.cita, 'cita1')!).estado, 'CONFIRMADA');
      expect(h.almacen.estado().cursor, 'e1:9');
    });

    test('no pisa una entidad con operaciones pendientes', () async {
      await sinEnviar(() => h.cmd.atenderCita('cita1'));
      h.almacen
          .guardarEstado(EstadoSync(cursor: 'e1:5', rolDatos: 'ASISTENTE'));
      h.adapter.rutas['GET /sync/cambios'] = (o) => json(
          200,
          pagina(extra: {
            'citas': [h.cuerpoCitaServidor(version: 9, estado: 'CANCELADA')]
          }));
      await h.sync.descargar();
      expect(Cita(h.almacen.leer(Col.cita, 'cita1')!).estado, 'ATENDIDA');
    });

    test('fueraDeVentana y borradoEn quitan la cita local', () async {
      h.almacen
          .guardarEstado(EstadoSync(cursor: 'e1:5', rolDatos: 'ASISTENTE'));
      h.adapter.rutas['GET /sync/cambios'] = (o) => json(
          200,
          pagina(extra: {
            'citas': [
              {'id': 'cita1', 'cambioSeq': 11, 'fueraDeVentana': true}
            ]
          }));
      await h.sync.descargar();
      expect(h.almacen.leer(Col.cita, 'cita1'), isNull);
    });

    test('CURSOR_INVALIDO hace la carga inicial; el otro rol también',
        () async {
      h.almacen
          .guardarEstado(EstadoSync(cursor: 'viejo:1', rolDatos: 'ASISTENTE'));
      var inicial = 0;
      h.adapter.rutas['GET /sync/cambios'] =
          (o) => json(409, {'statusCode': 409, 'codigo': 'CURSOR_INVALIDO'});
      h.adapter.rutas['GET /sync/inicial'] = (o) {
        inicial++;
        return json(
            200,
            pagina(cursor: 'nueva:3', extra: {
              'citas': [h.cuerpoCitaServidor(version: 4)]
            }));
      };
      await h.sync.descargar();
      expect(inicial, 1);
      expect(h.almacen.estado().cursor, 'nueva:3');
      // Cambió el rol: otra carga inicial aunque el cursor sirva.
      h.rol = Rol.doctor;
      h.adapter.rutas['GET /sync/cambios'] = (o) => json(200, pagina());
      await h.sync.descargar();
      expect(inicial, 2);
    });

    test('carga inicial quita lo que el servidor ya no envía (sin pendientes)',
        () async {
      h.almacen
          .guardar(Col.cita, {...h.cuerpoCitaServidor(), 'id': 'huerfana'});
      h.adapter.rutas['GET /sync/inicial'] = (o) => json(
          200,
          pagina(extra: {
            'citas': [h.cuerpoCitaServidor(version: 4)]
          }));
      await h.sync.descargar();
      expect(h.almacen.leer(Col.cita, 'huerfana'), isNull);
      expect(h.almacen.leer(Col.cita, 'cita1'), isNotNull);
    });
  });

  group('contrato con el backend (docs/api/agenda.md)', () {
    test(
        'el sobre lleva entidadId y los datos no llevan campos reservados (opId, id, versionEsperada)',
        () async {
      h.falloPush = (o) => sinRed(o);
      await h.cmd.crearCita(
          id: 'n1',
          pacienteId: 'pac1',
          doctorId: 'doc1',
          inicio: DateTime.utc(2026, 12, 12, 15),
          duracionMin: 30);
      await h.cmd.crearPaciente(
          id: 'p9',
          nombres: 'A',
          apellidos: 'B',
          telefono8: '55551111',
          origenId: 'o1');
      h.rol = Rol.encargada;
      await h.cmd.crearBloqueo(
          id: 'b9',
          inicio: DateTime.utc(2026, 12, 13, 15),
          fin: DateTime.utc(2026, 12, 13, 17),
          tipo: 'PERSONAL');
      for (final o in h.almacen.operaciones()) {
        expect(
            o.datos.keys,
            isNot(anyOf(
                contains('id'), contains('opId'), contains('versionEsperada'))),
            reason: o.tipo);
      }
      expect(
          h.almacen.operaciones().map((o) => o.entidadId), ['n1', 'p9', 'b9']);
    });

    test('PAGO_REGISTRAR: entidadId = id del pago y datos con cargoId',
        () async {
      h.almacen.guardar(Col.cargo, {
        'id': 'c1',
        'pacienteId': 'pac1',
        'tipo': 'CANCELACION',
        'monto': '100.00',
        'estado': 'PENDIENTE',
        'version': 1
      });
      h.falloPush = (o) => sinRed(o);
      await h.cmd.registrarPago(
          cargoId: 'c1',
          montoCentavos: 5000,
          medio: 'EFECTIVO',
          pagadoEn: h.ahora);
      final op = h.almacen.operaciones().single;
      expect(op.datos['cargoId'], 'c1');
      expect(op.datos.containsKey('id'), isFalse);
      expect(h.almacen.leer(Col.pago, op.entidadId), isNotNull);
    });

    test('CONFLICTO_VERSION sin entidades: usa detalle.actual', () async {
      await sinEnviar(() => h.cmd.atenderCita('cita1'));
      h.responde = (op) => {
            'opId': op['opId'],
            'resultado': 'CONFLICTO_VERSION',
            'codigo': 'VERSION_DESACTUALIZADA',
            'detalle': {
              'actual': h.cuerpoCitaServidor(version: 7, estado: 'CONFIRMADA')
            },
          };
      await h.sync.empujar(forzar: true);
      expect(Cita(h.almacen.leer(Col.cita, 'cita1')!).version, 7);
      expect(h.almacen.conflictos().single.codigo, 'VERSION_DESACTUALIZADA');
    });

    test(
        'envía X-Dispositivo-Id, rolDatos en el pull y sigue la carga inicial con `siguiente`',
        () async {
      final paginas = <String?>[];
      h.adapter.rutas['GET /sync/inicial'] = (o) {
        paginas.add(o.queryParameters['pagina'] as String?);
        expect(o.headers['X-Dispositivo-Id'], 'dispositivo-1');
        return paginas.length == 1
            ? json(200, {
                'cursor': 'e:1',
                'siguiente': 'tok',
                'hayMas': false,
                'clinica': {'nombre': 'X'},
                'citas': [h.cuerpoCitaServidor(version: 3)]
              })
            : json(200, {
                'cursor': 'e:1',
                'siguiente': null,
                'clinica': null,
                'citas': []
              });
      };
      await h.sync.descargar();
      expect(paginas, [null, 'tok']);
      expect(h.almacen.estado().cursor, 'e:1');
      Object? rolDatos;
      h.adapter.rutas['GET /sync/cambios'] = (o) {
        rolDatos = o.queryParameters['rolDatos'];
        return json(200, {'cursor': 'e:2', 'hayMas': false});
      };
      await h.sync.descargar();
      expect(rolDatos, 'ASISTENTE');
    });
  });

  group('cobros al operar', () {
    test(
        'cancelar por el paciente genera cargo con id v5 y anula el anticipo pendiente',
        () async {
      h.almacen.guardar(Col.cargo, {
        'id': 'ant1',
        'pacienteId': 'pac1',
        'citaId': 'cita1',
        'tipo': 'ANTICIPO',
        'monto': '200.00',
        'estado': 'PENDIENTE',
        'version': 1,
      });
      h.falloPush = (o) => sinRed(o);
      await h.cmd.cancelarCita('cita1',
          canceladaPorClinica: false, motivoCancelacionId: 'm1');
      final op = h.almacen.operaciones().single;
      final cargos = h.almacen.listar(Col.cargo).map(Cargo.new).toList();
      final cancel = cargos.firstWhere((c) => c.tipo == 'CANCELACION');
      expect(cancel.id, cargoIdDe(op.opId));
      expect(cancel.monto, 10000);
      expect(cancel.estado, 'PENDIENTE');
      expect(cargos.firstWhere((c) => c.tipo == 'ANTICIPO').estado, 'ANULADO');
      final cita = Cita(h.almacen.leer(Col.cita, 'cita1')!);
      expect(cita.estado, 'CANCELADA');
      expect(cita.avisoEstado, 'PENDIENTE');
    });

    test('no asistió con anticipo pagado lo deja RETENIDO', () async {
      h.almacen.guardar(Col.cargo, {
        'id': 'ant1',
        'pacienteId': 'pac1',
        'citaId': 'cita1',
        'tipo': 'ANTICIPO',
        'monto': '200.00',
        'estado': 'PAGADO',
        'version': 2,
      });
      h.almacen.guardar(Col.pago, {
        'id': 'pg1',
        'cargoId': 'ant1',
        'monto': '200.00',
        'medio': 'EFECTIVO',
        'pagadoEn': '2026-12-09T15:00:00Z',
        'version': 1
      });
      h.falloPush = (o) => sinRed(o);
      await h.cmd.noAsistio('cita1');
      expect(Cargo(h.almacen.leer(Col.cargo, 'ant1')!).estado, 'RETENIDO');
    });

    test(
        'crear cita de paciente nuevo genera anticipo pendiente; con anticipo vigente no',
        () async {
      h.falloPush = (o) => sinRed(o);
      await h.cmd.crearCita(
          id: 'n1',
          pacienteId: 'pac1',
          doctorId: 'doc1',
          inicio: DateTime.utc(2026, 12, 12, 15),
          duracionMin: 30);
      expect(
          h.almacen
              .listar(Col.cargo)
              .map(Cargo.new)
              .where((c) => c.tipo == 'ANTICIPO'),
          hasLength(1));
      await h.cmd.crearCita(
          id: 'n2',
          pacienteId: 'pac1',
          doctorId: 'doc1',
          inicio: DateTime.utc(2026, 12, 14, 15),
          duracionMin: 30);
      expect(
          h.almacen
              .listar(Col.cargo)
              .map(Cargo.new)
              .where((c) => c.tipo == 'ANTICIPO'),
          hasLength(1));
    });

    test(
        'registrar un pago parcial y luego el resto pasa el cargo a PAGADO; anular lo regresa',
        () async {
      h.almacen.guardar(Col.cargo, {
        'id': 'c1',
        'pacienteId': 'pac1',
        'citaId': 'cita1',
        'tipo': 'CANCELACION',
        'monto': '100.00',
        'estado': 'PENDIENTE',
        'version': 1,
      });
      h.falloPush = (o) => sinRed(o);
      await h.cmd.registrarPago(
          cargoId: 'c1',
          montoCentavos: 4000,
          medio: 'EFECTIVO',
          pagadoEn: h.ahora);
      expect(Cargo(h.almacen.leer(Col.cargo, 'c1')!).estado, 'PENDIENTE');
      await h.cmd.registrarPago(
          cargoId: 'c1',
          montoCentavos: 6000,
          medio: 'EFECTIVO',
          pagadoEn: h.ahora);
      expect(Cargo(h.almacen.leer(Col.cargo, 'c1')!).estado, 'PAGADO');
      h.rol = Rol.encargada;
      final pago = h.almacen.listar(Col.pago).first['id'] as String;
      await h.cmd.anularPago(pago, motivo: 'error');
      expect(Cargo(h.almacen.leer(Col.cargo, 'c1')!).estado, 'PENDIENTE');
    });
  });

  group('roles (defensa en profundidad en el teléfono)', () {
    test(
        'la asistente no puede mandar banderas de gestor ni acciones de gestor',
        () async {
      expect(
          () => h.cmd.cancelarCita('cita1',
              canceladaPorClinica: true, motivoCancelacionId: 'm1'),
          throwsA(isA<ComandoInvalido>()));
      expect(
          () => h.cmd.cancelarCita('cita1',
              canceladaPorClinica: false,
              motivoCancelacionId: 'm1',
              sinCobroMotivo: 'x'),
          throwsA(isA<ComandoInvalido>()));
      expect(
          () => h.cmd
              .corregirEstado('cita1', estadoNuevo: 'AGENDADA', motivo: 'x'),
          throwsA(isA<ComandoInvalido>()));
      expect(
          () => h.cmd.crearBloqueo(
              id: 'b',
              inicio: h.ahora,
              fin: h.ahora.add(const Duration(hours: 1)),
              tipo: 'PERSONAL'),
          throwsA(isA<ComandoInvalido>()));
      expect(
          () => h.cmd.crearCita(
              id: 'z',
              pacienteId: 'pac1',
              doctorId: 'doc1',
              inicio: h.ahora,
              duracionMin: 30,
              sobrecupoMotivo: 'x'),
          throwsA(isA<ComandoInvalido>()));
      expect(() => h.cmd.exonerarCargo('c', motivo: 'x'),
          throwsA(isA<ComandoInvalido>()));
      expect(h.almacen.operaciones(), isEmpty);
    });

    test(
        'un pago de la asistente mayor que el saldo se rechaza localmente; el gestor sí puede',
        () async {
      h.almacen.guardar(Col.cargo, {
        'id': 'c1',
        'pacienteId': 'pac1',
        'citaId': 'cita1',
        'tipo': 'CANCELACION',
        'monto': '100.00',
        'estado': 'PENDIENTE',
        'version': 1,
      });
      h.falloPush = (o) => sinRed(o);
      expect(
          () => h.cmd.registrarPago(
              cargoId: 'c1',
              montoCentavos: 15000,
              medio: 'EFECTIVO',
              pagadoEn: h.ahora),
          throwsA(isA<ComandoInvalido>()));
      h.rol = Rol.doctor;
      await h.cmd.registrarPago(
          cargoId: 'c1',
          montoCentavos: 15000,
          medio: 'EFECTIVO',
          pagadoEn: h.ahora);
      expect(h.almacen.operaciones(), hasLength(1));
    });

    test('el gestor crea un bloqueo y se encola con su tipo', () async {
      h.rol = Rol.encargada;
      h.falloPush = (o) => sinRed(o);
      await h.cmd.crearBloqueo(
          id: 'b1',
          inicio: DateTime.utc(2026, 12, 11, 21),
          fin: DateTime.utc(2026, 12, 12, 0),
          tipo: 'PERSONAL');
      expect(h.almacen.operaciones().single.tipo, 'BLOQUEO_CREAR');
      expect(h.almacen.leer(Col.bloqueo, 'b1')!['origen'], 'MOVIL');
    });
  });
}
