import '../../../core/network/api_error.dart';
import '../auth_controller.dart';
import 'tope_sin_red.dart';

/// Textos de interfaz (spec UI §7). Nunca se muestra el `mensaje` crudo de la API.
abstract final class Textos {
  static const credenciales =
      'Correo o contraseña incorrectos, o la cuenta no está disponible. Si sigues sin poder entrar, '
      'habla con el doctor o la encargada de tu clínica.';
  static const sinRed =
      'No hay conexión con el servidor. Revisa tu internet e inténtalo de nuevo.';
  static const sinRedLogin = 'Necesitas internet para iniciar sesión.';
  static const servidor =
      'Algo salió mal de nuestro lado. Inténtalo de nuevo en unos minutos.';
  static const demasiados =
      'Demasiados intentos. Espera un minuto e inténtalo de nuevo.';
  static const generico = 'Revisa los datos e inténtalo de nuevo.';
  static const passwordIgual =
      'La contraseña nueva debe ser distinta de la actual.';
  static const sinPermiso = 'No tienes permiso para esta acción.';
  static const codigoMfa =
      'El código no es correcto. Escribe el que muestra tu app ahora mismo.';
  static const codigoMfaVerificar =
      'El código no es correcto. Prueba con el que muestra tu app ahora.';
  static const codigoRecuperacion =
      'Ese código de recuperación no es válido o ya se usó.';

  /// Texto genérico por tipo de fallo; los específicos de cada pantalla se resuelven allí.
  static String fallo(FalloTipo t, {bool login = false}) {
    switch (t) {
      case FalloTipo.sinRed:
        return login ? sinRedLogin : sinRed;
      case FalloTipo.servidor:
        return servidor;
      case FalloTipo.demasiadosIntentos:
        return demasiados;
      case FalloTipo.accesoDenegado:
        return sinPermiso;
      case FalloTipo.noEncontrado:
        return 'Esa sesión ya estaba cerrada.';
      case FalloTipo.passwordDebil:
        return 'Esa contraseña no es suficientemente segura. Usa al menos 12 caracteres y no incluyas tu nombre ni tu correo.';
      case FalloTipo.passwordComun:
        return 'Esa contraseña es muy común. Elige una frase más difícil de adivinar.';
      case FalloTipo.sesionInvalida:
        return avisoLogin(AvisoLogin.sesionExpirada);
      default:
        return generico;
    }
  }

  static String avisoLogin(AvisoLogin a) {
    switch (a) {
      case AvisoLogin.sesionExpirada:
        return 'Tu sesión terminó por inactividad o por tiempo. Inicia sesión de nuevo.';
      case AvisoLogin.cerroSesion:
        return 'Cerraste sesión.';
      case AvisoLogin.cerroSesionSoloAqui:
        return 'Cerraste sesión solo en este teléfono, porque no había internet. '
            'Puedes cerrarla en el servidor desde "Mis sesiones" en otro dispositivo.';
      case AvisoLogin.pasoDemasiadoTiempo:
        return 'Pasó demasiado tiempo. Inicia sesión de nuevo.';
      case AvisoLogin.noPudimosVerificar:
        return 'No pudimos verificar tu acceso. Inicia sesión de nuevo.';
      case AvisoLogin.sinRedVencido:
        return 'Han pasado más de $maxDiasSinRed días sin conexión. '
            'Conéctate e inicia sesión para sincronizar.';
      case AvisoLogin.sesionNoRestaurada:
        return 'No pudimos restaurar tu sesión. Inicia sesión de nuevo.';
      case AvisoLogin.pinAgotado:
        return 'Demasiados intentos con el PIN. Inicia sesión de nuevo; tus datos siguen guardados.';
      case AvisoLogin.cuentaDesactivadaSinBorrar:
        return 'Tu cuenta fue desactivada. No pudimos borrar todos los datos de este teléfono; se borrarán al abrir la app de nuevo.';
      case AvisoLogin.cuentaDesactivada:
        return 'Tu cuenta fue desactivada. Los datos de este teléfono se borraron.';
      case AvisoLogin.datosAnterioresBorrados:
        return 'Entró otra persona en este teléfono, así que se borraron los datos de la anterior.';
    }
  }
}

/// Validadores de formulario (spec UI §4). Devuelven `null` si el valor es válido.
abstract final class Validadores {
  static String? correo(String? v) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return 'Escribe tu correo.';
    if (t.length > 254 || !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t)) {
      return 'Revisa el correo: parece incompleto.';
    }
    return null;
  }

  static String? passwordLogin(String? v) {
    if (v == null || v.isEmpty) return 'Escribe tu contraseña.';
    if (v.length > 128) return 'Máximo 128 caracteres.';
    return null;
  }

  static String? passwordNueva(String? v) {
    if (v == null || v.length < 12) return 'Usa al menos 12 caracteres.';
    if (v.length > 128) return 'Máximo 128 caracteres.';
    return null;
  }

  /// Quita espacios y guiones (el código se puede pegar con formato).
  static String soloDigitos(String v) => v.replaceAll(RegExp(r'\s'), '');

  static String? codigo6(String? v) {
    if (!RegExp(r'^\d{6}$').hasMatch(soloDigitos(v ?? ''))) {
      return 'Escribe los 6 dígitos que muestra tu app.';
    }
    return null;
  }

  static String normalizarRecuperacion(String v) =>
      v.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();

  static String? codigoRecuperacion(String? v) {
    final n = normalizarRecuperacion(v ?? '');
    if (n.length < 16 || !RegExp(r'^[A-Z0-9]+$').hasMatch(n)) {
      return 'Escribe el código de recuperación completo.';
    }
    return null;
  }
}
