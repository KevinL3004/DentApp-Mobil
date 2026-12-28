import '../../../core/network/api_error.dart';
import 'espacios.dart';
import 'formato.dart';

/// Textos exactos de los errores del API (spec UI §12). Nunca se muestra el `mensaje`
/// crudo del servidor. Los datos entre llaves salen del `detalle` (solo ids y horas).
String textoError(
  String? codigo, {
  bool esGestor = false,
  Map<String, dynamic>? detalle,
  String Function(String doctorId)? nombreDoctor,
  String Function(String sillonId)? nombreSillon,
  DateTime Function(DateTime utc)? aLocal,
}) {
  String h(Object? iso) {
    final d = DateTime.tryParse('$iso');
    return d == null ? '' : hora12(aLocal == null ? d : aLocal(d.toUtc()));
  }

  switch (codigo) {
    case 'VERSION_DESACTUALIZADA':
      return 'Esta cita cambió mientras la editabas. Cargamos la versión nueva; revisa y guarda de nuevo.';
    case 'SOLAPE_DOCTOR':
      final citas = detalle?['citas'];
      if (citas is List && citas.isNotEmpty) {
        final c = citas.first as Map;
        return 'El doctor ya tiene una cita de ${h(c['inicio'])} a ${h(c['fin'])}. Elige otra hora o uno de los espacios libres.';
      }
      return 'Ese doctor ya tiene una cita en ese horario.';
    case 'SOLAPE_SILLON':
      return 'Ese sillón ya está ocupado a esa hora. Elige otro sillón o deja la cita sin sillón.';
    case 'FUERA_DE_HORARIO':
      final motivos = motivosTexto(detalle?['motivos']);
      return esGestor
          ? 'Esa hora queda fuera del horario: $motivos. ¿Agendar de todos modos?'
          : 'Esa hora queda fuera del horario: $motivos. Solo el doctor o la encargada pueden agendarla. Elige otra hora.';
    case 'CITA_EN_PASADO':
      return 'No se puede agendar una cita en una hora que ya pasó. Elige una hora de hoy en adelante.'
          '${esGestor ? ' Si la cita ya se atendió, activa «Registrar como cita ya atendida».' : ''}';
    case 'TRANSICION_INVALIDA':
      return 'Esta cita ya no puede pasar a ese estado. La actualizamos para que veas cómo está ahora.';
    case 'DEMASIADO_PRONTO':
      return 'Todavía no es la hora. Revisa desde cuándo puedes cambiar el estado de la cita.';
    case 'CITA_NO_EDITABLE':
      return 'Esta cita ya terminó y no se puede cambiar. Puedes agendar una nueva.';
    case 'ACCION_NO_PERMITIDA':
      return 'Solo el doctor o la encargada pueden hacer esto.';
    case 'BLOQUEO_CON_CITAS':
      final n = (detalle?['citas'] as List?)?.length ?? 0;
      return 'No se puede guardar el bloqueo: hay ${n == 1 ? '1 cita' : '$n citas'} en ese horario. '
          'Reprograma o cancela esas citas y vuelve a intentarlo.';
    case 'BLOQUEO_PASADO':
      return 'No se puede bloquear un horario que ya pasó.';
    case 'MONTO_INVALIDO':
      return 'Revisa el monto: usa números con hasta 2 decimales, por ejemplo 200.00.';
    case 'DOCTOR_NO_VALIDO':
      return 'Ese doctor ya no está disponible. Elige otro.';
    case 'SILLON_NO_VALIDO':
      return 'Ese sillón ya no está disponible. Elige otro o deja la cita sin sillón.';
    case 'CATALOGO_NO_VALIDO':
      return 'Esa opción ya no está disponible. Elige otra.';
    case 'CARGO_NO_EDITABLE':
      return 'Este cobro ya no se puede cambiar.';
    case 'PAGO_YA_ANULADO':
      return 'Ese pago ya estaba anulado.';
    case 'MONTO_EXCEDE_SALDO':
      return 'El pago es mayor que lo que falta. Solo el doctor o la encargada pueden registrarlo.';
    case 'FECHA_PAGO_INVALIDA':
      return 'La fecha del pago no es válida. Revisa que no sea futura ni muy antigua.';
    case 'REFERENCIA_DUPLICADA':
      return 'Ese número de referencia ya está registrado en otro pago.';
    case 'DEMASIADOS_CONFLICTOS':
      return 'Tienes muchos cambios por resolver. Revisa las alertas antes de seguir.';
    case 'TELEFONO_INVALIDO':
      return 'El teléfono debe tener 8 números.';
    case 'FECHA_FUERA_DE_RANGO':
      return 'Esa fecha está demasiado lejos. Elige una fecha dentro de los próximos 2 años.';
    case 'RANGO_INVALIDO':
      return 'El horario elegido no es válido. Revisa la hora de inicio y la de fin.';
    case 'DEMASIADOS_DISPOSITIVOS':
      return 'Esta cuenta ya se usa en 10 teléfonos, que es el máximo. Pide al doctor o a la encargada que cierre la sesión de un teléfono que ya no uses y vuelve a intentarlo.';
    case 'CUERPO_DEMASIADO_GRANDE':
      return 'Este cambio es demasiado grande para enviarlo. Hazlo de nuevo en partes más pequeñas.';
    case 'ERROR_INTERNO':
      return 'Algo salió mal de nuestro lado. Inténtalo de nuevo en unos minutos.';
    case 'DATOS_BORRADOS':
      return 'No se pudo guardar: la sesión terminó y los datos de este teléfono se están borrando.';
    case 'TIPO_NO_REAPLICABLE':
      return 'Este cambio no se puede rehacer con un toque.';
    case 'NO_ENCONTRADO':
      return 'No encontramos lo que buscabas.';
    case 'CONSENTIMIENTO_WHATSAPP_REQUERIDO':
      return 'El paciente no aceptó mensajes por WhatsApp. Llámale o confirma que quieres escribirle.';
  }
  return 'El servidor no pudo aplicar el cambio.';
}

String motivosTexto(Object? motivos) {
  final l = <String>[
    for (final m in (motivos as List? ?? const []))
      switch (m) {
        'CERRADO' => 'la clínica está cerrada',
        'PAUSA' => 'es la hora de la pausa',
        'BLOQUEO' => 'hay un bloqueo',
        _ => '',
      },
  ].where((e) => e.isNotEmpty).toList();
  return l.isEmpty ? 'fuera del horario' : l.join(' y ');
}

String motivosFueraTexto(List<MotivoFuera> m) =>
    motivosTexto([for (final x in m) x.name.toUpperCase()]);

/// Texto genérico por tipo de fallo de transporte (spec UI §1.2).
String textoFallo(ApiFallo f) {
  switch (f.tipo) {
    case FalloTipo.sinRed:
      return 'No hay conexión con el servidor. Revisa tu internet e inténtalo de nuevo.';
    case FalloTipo.servidor:
    case FalloTipo.reintentar:
      return 'Algo salió mal de nuestro lado. Inténtalo de nuevo en unos minutos.';
    case FalloTipo.demasiadosIntentos:
      return 'Demasiados intentos. Espera un minuto e inténtalo de nuevo.';
    case FalloTipo.accesoDenegado:
      return 'No tienes permiso para esta acción.';
    default:
      return f.codigo != null
          ? textoError(f.codigo)
          : 'No pudimos completar la acción. Inténtalo de nuevo.';
  }
}
