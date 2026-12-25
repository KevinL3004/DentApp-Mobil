import '../../agenda/domain/formato.dart';

/// Tope por pago (decidido por Kevin 2026-12-14): Q 20,000. Es el único tope del abono,
/// también para la ASISTENTE. El servidor lo vuelve a comprobar.
const maxPagoCentavos = 2000000;

/// Máximo de días hacia atrás que el servidor acepta para la fecha de un pago.
const maxDiasAtrasPago = 60;

/// Tamaño máximo del comprobante (5 MB).
const maxBytesComprobante = 5 * 1024 * 1024;

enum MedioPago { efectivo, transferencia, deposito, tarjeta, otro }

extension MedioPagoX on MedioPago {
  /// Valor del enum del backend (`MedioPago`).
  String get api => name.toUpperCase();

  String get etiqueta => switch (this) {
        MedioPago.efectivo => 'Efectivo',
        MedioPago.transferencia => 'Transferencia',
        MedioPago.deposito => 'Depósito',
        MedioPago.tarjeta => 'Tarjeta',
        MedioPago.otro => 'Otro',
      };

  /// Todo medio distinto de efectivo exige referencia o boleta.
  bool get exigeReferencia => this != MedioPago.efectivo;
}

/// Resultado de validar el texto del monto: o centavos o un mensaje.
class MontoValidado {
  const MontoValidado.ok(this.centavos) : error = null;
  const MontoValidado.error(this.error) : centavos = null;
  final int? centavos;
  final String? error;
}

MontoValidado validarMontoAbono(String texto) {
  final t = texto.trim();
  if (t.isEmpty) return const MontoValidado.error('Ingresa el monto.');
  final c = parseQuetzales(t);
  if (c == null) {
    return const MontoValidado.error(
        'Usa solo números, con hasta 2 decimales.');
  }
  if (c <= 0) {
    return const MontoValidado.error('Ingresa un monto mayor que cero.');
  }
  if (c > maxPagoCentavos) {
    return MontoValidado.error(
        'El monto máximo por pago es ${quetzales(maxPagoCentavos)}.');
  }
  return MontoValidado.ok(c);
}

String? validarReferencia(MedioPago medio, String texto) {
  final t = texto.trim();
  if (t.length > 60) return 'La referencia admite hasta 60 caracteres.';
  if (medio.exigeReferencia && t.isEmpty) {
    return 'Ingresa la referencia o boleta.';
  }
  return null;
}

/// Tipo MIME según los primeros bytes (JPEG o PNG); null si es otra cosa. No se fía de la extensión.
String? tipoImagen(List<int> b) {
  if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) {
    return 'image/jpeg';
  }
  const png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  if (b.length >= 8) {
    var ok = true;
    for (var i = 0; i < 8; i++) {
      if (b[i] != png[i]) ok = false;
    }
    if (ok) return 'image/png';
  }
  return null;
}

/// Mensaje si el comprobante no sirve (tipo o tamaño); null si es válido.
String? errorComprobante(List<int> bytes) {
  if (bytes.isEmpty) return 'No se pudo leer la imagen.';
  if (tipoImagen(bytes) == null) return 'Solo se admiten imágenes JPEG o PNG.';
  if (bytes.length > maxBytesComprobante) return 'La imagen supera los 5 MB.';
  return null;
}
