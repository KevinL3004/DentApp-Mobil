import 'package:timezone/data/latest_10y.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// Zona horaria de la clínica (la del teléfono nunca decide qué es "hoy", AG-73).
class Zona {
  Zona._(this.location);

  final tz.Location location;
  static bool _lista = false;

  /// Inicializa la base de zonas una sola vez (`main()` y pruebas).
  static void inicializar() {
    if (_lista) return;
    tzdata.initializeTimeZones();
    _lista = true;
  }

  static const guatemala = 'America/Guatemala';

  factory Zona.de(String nombre) {
    inicializar();
    return Zona._(tz.getLocation(nombre));
  }

  /// Medianoche local de [fecha] (aaaa-mm-dd) expresada en UTC.
  DateTime inicioDelDiaUtc(DateTime fecha) => aUtc(fecha, 0);

  /// Hora de pared local `minutos` desde medianoche de [fecha], en UTC.
  DateTime aUtc(DateTime fecha, int minutos) =>
      tz.TZDateTime(location, fecha.year, fecha.month, fecha.day, minutos ~/ 60, minutos % 60)
          .toUtc();

  /// Fecha local (sin hora) de un instante.
  DateTime fechaLocal(DateTime instante) {
    final l = tz.TZDateTime.from(instante.toUtc(), location);
    return DateTime.utc(l.year, l.month, l.day);
  }

  /// Instante convertido a hora de pared (para mostrar).
  DateTime local(DateTime instante) {
    final l = tz.TZDateTime.from(instante.toUtc(), location);
    return DateTime(l.year, l.month, l.day, l.hour, l.minute, l.second);
  }

  /// Minutos desde medianoche local.
  int minutosDelDia(DateTime instante) {
    final l = tz.TZDateTime.from(instante.toUtc(), location);
    return l.hour * 60 + l.minute;
  }
}
