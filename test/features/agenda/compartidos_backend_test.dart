import 'dart:convert';
import 'dart:io';

import 'package:dentapp_mobile/features/agenda/domain/cobros.dart';
import 'package:dentapp_mobile/features/agenda/domain/modelos.dart';
import 'package:dentapp_mobile/features/agenda/domain/transiciones.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

Cita _cita(String estado, String inicio) => Cita({
      'id': 'c', 'version': 1, 'pacienteId': 'p', 'doctorId': 'd', 'inicio': inicio,
      'fin': DateTime.parse(inicio).add(const Duration(minutes: 30)).toIso8601String(), 'duracionMin': 30, 'estado': estado,
    });

/// Resultado de una acción según mi tabla local (OK o el código del servidor).
String _resultado(String estado, String accion, {DateTime? ahora, String inicio = '2026-12-10T15:00:00Z'}) {
  if (!{'AGENDADA', 'CONFIRMADA', 'ATENDIDA', 'NO_ASISTIO', 'CANCELADA'}.contains(estado)) return 'TRANSICION_INVALIDA';
  final c = _cita(estado, inicio);
  final a = accionesDeCita(c, Rol.doctor, ahora ?? DateTime.parse(inicio).add(const Duration(hours: 5)));
  switch (accion) {
    case 'CONFIRMAR':
      return puedeConfirmar(c) ? 'OK' : 'TRANSICION_INVALIDA';
    case 'ATENDER':
      return c.activa && a.puede(Accion.atender) ? 'OK' : c.activa ? 'DEMASIADO_PRONTO' : 'TRANSICION_INVALIDA';
    case 'NO_ASISTIO':
      return c.activa && a.puede(Accion.noAsistio) ? 'OK' : c.activa ? 'DEMASIADO_PRONTO' : 'TRANSICION_INVALIDA';
    case 'CANCELAR':
      return c.activa ? 'OK' : 'TRANSICION_INVALIDA';
    case 'EDITAR':
      return c.activa ? 'OK' : 'CITA_NO_EDITABLE';
    case 'REPROGRAMAR':
      return c.activa ? 'OK' : 'CITA_NO_EDITABLE';
  }
  return 'DESCONOCIDA';
}

void main() {
  final t = jsonDecode(File('docs/agenda/transiciones-casos.json').readAsStringSync()) as Map<String, dynamic>;
  final v = jsonDecode(File('docs/agenda/sync-vectores.json').readAsStringSync()) as Map<String, dynamic>;

  test('la tolerancia de no asistió es la compartida', () {
    expect(t['toleranciaNoAsistioMin'], 15);
  });

  group('transiciones (casos compartidos)', () {
    for (final c in t['acciones'] as List) {
      test('${c['estado']} + ${c['accion']} = ${c['resultado']}', () {
        // Las acciones de tiempo se prueban aparte: aquí la hora es siempre suficiente.
        expect(_resultado(c['estado'], c['accion']), c['resultado']);
      });
    }
    for (final c in t['tiempo'] as List) {
      test('hora: ${c['accion']} ahora=${c['ahora']} -> ${c['resultado']}', () {
        expect(_resultado('AGENDADA', c['accion'], ahora: DateTime.parse(c['ahora']), inicio: c['inicio']), c['resultado']);
      });
    }
    for (final c in t['correccion'] as List) {
      test('corregir ${c['desde']} -> ${c['hacia']}: ${c['resultado']}', () {
        final ok = correccionValida(c['desde'], c['hacia']);
        expect(ok ? 'OK' : 'TRANSICION_INVALIDA', c['resultado']);
      });
    }
  });

  group('vectores de sincronización', () {
    for (final x in v['uuidv5'] as List) {
      test('uuidv5 ${x['nombre']}', () {
        expect(const Uuid().v5(x['namespace'] as String, x['nombre'] as String), x['esperado']);
      });
    }
    test('el id del cargo usa uuidv5(opId, "cargo")', () {
      final e = (v['uuidv5'] as List).firstWhere((x) => x['nombre'] == 'cargo');
      expect(cargoIdDe(e['namespace'] as String), e['esperado']);
    });
  });
}
