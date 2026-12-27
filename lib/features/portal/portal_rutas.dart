import 'package:go_router/go_router.dart';

import '../cuenta/presentation/apariencia_page.dart';
import 'presentation/apartar_cita_page.dart';
import 'presentation/avisos_portal_page.dart';
import 'presentation/cambiar_password_portal_page.dart';
import 'presentation/citas_portal_page.dart';
import 'presentation/comprobante_portal_page.dart';
import 'presentation/cuenta_portal_page.dart';
import 'presentation/informacion_portal_page.dart';
import 'presentation/inicio_portal_page.dart';
import 'presentation/login_portal_page.dart';
import 'presentation/mi_cuenta_portal_page.dart';
import 'presentation/plan_portal_page.dart';
import 'presentation/registro_portal_page.dart';
import 'presentation/selector_enlace.dart';
import 'presentation/solicitar_acceso_page.dart';

const rutaPortal = '/portal';
const rutaPortalEntrar = '/portal/entrar';
const rutaPortalRegistro = '/portal/registro';
const rutaPortalCambiarPassword = '/portal/cambiar-password';

/// Rutas del portal del paciente. Las públicas (entrar, registro) se pueden abrir sin sesión; el resto
/// exige sesión del paciente (lo decide `decidirRedireccion`).
final List<RouteBase> rutasPortal = [
  GoRoute(path: rutaPortalEntrar, builder: (_, __) => const LoginPortalPage()),
  GoRoute(
      path: rutaPortalRegistro, builder: (_, __) => const RegistroPortalPage()),
  GoRoute(
    path: rutaPortalCambiarPassword,
    builder: (_, __) => const CambiarPasswordPortalPage(obligatorio: true),
  ),
  GoRoute(
      path: rutaPortal,
      builder: (_, __) => const InicioPortalPage(),
      routes: [
        GoRoute(
            path: 'seleccionar',
            builder: (_, __) => const SeleccionarEnlacePage()),
        GoRoute(
            path: 'solicitar', builder: (_, __) => const SolicitarAccesoPage()),
        GoRoute(path: 'apartar', builder: (_, __) => const ApartarCitaPage()),
        GoRoute(
            path: 'citas',
            builder: (_, __) => const CitasPortalPage(),
            routes: [
              GoRoute(
                path: ':id/comprobante',
                builder: (_, st) =>
                    ComprobantePortalPage(citaId: st.pathParameters['id']!),
              ),
            ]),
        GoRoute(
            path: 'mis-datos',
            builder: (_, __) => const InformacionPortalPage()),
        GoRoute(
            path: 'plan',
            builder: (_, __) => const PlanesPortalPage(),
            routes: [
              GoRoute(
                path: ':id',
                builder: (_, st) =>
                    PlanDetallePortalPage(planId: st.pathParameters['id']!),
              ),
            ]),
        GoRoute(
            path: 'estado-de-cuenta',
            builder: (_, __) => const EstadoCuentaPortalPage()),
        GoRoute(path: 'avisos', builder: (_, __) => const AvisosPortalPage()),
        GoRoute(
            path: 'mi-cuenta',
            builder: (_, __) => const MiCuentaPortalPage(),
            routes: [
              GoRoute(
                path: 'password',
                builder: (_, __) =>
                    const CambiarPasswordPortalPage(obligatorio: false),
              ),
              GoRoute(
                  path: 'apariencia',
                  builder: (_, __) => const AparienciaPage()),
              GoRoute(
                  path: 'sesiones',
                  builder: (_, __) => const SesionesPortalPage()),
            ]),
      ]),
];
