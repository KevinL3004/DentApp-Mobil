import 'dart:convert';
import 'dart:typed_data';

import 'package:dentapp_mobile/core/crypto/cifrado_campos.dart';
import 'package:dentapp_mobile/core/crypto/codificador_documentos.dart';
import 'package:dentapp_mobile/features/agenda/data/almacen_agenda.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final cifra =
      CifradoCampos(Uint8List.fromList(List<int>.generate(32, (i) => i + 1)));
  final cod = CodificadorDocumentos(cifra);

  test(
      'un campo nuevo y desconocido se guarda cifrado (lista blanca, no lista negra)',
      () {
    final r = cod.codificar(
        'cita',
        'c1',
        {
          'id': 'c1',
          'estado': 'AGENDADA',
          'campoInventadoManana': 'dato sensible'
        },
        camposPlanos[Col.cita]!);
    expect(r.plano.keys, containsAll(['id', 'estado']));
    expect(r.plano.containsKey('campoInventadoManana'), isFalse);
    expect(jsonEncode(r.plano), isNot(contains('dato sensible')));
    expect(r.cifrado.keys, ['campoInventadoManana']);
    final ida = cod.decodificar('cita', 'c1', r.plano, r.cifrado);
    expect(ida['campoInventadoManana'], 'dato sensible');
  });

  test(
      'valores que no son texto (número, lista, mapa, bool) se serializan y se cifran',
      () {
    final r = cod.codificar(
        'paciente',
        'p1',
        {
          'id': 'p1',
          'edad': 41,
          'alergias': ['x', 'y'],
          'extra': {'a': 1},
          'flag': true
        },
        camposPlanos[Col.paciente]!);
    expect(r.cifrado.keys, containsAll(['edad', 'alergias', 'extra', 'flag']));
    final ida = cod.decodificar('paciente', 'p1', r.plano, r.cifrado);
    expect(ida['edad'], 41);
    expect(ida['alergias'], ['x', 'y']);
    expect(ida['extra'], {'a': 1});
    expect(ida['flag'], true);
  });

  test('los datos personales y de salud nunca quedan en claro', () {
    final paciente = cod.codificar(
        'paciente',
        'p1',
        {
          'id': 'p1',
          'version': 1,
          'nombres': 'Ana',
          'apellidos': 'Pérez',
          'telefono': '+50255551234',
          'fechaNacimiento': '1990-01-01',
          'nota': 'prefiere llamadas',
          'origenTexto': 'x',
          'campanaOrigen': 'y',
          'origenId': 'o1',
        },
        camposPlanos[Col.paciente]!);
    expect(paciente.plano.keys.toSet(), {'id', 'version', 'origenId'});
    final cita = cod.codificar(
        'cita',
        'c1',
        {
          'id': 'c1',
          'motivo': 'limpieza',
          'confirmacionJustificacion': 'j',
          'noAsistioJustificacion': 'n',
          'motivoCancelacionId': 'm',
          'motivoCancelacionTexto': 't',
          'sobrecupoMotivo': 's',
          'correccionMotivo': 'c',
          'inicio': '2026-12-10T15:00:00Z',
        },
        camposPlanos[Col.cita]!);
    expect(cita.plano.keys.toSet(), {'id', 'inicio'});
    final bloqueo = cod.codificar(
        'bloqueo',
        'b1',
        {
          'id': 'b1',
          'inicio': 'x',
          'fin': 'y',
          'tipo': 'OTRO',
          'motivoTexto': 'cita médica de Kevin'
        },
        camposPlanos[Col.bloqueo]!);
    expect(bloqueo.plano.containsKey('motivoTexto'), isFalse);
    expect(bloqueo.cifrado.keys, ['motivoTexto']);
    final usuario = cod.codificar(
        'usuario',
        'u1',
        {'id': 'u1', 'nombre': 'Dra. López', 'rol': 'DOCTOR', 'activo': true},
        camposPlanos[Col.usuario]!);
    expect(usuario.plano.containsKey('nombre'), isFalse);
    expect(usuario.plano['rol'], 'DOCTOR');
    final cargo = cod.codificar(
        'cargo',
        'g1',
        {
          'id': 'g1',
          'monto': '100.00',
          'ajusteMotivo': 'a',
          'exoneradoMotivo': 'e',
          'anuladoMotivo': 'n'
        },
        camposPlanos[Col.cargo]!);
    expect(cargo.plano.keys.toSet(), {'id', 'monto'});
    final pago = cod.codificar(
        'pago',
        'x1',
        {
          'id': 'x1',
          'monto': '10.00',
          'referencia': 'AB12',
          'anuladoMotivo': 'n'
        },
        camposPlanos[Col.pago]!);
    expect(pago.plano.keys.toSet(), {'id', 'monto'});
  });

  test('las claves locales (_*) y busqueda nunca se guardan', () {
    final r = cod.codificar(
        'paciente',
        'p1',
        {'id': 'p1', '_pendiente': true, 'busqueda': 'ana perez 5555'},
        camposPlanos[Col.paciente]!);
    expect(r.plano.keys, ['id']);
    expect(r.cifrado, isEmpty);
  });

  test('un campo copiado a otro registro o a otro campo no autentica', () {
    final r = cod.codificar('paciente', 'p1', {'id': 'p1', 'nombres': 'Ana'},
        camposPlanos[Col.paciente]!);
    expect(() => cod.decodificar('paciente', 'p2', r.plano, r.cifrado),
        throwsA(isA<CifradoInvalido>()));
    expect(
        () => cod.decodificar(
            'paciente', 'p1', r.plano, {'apellidos': r.cifrado['nombres']}),
        throwsA(isA<CifradoInvalido>()));
  });
}
