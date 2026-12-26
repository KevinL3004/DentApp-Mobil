import '../../pagos/domain/dinero.dart';

enum EstadoPlan {
  propuesto,
  aceptado,
  rechazado,
  vencido,
  completado,
  desconocido
}

enum EstadoLinea { pendiente, realizada, quitada, desconocido }

EstadoPlan estadoPlanDe(Object? v) => switch (v) {
      'PROPUESTO' => EstadoPlan.propuesto,
      'ACEPTADO' => EstadoPlan.aceptado,
      'RECHAZADO' => EstadoPlan.rechazado,
      'VENCIDO' => EstadoPlan.vencido,
      'COMPLETADO' => EstadoPlan.completado,
      _ => EstadoPlan.desconocido,
    };

EstadoLinea estadoLineaDe(Object? v) => switch (v) {
      'PENDIENTE' => EstadoLinea.pendiente,
      'REALIZADA' => EstadoLinea.realizada,
      'QUITADA' => EstadoLinea.quitada,
      _ => EstadoLinea.desconocido,
    };

String etiquetaEstadoPlan(EstadoPlan e) => switch (e) {
      EstadoPlan.propuesto => 'Propuesto',
      EstadoPlan.aceptado => 'Aceptado',
      EstadoPlan.rechazado => 'Rechazado',
      EstadoPlan.vencido => 'Vencido',
      EstadoPlan.completado => 'Completado',
      EstadoPlan.desconocido => 'Estado desconocido',
    };

/// Centavos obligatorios: un monto ilegible no se inventa (se rechaza la respuesta entera).
int _centavos(Object? v) {
  final c = centavosDeApi(v);
  if (c == null) throw const FormatException('monto');
  return c;
}

DateTime? _instante(Object? v) =>
    v is String ? DateTime.tryParse(v)?.toUtc() : null;

class LineaPlan {
  const LineaPlan({
    required this.id,
    required this.nombre,
    required this.piezas,
    required this.fechaProgramada,
    required this.precio,
    required this.descuento,
    required this.montoCobrar,
    required this.estado,
    required this.realizadaEn,
  });

  factory LineaPlan.desde(Map<String, dynamic> j) => LineaPlan(
        id: j['id'] as String,
        nombre: (j['nombre'] as String?) ?? 'Tratamiento',
        piezas: [
          for (final p in (j['piezas'] as List?) ?? const [])
            if (p is int) p
        ],
        fechaProgramada: j['fechaProgramada'] as String?,
        precio: _centavos(j['precio']),
        descuento: _centavos(j['descuento']),
        montoCobrar: _centavos(j['montoCobrar']),
        estado: estadoLineaDe(j['estado']),
        realizadaEn: j['realizadaEn'] as String?,
      );

  final String id;
  final String nombre;
  final List<int> piezas;

  /// `YYYY-MM-DD` o null.
  final String? fechaProgramada;
  final int precio;
  final int descuento;
  final int montoCobrar;
  final EstadoLinea estado;

  /// `YYYY-MM-DD` o null.
  final String? realizadaEn;
}

/// Totales que calcula el servidor (el cliente no recalcula): centavos.
class TotalesPlan {
  const TotalesPlan({
    required this.total,
    required this.descuento,
    required this.realizado,
    required this.pendientePorRealizar,
    required this.pagado,
    required this.saldo,
  });

  factory TotalesPlan.desde(Map<String, dynamic> j) => TotalesPlan(
        total: _centavos(j['total']),
        descuento: _centavos(j['descuento']),
        realizado: _centavos(j['realizado']),
        pendientePorRealizar: _centavos(j['pendientePorRealizar']),
        pagado: _centavos(j['pagado']),
        saldo: _centavos(j['saldo']),
      );

  final int total;
  final int descuento;
  final int realizado;
  final int pendientePorRealizar;
  final int pagado;

  /// Con signo: positivo = debe, negativo = a favor.
  final int saldo;
}

class PlanTratamiento {
  const PlanTratamiento({
    required this.id,
    required this.estado,
    required this.version,
    required this.doctorId,
    required this.doctorNombre,
    required this.creadoEn,
    required this.venceEn,
    required this.lineas,
    required this.totales,
  });

  factory PlanTratamiento.desde(Map<String, dynamic> j) {
    final d = Map<String, dynamic>.from(j['doctorTratante'] as Map);
    return PlanTratamiento(
      id: j['id'] as String,
      estado: estadoPlanDe(j['estado']),
      version: j['version'] as int,
      doctorId: d['id'] as String,
      doctorNombre: (d['nombre'] as String?) ?? 'Doctor',
      creadoEn: _instante(j['creadoEn']),
      venceEn: _instante(j['venceEn']),
      lineas: [
        for (final l in (j['lineas'] as List?) ?? const [])
          LineaPlan.desde(Map<String, dynamic>.from(l as Map))
      ],
      totales:
          TotalesPlan.desde(Map<String, dynamic>.from(j['totales'] as Map)),
    );
  }

  final String id;
  final EstadoPlan estado;

  /// Versión del plan: es la `versionEsperada` de «realizar» (no la de la línea).
  final int version;
  final String doctorId;
  final String doctorNombre;
  final DateTime? creadoEn;

  /// Solo viene si el plan está abierto (PROPUESTO/ACEPTADO con líneas pendientes).
  final DateTime? venceEn;
  final List<LineaPlan> lineas;
  final TotalesPlan totales;
}
