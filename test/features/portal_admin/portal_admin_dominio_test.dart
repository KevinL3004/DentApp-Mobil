import 'dart:async';

import 'package:dentapp_mobile/core/network/api_error.dart';
import 'package:dentapp_mobile/features/auth/auth_controller.dart';
import 'package:dentapp_mobile/features/auth/domain/modelos.dart';
import 'package:dentapp_mobile/features/portal_admin/data/portal_admin_api.dart';
import 'package:dentapp_mobile/features/portal_admin/data/portal_admin_providers.dart';
import 'package:dentapp_mobile/features/portal_admin/domain/errores_portal_admin.dart';
import 'package:dentapp_mobile/features/portal_admin/domain/modelos_portal_admin.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _comprobante({String id = 'cmp1', Object? version = 4}) =>
    {
      'id': id,
      if (version != null) 'version': version,
      'estado': 'PENDIENTE',
      'cita': {
        'id': 'c1',
        'inicio': '2026-12-11T15:00:00.000Z',
        'doctorId': 'doc1'
      },
      'paciente': {'id': 'p1', 'nombres': 'Ana', 'apellidos': 'Pérez'},
      'monto': '200.00',
      'pagadoEn': '2026-12-10T15:00:00.000Z',
      'medio': 'TRANSFERENCIA',
      'referencia': 'BI-123',
      'archivoId': 'arch1',
      'rechazoMotivo': null,
      'creadoEn': '2026-12-10T16:00:00.000Z',
    };

/// API controlada: cada llamada espera a su `Completer`.
class ApiControlada extends PortalAdminApi {
  ApiControlada() : super(Dio());
  final avisosPendientes = <Completer<AvisosPortal>>[];
  final comprobantesPendientes = <Completer<List<ComprobantePendiente>>>[];

  @override
  Future<AvisosPortal> avisos() {
    final c = Completer<AvisosPortal>();
    avisosPendientes.add(c);
    return c.future;
  }

  @override
  Future<List<ComprobantePendiente>> comprobantes() {
    final c = Completer<List<ComprobantePendiente>>();
    comprobantesPendientes.add(c);
    return c.future;
  }
}

/// Sesión simulada que cambia de identidad a mano.
class AuthFalso extends AuthController {
  @override
  AuthState build() => const AuthState(
      estado: EstadoSesion.autenticada,
      usuario: Usuario(
          id: 'u1',
          nombre: 'A',
          correo: 'a@x',
          rol: 'DOCTOR',
          clinicaId: 'c',
          debeCambiarPassword: false));
  void poner(Usuario? u) => state = AuthState(
      estado: u == null ? EstadoSesion.sinSesion : EstadoSesion.autenticada,
      usuario: u);
}

AvisosPortal _avisos(String nombre) => AvisosPortal.desde({
      'solicitudesPortal': [
        {
          'id': 's$nombre',
          'tipo': 'TITULAR',
          'nombres': nombre,
          'apellidos': 'X',
          'creadoEn': '2026-12-10T10:00:00.000Z',
          'vencida72h': false
        }
      ],
      'citasSinPago': [],
    });

void main() {
  group('modelos del portal para el personal', () {
    test(
        'los avisos se leen con secciones por rol vacías y claves que el móvil no usa',
        () {
      final a = AvisosPortal.desde({
        'generadoEn': '2026-12-10T10:00:00.000Z',
        'solicitudesPortal': [
          {
            'id': 's1',
            'tipo': 'TUTOR',
            'nombres': 'Luz',
            'apellidos': 'Gómez',
            'creadoEn': '2026-12-06T10:00:00.000Z',
            'vencida72h': true
          }
        ],
        'comprobantesPorValidar': [],
        'citasSinPago': [
          {
            'citaId': 'c1',
            'inicio': '2026-12-11T15:00:00.000Z',
            'doctorId': 'd1',
            'paciente': {'id': 'p1', 'nombres': 'Ana', 'apellidos': 'Pérez'},
            'comprobantePendiente': true
          },
          {
            'citaId': 'c2',
            'inicio': '2026-12-01T15:00:00.000Z',
            'doctorId': 'd1',
            'paciente': {'id': 'p2', 'nombres': 'Eva', 'apellidos': 'Ruiz'},
            'comprobantePendiente': false
          },
        ],
        'planesVencidos': [],
        'actividadInusual': [],
      });
      expect(a.solicitudes.single.vencida72h, isTrue);
      expect(a.solicitudes.single.etiquetaTipo, 'Tutor de un menor');
      expect(a.citasSinPago.map((c) => c.comprobantePendiente), [true, false]);
      expect(a.citasSinPago.first.paciente.nombreCompleto, 'Ana Pérez');
    });

    test(
        'un comprobante sin versión (la versionEsperada) no se acepta: no se puede validar a ciegas',
        () {
      expect(() => ComprobantePendiente.desde(_comprobante(version: null)),
          throwsFormatException);
      final c = ComprobantePendiente.desde(_comprobante());
      expect((c.version, c.monto, c.referencia, c.archivoId),
          (4, 20000, 'BI-123', 'arch1'));
    });

    test('un comprobante nunca se valida como efectivo', () {
      expect(
          mediosDeComprobante.map((m) => m.name), isNot(contains('efectivo')));
    });

    test('un medio desconocido cae en transferencia en vez de romper', () {
      expect(medioDe('CRIPTO').name, 'transferencia');
    });
  });

  group('mensajes por código (nunca el texto crudo del servidor)', () {
    ApiFallo f(int s, [String? c]) =>
        ApiFallo(FalloTipo.desconocido, statusCode: s, codigo: c);
    test('validar', () {
      expect(mensajeValidarComprobante(f(409, 'REFERENCIA_DUPLICADA')),
          contains('Ya existe un pago con esa referencia'));
      expect(mensajeValidarComprobante(f(422, 'MONTO_INVALIDO')),
          contains('Revisa el monto'));
      expect(
          mensajeValidarComprobante(
              const ApiFallo(FalloTipo.accesoDenegado, statusCode: 403)),
          'Tu rol no permite esta acción.');
      expect(
          mensajeValidarComprobante(
              const ApiFallo(FalloTipo.demasiadosIntentos, statusCode: 429)),
          'Demasiados intentos. Espera un momento.');
      expect(mensajeValidarComprobante(const ApiFallo(FalloTipo.sinRed)),
          contains('No se pudo guardar'));
      expect(mensajeValidarComprobante(f(500)),
          'No se pudo validar el comprobante. Intenta de nuevo.');
    });
    test('aceptar sin pago explica el comprobante pendiente', () {
      expect(mensajeAceptarSinPago(f(409, 'COMPROBANTE_PENDIENTE')),
          contains('comprobante por validar'));
    });
    test(
        '404, 409 de versión y de transición son «ya resuelto» y cierran el diálogo',
        () {
      expect(yaResuelto(f(404, 'NO_ENCONTRADO')), isTrue);
      expect(yaResuelto(f(409, 'VERSION_DESACTUALIZADA')), isTrue);
      expect(yaResuelto(f(409, 'TRANSICION_INVALIDA')), isTrue);
      expect(yaResuelto(f(409, 'REFERENCIA_DUPLICADA')), isFalse);
      expect(yaResuelto(f(422, 'MONTO_INVALIDO')), isFalse);
      expect(yaResuelto(f(429)), isFalse);
    });
  });

  group('bandeja: contador de generación y sesión', () {
    late ApiControlada api;
    late ProviderContainer c;
    setUp(() {
      api = ApiControlada();
      c = ProviderContainer(overrides: [
        portalAdminApiProvider.overrideWithValue(api),
        authControllerProvider.overrideWith(AuthFalso.new)
      ]);
      addTearDown(c.dispose);
      c.listen(
          bandejaPortalProvider, (_, __) {}); // la mantiene viva (autoDispose)
    });

    test('una respuesta que llega fuera de orden no pisa a la más reciente',
        () async {
      final n = c.read(bandejaPortalProvider.notifier);
      final primera = n.cargar();
      final segunda = n.cargar();
      // La segunda (más nueva) responde primero.
      api.avisosPendientes[1].complete(_avisos('Nueva'));
      api.comprobantesPendientes[1].complete([]);
      await segunda;
      // La primera (vieja) llega tarde: se descarta.
      api.avisosPendientes[0].complete(_avisos('Vieja'));
      api.comprobantesPendientes[0]
          .complete([ComprobantePendiente.desde(_comprobante())]);
      await primera;
      final e = c.read(bandejaPortalProvider);
      expect(e.avisos!.solicitudes.single.nombres, 'Nueva');
      expect(e.comprobantes, isEmpty);
    });

    test(
        'tras cerrar sesión se vacía y una respuesta en vuelo no repuebla nada',
        () async {
      final n = c.read(bandejaPortalProvider.notifier);
      final carga = n.cargar();
      (c.read(authControllerProvider.notifier) as AuthFalso).poner(null);
      expect(c.read(bandejaPortalProvider).hayDatos, isFalse);
      api.avisosPendientes[0].complete(_avisos('Paciente'));
      api.comprobantesPendientes[0]
          .complete([ComprobantePendiente.desde(_comprobante())]);
      await carga;
      final e = c.read(bandejaPortalProvider);
      expect(e.hayDatos, isFalse);
      expect(e.pendientes, 0);
    });

    test(
        'entrar otra persona directamente (A → B, sin pasar por null) también limpia los datos',
        () async {
      final n = c.read(bandejaPortalProvider.notifier);
      final carga = n.cargar();
      api.avisosPendientes[0].complete(_avisos('DeA'));
      api.comprobantesPendientes[0].complete([]);
      await carga;
      expect(c.read(bandejaPortalProvider).pendientes, 1);
      (c.read(authControllerProvider.notifier) as AuthFalso).poner(
          const Usuario(
              id: 'u2',
              nombre: 'B',
              correo: 'b@x',
              rol: 'ASISTENTE',
              clinicaId: 'c',
              debeCambiarPassword: false));
      expect(c.read(bandejaPortalProvider).hayDatos, isFalse);
    });

    test('un fallo conserva lo ya cargado y deja el error para reintentar',
        () async {
      final n = c.read(bandejaPortalProvider.notifier);
      var carga = n.cargar();
      api.avisosPendientes[0].complete(_avisos('Ok'));
      api.comprobantesPendientes[0].complete([]);
      await carga;
      carga = n.cargar();
      api.avisosPendientes[1].completeError(const ApiFallo(FalloTipo.sinRed));
      api.comprobantesPendientes[1].complete([]);
      await carga;
      final e = c.read(bandejaPortalProvider);
      expect(e.avisos!.solicitudes, hasLength(1));
      expect(e.error?.tipo, FalloTipo.sinRed);
      expect(e.cargando, isFalse);
    });
  });
}
