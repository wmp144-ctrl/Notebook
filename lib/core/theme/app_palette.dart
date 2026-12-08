import 'package:flutter/material.dart';

/// Central colour definitions for the app.
///
/// The palette is intentionally small and calm: soft pastel surfaces for
/// backgrounds and cards, one saturated accent for actions, and clearly
/// separated ink colours for text.
abstract final class AppPalette {
  // Pastel surface palette (from the design brief).
  static const Color lavender = Color(0xFFF7F5FF);
  static const Color mint = Color(0xFFE8F4EE);
  static const Color peach = Color(0xFFFFF0E7);
  static const Color blue = Color(0xFFEAF1FC);
  static const Color cream = Color(0xFFFFF6D9);
  static const Color white = Color(0xFFFFFFFF);

  // Accents.
  static const Color violet = Color(0xFF7B6BD9);
  static const Color violetDeep = Color(0xFF5B4BC4);
  static const Color mintAccent = Color(0xFF4FA98B);
  static const Color peachAccent = Color(0xFFE08A62);
  static const Color blueAccent = Color(0xFF5686C9);
  static const Color danger = Color(0xFFD9645C);

  // Ink.
  static const Color ink = Color(0xFF26253A);
  static const Color inkSoft = Color(0xFF55526B);
  static const Color inkMuted = Color(0xFF8A87A0);
  static const Color hairline = Color(0xFFEDEBF5);

  // Dark surfaces.
  static const Color darkBackground = Color(0xFF14131C);
  static const Color darkSurface = Color(0xFF1D1C28);
  static const Color darkSurfaceHigh = Color(0xFF262537);
  static const Color darkHairline = Color(0xFF333146);
  static const Color darkInk = Color(0xFFF2F1F8);
  static const Color darkInkSoft = Color(0xFFB9B6CC);

  /// Pastel colours a user can pick for a note card (ARGB values).
  static const List<int> noteColors = <int>[
    0xFFF7F5FF, // lavender
    0xFFE8F4EE, // mint
    0xFFFFF0E7, // peach
    0xFFEAF1FC, // blue
    0xFFFFF6D9, // cream
    0xFFFFFFFF, // white
    0xFFFDEFF4, // blush
    0xFFF0F0F5, // stone
  ];

  static Color noteColor(int argb, Brightness brightness) {
    if (brightness == Brightness.light) return Color(argb);
    // Dark mode: keep the hue but darken strongly so cards never glare.
    final HSLColor hsl = HSLColor.fromColor(Color(argb));
    return hsl
        .withLightness((hsl.lightness * 0.18) + 0.10)
        .withSaturation(hsl.saturation * 0.55)
        .toColor();
  }
}
