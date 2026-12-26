import '../../agenda/domain/modelos.dart';
import 'plan.dart';

/// «Marcar como realizada» (backend §5): el plan debe estar ACEPTADO y la línea PENDIENTE.
/// Cualquier rol del personal puede; el 403 del servidor es respaldo.
bool puedeRealizarLinea(PlanTratamiento plan, LineaPlan linea) =>
    plan.estado == EstadoPlan.aceptado && linea.estado == EstadoLinea.pendiente;

/// Las líneas solo se editan con el plan PROPUESTO o ACEPTADO y la línea aún no realizada
/// (PT-05). En el móvil no hay edición (se hace en la web); la regla queda para no divergir.
bool lineaEditable(EstadoPlan plan, EstadoLinea linea) =>
    (plan == EstadoPlan.propuesto || plan == EstadoPlan.aceptado) &&
    linea == EstadoLinea.pendiente;

/// Cambiar precio o descuento: solo DOCTOR y ENCARGADA (la ASISTENTE usa el precio de catálogo).
bool puedeCambiarPrecio(Rol rol) => rol.esGestor;

/// Cambiar precio o descuento exige un motivo de al menos 3 caracteres.
bool motivoPrecioValido(String? motivo) => (motivo ?? '').trim().length >= 3;

/// ¿El plan sigue abierto? (para mostrar su fecha de vencimiento).
bool planAbierto(PlanTratamiento p) =>
    p.estado == EstadoPlan.propuesto || p.estado == EstadoPlan.aceptado;
