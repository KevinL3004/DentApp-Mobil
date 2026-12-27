/// Doctor activo de la clínica (`GET /planes/opciones`): solo id y nombre, sin datos de contacto.
class DoctorOpcion {
  const DoctorOpcion(this.id, this.nombre);
  final String id;
  final String nombre;
}

/// Motivo de rechazo de plan del catálogo `MOTIVO_RECHAZO_PLAN`.
class MotivoRechazoPlan {
  const MotivoRechazoPlan(this.id, this.nombre, {required this.pideTexto});
  final String id;
  final String nombre;
  final bool pideTexto;
}

/// Opciones del plan que sirve el servidor a **cualquier rol del personal** (contrato §5), igual
/// que la web: los doctores salen de aquí y no del caché de la agenda, que no siempre los trae
/// (p. ej. a la ASISTENTE). Nada de esto se guarda en disco.
class OpcionesPlan {
  const OpcionesPlan({required this.doctores, required this.motivosRechazo});

  factory OpcionesPlan.desde(Map<String, dynamic> j) {
    String? texto(Object? v) => v is String && v.isNotEmpty ? v : null;
    return OpcionesPlan(
      doctores: [
        for (final d in (j['doctores'] as List?) ?? const [])
          if (d is Map && texto(d['id']) != null && texto(d['nombre']) != null)
            DoctorOpcion(d['id'] as String, d['nombre'] as String)
      ],
      motivosRechazo: [
        for (final m in (j['motivosRechazo'] as List?) ?? const [])
          if (m is Map && texto(m['id']) != null && texto(m['nombre']) != null)
            MotivoRechazoPlan(m['id'] as String, m['nombre'] as String,
                pideTexto: m['pideTexto'] == true)
      ],
    );
  }

  final List<DoctorOpcion> doctores;
  final List<MotivoRechazoPlan> motivosRechazo;
}
