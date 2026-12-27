import 'package:dentapp_mobile/core/network/api_error.dart';
import 'package:dentapp_mobile/core/router/app_router.dart';
import 'package:dentapp_mobile/features/auth/auth_controller.dart';
import 'package:dentapp_mobile/features/auth/domain/modelos.dart';
import 'package:dentapp_mobile/features/auth/domain/tipo_sesion.dart';
import 'package:dentapp_mobile/features/auth/mfa_flow.dart';
import 'package:dentapp_mobile/features/portal/data/notificaciones_portal.dart';
import 'package:dentapp_mobile/features/portal/data/portal_auth_controller.dart';
import 'package:dentapp_mobile/features/portal/domain/errores_portal.dart';
import 'package:dentapp_mobile/features/portal/domain/formatos_portal.dart';
import 'package:dentapp_mobile/features/portal/domain/modelos.dart';
import 'package:flutter_test/flutter_test.dart';

ApiFallo fallo(int status, String codigo, {Duration? retryAfter}) => ApiFallo(
      status == 429
          ? FalloTipo.demasiadosIntentos
          : status >= 500
              ? FalloTipo.servidor
              : FalloTipo.desconocido,
      statusCode: status,
      codigo: codigo,
      retryAfter: retryAfter,
    );

void main() {
  group('mensajes de error', () {
    test('403, 404, 409, 422 y 5xx tienen un texto propio', () {
      expect(
          mensajePortal(fallo(403, 'X')), 'No tienes acceso a esta sección.');
      expect(mensajePortal(fallo(404, 'X')), contains('No encontramos'));
      expect(mensajePortal(fallo(409, 'X'), lectura: false),
          contains('Actualiza'));
      expect(mensajePortal(fallo(422, 'X'), lectura: false),
          'Revisa los campos marcados.');
      expect(mensajePortal(fallo(500, 'X')), textoError5xx);
    });

    test('sin red distingue lectura y envío', () {
      const f = ApiFallo(FalloTipo.sinRed);
      expect(mensajePortal(f), textoSinRed);
      expect(mensajePortal(f, lectura: false), textoSinRedEnviar);
    });

    test('nunca se muestra el mensaje del servidor ni se revela si algo existe',
        () {
      final f = fallo(401, 'CREDENCIALES_INVALIDAS');
      expect(mensajePortal(f), isNot(contains('no existe')));
      expect(mensajePortal(f), 'Celular, correo o contraseña incorrectos.');
    });

    test(
        '429 sin Retry-After espera 30 s; con Retry-After, lo que diga el servidor',
        () {
      expect(esperaDe(fallo(429, 'T')), const Duration(seconds: 30));
      expect(esperaDe(fallo(429, 'T', retryAfter: const Duration(seconds: 7))),
          const Duration(seconds: 7));
      expect(mensajePortal(fallo(429, 'T')), texto429);
    });

    test('rechazo definitivo: 4xx menos 429', () {
      expect(esRechazoDefinitivo(fallo(422, 'X')), isTrue);
      expect(esRechazoDefinitivo(fallo(409, 'X')), isTrue);
      expect(esRechazoDefinitivo(fallo(429, 'X')), isFalse);
      expect(esRechazoDefinitivo(fallo(500, 'X')), isFalse);
    });

    test('códigos del contrato', () {
      for (final c in [
        'PASSWORD_DEBIL',
        'PASSWORD_IGUAL',
        'MENOR_DE_EDAD',
        'TERMINOS_DESACTUALIZADOS',
        'HORARIO_NO_DISPONIBLE',
        'LIMITE_CITAS',
        'COMPROBANTE_EN_REVISION',
        'CITA_NO_ADMITE_COMPROBANTE',
        'COMPROBANTE_RECHAZOS_AGOTADOS',
        'ARCHIVO_MUY_GRANDE',
      ]) {
        expect(mensajePortal(fallo(409, c), lectura: false),
            isNot('Revisa los campos marcados.'),
            reason: c);
      }
    });
  });

  group('teléfono y nombres', () {
    test('telefonoParaLlamar', () {
      expect(telefonoParaLlamar('+50255512345'), '+50255512345');
      expect(telefonoParaLlamar('5551 2345'), '+50255512345');
      expect(telefonoParaLlamar('abc'), isNull);
      expect(telefonoParaLlamar(null), isNull);
    });

    test('nombreDePila', () {
      expect(nombreDePila('Ana María López'), 'Ana');
      expect(nombreDePila('  '), '');
    });
  });

  group('citas', () {
    CitaPortal cita(String estado, String fin) => CitaPortal.desde({
          'id': 'c1',
          'inicio': '2026-12-24T15:00:00.000Z',
          'fin': fin,
          'estadoPortal': estado,
        });
    final ahora = DateTime.utc(2026, 12, 25, 18);

    test('apartada con la hora pasada: solo ver, texto neutro', () {
      final c = cita('APARTADA_PAGO_PENDIENTE', '2026-12-24T15:30:00.000Z');
      expect(c.horaPasada(ahora), isTrue);
      expect(c.puedeSubirComprobante(ahora), isFalse);
      expect(
          textoEstadoCita(c, ahora), 'Pendiente de confirmar por la clínica');
    });

    test('apartada futura: puede subir comprobante', () {
      final c = cita('APARTADA_PAGO_PENDIENTE', '2026-12-30T15:30:00.000Z');
      expect(c.puedeSubirComprobante(ahora), isTrue);
    });

    test('en revisión no admite otro comprobante', () {
      final c = cita('APARTADA_EN_REVISION', '2026-12-30T15:30:00.000Z');
      expect(c.puedeSubirComprobante(ahora), isFalse);
    });

    test('estado desconocido no revienta', () {
      expect(estadoCitaDe('NUEVO_ESTADO'), EstadoCita.desconocido);
    });

    test('fechas del servidor a dd/mm/aaaa', () {
      expect(fechaIsoAHumana('2026-12-05'), '05/12/2026');
      expect(fechaIsoAHumana(null), isNotNull);
    });
  });

  group('avisos (B5)', () {
    test('texto fijo por tipo, sin inventar los desconocidos', () {
      expect(textoNotificacion('CITA_CONFIRMADA'), 'Tu cita fue confirmada.');
      expect(textoNotificacion('TIPO_QUE_NO_EXISTE'),
          isNot(contains('TIPO_QUE_NO_EXISTE')));
    });
  });

  group('enrutamiento del portal', () {
    const flujo = MfaFlowState();
    const sinSesion = AuthState(estado: EstadoSesion.sinSesion);
    const paciente = PortalAuthState(autenticada: true);
    const pacienteTemporal =
        PortalAuthState(autenticada: true, debeCambiarPassword: true);
    const sinPortal = PortalAuthState();

    String? ir(String ruta,
            {AuthState auth = sinSesion,
            PortalAuthState portal = sinPortal,
            TipoSesion tipo = TipoSesion.personal}) =>
        decidirRedireccion(ruta, auth, flujo, null, portal, tipo);

    test('sin sesión se puede entrar y registrarse como paciente', () {
      expect(ir('/portal/entrar'), isNull);
      expect(ir('/portal/registro'), isNull);
    });

    test('sin sesión, el resto del portal lleva al acceso según el selector',
        () {
      expect(ir('/portal'), '/login');
      expect(ir('/portal', tipo: TipoSesion.paciente), '/portal/entrar');
      expect(ir('/agenda', tipo: TipoSesion.paciente), '/portal/entrar');
      expect(ir('/agenda'), '/login');
    });

    test('paciente con sesión: solo /portal/**', () {
      expect(ir('/portal/citas', portal: paciente), isNull);
      expect(ir('/agenda', portal: paciente), '/portal');
      expect(ir('/login', portal: paciente), '/portal');
      expect(ir('/portal/entrar', portal: paciente), '/portal');
      expect(ir('/portal/registro', portal: paciente), '/portal');
    });

    test('contraseña temporal: solo se puede cambiar la contraseña', () {
      expect(
          ir('/portal', portal: pacienteTemporal), '/portal/cambiar-password');
      expect(ir('/portal/citas', portal: pacienteTemporal),
          '/portal/cambiar-password');
      expect(ir('/portal/cambiar-password', portal: pacienteTemporal), isNull);
    });

    test('con la contraseña ya cambiada no se vuelve a pedir', () {
      expect(ir('/portal/cambiar-password', portal: paciente), '/portal');
    });

    test('el personal no abre el portal del paciente', () {
      final staff =
          AuthState(estado: EstadoSesion.autenticada, usuario: _usuario());
      expect(ir('/portal', auth: staff), '/agenda');
      expect(ir('/portal/citas', auth: staff), '/agenda');
    });

    test('las llamadas antiguas (sin portal) siguen funcionando', () {
      expect(decidirRedireccion('/agenda', sinSesion, flujo), '/login');
      expect(decidirRedireccion('/login', sinSesion, flujo), isNull);
    });
  });
}

Usuario _usuario() => Usuario.fromJson({
      'id': 'u1',
      'nombre': 'Ana',
      'correo': 'a@b.gt',
      'rol': 'ASISTENTE',
      'clinicaId': 'c1',
      'debeCambiarPassword': false,
    });
