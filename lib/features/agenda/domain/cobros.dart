import 'package:uuid/uuid.dart';

import 'modelos.dart';

/// Reglas de cobros, pagos y saldo (diseño §2.2 y §5). Todo en centavos enteros.

/// Id del cargo que genera una operación: ambos lados lo calculan (H-05).
String cargoIdDe(String opId) => const Uuid().v5(opId, 'cargo');

/// Pagos vigentes (no anulados) de un cargo.
int pagado(List<Pago> pagos, String cargoId) =>
    pagos.where((p) => p.cargoId == cargoId && !p.anulado).fold(0, (a, p) => a + p.monto);

/// Lo que falta por pagar de un cargo (negativo = pagó de más).
int faltaDe(Cargo c, List<Pago> pagos) => c.monto - pagado(pagos, c.id);

/// Saldo del paciente con signo: positivo = debe; negativo = saldo a favor.
/// Solo cuentan los cargos PENDIENTE o PAGADO; ANULADO, EXONERADO y RETENIDO
/// (y sus pagos) no cuentan.
int saldoPaciente(List<Cargo> cargos, List<Pago> pagos) {
  var s = 0;
  for (final c in cargos) {
    if (c.estado == 'PENDIENTE' || c.estado == 'PAGADO') s += faltaDe(c, pagos);
  }
  return s;
}

String textoSaldo(int centavos, String Function(int) fmt) {
  if (centavos > 0) return 'Debe ${fmt(centavos)}';
  if (centavos < 0) return 'Saldo a favor ${fmt(-centavos)}';
  return 'Al día';
}

/// Estado que corresponde a un cargo según sus pagos: PAGADO si el saldo es <= 0.
/// No toca estados que solo cambian por comandos (EXONERADO, ANULADO, RETENIDO).
String estadoSegunPagos(Cargo c, List<Pago> pagos) {
  if (c.estado != 'PENDIENTE' && c.estado != 'PAGADO') return c.estado;
  return faltaDe(c, pagos) <= 0 ? 'PAGADO' : 'PENDIENTE';
}

/// Qué pasa con el anticipo de la cita al cancelarla o marcarla "No asistió" (S6, H-05):
/// sin pagos se anula; con algún pago vigente queda RETENIDO (la clínica lo conserva).
String? estadoAnticipoTrasPerderCita(Cargo anticipo, List<Pago> pagos) {
  if (anticipo.tipo != 'ANTICIPO') return null;
  if (anticipo.estado == 'PENDIENTE' && pagado(pagos, anticipo.id) == 0) return 'ANULADO';
  if (anticipo.estado == 'PENDIENTE' || anticipo.estado == 'PAGADO') {
    return pagado(pagos, anticipo.id) > 0 ? 'RETENIDO' : 'ANULADO';
  }
  return null;
}

/// ¿Hay que pedir anticipo al agendar? Paciente nuevo sin anticipo vigente (P12):
/// ANULADO y RETENIDO no cuentan como vigente.
bool requiereAnticipo({required bool pacienteNuevo, required List<Cargo> cargosDelPaciente}) {
  if (!pacienteNuevo) return false;
  return !cargosDelPaciente.any(
      (c) => c.tipo == 'ANTICIPO' && c.estado != 'ANULADO' && c.estado != 'RETENIDO');
}

/// Validación de un pago antes de encolarlo. Devuelve el mensaje de error o null.
String? validarPago({
  required int monto,
  required String medio,
  required String? referencia,
  required DateTime pagadoEn,
  required DateTime ahora,
}) {
  if (monto <= 0) return 'El monto debe ser mayor que cero.';
  if (medio != 'EFECTIVO' && (referencia == null || referencia.trim().isEmpty)) {
    return 'Escribe el número de referencia o de boleta.';
  }
  if (pagadoEn.isAfter(ahora.add(const Duration(minutes: 5)))) {
    return 'La fecha del pago no puede ser futura.';
  }
  return null;
}

/// Referencia normalizada igual que el servidor: trim, mayúsculas, sin espacios.
String normalizarReferencia(String r) => r.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
