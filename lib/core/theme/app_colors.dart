import 'package:flutter/material.dart';

/// Tokens semánticos del sistema de diseño v2 (claro / oscuro). Los widgets leen siempre estos
/// nombres con `context.dc`; nunca un hex ni `Colors.*` suelto. Valores y contrastes WCAG: spec UI §2.
@immutable
class DentappColors extends ThemeExtension<DentappColors> {
  const DentappColors({
    required this.bg,
    required this.surface,
    required this.surfaceAlt,
    required this.text,
    required this.textMuted,
    required this.border,
    required this.divider,
    required this.primary,
    required this.onPrimary,
    required this.success,
    required this.successBg,
    required this.warning,
    required this.warningBg,
    required this.error,
    required this.errorBg,
    required this.focus,
  });

  final Color bg; // fondo de página
  final Color surface; // tarjetas, diálogos, campos
  final Color surfaceAlt; // avisos info, fila seleccionada
  final Color text; // texto principal (tinta)
  final Color textMuted; // texto secundario
  final Color border; // borde de controles (>= 3:1)
  final Color divider; // línea decorativa de tarjetas y separadores
  final Color primary;
  final Color onPrimary;
  final Color success;
  final Color successBg;
  final Color warning;
  final Color warningBg;
  final Color error;
  final Color errorBg;
  final Color focus;

  static const light = DentappColors(
    bg: Color(0xFFF4F8F8),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFE3F2F3),
    text: Color(0xFF10303A),
    textMuted: Color(0xFF48606A),
    border: Color(0xFF6B8189),
    divider: Color(0xFFD5E0E2),
    primary: Color(0xFF0B7480),
    onPrimary: Color(0xFFFFFFFF),
    success: Color(0xFF1E6B3C),
    successBg: Color(0xFFE7F4EC),
    warning: Color(0xFFB4530A),
    warningBg: Color(0xFFFFF6EE),
    error: Color(0xFFA3262A),
    errorBg: Color(0xFFFDECEC),
    focus: Color(0xFF0B7480),
  );

  /// Oscuro sin negro puro; primario #5CC0CD (aprobado por el CTO, 7,36:1 sobre la superficie).
  static const dark = DentappColors(
    bg: Color(0xFF0D1B1F),
    surface: Color(0xFF14262B),
    surfaceAlt: Color(0xFF0F3A41),
    text: Color(0xFFE4EEF0),
    textMuted: Color(0xFFA9BEC3),
    border: Color(0xFF7F989E),
    divider: Color(0xFF2C4248),
    primary: Color(0xFF5CC0CD),
    onPrimary: Color(0xFF00262B),
    success: Color(0xFF6FD08F),
    successBg: Color(0xFF12301F),
    warning: Color(0xFFF0A15F),
    warningBg: Color(0xFF33200F),
    error: Color(0xFFFF9A9D),
    errorBg: Color(0xFF3A1618),
    focus: Color(0xFF7DD4E0),
  );

  @override
  DentappColors copyWith({
    Color? bg,
    Color? surface,
    Color? surfaceAlt,
    Color? text,
    Color? textMuted,
    Color? border,
    Color? divider,
    Color? primary,
    Color? onPrimary,
    Color? success,
    Color? successBg,
    Color? warning,
    Color? warningBg,
    Color? error,
    Color? errorBg,
    Color? focus,
  }) {
    return DentappColors(
      bg: bg ?? this.bg,
      surface: surface ?? this.surface,
      surfaceAlt: surfaceAlt ?? this.surfaceAlt,
      text: text ?? this.text,
      textMuted: textMuted ?? this.textMuted,
      border: border ?? this.border,
      divider: divider ?? this.divider,
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      success: success ?? this.success,
      successBg: successBg ?? this.successBg,
      warning: warning ?? this.warning,
      warningBg: warningBg ?? this.warningBg,
      error: error ?? this.error,
      errorBg: errorBg ?? this.errorBg,
      focus: focus ?? this.focus,
    );
  }

  @override
  DentappColors lerp(ThemeExtension<DentappColors>? other, double t) {
    if (other is! DentappColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return DentappColors(
      bg: l(bg, other.bg),
      surface: l(surface, other.surface),
      surfaceAlt: l(surfaceAlt, other.surfaceAlt),
      text: l(text, other.text),
      textMuted: l(textMuted, other.textMuted),
      border: l(border, other.border),
      divider: l(divider, other.divider),
      primary: l(primary, other.primary),
      onPrimary: l(onPrimary, other.onPrimary),
      success: l(success, other.success),
      successBg: l(successBg, other.successBg),
      warning: l(warning, other.warning),
      warningBg: l(warningBg, other.warningBg),
      error: l(error, other.error),
      errorBg: l(errorBg, other.errorBg),
      focus: l(focus, other.focus),
    );
  }
}

extension DentappColorsContexto on BuildContext {
  /// Tokens del tema activo. Sin la extensión (un `MaterialApp` de prueba) cae al claro.
  DentappColors get dc =>
      Theme.of(this).extension<DentappColors>() ?? DentappColors.light;
}
