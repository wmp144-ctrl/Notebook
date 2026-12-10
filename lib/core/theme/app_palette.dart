import 'package:flutter/material.dart';

/// Central colour definitions for the app.
///
/// One calm pastel palette is shared by every screen: a light, quiet
/// background, white cards, a single violet accent for actions, and clearly
/// separated ink colours for text. Nothing saturated is used for decoration.
abstract final class AppPalette {
  // ------------------------------------------------------------ light theme
  static const Color background = Color(0xFFF8F8FC);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceMuted = Color(0xFFF4F4FA);
  static const Color lavender = Color(0xFFF0EDFF);
  static const Color mint = Color(0xFFE9F5EF);
  static const Color peach = Color(0xFFFFF0E8);
  static const Color blue = Color(0xFFEAF1FC);
  static const Color cream = Color(0xFFFFF7E5);

  static const Color primary = Color(0xFF8275CF);
  static const Color primaryDeep = Color(0xFF6558B8);

  static const Color ink = Color(0xFF29283A);
  static const Color inkSoft = Color(0xFF5A5971);
  static const Color inkMuted = Color(0xFF88889B);
  static const Color border = Color(0xFFECECF2);

  // ------------------------------------------------------------- dark theme
  static const Color darkBackground = Color(0xFF141420);
  static const Color darkSurface = Color(0xFF1C1B29);
  static const Color darkSurfaceMuted = Color(0xFF232233);
  static const Color darkBorder = Color(0xFF302E42);
  static const Color darkInk = Color(0xFFF1F0F7);
  static const Color darkInkSoft = Color(0xFFB4B2C6);
  static const Color darkInkMuted = Color(0xFF8B899D);

  // --------------------------------------------------------------- accents
  static const Color violet = primary;
  static const Color violetDeep = primaryDeep;
  static const Color white = surface;
  static const Color mintAccent = Color(0xFF5AA78D);
  static const Color peachAccent = Color(0xFFE1936B);
  static const Color blueAccent = Color(0xFF5B87C7);
  static const Color danger = Color(0xFFD4695F);
  static const Color hairline = border;

  /// Pastel colours a user can pick for a note card (ARGB values).
  static const List<int> noteColors = <int>[
    0xFFF0EDFF, // lavender
    0xFFE9F5EF, // mint
    0xFFFFF0E8, // peach
    0xFFEAF1FC, // blue
    0xFFFFF7E5, // cream
    0xFFFFFFFF, // white
    0xFFFDEFF4, // blush
    0xFFF2F2F8, // stone
  ];

  /// A very light pastel rotation, used by icons and empty states.
  static const List<int> pastels = <int>[
    0xFFF0EDFF,
    0xFFE9F5EF,
    0xFFFFF0E8,
    0xFFEAF1FC,
    0xFFFFF7E5,
  ];

  static Color noteColor(int argb, Brightness brightness) {
    if (brightness == Brightness.light) return Color(argb);
    // Dark mode: keep a hint of the hue, on one calm dark level, so cards never
    // glare and never turn muddy.
    final HSLColor hsl = HSLColor.fromColor(Color(argb));
    return hsl.withLightness(0.17).withSaturation(0.22).toColor();
  }
}
