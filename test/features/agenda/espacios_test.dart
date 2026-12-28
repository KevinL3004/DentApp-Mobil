import 'dart:convert';
import 'dart:io';

import 'package:dentapp_mobile/core/time/zona.dart';
import 'package:dentapp_mobile/features/agenda/domain/espacios.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime _d(String s) => DateTime.parse(s).toUtc();
List<DiaHorario> _h(dynamic l) => ((l is Map ? l['dias'] : l) as List)
    .map((e) => DiaHorario.fromJson(e as Map<String, dynamic>))
    .toList();

EntradaEspacios _entrada(
    Map<String, dynamic> e, Map<String, dynamic> horarios) {
  return EntradaEspacios(
    fecha: DateTime.parse('${e['fecha']}T00:00:00Z'),
    zona: Zona.de(e['zona'] as String),
    doctores: List<String>.from(e['doctores'] as List),
    horarioClinica: _h(horarios[e['horarioClinica']]),
    horariosDoctor: {
      for (final en in (e['horariosDoctor'] as Map<String, dynamic>).entries)
        en.key: _h(horarios[en.value]),
    },
    bloqueos: [
      for (final b in e['bloqueos'] as List)
        BloqueoEsp(
            doctorId: b['doctorId'] as String?,
            inicio: _d(b['inicio']),
            fin: _d(b['fin']),
            tipo: b['tipo'] as String?),
    ],
    citas: [
      for (final c in e['citas'] as List)
        CitaEsp(
            doctorId: c['doctorId'],
            inicio: _d(c['inicio']),
            fin: _d(c['fin']),
            estado: c['estado']),
    ],
    ahora: e['ahora'] == null ? null : _d(e['ahora']),
    duracionMin: e['duracionMin'] as int?,
  );
}

String _z(DateTime d) => d.toUtc().toIso8601String().replaceAll('.000Z', 'Z');
List<List<String>> _fmt(List<Intervalo> l) =>
    l.map((i) => [_z(i.inicio), _z(i.fin)]).toList();

void main() {
  Zona.inicializar();
  // Casos compartidos con el backend (se copian tal cual de DentApp-BackEnd/docs/agenda).
  final raiz =
      jsonDecode(File('docs/agenda/espacios-casos.json').readAsStringSync())
          as Map<String, dynamic>;
  final horarios = raiz['horarios'] as Map<String, dynamic>;

  group('espacios libres: casos compartidos con el backend', () {
    for (final c in raiz['dia'] as List) {
      test(c['nombre'] as String, () {
        final esperado = c['esperado'] as Map<String, dynamic>;
        final r = calcularEspacios(
            _entrada(c['entrada'] as Map<String, dynamic>, horarios));
        for (final en
            in (esperado['porDoctor'] as Map<String, dynamic>).entries) {
          final got = r.porDoctor[en.key]!;
          expect(_fmt(got.huecos), en.value['huecos'],
              reason: '${en.key} huecos');
          expect(
              got.tramos.map((t) => _z(t.inicio)).toList(), en.value['tramos'],
              reason: '${en.key} tramos');
        }
        expect(
          r.todos
              .map((t) =>
                  {'inicio': _z(t.tramo.inicio), 'doctorIds': t.doctorIds})
              .toList(),
          esperado['todos'],
        );
        final dia = esperado['dia'] as Map<String, dynamic>;
        expect(r.estadoDia == EstadoDia.cerrado, dia['cerrado'],
            reason: 'cerrado');
        expect(r.citasActivas, dia['citasActivas']);
        expect(r.hayLibres, dia['hayLibres']);
        expect(r.bloqueos, dia['bloqueos']);
      });
    }
  });

  group('fuera de horario (compartidos)', () {
    for (final c in raiz['fueraDeHorario'] as List) {
      test(c['nombre'] as String, () {
        final e = c['entrada'] as Map<String, dynamic>;
        final cita = e['cita'] as Map<String, dynamic>;
        final zona = Zona.de(e['zona'] as String);
        final ini = _d(cita['inicio']);
        final f = zona.fechaLocal(ini);
        final base = EntradaEspacios(
          fecha: f,
          zona: zona,
          doctores: [cita['doctorId']],
          horarioClinica: _h(horarios[e['horarioClinica']]),
          horariosDoctor: {
            for (final en
                in (e['horariosDoctor'] as Map<String, dynamic>).entries)
              en.key: _h(horarios[en.value])
          },
          bloqueos: [
            for (final b in e['bloqueos'] as List)
              BloqueoEsp(
                  doctorId: b['doctorId'] as String?,
                  inicio: _d(b['inicio']),
                  fin: _d(b['fin']),
                  tipo: b['tipo'] as String?),
          ],
        );
        final m = motivosFueraDeHorario(
            base: base,
            doctorId: cita['doctorId'],
            inicio: ini,
            fin: _d(cita['fin']));
        expect(m.map((x) => x.name.toUpperCase()).toList(), c['esperado']);
      });
    }
  });

  group('sugerencias (compartidos)', () {
    for (final c in raiz['sugerencias'] as List) {
      test(c['nombre'] as String, () {
        final e = c['entrada'] as Map<String, dynamic>;
        final zona = Zona.de(e['zona'] as String);
        final desde = _d(e['desde']);
        final base = EntradaEspacios(
          fecha: zona.fechaLocal(desde),
          zona: zona,
          doctores: [e['doctorId']],
          horarioClinica: _h(horarios[e['horarioClinica']]),
          horariosDoctor: {
            for (final en
                in (e['horariosDoctor'] as Map<String, dynamic>).entries)
              en.key: _h(horarios[en.value])
          },
          bloqueos: [
            for (final b in e['bloqueos'] as List)
              BloqueoEsp(
                  doctorId: b['doctorId'] as String?,
                  inicio: _d(b['inicio']),
                  fin: _d(b['fin']),
                  tipo: b['tipo'] as String?),
          ],
          citas: [
            for (final x in e['citas'] as List)
              CitaEsp(
                  doctorId: x['doctorId'],
                  inicio: _d(x['inicio']),
                  fin: _d(x['fin']),
                  estado: x['estado'])
          ],
          ahora: _d(e['ahora']),
        );
        final r = sugerencias(
            base: base,
            doctorId: e['doctorId'],
            desde: zona.fechaLocal(desde),
            duracionMin: e['duracionMin'] as int,
            instante: desde,
            n: e['n'] as int);
        expect(_fmt(r), c['esperado']);
      });
    }
  });

  test(
      'sillones libres excluye los que cruzan la hora y respeta la cita ignorada',
      () {
    final citas = [
      (
        sillonId: 's1',
        inicio: _d('2026-12-10T15:00:00Z'),
        fin: _d('2026-12-10T15:30:00Z'),
        activa: true,
        id: 'c1'
      ),
      (
        sillonId: 's2',
        inicio: _d('2026-12-10T15:30:00Z'),
        fin: _d('2026-12-10T16:00:00Z'),
        activa: true,
        id: 'c2'
      ),
      (
        sillonId: 's3',
        inicio: _d('2026-12-10T15:00:00Z'),
        fin: _d('2026-12-10T15:30:00Z'),
        activa: false,
        id: 'c3'
      ),
    ];
    expect(
        sillonesLibres(
            sillonesActivos: ['s1', 's2', 's3'],
            citas: citas,
            inicio: _d('2026-12-10T15:00:00Z'),
            fin: _d('2026-12-10T15:30:00Z')),
        ['s2', 's3']);
    expect(
        sillonesLibres(
            sillonesActivos: ['s1'],
            citas: citas,
            inicio: _d('2026-12-10T15:00:00Z'),
            fin: _d('2026-12-10T15:30:00Z'),
            ignorarCitaId: 'c1'),
        ['s1']);
  });
}
