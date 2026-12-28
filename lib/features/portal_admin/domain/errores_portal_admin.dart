import '../../../core/network/api_error.dart';
import '../../pacientes/domain/errores_expediente.dart';

/// Textos de error de las acciones del portal para el personal. Siempre por código del servidor,
/// nunca el `mensaje` crudo ni datos del paciente.

/// Mensaje al **leer** la bandeja del portal.
String mensajeLecturaPortal(ApiFallo f) =>
    mensajeLectura(f, 'el portal de pacientes');

/// ¿Otra persona ya resolvió esto (o ya no existe)? Se cierra el diálogo y se recarga la lista.
bool yaResuelto(ApiFallo f) =>
    f.statusCode == 404 ||
    f.tipo == FalloTipo.noEncontrado ||
    esVersionDesactualizada(f) ||
    f.codigo == 'TRANSICION_INVALIDA' ||
    f.codigo == 'COMPROBANTE_RESUELTO';

const textoYaResuelto = 'Otra persona ya resolvió esto. Se actualizó la lista.';

String? _generico(ApiFallo f) {
  if (esSinRed(f)) return textoNoGuardadoSinRed;
  if (f.tipo == FalloTipo.accesoDenegado || f.statusCode == 403) {
    return 'Tu rol no permite esta acción.';
  }
  if (f.tipo == FalloTipo.demasiadosIntentos) {
    return 'Demasiados intentos. Espera un momento.';
  }
  return null;
}

/// Validar un comprobante.
String mensajeValidarComprobante(ApiFallo f) {
  switch (f.codigo) {
    case 'REFERENCIA_DUPLICADA':
      return 'Ya existe un pago con esa referencia. Revisa que no se haya registrado antes.';
    case 'MONTO_INVALIDO':
    case 'PAGO_MONTO_MAXIMO':
      return 'Revisa el monto: debe ser mayor que cero y de hasta Q 20,000.00.';
    case 'FECHA_PAGO_INVALIDA':
      return 'La fecha del pago no es válida: no puede ser futura ni de hace más de 60 días.';
    case 'ARCHIVO_NO_DISPONIBLE':
      return 'La imagen no está disponible por ahora.';
  }
  return _generico(f) ??
      (f.statusCode == 422
          ? 'Revisa los campos marcados.'
          : 'No se pudo validar el comprobante. Intenta de nuevo.');
}

/// Rechazar un comprobante.
String mensajeRechazarComprobante(ApiFallo f) =>
    _generico(f) ??
    (f.statusCode == 422
        ? 'Elige un motivo de la lista.'
        : 'No se pudo rechazar el comprobante. Intenta de nuevo.');

/// Aceptar una cita apartada sin pago.
String mensajeAceptarSinPago(ApiFallo f) {
  if (f.codigo == 'COMPROBANTE_PENDIENTE') {
    return 'Esta cita tiene un comprobante por validar. Valídalo o recházalo antes de aceptarla sin pago.';
  }
  return _generico(f) ?? 'No se pudo aceptar la cita. Intenta de nuevo.';
}

/// Rechazar (cancelar) una cita apartada desde el portal.
String mensajeRechazarSolicitud(ApiFallo f) =>
    _generico(f) ??
    (f.statusCode == 422
        ? 'Elige el motivo de la cancelación.'
        : 'No se pudo cancelar la cita. Intenta de nuevo.');
