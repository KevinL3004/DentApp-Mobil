import 'package:flutter/material.dart';

import 'app_colors.dart';

/// Tema minimalista v2: botones outline por defecto (el relleno solo en la acción principal),
/// tarjetas sin sombra con borde, Roboto y radio 12. Claro y oscuro comparten la misma forma.
abstract final class AppTheme {
  static const double _radio = 12;

  static ThemeData light() => _construir(DentappColors.light, Brightness.light);
  static ThemeData dark() => _construir(DentappColors.dark, Brightness.dark);

  static ThemeData _construir(DentappColors c, Brightness brillo) {
    final forma =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(_radio));
    final scheme = ColorScheme(
      brightness: brillo,
      primary: c.primary,
      onPrimary: c.onPrimary,
      primaryContainer: c.surfaceAlt,
      onPrimaryContainer: c.text,
      secondary: c.primary,
      onSecondary: c.onPrimary,
      secondaryContainer: c.surfaceAlt,
      onSecondaryContainer: c.text,
      error: c.error,
      onError: brillo == Brightness.light ? Colors.white : c.errorBg,
      errorContainer: c.errorBg,
      onErrorContainer: c.text,
      surface: c.surface,
      onSurface: c.text,
      onSurfaceVariant: c.textMuted,
      surfaceTint: Colors.transparent,
      surfaceContainerLowest: c.bg,
      surfaceContainerLow: c.surface,
      surfaceContainer: c.surface,
      surfaceContainerHigh: c.surface,
      surfaceContainerHighest: c.surfaceAlt,
      outline: c.border,
      outlineVariant: c.divider,
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: c.text,
      onInverseSurface: c.bg,
      inversePrimary: c.primary,
    );
    const textoBoton = TextStyle(fontSize: 16, fontWeight: FontWeight.w500);
    return ThemeData(
      useMaterial3: true,
      brightness: brillo,
      colorScheme: scheme,
      extensions: [c],
      fontFamily: 'Roboto',
      scaffoldBackgroundColor: c.bg,
      canvasColor: c.bg,
      dividerColor: c.divider,
      dividerTheme: DividerThemeData(color: c.divider, thickness: 1, space: 1),
      focusColor: c.focus.withOpacity(0.2),
      appBarTheme: AppBarTheme(
        backgroundColor: c.bg,
        foregroundColor: c.text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      // Botón por defecto: outline (borde y texto primarios, sin relleno).
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.primary,
          disabledForegroundColor: c.text.withOpacity(0.6),
          minimumSize: const Size(64, 48),
          shape: forma,
          side: BorderSide(color: c.primary),
          textStyle: textoBoton,
        ).copyWith(
          side: WidgetStateProperty.resolveWith(
            (s) => BorderSide(
                color:
                    s.contains(WidgetState.disabled) ? c.divider : c.primary),
          ),
        ),
      ),
      // Relleno: una sola acción principal por pantalla o diálogo.
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.primary,
          foregroundColor: c.onPrimary,
          minimumSize: const Size(64, 48),
          shape: forma,
          textStyle: textoBoton,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.primary,
          disabledForegroundColor: c.text.withOpacity(0.6),
          minimumSize: const Size(64, 48),
          shape: forma,
          textStyle: textoBoton,
        ),
      ),
      cardTheme: CardTheme(
        color: c.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(_radio),
            side: BorderSide(color: c.divider)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surface,
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(_radio),
            borderSide: BorderSide(color: c.border)),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(_radio),
            borderSide: BorderSide(color: c.border)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(_radio),
            borderSide: BorderSide(color: c.focus, width: 2)),
        errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(_radio),
            borderSide: BorderSide(color: c.error)),
        focusedErrorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(_radio),
            borderSide: BorderSide(color: c.error, width: 2)),
        helperStyle: TextStyle(color: c.textMuted),
        labelStyle: TextStyle(color: c.textMuted),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: c.surface,
        selectedColor: c.surfaceAlt,
        labelStyle: TextStyle(color: c.text),
        side: BorderSide(color: c.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      dialogTheme: DialogTheme(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 3, // única excepción de sombra (spec §5)
        shape: forma,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: c.surface,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(_radio))),
      ),
      popupMenuTheme: PopupMenuThemeData(
          color: c.surface, surfaceTintColor: Colors.transparent, shape: forma),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: c.surfaceAlt,
        contentTextStyle: TextStyle(color: c.text, fontSize: 14),
        actionTextColor: c.primary,
        behavior: SnackBarBehavior.floating,
        shape: forma,
      ),
      listTileTheme:
          ListTileThemeData(iconColor: c.textMuted, textColor: c.text),
      iconTheme: IconThemeData(color: c.textMuted),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: c.surfaceAlt,
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(
              color:
                  s.contains(WidgetState.selected) ? c.primary : c.textMuted),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => TextStyle(
              fontSize: 12,
              color:
                  s.contains(WidgetState.selected) ? c.primary : c.textMuted),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: c.primary),
      radioTheme: RadioThemeData(fillColor: WidgetStatePropertyAll(c.primary)),
      checkboxTheme: CheckboxThemeData(
        side: BorderSide(color: c.border, width: 2),
        fillColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? c.primary : null),
        checkColor: WidgetStatePropertyAll(c.onPrimary),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? c.onPrimary : c.border),
        trackColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? c.primary : c.surface),
        trackOutlineColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? c.primary : c.border),
      ),
    );
  }
}
