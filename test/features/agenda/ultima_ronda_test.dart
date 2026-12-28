import 'package:dentapp_mobile/features/agenda/data/almacen_agenda.dart';
import 'package:dentapp_mobile/features/agenda/domain/alertas.dart';
import 'package:dentapp_mobile/features/agenda/domain/modelos.dart';
import 'package:dentapp_mobile/core/time/zona.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/agenda_harness.dart';
import '../../support/fakes.dart';

void main() {
  late AgendaHarness h;
  setUp(() {
    h = AgendaHarness(rol: Rol.encargada)..instalarRutas();
    h.sembrarBase();
    h.sembrarCita(estado: 'ATENDIDA');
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
  });

  group('I-A: corregir a CANCELADA envía canceladaPor', () {
    test(
        'cancela el paciente: canceladaPor PACIENTE, cobro de cancelación y anticipo anulado',
        () async {
      await h.cmd.corregirEstado('cita1',
          estadoNuevo: 'CANCELADA', motivo: 'error de registro');
      final op = h.almacen.operaciones().single;
      expect(op.datos['canceladaPor'], 'PACIENTE');
      final cita = Cita(h.almacen.leer(Col.cita, 'cita1')!);
      expect(cita.canceladaPor, 'PACIENTE');
      expect(h.almacen.leer(Col.cargo, 'ant')!['estado'], 'ANULADO');
      expect(
          h.almacen.listar(Col.cargo).where((c) => c['tipo'] == 'CANCELACION'),
          hasLength(1));
    });

    test(
        'cancela la clínica: canceladaPor CLINICA, sin cobro y el anticipo no cambia',
        () async {
      await h.cmd.corregirEstado('cita1',
          estadoNuevo: 'CANCELADA', motivo: 'error', canceladaPorClinica: true);
      expect(h.almacen.operaciones().single.datos['canceladaPor'], 'CLINICA');
      expect(h.almacen.leer(Col.cargo, 'ant')!['estado'], 'PENDIENTE');
      expect(h.almacen.listar(Col.cargo), hasLength(1));
    });

    test('otros estados no mandan canceladaPor', () async {
      await h.cmd
          .corregirEstado('cita1', estadoNuevo: 'AGENDADA', motivo: 'error');
      expect(h.almacen.operaciones().single.datos.containsKey('canceladaPor'),
          isFalse);
    });
  });

  test(
      'M-A: un 403 del lote no impide el pull: el cambio de rol se detecta y se hace la carga inicial',
      () async {
    await h.cmd.atenderCita('cita1');
    h.falloPush =
        (o) => json(403, {'statusCode': 403, 'codigo': 'ACCESO_DENEGADO'});
    h.almacen.guardarEstado(EstadoSync(cursor: 'e:1', rolDatos: 'DOCTOR'));
    h.adapter.rutas['GET /sync/cambios'] = (_) => json(409, {
          'statusCode': 409,
          'codigo': 'CURSOR_INVALIDO',
          'detalle': {'motivo': 'ROL_CAMBIADO'}
        });
    h.adapter.rutas['GET /sync/inicial'] =
        (_) => json(200, {'cursor': 'e:9', 'siguiente': null});
    expect(await h.sync.sincronizarForzado(forzar: true), isFalse);
    expect(h.adapter.contar('GET /sync/inicial'), 1);
    expect(h.sync.ultimoFallo?.statusCode, 403);
    expect(h.almacen.operaciones(), hasLength(1),
        reason: 'la operación sigue pendiente');
    expect(h.almacen.conflictos(), isEmpty);
  });

  group('M-B: operación ilegible descartada', () {
    test('la sincronización la descarta y deja un aviso para la persona',
        () async {
      h.almacen.ilegiblesPendientes.add('op:abc');
      h.adapter.rutas['GET /sync/cambios'] =
          (_) => json(200, {'cursor': 'e:2', 'hayMas': false});
      h.almacen.guardarEstado(EstadoSync(cursor: 'e:1', rolDatos: 'ASISTENTE'));
      await h.sync.sincronizar();
      expect(h.almacen.estado().descartadas, 1);
    });

    test('la campana muestra la alerta mientras haya descartes', () {
      Zona.inicializar();
      final a = calcularAlertas(
        ahora: DateTime.utc(2026, 12, 10, 14),
        zona: Zona.de(Zona.guatemala),
        rol: Rol.asistente,
        citas: const [],
        pacientes: const [],
        cargos: const [],
        pagos: const [],
        bloqueos: const [],
        usuarios: const [],
        sillones: const [],
        horarioClinica: const [],
        horariosDoctor: const {},
        conflictosSync: 0,
        conflictosSyncDetalle: const [],
        clinica: ClinicaCfg(const {}),
        cambiosDescartados: 2,
      );
      final x = a.singleWhere((e) => e.tipo == TipoAlerta.cambioDescartado);
      expect(x.titulo,
          'Un cambio guardado en este teléfono no se pudo leer y se descartó');
      expect(x.subtitulo, contains('Revisa'));
    });
  });
}
