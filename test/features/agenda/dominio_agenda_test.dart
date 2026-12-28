import 'package:dentapp_mobile/core/network/api_error.dart';
import 'package:dentapp_mobile/core/time/zona.dart';
import 'package:dentapp_mobile/features/agenda/domain/alertas.dart';
import 'package:dentapp_mobile/features/agenda/domain/busqueda.dart';
import 'package:dentapp_mobile/features/agenda/domain/errores.dart';
import 'package:dentapp_mobile/features/agenda/domain/espacios.dart';
import 'package:dentapp_mobile/features/agenda/domain/mensajes.dart';
import 'package:dentapp_mobile/features/agenda/domain/modelos.dart';
import 'package:flutter_test/flutter_test.dart';

Paciente pac(String id, String n, String a, String tel) => Paciente(
    {'id': id, 'version': 1, 'nombres': n, 'apellidos': a, 'telefono': tel});

void main() {
  Zona.inicializar();
  final zona = Zona.de(Zona.guatemala);

  group('aviso por WhatsApp', () {
    test('las plantillas no llevan el nombre del paciente ni el motivo', () {
      final inicio = DateTime(2026, 12, 10, 9);
      final m = mensajeCancelacion(
          clinica: 'Clínica Sonrisa',
          inicioLocal: inicio,
          cobroCentavos: 10000);
      expect(m, startsWith('Hola, te escribimos de Clínica Sonrisa.'));
      expect(m, contains('jueves 10/12/2026'));
      expect(m, contains('Cobro por cancelación: Q 100.00.'));
      expect(m, isNot(contains('Ana')));
      final r = mensajeReprogramacion(
          clinica: 'Clínica Sonrisa',
          nuevoInicioLocal: DateTime(2026, 12, 11, 10));
      expect(r, contains('se movió al viernes 11/12/2026'));
    });
    test('enlace wa.me y tel solo con teléfono válido', () {
      final u = enlaceWhatsapp('+50255551234', 'Hola, ñ & más');
      expect(u.toString(), startsWith('https://wa.me/50255551234?text='));
      expect(u!.queryParameters['text'], 'Hola, ñ & más');
      expect(enlaceLlamada('+50255551234').toString(), 'tel:+50255551234');
      for (final malo in [
        '55551234',
        '+5025555123',
        '+502555512345',
        '+50255551234; rm',
        '',
        null
      ]) {
        expect(enlaceWhatsapp(malo, 'x'), isNull, reason: '$malo');
        expect(enlaceLlamada(malo), isNull);
      }
    });
  });

  group('búsqueda en memoria', () {
    final idx = IndiceBusqueda([
      pac('1', 'Ana María', 'Pérez López', '+50255551234'),
      pac('2', 'José', 'Pérez', '+50244449999'),
      pac('3', 'Marta', 'Gómez', '+50255559999'),
    ]);
    test('sin tildes, sin mayúsculas, por varias palabras y por teléfono', () {
      expect(idx.buscar('perez'), ['1', '2']);
      expect(idx.buscar('ANA perez'), ['1']);
      expect(idx.buscar('jose'), ['2']);
      expect(idx.buscar('9999'), ['2', '3']);
      expect(idx.buscar('5555 1234'), ['1']);
    });
    test('mínimo 2 caracteres y duplicados por teléfono o nombre', () {
      expect(idx.buscar('a'), isEmpty);
      expect(
          idx.duplicados(
              telefono8: '44449999', nombres: 'Otro', apellidos: 'Nombre'),
          ['2']);
      expect(
          idx.duplicados(
              telefono8: '00000000', nombres: 'marta', apellidos: 'GOMEZ'),
          ['3']);
    });
  });

  group('textos de error', () {
    test('no muestran el mensaje crudo y distinguen gestor de asistente', () {
      expect(
          textoError('FUERA_DE_HORARIO', esGestor: true, detalle: {
            'motivos': ['PAUSA', 'BLOQUEO']
          }),
          'Esa hora queda fuera del horario: es la hora de la pausa y hay un bloqueo. ¿Agendar de todos modos?');
      expect(
          textoError('FUERA_DE_HORARIO', detalle: {
            'motivos': ['CERRADO']
          }),
          contains('Solo el doctor o la encargada'));
      expect(
          textoError('BLOQUEO_CON_CITAS', detalle: {
            'citas': [{}]
          }),
          contains('hay 1 cita en ese horario'));
      expect(
          textoError('CODIGO_RARO'), 'El servidor no pudo aplicar el cambio.');
      expect(
          textoError('SOLAPE_DOCTOR',
              detalle: {
                'citas': [
                  {
                    'inicio': '2026-12-10T15:00:00Z',
                    'fin': '2026-12-10T15:30:00Z'
                  }
                ]
              },
              aLocal: zona.local),
          contains('de 9:00 a. m. a 9:30 a. m.'));
      expect(textoFallo(const ApiFallo(FalloTipo.sinRed)),
          contains('No hay conexión'));
    });
  });

  group('alertas de la campana', () {
    final ahora = DateTime.utc(2026, 12, 10, 14);
    List<Alerta> calcular({
      List<Cita> citas = const [],
      List<Cargo> cargos = const [],
      List<Pago> pagos = const [],
      Rol rol = Rol.asistente,
      bool provisional = false,
      List<Bloqueo> bloqueos = const [],
      List<UsuarioAgenda> usuarios = const [],
      List<Sillon> sillones = const [],
    }) =>
        calcularAlertas(
          ahora: ahora,
          zona: zona,
          rol: rol,
          citas: citas,
          pacientes: [pac('p1', 'Ana', 'Pérez', '+50255551234')],
          cargos: cargos,
          pagos: pagos,
          bloqueos: bloqueos,
          usuarios: usuarios,
          sillones: sillones,
          horarioClinica: [
            for (var i = 1; i <= 5; i++)
              DiaHorario(
                  dia: i,
                  abierto: true,
                  apertura: 480,
                  cierre: 1020,
                  pausaInicio: 720,
                  pausaFin: 780),
            const DiaHorario(dia: 6, abierto: false),
            const DiaHorario(dia: 7, abierto: false)
          ],
          horariosDoctor: const {},
          conflictosSync: 0,
          conflictosSyncDetalle: const [],
          clinica: ClinicaCfg({'horarioProvisional': provisional}),
        );
    Cita cita(String id, String inicio,
            {String estado = 'AGENDADA',
            String? conflicto,
            String aviso = 'NO_REQUIERE',
            String doctor = 'd1'}) =>
        Cita({
          'id': id,
          'version': 1,
          'pacienteId': 'p1',
          'doctorId': doctor,
          'inicio': inicio,
          'fin': DateTime.parse(inicio)
              .add(const Duration(minutes: 30))
              .toIso8601String(),
          'duracionMin': 30,
          'estado': estado,
          'conflicto': conflicto,
          'avisoEstado': aviso,
          'avisoMotivo': 'CANCELACION',
        });
    Cargo cargo(String tipo, String estado,
            {String? citaId, String origen = 'CANCELACION_PACIENTE'}) =>
        Cargo({
          'id': 'g$tipo$estado',
          'version': 1,
          'pacienteId': 'p1',
          'citaId': citaId,
          'tipo': tipo,
          'monto': tipo == 'ANTICIPO' ? '200.00' : '100.00',
          'estado': estado,
          'origen': origen
        });

    test(
        'sin confirmar: solo mañana y pasado mañana; sin motivo ni justificación',
        () {
      final a = calcular(citas: [
        cita('c1', '2026-12-11T15:00:00Z'),
        cita('c2', '2026-12-14T15:00:00Z')
      ]);
      expect(a.where((x) => x.tipo == TipoAlerta.sinConfirmar), hasLength(1));
      expect(a.first.titulo, 'Sin confirmar: Ana Pérez');
      expect(a.first.subtitulo, startsWith('Mañana, 9:00'));
    });
    test(
        'anticipo pendiente de cita en <= 2 días; cobro pendiente va a la ficha',
        () {
      final a = calcular(citas: [
        cita('c1', '2026-12-11T15:00:00Z')
      ], cargos: [
        cargo('ANTICIPO', 'PENDIENTE', citaId: 'c1'),
        cargo('CANCELACION', 'PENDIENTE')
      ]);
      expect(a.any((x) => x.tipo == TipoAlerta.anticipoPendiente), isTrue);
      expect(a.firstWhere((x) => x.tipo == TipoAlerta.cobroPendiente).ruta,
          '/pacientes/p1');
    });
    test('conflicto, aviso pendiente, desactivados y fuera de horario', () {
      final a = calcular(
        citas: [
          cita('c1', '2026-12-11T15:00:00Z', conflicto: 'SOLAPE_DOCTOR'),
          cita('c2', '2026-12-11T16:00:00Z',
              estado: 'CANCELADA', aviso: 'PENDIENTE'),
          cita('c3', '2026-12-12T15:00:00Z'), // sábado: clínica cerrada
          cita('c4', '2026-12-15T15:00:00Z', doctor: 'dX'),
        ],
        usuarios: [
          UsuarioAgenda(
              {'id': 'dX', 'nombre': 'Dr. X', 'rol': 'DOCTOR', 'activo': false})
        ],
      );
      final tipos = a.map((x) => x.tipo).toSet();
      expect(
          tipos,
          containsAll([
            TipoAlerta.conflictoHorario,
            TipoAlerta.avisarPaciente,
            TipoAlerta.citaFueraDeHorario,
            TipoAlerta.doctorDesactivado
          ]));
      expect(a.first.grupo, GrupoAlerta.conflictos);
    });
    test('horario provisional y bloqueo en conflicto solo para gestores', () {
      final b = Bloqueo({
        'id': 'b1',
        'version': 1,
        'inicio': '2026-12-11T20:00:00Z',
        'fin': '2026-12-11T22:00:00Z',
        'tipo': 'PERSONAL',
        'conflicto': true
      });
      expect(calcular(provisional: true, bloqueos: [b]), isEmpty);
      final g = calcular(provisional: true, bloqueos: [b], rol: Rol.encargada)
          .map((x) => x.tipo);
      expect(
          g,
          containsAll(
              [TipoAlerta.horarioProvisional, TipoAlerta.bloqueoConflicto]));
    });
    test('saldo a favor', () {
      final pg = Pago({
        'id': 'x',
        'version': 1,
        'cargoId': 'gCANCELACIONPENDIENTE',
        'monto': '150.00',
        'medio': 'EFECTIVO',
        'pagadoEn': '2026-12-10T15:00:00Z'
      });
      final a =
          calcular(cargos: [cargo('CANCELACION', 'PENDIENTE')], pagos: [pg]);
      expect(a.any((x) => x.tipo == TipoAlerta.saldoAFavor), isTrue);
    });
  });
}
