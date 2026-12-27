import '../../../core/network/api_error.dart';

/// Textos de error del portal (spec UI `portal.md` §0). El mensaje del servidor nunca se muestra:
/// solo el `codigo`. Ningún texto revela si un celular, correo, DPI o clínica existe.
const textoSinRed = 'Necesitas conexión a internet para ver esto.';
const textoSinRedEnviar =
    'Sin conexión a internet. Revisa tu red e inténtalo de nuevo.';
const textoError5xx = 'No se pudo cargar. Inténtalo de nuevo.';
const texto429 = 'Demasiados intentos. Espera un momento e inténtalo otra vez.';
const textoSesionTerminada = 'Tu sesión terminó. Entra de nuevo.';

/// Espera tras un 429 sin `Retry-After` (decidido por el CTO, 2026-12-25).
const esperaPor429 = Duration(seconds: 30);

Duration esperaDe(ApiFallo f) => f.retryAfter ?? esperaPor429;

bool esSinRed(ApiFallo f) => f.tipo == FalloTipo.sinRed;
bool es429(ApiFallo f) => f.tipo == FalloTipo.demasiadosIntentos;

/// Un rechazo definitivo del servidor (4xx salvo 429): el reintento ya no es «el mismo envío».
bool esRechazoDefinitivo(ApiFallo f) {
  final s = f.statusCode;
  return s != null && s >= 400 && s < 500 && s != 429;
}

/// Mensaje por `codigo` / estado. [lectura] cambia solo el texto genérico de red y de servidor.
String mensajePortal(ApiFallo f, {bool lectura = true}) {
  if (esSinRed(f)) return lectura ? textoSinRed : textoSinRedEnviar;
  if (es429(f)) return texto429;
  switch (f.codigo) {
    case 'CREDENCIALES_INVALIDAS':
      return 'Celular, correo o contraseña incorrectos.';
    case 'SESION_INVALIDA':
      return textoSesionTerminada;
    case 'PASSWORD_ACTUAL_INCORRECTA':
      return 'La contraseña actual no es correcta.';
    case 'PASSWORD_DEBIL':
      return 'Elige otra contraseña: al menos 12 caracteres, que no sea común ni contenga tu nombre, celular o correo.';
    case 'PASSWORD_IGUAL':
      return 'La contraseña nueva debe ser distinta de la actual.';
    case 'MENOR_DE_EDAD':
      return 'Para menores de 18 años la solicitud la hace su madre, padre o tutor.';
    case 'TERMINOS_DESACTUALIZADOS':
      return 'Los términos cambiaron. Léelos y acéptalos de nuevo.';
    case 'IDENTIFICADOR_NO_DISPONIBLE':
      return 'Ese celular o correo no está disponible.';
    case 'HORARIO_NO_DISPONIBLE':
      return 'Ese horario ya no está disponible. Elige otro.';
    case 'LIMITE_CITAS':
      return 'Ya tienes el máximo de citas apartadas. Llama a la clínica.';
    case 'COMPROBANTE_EN_REVISION':
      return 'Ya enviaste un comprobante; la clínica lo está revisando.';
    case 'CITA_NO_ADMITE_COMPROBANTE':
      return 'Esta cita ya no necesita comprobante.';
    case 'COMPROBANTE_RECHAZOS_AGOTADOS':
      return 'Esta cita ya no admite más comprobantes. Llama a la clínica.';
    case 'ARCHIVO_MUY_GRANDE':
      return 'La imagen pesa más de 5 MB. Elige una más ligera.';
    case 'ARCHIVO_TIPO_NO_PERMITIDO':
      return 'Solo se aceptan fotos JPG o PNG.';
    case 'ARCHIVO_NO_DISPONIBLE':
      return 'La imagen no está disponible por ahora.';
  }
  switch (f.statusCode) {
    case 413:
      return 'La imagen pesa más de 5 MB. Elige una más ligera.';
    case 403:
      return 'No tienes acceso a esta sección.';
    case 404:
      return 'No encontramos esta información. Puede que ya no esté disponible.';
    case 400:
    case 422:
      return 'Revisa los campos marcados.';
    case 409:
      return 'No se pudo completar. Actualiza la pantalla e inténtalo de nuevo.';
  }
  if (f.tipo == FalloTipo.servidor || (f.statusCode ?? 0) >= 500) {
    return lectura ? textoError5xx : 'Algo salió mal. Inténtalo de nuevo.';
  }
  return lectura ? textoError5xx : 'No se pudo completar. Inténtalo de nuevo.';
}

/// Nombre de pila para saludar («Hola, Ana»): el primer nombre.
String nombreDePila(String nombres) {
  final p = nombres.trim().split(RegExp(r'\s+'));
  return p.isEmpty ? '' : p.first;
}

/// Teléfono de la clínica listo para `tel:`: acepta `+502XXXXXXXX` o 8 dígitos; `null` si no sirve.
String? telefonoParaLlamar(String? t) {
  if (t == null) return null;
  final d = t.replaceAll(RegExp(r'[\s-]'), '');
  if (RegExp(r'^\+502\d{8}$').hasMatch(d)) return d;
  if (RegExp(r'^\d{8}$').hasMatch(d)) return '+502$d';
  return null;
}

/// Categoría del rechazo de un comprobante (el paciente solo ve la categoría, no el texto libre).
String textoRechazoComprobante(String? motivo) => switch (motivo) {
      'ILEGIBLE' => 'ilegible',
      'MONTO_INCORRECTO' => 'monto incorrecto',
      'DEPOSITO_NO_ENCONTRADO' => 'no encontramos el depósito',
      _ => 'otro motivo',
    };
