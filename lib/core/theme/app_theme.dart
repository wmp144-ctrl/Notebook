import 'package:flutter/material.dart';

import 'app_palette.dart';

/// Builds the light and dark themes for the app.
///
/// Kept in one place so every screen shares the same spacing, radii and
/// typography, which is what makes the UI feel like one product.
abstract final class AppTheme {
  static const double radiusSmall = 12;
  static const double radiusMedium = 18;
  static const double radiusLarge = 26;

  static ThemeData light() => _build(Brightness.light);

  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final bool isLight = brightness == Brightness.light;

    final ColorScheme scheme = ColorScheme(
      brightness: brightness,
      primary: isLight ? AppPalette.violet : const Color(0xFFB3A8FF),
      onPrimary: Colors.white,
      primaryContainer:
          isLight ? const Color(0xFFEDE9FF) : const Color(0xFF322C5A),
      onPrimaryContainer:
          isLight ? AppPalette.violetDeep : const Color(0xFFE4DEFF),
      secondary: isLight ? AppPalette.mintAccent : const Color(0xFF8FD7BF),
      onSecondary: Colors.white,
      secondaryContainer:
          isLight ? AppPalette.mint : const Color(0xFF213A34),
      onSecondaryContainer:
          isLight ? const Color(0xFF1F4A3C) : const Color(0xFFCDEEE3),
      tertiary: isLight ? AppPalette.peachAccent : const Color(0xFFF0B394),
      onTertiary: Colors.white,
      tertiaryContainer: isLight ? AppPalette.peach : const Color(0xFF3D2A22),
      onTertiaryContainer:
          isLight ? const Color(0xFF6B3A22) : const Color(0xFFF8DACA),
      error: AppPalette.danger,
      onError: Colors.white,
      errorContainer: const Color(0xFFFBE4E2),
      onErrorContainer: const Color(0xFF7A2620),
      surface: isLight ? AppPalette.white : AppPalette.darkSurface,
      onSurface: isLight ? AppPalette.ink : AppPalette.darkInk,
      surfaceContainerHighest: isLight
          ? const Color(0xFFF3F1FA)
          : AppPalette.darkSurfaceHigh,
      onSurfaceVariant:
          isLight ? AppPalette.inkSoft : AppPalette.darkInkSoft,
      outline: isLight ? const Color(0xFFDCD8EA) : AppPalette.darkHairline,
      outlineVariant: isLight ? AppPalette.hairline : const Color(0xFF2C2A3D),
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: isLight ? AppPalette.ink : AppPalette.white,
      onInverseSurface:
          isLight ? AppPalette.white : AppPalette.ink,
      inversePrimary: isLight ? const Color(0xFFB3A8FF) : AppPalette.violet,
    );

    final TextTheme text = _textTheme(
      isLight ? AppPalette.ink : AppPalette.darkInk,
      isLight ? AppPalette.inkSoft : AppPalette.darkInkSoft,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor:
          isLight ? AppPalette.lavender : AppPalette.darkBackground,
      textTheme: text,
      splashFactory: InkSparkle.splashFactory,
      visualDensity: VisualDensity.standard,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge,
        toolbarHeight: 60,
      ),
      cardTheme: CardTheme(
        color: isLight ? AppPalette.white : AppPalette.darkSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMedium),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isLight
            ? const Color(0xFFF4F2FB)
            : AppPalette.darkSurfaceHigh,
        hintStyle: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        labelStyle: text.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
        floatingLabelStyle: text.labelMedium?.copyWith(color: scheme.primary),
        iconColor: scheme.onSurfaceVariant,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSmall),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSmall),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSmall),
          borderSide: BorderSide(color: scheme.primary, width: 1.4),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          minimumSize: const Size(0, 46),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSmall),
          ),
          textStyle: text.labelLarge,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          textStyle: WidgetStatePropertyAll<TextStyle?>(text.labelLarge),
          padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
            EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          ),
          side: WidgetStatePropertyAll<BorderSide>(
            BorderSide(color: scheme.outlineVariant),
          ),
          shape: WidgetStatePropertyAll<OutlinedBorder>(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusSmall),
            ),
          ),
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: scheme.onSurfaceVariant,
        textColor: scheme.onSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusSmall),
        ),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 3,
        activeTrackColor: scheme.primary,
        inactiveTrackColor: scheme.outlineVariant,
        thumbColor: scheme.primary,
        overlayColor: scheme.primary.withOpacity(0.12),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearMinHeight: 3,
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll<double>(7),
        radius: const Radius.circular(8),
        thumbColor: WidgetStatePropertyAll<Color>(
          scheme.onSurfaceVariant.withOpacity(0.35),
        ),
      ),
      navigationDrawerTheme: NavigationDrawerThemeData(
        backgroundColor: isLight ? AppPalette.white : AppPalette.darkSurface,
        surfaceTintColor: Colors.transparent,
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: text.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSmall),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: scheme.onSurfaceVariant,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: isLight
            ? const Color(0xFFF4F2FB)
            : AppPalette.darkSurfaceHigh,
        side: BorderSide.none,
        labelStyle: text.labelMedium,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isLight ? AppPalette.ink : AppPalette.darkSurfaceHigh,
        contentTextStyle: text.bodyMedium?.copyWith(color: Colors.white),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusSmall),
        ),
      ),
      dialogTheme: DialogTheme(
        backgroundColor: isLight ? AppPalette.white : AppPalette.darkSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusLarge),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: isLight ? AppPalette.white : AppPalette.darkSurface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: scheme.outline,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: isLight ? AppPalette.white : AppPalette.darkSurfaceHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusSmall),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: isLight ? AppPalette.ink : AppPalette.darkSurfaceHigh,
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: text.bodySmall?.copyWith(color: Colors.white),
      ),
    );
  }

  static TextTheme _textTheme(Color primary, Color secondary) {
    TextStyle style(double size, FontWeight weight,
            {double height = 1.5, double? spacing}) =>
        TextStyle(
          fontSize: size,
          fontWeight: weight,
          height: height,
          letterSpacing: spacing,
          color: primary,
        );

    return TextTheme(
      displayLarge: style(46, FontWeight.w700, height: 1.15, spacing: -0.6),
      displayMedium: style(38, FontWeight.w700, height: 1.18, spacing: -0.4),
      displaySmall: style(32, FontWeight.w700, height: 1.2),
      headlineLarge: style(28, FontWeight.w700, height: 1.25),
      headlineMedium: style(24, FontWeight.w700, height: 1.28),
      headlineSmall: style(21, FontWeight.w600, height: 1.3),
      titleLarge: style(19, FontWeight.w600, height: 1.35),
      titleMedium: style(16, FontWeight.w600, height: 1.4),
      titleSmall: style(14, FontWeight.w600, height: 1.4),
      bodyLarge: style(16, FontWeight.w400, height: 1.7),
      bodyMedium: style(14, FontWeight.w400, height: 1.7),
      bodySmall: style(12.5, FontWeight.w400, height: 1.6, spacing: 0.1)
          .copyWith(color: secondary),
      labelLarge: style(14, FontWeight.w600, height: 1.2),
      labelMedium: style(12.5, FontWeight.w500, height: 1.2)
          .copyWith(color: secondary),
      labelSmall: style(11, FontWeight.w500, height: 1.2)
          .copyWith(color: secondary),
    );
  }
}
