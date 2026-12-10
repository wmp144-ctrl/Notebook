import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Draws an audio waveform from its peaks (0..1 each).
///
/// The bars before [progress] use [playedColor], the rest [color]. When the
/// file has no measured peaks (an imported song, for example) a stable,
/// decorative shape is drawn from [seed], so the player still looks like a
/// recorder app.
class WaveformBars extends StatelessWidget {
  const WaveformBars({
    super.key,
    required this.peaks,
    this.progress = 0,
    this.color = const Color(0xFF9C93D8),
    this.playedColor = const Color(0xFF4FA98B),
    this.height = 34,
    this.bars = 64,
    this.seed = 7,
  });

  final List<double> peaks;
  final double progress;
  final Color color;
  final Color playedColor;
  final double height;
  final int bars;
  final int seed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _WaveformPainter(
          peaks: peaks,
          progress: progress.clamp(0.0, 1.0),
          color: color,
          playedColor: playedColor,
          bars: bars,
          seed: seed,
        ),
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter({
    required this.peaks,
    required this.progress,
    required this.color,
    required this.playedColor,
    required this.bars,
    required this.seed,
  });

  final List<double> peaks;
  final double progress;
  final Color color;
  final Color playedColor;
  final int bars;
  final int seed;

  List<double> get _levels {
    if (peaks.isEmpty) {
      final math.Random random = math.Random(seed);
      return <double>[
        for (int i = 0; i < bars; i++) 0.25 + random.nextDouble() * 0.5,
      ];
    }
    final List<double> out = <double>[];
    final int step = math.max(1, (peaks.length / bars).ceil());
    for (int i = 0; i < peaks.length; i += step) {
      double max = 0;
      for (int j = i; j < math.min(i + step, peaks.length); j++) {
        if (peaks[j] > max) max = peaks[j];
      }
      out.add(max.clamp(0.02, 1.0));
    }
    return out;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final List<double> levels = _levels;
    if (levels.isEmpty) return;
    final double slot = size.width / levels.length;
    final double barWidth = math.max(1.2, slot * 0.62);
    final Paint paint = Paint()..style = PaintingStyle.fill;
    final double playedX = size.width * progress;
    for (int i = 0; i < levels.length; i++) {
      final double center = slot * i + slot / 2;
      final double barHeight = math.max(2, levels[i] * size.height);
      paint.color = center <= playedX ? playedColor : color;
      final Rect rect = Rect.fromCenter(
        center: Offset(center, size.height / 2),
        width: barWidth,
        height: barHeight,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(barWidth / 2)),
        paint,
      );
    }
    if (progress > 0 && progress < 1) {
      canvas.drawLine(
        Offset(playedX, 0),
        Offset(playedX, size.height),
        Paint()
          ..color = playedColor.withOpacity(0.6)
          ..strokeWidth = 1,
      );
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.peaks != peaks ||
      oldDelegate.color != color ||
      oldDelegate.playedColor != playedColor ||
      oldDelegate.seed != seed;
}
