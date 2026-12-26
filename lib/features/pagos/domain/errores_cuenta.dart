import '../../../core/network/api_error.dart';
import '../../pacientes/domain/errores_expediente.dart';
import 'abono.dart';
import '../../agenda/domain/formato.dart';

/// Mensaje al **leer** el estado de cuenta.
String mensajeLecturaCuenta(ApiFallo f) {
  if (esSinRed(f)) return textoSinConexion('el estado de cuenta');
  return mensajeLectura(f, 'el estado de cuenta');
}

/// Mensaje al **registrar un abono**. Textos por código del backend, en español.
String mensajeAbono(ApiFallo f) {
  if (esSinRed(f)) return textoNoGuardadoSinRed;
  switch (f.codigo) {
    case 'REFERENCIA_DUPLICADA':
      return 'Ya existe un pago con esa referencia.';
    case 'REFERENCIA_REQUERIDA':
      return 'Ingresa la referencia o boleta.';
    case 'PAGO_MONTO_MAXIMO':
    case 'MONTO_INVALIDO':
      return 'Revisa el monto. El máximo por pago es ${quetzales(maxPagoCentavos)}.';
    case 'FECHA_PAGO_INVALIDA':
      return 'La fecha del pago no es válida: no puede ser futura ni de hace más de $maxDiasAtrasPago días.';
    case 'OP_ID_EN_USO':
    case 'ID_INVALIDO':
      return 'No se pudo guardar. Intenta de nuevo.';
  }
  if (f.statusCode == 404 || f.tipo == FalloTipo.noEncontrado) {
    return 'No encontramos este paciente. Puede que ya no esté disponible.';
  }
  if (f.tipo == FalloTipo.accesoDenegado || f.statusCode == 403) {
    return 'Tu rol no permite esta acción.';
  }
  if (f.tipo == FalloTipo.demasiadosIntentos) {
    return 'Demasiados intentos. Espera un momento.';
  }
  if (f.statusCode == 422) return 'Revisa los campos marcados.';
  return 'No se pudo guardar. Tus datos siguen aquí; intenta de nuevo.';
}

/// Mensaje al **adjuntar el comprobante** (el abono ya quedó registrado).
String mensajeComprobante(ApiFallo f) {
  final base = switch (f.codigo) {
    'ARCHIVO_TIPO_NO_PERMITIDO' => 'Solo se admiten imágenes JPEG o PNG.',
    'ARCHIVO_MUY_GRANDE' => 'La imagen supera los 5 MB.',
    'ARCHIVO_REQUERIDO' => 'Falta la imagen del comprobante.',
    'ARCHIVO_NO_DISPONIBLE' ||
    'ARCHIVOS_NO_DISPONIBLES' =>
      'El almacenamiento de imágenes no está disponible por ahora.',
    'TRANSICION_INVALIDA' => 'El pago está anulado y no admite comprobante.',
    'ACCION_NO_PERMITIDA' =>
      'Tu rol no permite cambiar un comprobante ya adjuntado.',
    _ => null,
  };
  if (base != null) return base;
  if (esSinRed(f)) return 'No se pudo subir la imagen: sin conexión.';
  if (f.statusCode == 413) return 'La imagen supera los 5 MB.';
  if (f.tipo == FalloTipo.demasiadosIntentos) {
    return 'Demasiados intentos. Espera un momento.';
  }
  return 'No se pudo subir el comprobante.';
}
