import 'package:flutter/material.dart';

import 'app_palette.dart';

/// Builds the light and dark themes for the app.
///
/// Every screen reads its colours, radii, spacing and text styles from here, so
/// the app keeps one visual identity on Android and Windows.
abstract final class AppTheme {
  // Radii: cards 14–20, buttons 10–14.
  static const double radiusSmall = 12;
  static const double radiusMedium = 16;
  static const double radiusCard = 18;
  static const double radiusLarge = 22;
  static const double radiusPill = 999;

  // Spacing scale used by all layouts.
  static const double space4 = 4;
  static const double space8 = 8;
  static const double space12 = 12;
  static const double space16 = 16;
  static const double space24 = 24;

  static const String fontFamily = 'Vazirmatn';

  /// Quiet, natural shadow for resting cards.
  static List<BoxShadow> softShadow(Brightness brightness) => <BoxShadow>[
        BoxShadow(
          color: Colors.black
              .withOpacity(brightness == Brightness.light ? 0.035 : 0.24),
          blurRadius: 18,
          offset: const Offset(0, 6),
        ),
      ];

  /// Slightly lifted shadow, only while the pointer hovers a card.
  static List<BoxShadow> hoverShadow(Brightness brightness) => <BoxShadow>[
        BoxShadow(
          color: Colors.black
              .withOpacity(brightness == Brightness.light ? 0.07 : 0.34),
          blurRadius: 24,
          offset: const Offset(0, 10),
        ),
      ];

  static ThemeData light() => _build(Brightness.light);

  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final bool isLight = brightness == Brightness.light;
    final Color surface =
        isLight ? AppPalette.surface : AppPalette.darkSurface;
    final Color background =
        isLight ? AppPalette.background : AppPalette.darkBackground;
    final Color ink = isLight ? AppPalette.ink : AppPalette.darkInk;
    final Color inkSoft = isLight ? AppPalette.inkSoft : AppPalette.darkInkSoft;
    final Color line = isLight ? AppPalette.border : AppPalette.darkBorder;

    final ColorScheme scheme = ColorScheme(
      brightness: brightness,
      primary: isLight ? AppPalette.primary : const Color(0xFFB0A6F0),
      // A light violet needs dark text on top of it in dark mode.
      onPrimary: isLight ? Colors.white : const Color(0xFF1B1A26),
      primaryContainer:
          isLight ? AppPalette.lavender : const Color(0xFF2E2A4D),
      onPrimaryContainer:
          isLight ? AppPalette.primaryDeep : const Color(0xFFDCD6FF),
      secondary: isLight ? AppPalette.mintAccent : const Color(0xFF8FD3BA),
      onSecondary: isLight ? Colors.white : const Color(0xFF12201C),
      secondaryContainer: isLight ? AppPalette.mint : const Color(0xFF203632),
      onSecondaryContainer:
          isLight ? const Color(0xFF215040) : const Color(0xFFCBEDE2),
      tertiary:
          isLight ? AppPalette.peachAccent : const Color(0xFFEBB096),
      onTertiary: isLight ? Colors.white : const Color(0xFF241812),
      tertiaryContainer: isLight ? AppPalette.peach : const Color(0xFF3A2A23),
      onTertiaryContainer:
          isLight ? const Color(0xFF6D3C25) : const Color(0xFFF6DCCA),
      error: AppPalette.danger,
      onError: Colors.white,
      errorContainer: isLight ? const Color(0xFFFAE6E4) : const Color(0xFF3D2321),
      onErrorContainer:
          isLight ? const Color(0xFF7A2A24) : const Color(0xFFF6CFCB),
      surface: surface,
      onSurface: ink,
      surfaceContainerHighest:
          isLight ? AppPalette.surfaceMuted : AppPalette.darkSurfaceMuted,
      onSurfaceVariant: inkSoft,
      outline: isLight ? const Color(0xFFDAD9E6) : AppPalette.darkBorder,
      outlineVariant: line,
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: isLight ? AppPalette.ink : AppPalette.surface,
      onInverseSurface: isLight ? AppPalette.surface : AppPalette.ink,
      inversePrimary: isLight ? const Color(0xFFB0A6F0) : AppPalette.primary,
    );

    final TextTheme text = _textTheme(ink, inkSoft);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: fontFamily,
      scaffoldBackgroundColor: background,
      canvasColor: background,
      textTheme: text,
      splashFactory: InkSparkle.splashFactory,
      visualDensity: VisualDensity.standard,
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge,
        toolbarHeight: 60,
      ),
      cardTheme: CardTheme(
        color: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusCard),
          side: BorderSide(color: line),
        ),
      ),
      dividerTheme: DividerThemeData(color: line, thickness: 1, space: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor:
            isLight ? AppPalette.surfaceMuted : AppPalette.darkSurfaceMuted,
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
            BorderSide(color: line),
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
          scheme.onSurfaceVariant.withOpacity(0.3),
        ),
      ),
      navigationDrawerTheme: NavigationDrawerThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSmall),
          ),
          textStyle: text.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          side: BorderSide(color: line),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSmall),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: scheme.onSurfaceVariant,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSmall),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor:
            isLight ? AppPalette.surfaceMuted : AppPalette.darkSurfaceMuted,
        side: BorderSide.none,
        labelStyle: text.labelMedium,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isLight ? AppPalette.ink : AppPalette.darkSurfaceMuted,
        contentTextStyle: text.bodyMedium?.copyWith(color: Colors.white),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusSmall),
        ),
      ),
      dialogTheme: DialogTheme(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusLarge),
        ),
        titleTextStyle: text.titleLarge,
        contentTextStyle: text.bodyMedium,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: scheme.outline,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(radiusLarge)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: isLight ? surface : AppPalette.darkSurfaceMuted,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMedium),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: isLight ? AppPalette.ink : AppPalette.darkSurfaceMuted,
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: text.bodySmall?.copyWith(color: Colors.white),
        waitDuration: const Duration(milliseconds: 400),
      ),
    );
  }

  /// Standard type scale. Vazirmatn needs a little more line height for
  /// Persian, and the sizes stay the same on every screen.
  static TextTheme _textTheme(Color primary, Color secondary) {
    TextStyle style(
      double size,
      FontWeight weight, {
      double height = 1.6,
      double? spacing,
    }) =>
        TextStyle(
          fontSize: size,
          fontWeight: weight,
          height: height,
          letterSpacing: spacing,
          color: primary,
          fontFamily: fontFamily,
          fontFamilyFallback: const <String>['Vazirmatn', 'Segoe UI', 'Tahoma'],
        );

    return TextTheme(
      displayLarge: style(42, FontWeight.w700, height: 1.2, spacing: -0.4),
      displayMedium: style(34, FontWeight.w700, height: 1.22, spacing: -0.3),
      displaySmall: style(29, FontWeight.w700, height: 1.25),
      headlineLarge: style(26, FontWeight.w700, height: 1.3),
      headlineMedium: style(23, FontWeight.w700, height: 1.32),
      headlineSmall: style(20, FontWeight.w600, height: 1.35),
      titleLarge: style(18, FontWeight.w600, height: 1.4),
      titleMedium: style(15.5, FontWeight.w600, height: 1.5),
      titleSmall: style(14, FontWeight.w500, height: 1.5),
      bodyLarge: style(15.5, FontWeight.w400, height: 1.85),
      bodyMedium: style(14, FontWeight.w400, height: 1.8),
      bodySmall: style(12.5, FontWeight.w400, height: 1.7)
          .copyWith(color: secondary),
      labelLarge: style(14, FontWeight.w600, height: 1.3),
      labelMedium: style(12.5, FontWeight.w500, height: 1.3)
          .copyWith(color: secondary),
      labelSmall: style(11.5, FontWeight.w400, height: 1.3)
          .copyWith(color: secondary),
    );
  }
}
