import 'dart:async';

import 'package:dentapp_mobile/features/agenda/data/agenda_api.dart';
import 'package:dentapp_mobile/features/agenda/data/almacen_agenda.dart';
import 'package:dentapp_mobile/features/agenda/data/comandos.dart';
import 'package:dentapp_mobile/features/agenda/data/sync_service.dart';
import 'package:dentapp_mobile/features/agenda/domain/modelos.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/agenda_harness.dart';
import '../../support/almacen_memoria.dart';
import '../../support/fakes.dart';

class AlmacenContador extends AlmacenMemoria {
  int llamadasOperaciones = 0;
  @override
  List<Operacion> operaciones() {
    llamadasOperaciones++;
    return super.operaciones();
  }
}

String _id(int i) => '00000000-0000-4000-8000-${i.toString().padLeft(12, '0')}';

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

  test(
      'M1: aplicar una página de 60 citas consulta la bandeja una sola vez, no por documento',
      () async {
    final alm = AlmacenContador();
    final sync = SyncService.sinValidarIds(
      almacen: alm,
      api: AgendaApi(h.dio, dispositivoId: () async => 'd'),
      dispositivoId: () async => 'd',
      rolActual: () => 'ASISTENTE',
      seguro: h.seguro,
      ahora: () => h.ahora,
    );
    alm.guardarEstado(EstadoSync(cursor: 'e:1', rolDatos: 'ASISTENTE'));
    h.adapter.rutas['GET /sync/cambios'] = (_) => json(200, {
          'cursor': 'e:2',
          'hayMas': false,
          'citas': [
            for (var i = 0; i < 60; i++)
              {...h.cuerpoCitaServidor(version: 2), 'id': _id(i)}
          ],
        });
    await sync.descargar();
    expect(alm.listar(Col.cita), hasLength(60));
    expect(alm.llamadasOperaciones, lessThanOrEqualTo(3));
  });

  test('M3: editar un paciente sin versión no falla con TypeError', () async {
    h.almacen.guardar(Col.paciente, {
      'id': 'sinv',
      'nombres': 'Ana',
      'apellidos': 'P',
      'telefono': '+50255551234'
    });
    h.falloPush = (o) => sinRed(o);
    await h.cmd.editarPaciente('sinv', {'nota': 'x'});
    expect(h.almacen.operaciones().single.versionEsperada, 0);
    expect(Paciente(h.almacen.leer(Col.paciente, 'sinv')!).version, 1);
  });

  test(
      'M4: "Reintentar ahora" durante un sync en curso encadena un ciclo forzado al terminar',
      () async {
    await sinEnviar(() =>
        h.cmd.atenderCita('cita1')); // queda en espera (proximoIntento futuro)
    h.almacen.guardarEstado(EstadoSync(cursor: 'e1:1', rolDatos: 'ASISTENTE'));
    final liberar = Completer<void>();
    h.adapter.rutas['GET /sync/cambios'] = (_) async {
      await liberar.future;
      return json(200, {'cursor': 'e1:2', 'hayMas': false});
    };
    h.lotes.clear();
    final enCurso =
        h.sync.sincronizar(); // normal: respeta la espera, se queda en el pull
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(h.lotes, isEmpty);
    final forzado = h.sync.sincronizarForzado(forzar: true);
    liberar.complete();
    await enCurso;
    await forzado;
    expect(h.lotes, isNotEmpty,
        reason: 'el ciclo forzado envió lo que estaba en espera');
    expect(h.almacen.operaciones(), isEmpty);
  });

  test(
      'M5: la carga inicial depura usuarios, sillones, catálogo y horarios que ya no vienen',
      () async {
    h.almacen.guardar(Col.sillon, {
      'id': 's-viejo',
      'nombre': 'Sillón viejo',
      'activo': true,
      'version': 1
    });
    h.almacen.guardar(Col.sillon, {
      'id': 's-vigente',
      'nombre': 'Sillón 1',
      'activo': true,
      'version': 1
    });
    h.almacen.guardar(Col.usuario,
        {'id': 'u-baja', 'nombre': 'Baja', 'rol': 'ASISTENTE', 'activo': true});
    h.almacen.guardar(Col.horario,
        {'id': 'h-viejo', 'doctorId': 'doc-x', 'dias': [], 'version': 1});
    h.adapter.rutas['GET /sync/inicial'] = (_) => json(200, {
          'cursor': 'e:1',
          'siguiente': null,
          'usuarios': [
            {
              'id': 'doc1',
              'nombre': 'Dra. López',
              'rol': 'DOCTOR',
              'activo': true
            }
          ],
          'sillones': [
            {
              'id': 's-vigente',
              'nombre': 'Sillón 1',
              'activo': true,
              'version': 2
            }
          ],
          'catalogo': [
            {
              'id': 'm1',
              'catalogo': 'MOTIVO_CANCELACION',
              'codigo': 'TRABAJO',
              'nombre': 'Trabajo',
              'activo': true
            }
          ],
          'horarios': [],
        });
    await h.sync.descargar();
    expect(h.almacen.leer(Col.sillon, 's-viejo'), isNull);
    expect(h.almacen.leer(Col.sillon, 's-vigente'), isNotNull);
    expect(h.almacen.leer(Col.usuario, 'u-baja'), isNull);
    expect(h.almacen.leer(Col.horario, 'h-viejo'), isNull);
    expect(h.almacen.leer(Col.usuario, 'doc1'), isNotNull);
    expect(h.almacen.leer(Col.catalogo, 'm1'), isNotNull);
    expect(h.almacen.leer(Col.clinica, 'clinica'), isNotNull,
        reason: 'la clínica no se depura');
  });

  test(
      'M7: PAGO_REGISTRAR rechazado arrastra a otro PAGO_REGISTRAR del mismo cargo pero no a otros cargos',
      () async {
    h.almacen.guardar(Col.cargo, {
      'id': 'cg1',
      'pacienteId': 'pac1',
      'citaId': 'cita1',
      'tipo': 'CANCELACION',
      'monto': '100.00',
      'estado': 'PENDIENTE',
      'version': 1
    });
    h.almacen.guardar(Col.cargo, {
      'id': 'cg2',
      'pacienteId': 'pac1',
      'citaId': 'cita1',
      'tipo': 'CANCELACION',
      'monto': '100.00',
      'estado': 'PENDIENTE',
      'version': 1
    });
    await sinEnviar(() => h.cmd.registrarPago(
        cargoId: 'cg1',
        montoCentavos: 3000,
        medio: 'EFECTIVO',
        pagadoEn: h.ahora));
    await sinEnviar(() => h.cmd.registrarPago(
        cargoId: 'cg2',
        montoCentavos: 1000,
        medio: 'EFECTIVO',
        pagadoEn: h.ahora));
    await sinEnviar(() => h.cmd.registrarPago(
        cargoId: 'cg1',
        montoCentavos: 2000,
        medio: 'EFECTIVO',
        pagadoEn: h.ahora));
    final primera = h.almacen.operaciones().first.opId;
    h.responde = (op) => op['opId'] == primera
        ? {
            'opId': op['opId'],
            'resultado': 'RECHAZADA',
            'codigo': 'CARGO_NO_EDITABLE'
          }
        : {'opId': op['opId'], 'resultado': 'APLICADA'};
    await h.sync.empujar(forzar: true);
    final c = h.almacen.conflictos().single;
    expect(c.tuCambio, hasLength(2), reason: 'los dos pagos del cargo 1');
    expect(
        c.tuCambio.map((t) => (t['datos'] as Map)['cargoId']), ['cg1', 'cg1']);
    expect(h.almacen.operaciones(), isEmpty,
        reason: 'el pago del cargo 2 sí se aplicó');
  });
}
