/// Decisión de Kevin (2026-12-02): con sesión guardada y sin poder renovar, la app
/// trabaja sin red como máximo este número de días desde la última renovación exitosa.
const maxDiasSinRed = 2;

/// Tolerancia a un reloj corrido hacia atrás unos minutos (sincronización de hora).
const toleranciaReloj = Duration(minutes: 5);

/// `true` si ya pasó el tope. Fecha ausente o ilegible, o claramente en el futuro
/// (reloj manipulado), cuenta como vencida: falla cerrado.
bool vencidaSinRed(DateTime? ultimaRenovacion, DateTime ahora) {
  if (ultimaRenovacion == null) return true;
  final transcurrido = ahora.difference(ultimaRenovacion);
  if (transcurrido < -toleranciaReloj) return true;
  return transcurrido > const Duration(days: maxDiasSinRed);
}

/// `true` si el reloj del teléfono está por detrás del mayor valor que la app ya vio
/// (alguien lo atrasó para estirar el tope). Mitigación parcial: no detecta un reinicio
/// con el reloj atrasado antes de que la app vuelva a correr.
bool relojAtrasado(DateTime? ultimoRelojVisto, DateTime ahora) =>
    ultimoRelojVisto != null &&
    ahora.isBefore(ultimoRelojVisto.subtract(toleranciaReloj));

/// Tope vencido por tiempo transcurrido o por reloj atrasado. No usa la hora del servidor.
bool topeVencido({
  required DateTime? ultimaRenovacion,
  required DateTime? ultimoRelojVisto,
  required DateTime ahora,
}) =>
    vencidaSinRed(ultimaRenovacion, ahora) ||
    relojAtrasado(ultimoRelojVisto, ahora);
