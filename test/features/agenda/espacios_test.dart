import 'dart:convert';
import 'dart:io';

import 'package:dentapp_mobile/core/time/zona.dart';
import 'package:dentapp_mobile/features/agenda/domain/espacios.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime _d(String s) => DateTime.parse(s).toUtc();
List<DiaHorario> _h(dynamic l) => (l as List).map((e) => DiaHorario.fromJson(e as Map<String, dynamic>)).toList();

EntradaEspacios _entrada(Map<String, dynamic> e, Map<String, dynamic> horarios) {
  return EntradaEspacios(
    fecha: DateTime.parse('${e['fecha']}T00:00:00Z'),
    zona: Zona.de(e['zona'] as String),
    doctores: List<String>.from(e['doctores'] as List),
    horarioClinica: _h(horarios[e['horarioClinica']]),
    horariosDoctor: {
      for (final en in (e['horariosDoctor'] as Map<String, dynamic>).entries) en.key: _h(horarios[en.value]),
    },
    bloqueos: [
      for (final b in e['bloqueos'] as List)
        BloqueoEsp(doctorId: b['doctorId'] as String?, inicio: _d(b['inicio']), fin: _d(b['fin'])),
    ],
    citas: [
      for (final c in e['citas'] as List)
        CitaEsp(doctorId: c['doctorId'], inicio: _d(c['inicio']), fin: _d(c['fin']), estado: c['estado']),
    ],
    ahora: e['ahora'] == null ? null : _d(e['ahora']),
    duracionMin: e['duracionMin'] as int?,
  );
}

List<List<String>> _fmt(List<Intervalo> l) =>
    l.map((i) => [i.inicio.toIso8601String().replaceAll('.000Z', 'Z'), i.fin.toIso8601String().replaceAll('.000Z', 'Z')]).toList();

void main() {
  Zona.inicializar();
  final raiz = jsonDecode(File('docs/agenda/espacios-casos.json').readAsStringSync()) as Map<String, dynamic>;
  final horarios = raiz['horarios'] as Map<String, dynamic>;

  group('casos compartidos con el backend', () {
    for (final c in raiz['casos'] as List) {
      test(c['nombre'] as String, () {
        final esperado = c['esperado'] as Map<String, dynamic>;
        final r = calcularEspacios(_entrada(c['entrada'] as Map<String, dynamic>, horarios));
        for (final en in (esperado['porDoctor'] as Map<String, dynamic>).entries) {
          final got = r.porDoctor[en.key]!;
          expect(got.cerrado, en.value['cerrado'], reason: '${en.key} cerrado');
          expect(_fmt(got.huecos), en.value['huecos'], reason: '${en.key} huecos');
          expect(_fmt(got.tramos), en.value['tramos'], reason: '${en.key} tramos');
        }
        expect(
          r.todos.map((t) => {'inicio': _fmt([t.tramo]).first[0], 'fin': _fmt([t.tramo]).first[1], 'doctorIds': t.doctorIds}).toList(),
          esperado['todos'],
        );
        expect(r.citasActivas, esperado['citasActivas']);
        expect(r.hayLibres, esperado['hayLibres']);
        expect(r.estadoDia.name.toUpperCase(), esperado['estadoDia']);
      });
    }
  });

  group('fuera de horario', () {
    for (final c in raiz['fueraDeHorario'] as List) {
      test(c['nombre'] as String, () {
        final base = EntradaEspacios(
          fecha: DateTime.parse('${c['fecha']}T00:00:00Z'),
          zona: Zona.de(Zona.guatemala),
          doctores: [c['doctorId']],
          horarioClinica: _h(horarios['estandar']),
          bloqueos: [
            for (final b in c['bloqueos'] as List)
              BloqueoEsp(doctorId: b['doctorId'] as String?, inicio: _d(b['inicio']), fin: _d(b['fin'])),
          ],
        );
        final m = motivosFueraDeHorario(
            base: base, doctorId: c['doctorId'], inicio: _d(c['inicio']), fin: _d(c['fin']));
        expect(m.map((e) => e.name.toUpperCase()).toList(), c['motivos']);
      });
    }
  });

  group('sugerencias y sillones', () {
    final base = EntradaEspacios(
      fecha: DateTime.utc(2026, 12, 10),
      zona: Zona.de(Zona.guatemala),
      doctores: const ['d1'],
      horarioClinica: _h(horarios['estandar']),
      citas: [CitaEsp(doctorId: 'd1', inicio: _d('2026-12-10T14:00:00Z'), fin: _d('2026-12-10T18:00:00Z'), estado: 'AGENDADA')],
    );
    test('devuelve los primeros n huecos del doctor y salta días cerrados', () {
      final s = sugerencias(base: base, doctorId: 'd1', desde: DateTime.utc(2026, 12, 10), duracionMin: 30);
      expect(s.length, 3);
      // 08:00 a 12:00 locales están ocupados; el primer hueco es a las 12:00 locales (pausa 12-13), así que 13:00.
      expect(s.first.inicio, _d('2026-12-10T19:00:00Z'));
      expect(s[1].inicio, _d('2026-12-10T19:30:00Z'));
    });
    test('sillones libres excluye los que cruzan la hora y respeta la cita ignorada', () {
      final citas = [
        (sillonId: 's1', inicio: _d('2026-12-10T15:00:00Z'), fin: _d('2026-12-10T15:30:00Z'), activa: true, id: 'c1'),
        (sillonId: 's2', inicio: _d('2026-12-10T15:30:00Z'), fin: _d('2026-12-10T16:00:00Z'), activa: true, id: 'c2'),
        (sillonId: 's3', inicio: _d('2026-12-10T15:00:00Z'), fin: _d('2026-12-10T15:30:00Z'), activa: false, id: 'c3'),
      ];
      final libres = sillonesLibres(
        sillonesActivos: ['s1', 's2', 's3'], citas: citas,
        inicio: _d('2026-12-10T15:00:00Z'), fin: _d('2026-12-10T15:30:00Z'));
      expect(libres, ['s2', 's3']);
      expect(
        sillonesLibres(sillonesActivos: ['s1'], citas: citas, inicio: _d('2026-12-10T15:00:00Z'),
            fin: _d('2026-12-10T15:30:00Z'), ignorarCitaId: 'c1'),
        ['s1'],
      );
    });
  });
}
