import '../../../core/network/api_error.dart';
import '../../pacientes/domain/errores_expediente.dart';

/// Mensaje al **leer** el plan.
String mensajeLecturaPlan(ApiFallo f) {
  if (esSinRed(f)) return textoSinConexion('el plan');
  if (f.statusCode == 404 || f.tipo == FalloTipo.noEncontrado) {
    return 'No encontramos este plan. Puede que ya no esté disponible.';
  }
  return mensajeLectura(f, 'el plan');
}

/// ¿El fallo indica que la pantalla quedó desactualizada y conviene recargar el plan?
bool planDesactualizado(ApiFallo f) =>
    f.statusCode == 409 &&
    const {
      'VERSION_DESACTUALIZADA',
      'LINEA_NO_PENDIENTE',
      'PLAN_NO_ACEPTADO',
      'TRANSICION_INVALIDA',
    }.contains(f.codigo);

/// Mensaje al **marcar una línea como realizada**. Textos por código del backend, en español.
String mensajeRealizar(ApiFallo f) {
  if (esSinRed(f)) return textoNoGuardadoSinRed;
  switch (f.codigo) {
    case 'VERSION_DESACTUALIZADA':
      return 'Otra persona modificó el plan mientras lo veías. Actualizamos la pantalla; revisa y vuelve a intentar.';
    case 'LINEA_NO_PENDIENTE':
      return 'Esta línea ya no está pendiente. Actualizamos la pantalla.';
    case 'PLAN_NO_ACEPTADO':
      return 'El plan no está aceptado. Acéptalo en la web antes de marcar tratamientos como realizados.';
    case 'TRANSICION_INVALIDA':
      return 'El plan cambió de estado. Actualizamos la pantalla.';
    case 'MONTO_INVALIDO':
      return 'El monto a cobrar de esta línea supera el máximo permitido o no es válido.';
    case 'FECHA_INVALIDA':
      return 'La fecha de realización no es válida.';
    case 'ACCION_NO_PERMITIDA':
      return 'Tu rol no permite esta acción.';
    case 'DOCTOR_NO_VALIDO':
      return 'El doctor elegido no es válido.';
  }
  if (f.statusCode == 404 || f.tipo == FalloTipo.noEncontrado) {
    return 'No encontramos este plan. Puede que ya no esté disponible.';
  }
  if (f.tipo == FalloTipo.accesoDenegado || f.statusCode == 403) {
    return 'Tu rol no permite esta acción.';
  }
  if (f.tipo == FalloTipo.demasiadosIntentos) {
    return 'Demasiados intentos. Espera un momento.';
  }
  if (f.statusCode == 422) return 'Revisa los datos e intenta de nuevo.';
  return 'No se pudo guardar. Intenta de nuevo.';
}
