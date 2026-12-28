import 'dart:convert';

import 'package:dentapp_mobile/core/network/api_error.dart';
import 'package:dentapp_mobile/core/platform/respaldo.dart';
import 'package:dentapp_mobile/features/agenda/data/agenda_datos.dart';
import 'package:dentapp_mobile/features/agenda/data/almacen_agenda.dart';
import 'package:dentapp_mobile/features/agenda/data/comandos.dart';
import 'package:dentapp_mobile/features/agenda/data/sync_service.dart';
import 'package:dentapp_mobile/features/agenda/domain/busqueda.dart';
import 'package:dentapp_mobile/features/agenda/domain/errores.dart';
import 'package:dentapp_mobile/features/agenda/domain/modelos.dart';
import 'package:dentapp_mobile/features/auth/auth_controller.dart';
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
    h.falloPush = (o) => sinRed(o);
    await f();
    h.falloPush = null;
  }

  group('contrato: cabeceras y rechazos repetidos', () {
    test('todo pull envía X-Dispositivo-Id igual al dispositivoId del push',
        () async {
      await h.cmd.atenderCita('cita1');
      final delPush = h.lotes.last['dispositivoId'];
      h.almacen.guardarEstado(EstadoSync(cursor: 'e:1', rolDatos: 'ASISTENTE'));
      final cabeceras = <Object?>[];
      h.adapter.rutas['GET /sync/cambios'] = (o) {
        cabeceras.add(o.headers['X-Dispositivo-Id']);
        return json(200, {'cursor': 'e:2', 'hayMas': false});
      };
      h.adapter.rutas['GET /sync/inicial'] = (o) {
        cabeceras.add(o.headers['X-Dispositivo-Id']);
        return json(200, {'cursor': 'e:2', 'siguiente': null});
      };
      await h.sync.descargar();
      h.almacen.guardarEstado(EstadoSync()); // sin cursor: carga inicial
      await h.sync.descargar();
      expect(
          cabeceras.length,
          greaterThanOrEqualTo(
              2)); // (un sync en segundo plano puede añadir otra)
      expect(cabeceras.toSet(), {delPush});
    });

    test(
        'un rechazo repetido (solo `codigo`, sin `detalle`) no rompe y la UI usa texto genérico',
        () async {
      await sinEnviar(() => h.cmd.atenderCita('cita1'));
      h.responde = (op) => {
            'opId': op['opId'],
            'resultado': 'RECHAZADA',
            'codigo': 'SOLAPE_DOCTOR'
          }; // replay
      await h.sync.empujar(forzar: true);
      final c = h.almacen.conflictos().single;
      expect(c.codigo, 'SOLAPE_DOCTOR');
      expect(c.detalle, isNull);
      expect(textoError(c.codigo, detalle: c.detalle),
          'Ese doctor ya tiene una cita en ese horario.');
    });

    test('la primera respuesta, con detalle, se conserva en el conflicto',
        () async {
      await sinEnviar(() => h.cmd.atenderCita('cita1'));
      final detalle = {
        'citas': [
          {
            'id': 'x',
            'inicio': '2026-12-11T15:00:00Z',
            'fin': '2026-12-11T15:30:00Z'
          }
        ],
        'sugerencias': []
      };
      h.responde = (op) => {
            'opId': op['opId'],
            'resultado': 'RECHAZADA',
            'codigo': 'SOLAPE_DOCTOR',
            'detalle': detalle
          };
      await h.sync.empujar(forzar: true);
      expect(h.almacen.conflictos().single.detalle, detalle);
    });
  });

  group('búsqueda de 3 a 50 caracteres', () {
    test('el índice local pide 3 caracteres, igual que el servidor', () {
      final idx = IndiceBusqueda([
        Paciente({
          'id': '1',
          'version': 1,
          'nombres': 'Ana',
          'apellidos': 'Pérez',
          'telefono': '+50255551234'
        })
      ]);
      expect(idx.buscar('an'), isEmpty);
      expect(idx.buscar('ana'), ['1']);
      expect(minimoBusqueda, 3);
    });

    test('al servidor nunca se manda una consulta de más de 50 caracteres',
        () async {
      Object? q;
      h.adapter.rutas['GET /pacientes'] = (o) {
        q = o.queryParameters['q'];
        return json(200, <dynamic>[]);
      };
      await h.sync.api.buscarPacientes('a' * 80);
      expect((q as String).length, 50);
    });
  });

  group('citas y bloqueos: horizonte y segundos', () {
    test(
        'más de 2 años en el futuro se rechaza en el teléfono con FECHA_FUERA_DE_RANGO',
        () async {
      final lejos = h.ahora.add(const Duration(days: 800));
      expect(
          () => h.cmd.crearCita(
              id: 'a',
              pacienteId: 'pac1',
              doctorId: 'doc1',
              inicio: lejos,
              duracionMin: 30),
          throwsA(isA<ComandoInvalido>()
              .having((e) => e.codigo, 'codigo', 'FECHA_FUERA_DE_RANGO')));
      expect(() => h.cmd.reprogramarCita('cita1', inicio: lejos),
          throwsA(isA<ComandoInvalido>()));
      h.rol = Rol.encargada;
      expect(
          () => h.cmd.crearBloqueo(
              id: 'b', inicio: h.ahora, fin: lejos, tipo: 'VACACIONES'),
          throwsA(isA<ComandoInvalido>()));
      expect(h.almacen.operaciones(), isEmpty);
    });

    test('inicio y fin siempre salen con segundos y milisegundos en 0',
        () async {
      h.rol = Rol.encargada;
      h.falloPush = (o) => sinRed(o);
      await h.cmd.crearCita(
          id: 'a',
          pacienteId: 'pac1',
          doctorId: 'doc1',
          inicio: DateTime.utc(2026, 12, 12, 15, 0, 37, 123),
          duracionMin: 30);
      await h.cmd.crearBloqueo(
          id: 'b',
          inicio: DateTime.utc(2026, 12, 12, 20, 0, 5),
          fin: DateTime.utc(2026, 12, 12, 22, 0, 59, 999),
          tipo: 'PERSONAL');
      for (final o in h.almacen.operaciones()) {
        for (final k in ['inicio', 'fin']) {
          final v = o.datos[k] as String?;
          if (v == null) continue;
          final t = DateTime.parse(v);
          expect(t.second, 0, reason: '${o.tipo}.$k');
          expect(t.millisecond, 0);
        }
      }
    });

    test('textos de los códigos nuevos', () {
      expect(textoError('FECHA_FUERA_DE_RANGO'), contains('2 años'));
      expect(textoError('RANGO_INVALIDO'), contains('hora de inicio'));
      expect(textoError('DEMASIADOS_DISPOSITIVOS'), contains('10 teléfonos'));
      expect(textoError('ERROR_INTERNO'), contains('de nuestro lado'));
    });
  });

  group('conflictos y anticipo al cancelar', () {
    test('atender, no asistió y cancelar limpian el conflicto de la cita',
        () async {
      for (final accion in [
        () => h.cmd.atenderCita('cita1'),
        () => h.cmd.noAsistio('cita1'),
        () => h.cmd.cancelarCita('cita1',
            canceladaPorClinica: false, motivoCancelacionId: 'm1'),
      ]) {
        h.almacen.guardar(Col.cita, {
          ...h.cuerpoCitaServidor(version: 1),
          'conflicto': 'SOLAPE_DOCTOR'
        });
        h.falloPush = (o) => sinRed(o);
        await accion();
        expect(Cita(h.almacen.leer(Col.cita, 'cita1')!).conflicto, isNull);
        for (final o in List.of(h.almacen.operaciones())) {
          h.almacen.quitarOperacion(o.opId);
        }
      }
    });

    test('cancelar por la clínica deja el anticipo intacto y no genera cobro',
        () async {
      h.rol = Rol.encargada;
      h.almacen.guardar(Col.cargo, {
        'id': 'ant',
        'pacienteId': 'pac1',
        'citaId': 'cita1',
        'tipo': 'ANTICIPO',
        'monto': '200.00',
        'estado': 'PENDIENTE',
        'version': 1
      });
      h.falloPush = (o) => sinRed(o);
      await h.cmd.cancelarCita('cita1',
          canceladaPorClinica: true, motivoCancelacionId: 'm1');
      expect(h.almacen.leer(Col.cargo, 'ant')!['estado'], 'PENDIENTE');
      expect(h.almacen.listar(Col.cargo), hasLength(1));
    });
  });

  group('rechazos del lote que no son de la operación', () {
    test(
        'DEMASIADOS_DISPOSITIVOS no pasa a conflicto y queda como último fallo',
        () async {
      await sinEnviar(() => h.cmd.atenderCita('cita1'));
      h.falloPush = (o) =>
          json(422, {'statusCode': 422, 'codigo': 'DEMASIADOS_DISPOSITIVOS'});
      for (var i = 0; i < 5; i++) {
        await expectLater(
            h.sync.empujar(forzar: true), throwsA(isA<ApiFallo>()));
      }
      expect(h.almacen.operaciones(), hasLength(1));
      expect(h.almacen.conflictos(), isEmpty);
      expect(h.sync.ultimoFallo?.codigo, 'DEMASIADOS_DISPOSITIVOS');
    });

    test('S2: un 403 (cambio de rol) no se atribuye a la operación', () async {
      await sinEnviar(() => h.cmd.atenderCita('cita1'));
      h.falloPush =
          (o) => json(403, {'statusCode': 403, 'codigo': 'ACCESO_DENEGADO'});
      for (var i = 0; i < 5; i++) {
        await expectLater(
            h.sync.empujar(forzar: true), throwsA(isA<ApiFallo>()));
      }
      expect(h.almacen.operaciones(), hasLength(1));
      expect(h.almacen.conflictos(), isEmpty);
    });

    test('S2: un 413 parte el lote en dos y no culpa a la primera operación',
        () async {
      for (var i = 0; i < 4; i++) {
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
      h.falloPush = (o) => (o.data as Map)['operaciones'].length > 2
          ? json(413, {'statusCode': 413})
          : json(200, {
              'resultados': [
                for (final x in (o.data as Map)['operaciones'])
                  {'opId': x['opId'], 'resultado': 'APLICADA'}
              ]
            });
      await h.sync.empujar(forzar: true);
      expect(h.almacen.operaciones(), isEmpty);
      expect(h.almacen.conflictos(), isEmpty);
    });

    test(
        'un 413 de una operación sola pasa a conflicto CUERPO_DEMASIADO_GRANDE',
        () async {
      await sinEnviar(() => h.cmd.atenderCita('cita1'));
      h.falloPush = (o) => json(413, {'statusCode': 413});
      await h.sync.empujar(forzar: true);
      expect(h.almacen.conflictos().single.codigo, 'CUERPO_DEMASIADO_GRANDE');
    });
  });

  group('incidentes', () {
    test(
        'operacionesPerdidas se limita a 1000 y tras un fallo no se insiste en cada ciclo',
        () async {
      h.seguro.datos[claveIncidentePendiente] = jsonEncode({
        'tipo': 'DATOS_LOCALES_DESCARTADOS',
        'motivo': 'LLAVE_PERDIDA',
        'operacionesPerdidas': 5000
      });
      Map? enviado;
      var llamadas = 0;
      h.adapter.rutas['POST /sync/incidentes'] = (o) {
        llamadas++;
        enviado = o.data as Map;
        return json(429, {'statusCode': 429, 'codigo': 'DEMASIADOS_INTENTOS'});
      };
      h.adapter.rutas['GET /sync/cambios'] =
          (_) => json(200, {'cursor': 'e:2', 'hayMas': false});
      h.almacen.guardarEstado(EstadoSync(cursor: 'e:1', rolDatos: 'ASISTENTE'));
      await h.sync.sincronizar();
      await h.sync.sincronizar();
      expect(enviado!['operacionesPerdidas'], 1000);
      expect(llamadas, 1,
          reason: 'la marca queda, pero no se reintenta en el siguiente ciclo');
      expect(h.seguro.datos.containsKey(claveIncidentePendiente), isTrue);
      h.ahora = h.ahora.add(const Duration(minutes: 20));
      h.adapter.rutas['POST /sync/incidentes'] = (_) => sinCuerpo(204);
      await h.sync.sincronizar();
      expect(h.seguro.datos.containsKey(claveIncidentePendiente), isFalse);
    });
  });

  group('Respaldo (O3 y C1)', () {
    tearDown(() {
      Respaldo.invocador = (r) async => null;
    });

    test(
        'cualquier error del canal se captura y devuelve false (no impide abrir la base)',
        () async {
      Respaldo.invocador =
          (r) async => throw StateError('Binding has not yet been initialized');
      expect(await Respaldo.excluir('/x'), isFalse);
    });

    test('si falla, reintenta una vez y deja un registro no sensible',
        () async {
      var llamadas = 0;
      final logs = <String>[];
      Respaldo.registro = logs.add;
      Respaldo.invocador = (r) async {
        llamadas++;
        return false;
      };
      expect(await Respaldo.excluirConReintento('/ruta/secreta'), isFalse);
      expect(llamadas, 2);
      expect(logs, hasLength(1));
      expect(logs.single, isNot(contains('secreta')));
    });

    test('si el segundo intento funciona, no registra fallo', () async {
      var n = 0;
      final logs = <String>[];
      Respaldo.registro = logs.add;
      Respaldo.invocador = (r) async => ++n == 2;
      expect(await Respaldo.excluirConReintento('/x'), isTrue);
      expect(logs, isEmpty);
    });
  });

  group('O1: las pantallas no conservan datos tras borrar', () {
    test(
        'al cerrar sesión, datosAgendaProvider e indiceBusquedaProvider se vacían',
        () async {
      final env = Entorno();
      env.datos.alBorrar = env.almacenAgenda.limpiar;
      final c = env.contenedor();
      addTearDown(c.dispose);
      env.sesionGuardada();
      env.adapter.rutas['POST /auth/logout'] = (_) => sinCuerpo(204);
      env.adapter.rutas['POST /auth/refresh'] = (_) => json(200, sesionJson());
      env.almacenAgenda.guardar(Col.paciente, {
        'id': 'p1',
        'version': 1,
        'nombres': 'Ana',
        'apellidos': 'P',
        'telefono': '+50255551234'
      });
      await c.read(authControllerProvider.notifier).iniciar();
      expect(c.read(datosAgendaProvider).paciente('p1'), isNotNull);
      expect(c.read(indiceBusquedaProvider).tamano, 1);
      await c.read(authControllerProvider.notifier).cerrarSesion();
      expect(c.read(datosAgendaProvider).paciente('p1'), isNull);
      expect(c.read(indiceBusquedaProvider).tamano, 0);
    });
  });
}
