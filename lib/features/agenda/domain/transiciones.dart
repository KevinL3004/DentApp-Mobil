import 'espacios.dart' show toleranciaNoAsistioMin;
import 'modelos.dart';

/// Máquina de estados de la cita (diseño §1.6) y acciones por rol, estado y hora.

/// Transiciones normales (sin corrección).
const transicionesNormales = <String, Set<String>>{
  'AGENDADA': {'CONFIRMADA', 'ATENDIDA', 'NO_ASISTIO', 'CANCELADA'},
  'CONFIRMADA': {
    'AGENDADA',
    'ATENDIDA',
    'NO_ASISTIO',
    'CANCELADA'
  }, // AGENDADA solo al reprogramar
  'ATENDIDA': <String>{},
  'NO_ASISTIO': <String>{},
  'CANCELADA': <String>{},
};

bool transicionValida(String desde, String hacia) =>
    transicionesNormales[desde]?.contains(hacia) ?? false;

/// Corrección de un estado final (AG-38): de un estado final a cualquier otro estado distinto.
bool correccionValida(String desde, String hacia) =>
    estadosFinales.contains(desde) &&
    desde != hacia &&
    (estadosCorregibles.contains(hacia) || estadosFinales.contains(hacia));

enum Accion {
  confirmar,
  atender,
  noAsistio,
  cancelar,
  reprogramar,
  editar,
  corregirEstado,
  agendarNueva,

  /// Solo desde SOLICITADA (REST, sin sync): confirma la cita con la reserva pendiente.
  aceptarSinPago,

  /// Solo desde SOLICITADA (REST, sin sync): la clínica la cancela, sin cobro.
  rechazarSolicitud,
}

class AccionesCita {
  const AccionesCita(this.disponibles,
      {this.atenderDesde, this.noAsistioDesde});
  final Set<Accion> disponibles;

  /// Mientras sea futuro, se muestra el texto "Podrás marcarla como atendida desde las…".
  final DateTime? atenderDesde;
  final DateTime? noAsistioDesde;
  bool puede(Accion a) => disponibles.contains(a);
}

/// Qué acciones muestra el detalle de una cita (spec UI §6.4). `ahora` es UTC.
/// Ocultar es comodidad: el servidor siempre revalida.
AccionesCita accionesDeCita(Cita c, Rol rol, DateTime ahora) {
  final a = <Accion>{};
  // SOLICITADA (contrato §6): nunca cambia sola; confirmar, atender, no asistió, cancelar y
  // reprogramar dan 409 TRANSICION_INVALIDA. Solo se acepta, se rechaza o se edita doctor/sillón/motivo.
  if (c.esSolicitada) {
    return const AccionesCita(
        {Accion.aceptarSinPago, Accion.rechazarSolicitud, Accion.editar});
  }
  if (c.activa) {
    final yaInicio = !ahora.isBefore(c.inicio);
    final yaTolerancia = !ahora.isBefore(
        c.inicio.add(const Duration(minutes: toleranciaNoAsistioMin)));
    if (c.estado == 'AGENDADA' && !yaInicio) a.add(Accion.confirmar);
    if (yaInicio) a.add(Accion.atender);
    if (yaTolerancia) a.add(Accion.noAsistio);
    a
      ..add(Accion.cancelar)
      ..add(Accion.reprogramar)
      ..add(Accion.editar);
    return AccionesCita(a,
        atenderDesde: yaInicio ? null : c.inicio,
        noAsistioDesde: yaTolerancia
            ? null
            : c.inicio.add(const Duration(minutes: toleranciaNoAsistioMin)));
  }
  a.add(Accion.agendarNueva);
  if (rol.esGestor) a.add(Accion.corregirEstado);
  return AccionesCita(a);
}

/// Una cita con estado CONFIRMADA no se vuelve a confirmar.
bool puedeConfirmar(Cita c) => c.estado == 'AGENDADA';
