/// Decisión de Kevin (2026-12-02): con sesión guardada y sin poder renovar, la app
/// trabaja sin red como máximo este número de días desde la última renovación exitosa.
const maxDiasSinRed = 2;

/// Tolerancia a un reloj corrido hacia atrás unos minutos (sincronización de hora).
const _toleranciaReloj = Duration(minutes: 5);

/// `true` si ya pasó el tope. Fecha ausente o ilegible, o claramente en el futuro
/// (reloj manipulado), cuenta como vencida: falla cerrado.
bool vencidaSinRed(DateTime? ultimaRenovacion, DateTime ahora) {
  if (ultimaRenovacion == null) return true;
  final transcurrido = ahora.difference(ultimaRenovacion);
  if (transcurrido < -_toleranciaReloj) return true;
  return transcurrido > const Duration(days: maxDiasSinRed);
}
