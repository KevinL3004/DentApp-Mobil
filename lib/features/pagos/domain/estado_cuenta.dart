import 'dinero.dart';

int _centavos(Object? v) {
  final c = centavosDeApi(v);
  if (c == null) throw const FormatException('monto');
  return c;
}

/// Una fila del estado de cuenta (`GET /pacientes/:id/estado-cuenta`).
class MovimientoCuenta {
  const MovimientoCuenta({
    required this.fecha,
    required this.tipo,
    required this.cargoTipo,
    required this.estado,
    required this.monto,
    required this.cubiertoPorAbono,
    required this.saldoAcumulado,
    required this.motivos,
    this.pagoId,
    this.pagoVersion,
    this.tieneComprobante = false,
    this.comprobanteArchivoId,
  });

  factory MovimientoCuenta.desde(Map<String, dynamic> j) {
    final f = DateTime.tryParse((j['fecha'] as String?) ?? '');
    if (f == null) throw const FormatException('fecha');
    final cubierto = j['cubiertoPorAbono'];
    final m = j['motivos'];
    return MovimientoCuenta(
      fecha: f.toUtc(),
      tipo: (j['tipo'] as String?) ?? '',
      cargoTipo: j['cargoTipo'] as String?,
      estado: (j['estado'] as String?) ?? '',
      monto: _centavos(j['monto']),
      cubiertoPorAbono: cubierto == null ? null : _centavos(cubierto),
      saldoAcumulado: _centavos(j['saldoAcumulado']),
      motivos: m is Map
          ? {
              for (final e in m.entries)
                if (e.value is String) '${e.key}': e.value as String
            }
          : const {},
      // Solo las filas PAGO/ABONO los traen; la clave del objeto en el almacén nunca sale (contrato §5).
      pagoId: j['pagoId'] is String ? j['pagoId'] as String : null,
      pagoVersion: j['pagoVersion'] is int ? j['pagoVersion'] as int : null,
      tieneComprobante: j['tieneComprobante'] == true,
      comprobanteArchivoId: j['comprobanteArchivoId'] is String
          ? j['comprobanteArchivoId'] as String
          : null,
    );
  }

  final DateTime fecha;

  /// `CARGO`, `PAGO` o `ABONO`.
  final String tipo;
  final String? cargoTipo;
  final String estado;
  final int monto;
  final int? cubiertoPorAbono;
  final int saldoAcumulado;

  /// Solo los recibe DOCTOR/ENCARGADA (ajuste, exoneración, anulación).
  final Map<String, String> motivos;

  /// Id del pago (solo PAGO/ABONO): con él se adjunta, se ve y se anula el comprobante.
  /// Nunca se deducen de la posición de la fila ni del monto.
  final String? pagoId;

  /// Versión del pago: es la `versionEsperada` de la anulación.
  final int? pagoVersion;
  final bool tieneComprobante;

  /// Archivo del comprobante (`GET /archivos/:id/contenido`); solo si el pago lo tiene.
  final String? comprobanteArchivoId;

  bool get esCobro => tipo == 'CARGO';

  /// Hay un pago concreto al que aplicar acciones (el servidor lo manda solo en PAGO/ABONO).
  bool get esPago => !esCobro && pagoId != null;

  /// Un pago ya anulado no admite acciones (el servidor responde 409 `TRANSICION_INVALIDA`).
  bool get pagoAnulado => estado == 'ANULADO';
}

class EstadoCuenta {
  const EstadoCuenta(
      {required this.movimientos, required this.saldo, required this.retenido});

  factory EstadoCuenta.desde(Map<String, dynamic> j) => EstadoCuenta(
        movimientos: [
          for (final m in (j['movimientos'] as List?) ?? const [])
            MovimientoCuenta.desde(Map<String, dynamic>.from(m as Map))
        ],
        saldo: _centavos(j['saldo']),
        retenido: j['retenido'] == null ? null : _centavos(j['retenido']),
      );

  final List<MovimientoCuenta> movimientos;

  /// Con signo: positivo = debe, negativo = a favor.
  final int saldo;

  /// Solo DOCTOR/ENCARGADA lo reciben.
  final int? retenido;
}

String conceptoMovimiento(MovimientoCuenta m) {
  final cargo = switch (m.cargoTipo) {
    'TRATAMIENTO' => 'Tratamiento',
    'ANTICIPO' => 'Anticipo',
    'RESERVA' => 'Reserva',
    'CANCELACION' => 'Cobro por cancelación',
    null => null,
    final otro => otro,
  };
  switch (m.tipo) {
    case 'CARGO':
      return cargo ?? 'Cargo';
    case 'PAGO':
      return cargo == null ? 'Pago' : 'Pago de ${cargo.toLowerCase()}';
    case 'ABONO':
      return cargo == null
          ? 'Abono a cuenta'
          : 'Abono a cuenta (${cargo.toLowerCase()})';
    default:
      return m.tipo.isEmpty ? 'Movimiento' : m.tipo;
  }
}

String etiquetaEstadoMovimiento(String estado) => switch (estado) {
      'PENDIENTE' => 'Pendiente',
      'PAGADO' => 'Pagado',
      'ANULADO' => 'Anulado',
      'EXONERADO' => 'Exonerado',
      'RETENIDO' => 'Retenido',
      'VIGENTE' => 'Vigente',
      'APLICADO_COMO_ABONO' => 'Aplicado como abono',
      _ => estado, // clave desconocida: se muestra tal cual
    };

String etiquetaMotivo(String clave) => switch (clave) {
      'ajuste' => 'Ajuste',
      'exoneracion' => 'Exoneración',
      'anulacion' => 'Anulación',
      _ => clave,
    };

/// Saldo con signo en texto (nunca solo color): «Debe Q 450.00», «A favor Q 50.00» o «Sin saldo pendiente».
String etiquetaSaldo(int centavos, String Function(int) formato) {
  if (centavos > 0) return 'Debe ${formato(centavos)}';
  if (centavos < 0) return 'A favor ${formato(-centavos)}';
  return 'Sin saldo pendiente';
}
