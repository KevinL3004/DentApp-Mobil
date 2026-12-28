import 'formato.dart';
import 'modelos.dart';
import '../../../core/time/zona.dart';

/// Plantillas fijas del aviso asistido (§6.2, H-13): llevan el nombre de la clínica y
/// **nunca** el motivo ni el nombre del paciente (el texto queda en WhatsApp y en el teléfono).
String mensajeCancelacion(
    {required String clinica,
    required DateTime inicioLocal,
    int? cobroCentavos}) {
  final base =
      'Hola, te escribimos de $clinica. Tu cita del ${diaConFecha(inicioLocal)} '
      'a las ${hora12(inicioLocal)} fue cancelada. Si quieres agendar otra, respóndenos aquí.';
  return cobroCentavos == null
      ? base
      : '$base Cobro por cancelación: ${quetzales(cobroCentavos)}.';
}

String mensajeReprogramacion(
        {required String clinica, required DateTime nuevoInicioLocal}) =>
    'Hola, te escribimos de $clinica. Tu cita se movió al ${diaConFecha(nuevoInicioLocal)} '
    'a las ${hora12(nuevoInicioLocal)}. Si no puedes asistir, avísanos.';

/// Mensaje según el motivo del aviso pendiente de la cita.
String mensajeAviso({
  required Cita cita,
  required ClinicaCfg clinica,
  required Zona zona,
  int? cobroCentavos,
}) {
  final inicio = zona.local(cita.inicio);
  return cita.avisoMotivo == 'REPROGRAMACION'
      ? mensajeReprogramacion(clinica: clinica.nombre, nuevoInicioLocal: inicio)
      : mensajeCancelacion(
          clinica: clinica.nombre,
          inicioLocal: inicio,
          cobroCentavos: cobroCentavos);
}

final _reTelefono = RegExp(r'^\+502\d{8}$');

/// Se revalida justo antes de armar el enlace (H-13).
bool telefonoValido(String? t) => t != null && _reTelefono.hasMatch(t);

/// `https://wa.me/502XXXXXXXX?text=…`; `null` si el teléfono no es válido.
Uri? enlaceWhatsapp(String? telefono, String mensaje) {
  if (!telefonoValido(telefono)) return null;
  return Uri.parse(
      'https://wa.me/${telefono!.substring(1)}?text=${Uri.encodeComponent(mensaje)}');
}

/// `tel:+502XXXXXXXX`; `null` si el teléfono no es válido.
Uri? enlaceLlamada(String? telefono) =>
    telefonoValido(telefono) ? Uri.parse('tel:$telefono') : null;
