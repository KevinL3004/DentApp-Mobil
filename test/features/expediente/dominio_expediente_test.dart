import 'package:dentapp_mobile/core/network/api_error.dart';
import 'package:dentapp_mobile/features/historia_clinica/domain/historia.dart';
import 'package:dentapp_mobile/features/historia_clinica/domain/nota.dart';
import 'package:dentapp_mobile/features/pacientes/domain/errores_expediente.dart';
import 'package:dentapp_mobile/features/pacientes/domain/idempotencia.dart';
import 'package:dentapp_mobile/features/pacientes/domain/perfil.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('perfil', () {
    test('DPI: acepta 13 dígitos con espacios o guiones y rechaza el resto',
        () {
      expect(normalizarDpi('2345 67890 0101'), '2345678900101');
      expect(normalizarDpi('2345-67890-0101'), '2345678900101');
      expect(normalizarDpi('123'), isNull);
      expect(normalizarDpi('23456789001012'), isNull);
      expect(normalizarDpi('23456789001ab'), isNull);
    });

    test('el DPI enmascarado del servidor se muestra tal cual', () {
      expect(dpiLegible('•••• •••• •0101'), '•••• •••• •0101');
      expect(dpiLegible('2345678900101'), '2345 67890 0101');
    });

    test('acceso al DPI por rol (decisión del CTO)', () {
      expect(accesoDpi(esGestor: true, dpiActual: '2345678900101'),
          AccesoDpi.editable);
      expect(accesoDpi(esGestor: true, dpiActual: null), AccesoDpi.editable);
      // La asistente nunca ve ni cambia uno existente…
      expect(accesoDpi(esGestor: false, dpiActual: '•••• •••• •0101'),
          AccesoDpi.soloLectura);
      // …y solo puede registrarlo si el paciente no tiene.
      expect(accesoDpi(esGestor: false, dpiActual: null),
          AccesoDpi.ocultoParaIngresar);
    });

    test('saldo del servidor con signo', () {
      expect(textoSaldoApi('450.00'), 'Debe Q 450.00');
      expect(textoSaldoApi('-20.5'), 'A favor Q 20.50');
      expect(textoSaldoApi('0.00'), 'Sin saldo');
      expect(textoSaldoApi('1250.00'), 'Debe Q 1,250.00');
      expect(textoSaldoApi(null), 'Sin dato');
    });

    test('clave de alerta desconocida se muestra tal cual', () {
      expect(etiquetaAlerta('ALERGIA_LATEX'), 'Alergia al látex');
      expect(etiquetaAlerta('NUEVA_CLAVE'), 'NUEVA_CLAVE');
      expect(textoAlerta('alergias.penicilina'), 'Penicilina o antibióticos');
    });

    test('validación de tutor y de correo', () {
      expect(
          validarTutor(nombre: 'María', celular: '5555 1234', dpi: ''), isNull);
      expect(validarTutor(nombre: '', celular: '55551234', dpi: ''), isNotNull);
      expect(validarTutor(nombre: 'María', celular: '123', dpi: ''), isNotNull);
      expect(validarTutor(nombre: 'María', celular: '55551234', dpi: '12'),
          isNotNull);
      expect(normalizarCelular('+502 5555-1234'), '55551234');
      expect(validarCorreo(''), isNull);
      expect(validarCorreo('ana@clinica.gt'), isNull);
      expect(validarCorreo('ana@'), isNotNull);
    });

    test('perfil: alertas como claves, menor y falta de fecha de nacimiento',
        () {
      final p = PerfilPaciente({
        'paciente': {
          'id': 'p',
          'nombres': 'Ana',
          'apellidos': 'Pérez',
          'version': 3,
          'esMenor': true,
          'fechaNacimiento': null
        },
        'tutores': [
          {
            'id': 't',
            'nombre': 'María',
            'parentesco': 'MADRE',
            'celular': '+50255551234'
          },
        ],
        'alertas': ['DIABETES'],
        'resumen': {'saldo': '10.00', 'planesActivos': 2},
      });
      expect(p.version, 3);
      expect(p.esMenor, isTrue);
      expect(p.faltaFechaNacimiento, isTrue);
      expect(p.alertas, ['DIABETES']);
      expect(p.tutores.single.nombre, 'María');
      expect(p.planesActivos, 2);
    });
  });

  group('errores', () {
    test('409 de versión: mensaje, reconocimiento y versión vigente', () {
      const f = ApiFallo(FalloTipo.desconocido,
          statusCode: 409,
          codigo: 'VERSION_DESACTUALIZADA',
          detalle: {
            'actual': {'version': 7}
          });
      expect(esVersionDesactualizada(f), isTrue);
      expect(versionActualDe(f), 7);
      expect(mensajeEscritura(f), textoVersion);
    });

    test('sin red al escribir conserva los datos; al leer pide conexión', () {
      const f = ApiFallo(FalloTipo.sinRed);
      expect(mensajeEscritura(f), textoNoGuardadoSinRed);
      expect(mensajeLectura(f, 'la historia'),
          'Necesitas conexión para ver la historia.');
    });

    test('403, 404 y 429', () {
      expect(
          mensajeLectura(
              const ApiFallo(FalloTipo.accesoDenegado, statusCode: 403), 'x'),
          'Tu rol no permite esta acción.');
      expect(
          mensajeLectura(
              const ApiFallo(FalloTipo.noEncontrado, statusCode: 404), 'x'),
          contains('No encontramos este paciente'));
      expect(
          mensajeEscritura(
              const ApiFallo(FalloTipo.demasiadosIntentos, statusCode: 429)),
          'Demasiados intentos. Espera un momento.');
    });

    test('códigos específicos de 422 y 5xx genérico', () {
      const dpi = ApiFallo(FalloTipo.desconocido,
          statusCode: 422, codigo: 'DPI_INVALIDO');
      expect(mensajeEscritura(dpi, {'DPI_INVALIDO': 'El DPI no es válido.'}),
          'El DPI no es válido.');
      expect(
          mensajeEscritura(const ApiFallo(FalloTipo.desconocido,
              statusCode: 422, codigo: 'OTRO')),
          'Revisa los campos marcados.');
      expect(
          mensajeLectura(
              const ApiFallo(FalloTipo.servidor, statusCode: 500), 'x'),
          'No se pudo cargar. Intenta de nuevo.');
    });
  });

  group('idempotencia', () {
    test(
        'mismo contenido y sin rechazo: mismo id; contenido nuevo o rechazo: id nuevo',
        () {
      var n = 0;
      final op = IdempotenciaOp(generar: () => 'id-${++n}');
      expect(op.para({'a': 1}), 'id-1');
      expect(op.para({'a': 1}), 'id-1'); // reintento tras fallo de red
      expect(op.para({'a': 2}), 'id-2'); // otro contenido
      op.rechazada();
      expect(op.para({'a': 2}), 'id-3'); // el servidor ya lo rechazó
    });
  });

  group('historia', () {
    test('limpiarDatos quita textos vacíos, objetos y listas vacías', () {
      final d = {
        'motivo': {
          'motivoConsulta': '  ',
          'medicoCabecera': {'nombre': ' Dr. X ', 'telefono': ''}
        },
        'alergias': {
          'penicilina': {},
          'latex': {'respuesta': 'SI', 'detalle': ''}
        },
        'medicamentos': {
          'lista': [
            {},
            {'nombre': 'Aspirina'}
          ],
          'insulina': true
        },
        'habitos': {'tabaco': {}, 'cepilladosDia': 0},
      };
      expect(limpiarDatos(d), {
        'motivo': {
          'medicoCabecera': {'nombre': 'Dr. X'}
        },
        'alergias': {
          'latex': {'respuesta': 'SI'}
        },
        'medicamentos': {
          'lista': [
            {'nombre': 'Aspirina'}
          ],
          'insulina': true
        },
        'habitos': {'cepilladosDia': 0},
      });
      expect(limpiarDatos({}), isEmpty);
    });

    test('clonarDatos no comparte referencias', () {
      final o = {
        'a': {
          'b': [1, 2]
        }
      };
      final c = clonarDatos(o);
      (c['a'] as Map)['b'] = [9];
      expect(o['a'], {
        'b': [1, 2]
      });
    });

    test('alertas manuales: claves cerradas y cuenta de «Sí»', () {
      expect(
          clavesAlertaManual.keys,
          containsAll([
            'antecedentesMedicos.hipertension',
            'alergias.latex',
            'odontologicos.atm',
            'habitos.bruxismo'
          ]));
      expect(clavesAlertaManual.length, 15 + 5 + 7 + 4);
      final d = {
        'antecedentesMedicos': {
          'diabetes': {'respuesta': 'SI'},
          'cancer': {'respuesta': 'NO'},
          'epilepsia': {'respuesta': 'SI', 'detalle': 'controlada'},
        },
      };
      expect(cuantosSi(d, antecedentesMedicos), 2);
      expect(textoRespuesta({'respuesta': 'SI', 'detalle': 'controlada'}),
          'Sí: controlada');
      expect(textoRespuesta({'respuesta': 'NO_SABE'}), 'No sabe');
      expect(textoRespuesta({}), isNull);
    });

    test('etiqueta de ruta de error sin copiar valores', () {
      expect(etiquetaRuta('antecedentesMedicos.diabetes.detalle'), 'Diabetes');
      expect(etiquetaRuta('medicamentos.lista[0].nombre'), 'Medicamentos');
    });
  });

  group('notas', () {
    test('piezas FDI: válidas, ordenadas y sin repetidas', () {
      expect(parsearPiezas(''), isEmpty);
      expect(parsearPiezas('26, 16 16'), [16, 26]);
      expect(parsearPiezas('51,85'), [51, 85]);
      expect(parsearPiezas('19'), isNull);
      expect(parsearPiezas('56'), isNull);
      expect(parsearPiezas('abc'), isNull);
    });

    test('presión y pulso con los rangos del DTO', () {
      expect(validarPresion('', ''), isNull);
      expect(validarPresion('120', '80'), isNull);
      expect(validarPresion('120', ''), isNotNull);
      expect(validarPresion('401', '80'), isNotNull);
      expect(validarPresion('120', '301'), isNotNull);
      expect(validarPulso(''), isNull);
      expect(validarPulso('72'), isNull);
      expect(validarPulso('0'), isNotNull);
    });

    test('comentario obligatorio y con tope de 4000', () {
      expect(validarComentario('  '), isNotNull);
      expect(validarComentario('ok'), isNull);
      expect(validarComentario('x' * 4001), isNotNull);
    });

    Nota nota({String vis = 'EQUIPO', String hasta = '2026-12-11T15:00:00Z'}) =>
        Nota.fromJson({
          'id': 'n1',
          'autor': {'id': 'd1', 'nombre': 'Dra. López'},
          'fechaAtencion': '2026-12-10',
          'piezas': [16],
          'comentario': 'Resina',
          'visibilidad': vis,
          'editableHasta': hasta,
          'version': 2,
          'presion': {'sistolica': 120, 'diastolica': 80},
          'pulso': 70,
        });

    test('edición solo dentro de 24 h y si no está compartida', () {
      expect(nota().editable(DateTime.utc(2026, 12, 11, 14)), isTrue);
      expect(nota().editable(DateTime.utc(2026, 12, 11, 16)), isFalse);
      expect(nota(vis: 'COMPARTIDA').editable(DateTime.utc(2026, 12, 11, 14)),
          isFalse);
    });

    test('modelo: presión, visibilidad y adendas', () {
      final n = nota(vis: 'SOLO_DOCTORES');
      expect(n.sistolica, 120);
      expect(textoVisibilidad(n.visibilidad), 'Solo doctores');
      expect(textoVisibilidad(visibilidadDe('COMPARTIDA')),
          'Compartida con el paciente');
      final a = Adenda.fromJson({
        'id': 'a1',
        'autorId': 'd1',
        'texto': 't',
        'visibilidad': 'EQUIPO',
        'creadoEn': '2026-12-11T10:00:00Z'
      });
      final it = NotaConAdendas(n, const []).conAdenda(a);
      expect(it.adendas.single.id, 'a1');
      expect(it.conAdenda(a).adendas,
          hasLength(1)); // misma adenda: se reemplaza, no se duplica
    });
  });
}
