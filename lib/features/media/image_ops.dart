/// Colour adjustments shared by the editor preview and the image isolate.
///
/// Both sides use the same 4x5 matrix, so the saved picture matches what the
/// user sees on screen.
class ColorAdjust {
  const ColorAdjust({
    this.brightness = 0,
    this.contrast = 0,
    this.saturation = 0,
  });

  /// -1 (black) to 1 (white).
  final double brightness;

  /// -1 (flat grey) to 1 (hard).
  final double contrast;

  /// -1 (grey) to 1 (strong colour).
  final double saturation;

  bool get isDefault => brightness == 0 && contrast == 0 && saturation == 0;

  ColorAdjust copyWith({double? brightness, double? contrast, double? saturation}) =>
      ColorAdjust(
        brightness: brightness ?? this.brightness,
        contrast: contrast ?? this.contrast,
        saturation: saturation ?? this.saturation,
      );

  bool get isEmpty => isDefault;

  /// Row-major matrix in the 0..255 space used by `ColorFilter.matrix`.
  List<double> matrix() {
    final double s = 1 + saturation;
    final double k = 1 + contrast;
    const double lumR = 0.2126;
    const double lumG = 0.7152;
    const double lumB = 0.0722;
    final double sr = (1 - s) * lumR * k;
    final double sg = (1 - s) * lumG * k;
    final double sb = (1 - s) * lumB * k;
    final double offset = 128 - 128 * k + brightness * 255;
    return <double>[
      sr + s * k, sg, sb, 0, offset,
      sr, sg + s * k, sb, 0, offset,
      sr, sg, sb + s * k, 0, offset,
      0, 0, 0, 1, 0,
    ];
  }

  @override
  bool operator ==(Object other) =>
      other is ColorAdjust &&
      other.brightness == brightness &&
      other.contrast == contrast &&
      other.saturation == saturation;

  @override
  int get hashCode => Object.hash(brightness, contrast, saturation);
}

/// Applies a colour matrix to one 0..255 channel triple.
///
/// Used by the isolate so the saved pixels are computed exactly like the
/// preview.
class ColorMatrix {
  ColorMatrix(List<double> values)
      : _m = List<double>.unmodifiable(values);

  final List<double> _m;

  int red(num r, num g, num b) => _clamp(_m[0] * r + _m[1] * g + _m[2] * b + _m[4]);

  int green(num r, num g, num b) => _clamp(_m[5] * r + _m[6] * g + _m[7] * b + _m[9]);

  int blue(num r, num g, num b) => _clamp(_m[10] * r + _m[11] * g + _m[12] * b + _m[14]);

  static int _clamp(num value) {
    final int rounded = value.round();
    if (rounded < 0) return 0;
    if (rounded > 255) return 255;
    return rounded;
  }
}
