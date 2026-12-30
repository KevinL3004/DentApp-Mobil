import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/agenda/presentation/agenda_page.dart';
import '../../features/agenda/presentation/alertas_page.dart';
import '../../features/agenda/presentation/aviso_page.dart';
import '../../features/agenda/presentation/bloqueo_page.dart';
import '../../features/agenda/presentation/cita_detalle_page.dart';
import '../../features/agenda/presentation/cita_form_page.dart';
import '../../features/agenda/presentation/conflictos_pages.dart';
import '../../features/agenda/presentation/pacientes_pages.dart';
import '../../features/auth/auth_controller.dart';
import '../../features/auth/mfa_flow.dart';
import '../../features/auth/presentation/cambiar_password_page.dart';
import '../../features/auth/presentation/codigos_recuperacion_page.dart';
import '../../features/auth/presentation/login_page.dart';
import '../../features/auth/presentation/mfa_configurar_page.dart';
import '../../features/auth/presentation/mfa_verificar_page.dart';
import '../../features/bloqueo/bloqueo_controller.dart';
import '../../features/bloqueo/presentation/bloqueo_page.dart';
import '../../features/bloqueo/presentation/configurar_pin_page.dart';
import '../../features/cuenta/presentation/apariencia_page.dart';
import '../../features/cuenta/presentation/cuenta_page.dart';
import '../../features/cuenta/presentation/sesiones_page.dart';
import '../../features/historia_clinica/domain/nota.dart';
import '../../features/inicio/presentation/inicio_page.dart';
import '../../features/historia_clinica/presentation/historia_form_page.dart';
import '../../features/historia_clinica/presentation/historia_tab.dart';
import '../../features/historia_clinica/presentation/nota_form_page.dart';
import '../../features/pacientes/presentation/editar_perfil_page.dart';
import '../../features/pacientes/presentation/expediente_page.dart';
import '../../features/pagos/presentation/abono_page.dart';
import '../../features/pagos/presentation/acciones_pago.dart';
import '../../features/portal_admin/presentation/portal_bandeja_page.dart';
import '../../features/portal_admin/presentation/revisar_comprobante_page.dart';
import '../../features/plan_tratamiento/presentation/plan_page.dart';
import '../../features/pacientes/presentation/tutores_page.dart';
import '../../features/auth/domain/tipo_sesion.dart';
import '../../features/portal/data/inactividad_portal.dart';
import '../../features/portal/data/portal_auth_controller.dart';
import '../../features/portal/portal_rutas.dart';

const rutaCambiarPassword = '/cambiar-password-temporal';

/// Decide a dónde ir según la sesión y el paso de MFA (UX-2: con sesión guardada
/// se abre el inicio aunque no haya red, y desde él la agenda local; solo `SESION_INVALIDA` lleva a login).
String? decidirRedireccion(String ruta, AuthState auth, MfaFlowState flujo,
    [BloqueoState? bloqueo,
    PortalAuthState? portal,
    TipoSesion tipoSesion = TipoSesion.personal]) {
  // El bloqueo va antes que todo lo demás (también antes del chequeo del tope, sin red).
  if (bloqueo != null &&
      (auth.autenticada || auth.estado == EstadoSesion.iniciando)) {
    if (bloqueo.estado == EstadoBloqueo.bloqueada) {
      return ruta == '/bloqueo' ? null : '/bloqueo';
    }
  }
  if (bloqueo?.estado == EstadoBloqueo.desconocido ||
      auth.estado == EstadoSesion.iniciando) {
    return ruta == '/cargando' ? null : '/cargando';
  }
  // Portal del paciente: sesión propia, sin PIN ni sincronización. Con sesión de paciente solo se
  // abre `/portal/**`; la contraseña temporal obliga a cambiarla antes que nada.
  final enPortal = ruta == rutaPortal || ruta.startsWith('$rutaPortal/');
  if (portal != null && portal.autenticada && !auth.autenticada) {
    if (!enPortal) return rutaPortal;
    if (portal.debeCambiarPassword) {
      return ruta == rutaPortalCambiarPassword
          ? null
          : rutaPortalCambiarPassword;
    }
    if (ruta == rutaPortalCambiarPassword ||
        ruta == rutaPortalEntrar ||
        ruta == rutaPortalRegistro) {
      return rutaPortal;
    }
    return null;
  }
  if (!auth.autenticada) {
    if (ruta == rutaPortalEntrar || ruta == rutaPortalRegistro) return null;
    if (enPortal) {
      return tipoSesion == TipoSesion.paciente ? rutaPortalEntrar : '/login';
    }
    switch (ruta) {
      case '/login':
        return null;
      case '/mfa/configurar':
        // También vale con códigos listos: la pantalla pasa a /mfa/codigos al activar.
        return flujo.puedeConfigurar || flujo.puedeVerCodigos ? null : '/login';
      case '/mfa/codigos':
        return flujo.puedeVerCodigos ? null : '/login';
      case '/mfa/verificar':
        return flujo.puedeVerificar ? null : '/login';
      default:
        return tipoSesion == TipoSesion.paciente ? rutaPortalEntrar : '/login';
    }
  }
  if (enPortal) return '/inicio'; // el personal no abre el portal del paciente
  if (bloqueo != null) {
    if (bloqueo.estado == EstadoBloqueo.configurarPin) {
      return ruta == '/bloqueo/configurar' ? null : '/bloqueo/configurar';
    }
    if (ruta.startsWith('/bloqueo')) return '/inicio';
  }
  if (auth.debeCambiarPassword) {
    return ruta == rutaCambiarPassword ? null : rutaCambiarPassword;
  }
  const soloSinSesion = ['/login', '/cargando', rutaCambiarPassword];
  if (soloSinSesion.contains(ruta) || ruta.startsWith('/mfa/')) {
    return '/inicio';
  }
  return null;
}

final routerProvider = Provider<GoRouter>((ref) {
  final cambios = ValueNotifier<int>(0);
  ref.listen(authControllerProvider, (_, __) => cambios.value++);
  ref.listen(mfaFlowProvider, (_, __) => cambios.value++);
  ref.listen(bloqueoControllerProvider, (_, __) => cambios.value++);
  ref.listen(portalAuthControllerProvider, (_, __) => cambios.value++);
  ref.listen(tipoSesionProvider, (_, __) => cambios.value++);
  ref.onDispose(cambios.dispose);

  final router = GoRouter(
    initialLocation: '/cargando',
    refreshListenable: cambios,
    // Navegar cuenta como actividad del portal (cierre a los 30 min sin uso).
    observers: [
      ObservadorActividadPortal(() =>
          ref.read(inactividadPortalProvider.notifier).registrarActividad()),
    ],
    redirect: (context, state) => decidirRedireccion(
      state.matchedLocation,
      ref.read(authControllerProvider),
      ref.read(mfaFlowProvider),
      ref.read(bloqueoControllerProvider),
      ref.read(portalAuthControllerProvider),
      ref.read(tipoSesionProvider),
    ),
    routes: [
      GoRoute(path: '/cargando', builder: (_, __) => const _Cargando()),
      GoRoute(path: '/login', builder: (_, __) => const LoginPage()),
      GoRoute(
          path: '/mfa/configurar',
          builder: (_, __) => const MfaConfigurarPage()),
      GoRoute(
          path: '/mfa/codigos',
          builder: (_, __) => const CodigosRecuperacionPage()),
      GoRoute(
          path: '/mfa/verificar', builder: (_, __) => const MfaVerificarPage()),
      GoRoute(
        path: rutaCambiarPassword,
        builder: (_, __) => const CambiarPasswordPage(obligatorio: true),
      ),
      ...rutasPortal,
      GoRoute(path: '/bloqueo', builder: (_, __) => const DesbloqueoPage()),
      GoRoute(
          path: '/bloqueo/configurar',
          builder: (_, __) => const ConfigurarPinPage()),
      GoRoute(path: '/inicio', builder: (_, __) => const InicioPage()),
      GoRoute(
        path: '/agenda',
        builder: (_, __) => const AgendaPage(),
        routes: [
          GoRoute(
              path: 'buscar',
              builder: (_, st) => BuscadorPage(
                  elegir: st.uri.queryParameters['modo'] == 'elegir')),
          GoRoute(path: 'alertas', builder: (_, __) => const AlertasPage()),
          GoRoute(
              path: 'portal',
              builder: (_, __) => const PortalBandejaPage(),
              routes: [
                GoRoute(
                    path: 'comprobantes/:id',
                    builder: (_, st) => RevisarComprobantePage(
                        comprobanteId: st.pathParameters['id']!)),
              ]),
          GoRoute(
            path: 'citas/nueva',
            builder: (_, st) => CitaFormPage(
              modo: ModoCita.nueva,
              inicio: DateTime.tryParse(st.uri.queryParameters['inicio'] ?? '')
                  ?.toUtc(),
              doctorId: st.uri.queryParameters['doctor'],
              fecha: fechaDeParametro(st.uri.queryParameters['fecha']),
              pacienteId: st.uri.queryParameters['pacienteId'],
            ),
          ),
          GoRoute(
              path: 'citas/:id',
              builder: (_, st) =>
                  CitaDetallePage(citaId: st.pathParameters['id']!),
              routes: [
                GoRoute(
                    path: 'editar',
                    builder: (_, st) => CitaFormPage(
                        modo: ModoCita.editar,
                        citaId: st.pathParameters['id'])),
                GoRoute(
                    path: 'reprogramar',
                    builder: (_, st) => CitaFormPage(
                        modo: ModoCita.reprogramar,
                        citaId: st.pathParameters['id'])),
                GoRoute(
                    path: 'conflicto',
                    builder: (_, st) =>
                        ConflictoCitaPage(citaId: st.pathParameters['id']!)),
                GoRoute(
                    path: 'avisar',
                    builder: (_, st) =>
                        AvisarPage(citaId: st.pathParameters['id']!)),
              ]),
          GoRoute(
              path: 'cambios/:id',
              builder: (_, st) =>
                  ConflictoSyncPage(conflictoId: st.pathParameters['id']!)),
          GoRoute(
            path: 'bloqueos/nuevo',
            builder: (_, st) => BloqueoPage(
              inicio: DateTime.tryParse(st.uri.queryParameters['inicio'] ?? '')
                  ?.toUtc(),
              fin: DateTime.tryParse(st.uri.queryParameters['fin'] ?? '')
                  ?.toUtc(),
              fecha: fechaDeParametro(st.uri.queryParameters['fecha']),
            ),
          ),
          GoRoute(
              path: 'bloqueos/:id',
              builder: (_, st) =>
                  BloqueoPage(bloqueoId: st.pathParameters['id'])),
        ],
      ),
      GoRoute(
          path: '/pacientes/nuevo',
          builder: (_, __) => const PacienteFormPage()),
      GoRoute(
          path: '/pacientes/:id',
          builder: (_, st) =>
              ExpedientePage(pacienteId: st.pathParameters['id']!),
          routes: [
            GoRoute(
                path: 'editar',
                builder: (_, st) =>
                    PacienteFormPage(pacienteId: st.pathParameters['id'])),
            // Pestañas del expediente: la ruta solo decide cuál se abre primero.
            for (final t in const ['datos', 'citas'])
              GoRoute(
                  path: t,
                  builder: (_, st) => ExpedientePage(
                      pacienteId: st.pathParameters['id']!, pestana: t)),
            GoRoute(
                path: 'plan',
                builder: (_, st) => ExpedientePage(
                    pacienteId: st.pathParameters['id']!, pestana: 'plan'),
                routes: [
                  GoRoute(
                      path: ':planId',
                      builder: (_, st) => PlanPage(
                          pacienteId: st.pathParameters['id']!,
                          planId: st.pathParameters['planId']!)),
                ]),
            GoRoute(
                path: 'cuenta',
                builder: (_, st) => ExpedientePage(
                    pacienteId: st.pathParameters['id']!, pestana: 'cuenta'),
                routes: [
                  GoRoute(
                      path: 'abono',
                      builder: (_, st) =>
                          AbonoPage(pacienteId: st.pathParameters['id']!)),
                  GoRoute(
                      path: 'comprobante/:archivoId',
                      builder: (_, st) => ComprobantePagoPage(
                          archivoId: st.pathParameters['archivoId']!)),
                  GoRoute(
                      path: 'pagos/:pagoId/comprobante',
                      builder: (_, st) => AdjuntarComprobantePage(
                          pacienteId: st.pathParameters['id']!,
                          pagoId: st.pathParameters['pagoId']!)),
                ]),
            GoRoute(
                path: 'perfil/editar',
                builder: (_, st) =>
                    EditarPerfilPage(pacienteId: st.pathParameters['id']!)),
            GoRoute(
                path: 'tutores',
                builder: (_, st) =>
                    TutoresPage(pacienteId: st.pathParameters['id']!)),
            GoRoute(
                path: 'historia',
                builder: (_, st) => ExpedientePage(
                    pacienteId: st.pathParameters['id']!, pestana: 'historia'),
                routes: [
                  GoRoute(
                      path: 'editar',
                      builder: (_, st) => HistoriaFormPage(
                          pacienteId: st.pathParameters['id']!)),
                  GoRoute(
                      path: 'versiones',
                      builder: (_, st) => VersionesHistoriaPage(
                          pacienteId: st.pathParameters['id']!),
                      routes: [
                        GoRoute(
                          path: ':v',
                          builder: (_, st) => VersionHistoriaPage(
                              pacienteId: st.pathParameters['id']!,
                              version:
                                  int.tryParse(st.pathParameters['v'] ?? '') ??
                                      0),
                        ),
                      ]),
                ]),
            GoRoute(
                path: 'notas',
                builder: (_, st) => ExpedientePage(
                    pacienteId: st.pathParameters['id']!, pestana: 'notas'),
                routes: [
                  GoRoute(
                      path: 'nueva',
                      builder: (_, st) =>
                          NotaFormPage(pacienteId: st.pathParameters['id']!)),
                  GoRoute(
                    path: 'editar',
                    // Sin la nota en `extra` (restauración o deep link) no se abre «Nueva nota».
                    redirect: (_, st) => st.extra is Nota
                        ? null
                        : '/pacientes/${st.pathParameters['id']}/notas',
                    builder: (_, st) => NotaFormPage(
                        pacienteId: st.pathParameters['id']!,
                        nota: st.extra as Nota),
                  ),
                ]),
          ]),
      GoRoute(path: '/cuenta', builder: (_, __) => const CuentaPage()),
      GoRoute(
        path: '/cuenta/password',
        builder: (_, __) => const CambiarPasswordPage(obligatorio: false),
      ),
      GoRoute(
          path: '/cuenta/apariencia',
          builder: (_, __) => const AparienciaPage()),
      GoRoute(
          path: '/cuenta/sesiones', builder: (_, __) => const SesionesPage()),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

class _Cargando extends ConsumerWidget {
  const _Cargando();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final comprobando =
        ref.watch(authControllerProvider.select((s) => s.comprobandoConexion));
    return Scaffold(
      body: Center(
        child: Semantics(
          liveRegion: true,
          label: comprobando ? 'Comprobando la conexión…' : 'Cargando…',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              if (comprobando) ...[
                const SizedBox(height: 16),
                const Text('Comprobando la conexión…'),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
