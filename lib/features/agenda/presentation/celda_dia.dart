import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';

/// Celda de un día del calendario de la agenda (Mes / 2 semanas / Semana).
///
/// `table_calendar` coloca la celda dentro de un `Stack` suelto: sin tamaño propio la celda se
/// ajusta a su contenido (el "círculo" quedaba del tamaño del texto, lo cortaba y el área táctil era
/// diminuta). Por eso aquí la celda ocupa **toda** la casilla (área táctil = casilla, >= 48 dp) y el
/// número va solo dentro de su círculo, de tamaño propio. El conteo de citas y el símbolo de estado
/// (UA-2: no dependen del color) van debajo, fuera del círculo.
class CeldaDia extends StatelessWidget {
  const CeldaDia({
    super.key,
    required this.dia,
    required this.etiqueta,
    required this.icono,
    required this.citas,
    this.esHoy = false,
    this.seleccionado = false,
    this.fuera = false,
  });

  /// Diámetro mínimo del círculo del número (a escala de texto 1,0).
  static const double diametroMinimo = 36;

  /// Tamaño base del número y del conteo; el sistema los escala con el factor de texto.
  static const double _tamanoNumero = 14;
  static const double _tamanoConteo = 11;

  /// Desde esta escala de texto el conteo se omite (queda el símbolo): no cabe en el ancho.
  static const double _escalaSinConteo = 1.6;

  final int dia;
  final String etiqueta;
  final IconData icono;
  final int citas;
  final bool esHoy;
  final bool seleccionado;
  final bool fuera;

  /// Diámetro del círculo: crece con la escala de texto para que el número (1-2 dígitos) quepa
  /// completo y centrado aun con el texto grande del sistema.
  static double diametro(TextScaler escala) =>
      math.max(diametroMinimo, escala.scale(_tamanoNumero) * 1.5 + 4);

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final escala = MediaQuery.textScalerOf(context);
    final d = diametro(escala);
    final colorNumero =
        seleccionado ? c.onPrimary : (fuera ? c.textMuted : c.text);
    final colorIndicador = fuera ? c.textMuted : c.text;
    final conteo = citas > 0 && escala.scale(1) < _escalaSinConteo;
    return Semantics(
      label: etiqueta,
      button: true,
      selected: seleccionado,
      excludeSemantics: true,
      child: SizedBox.expand(
        child: Center(
          // Red de seguridad: si algún tipo de letra no cabe, se reduce todo junto (el círculo
          // sigue siendo círculo) en vez de desbordar.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: d,
                height: d,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: seleccionado ? c.primary : null,
                  shape: BoxShape.circle,
                  border: esHoy && !seleccionado
                      ? Border.all(color: c.primary, width: 2)
                      : null,
                ),
                child: Text(
                  '$dia',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: _tamanoNumero,
                    height:
                        1, // caja ajustada al número: centrado óptico en el círculo
                    fontWeight: esHoy || seleccionado ? FontWeight.w600 : null,
                    color: colorNumero,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Row(mainAxisSize: MainAxisSize.min, children: [
                if (conteo)
                  Padding(
                    padding: const EdgeInsets.only(right: 2),
                    child: Text('$citas',
                        style: TextStyle(
                            fontSize: _tamanoConteo, color: colorIndicador)),
                  ),
                Icon(icono, size: 10, color: colorIndicador),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}
