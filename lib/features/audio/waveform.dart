import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/utils/formatting.dart';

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
    this.showHandle = false,
  });

  final List<double> peaks;
  final double progress;
  final Color color;
  final Color playedColor;
  final double height;
  final int bars;
  final int seed;
  final bool showHandle;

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
          showHandle: showHandle,
        ),
      ),
    );
  }
}

/// A waveform the user can tap or drag to move the playback position.
///
/// While the finger or mouse moves, the playhead follows it and the sound is
/// not disturbed. The seek happens once, when the gesture ends, so dragging
/// over a long recording stays smooth.
class WaveformScrubber extends StatefulWidget {
  const WaveformScrubber({
    super.key,
    required this.peaks,
    required this.progress,
    required this.duration,
    this.onSeekFraction,
    this.color = const Color(0xFF9C93D8),
    this.playedColor = const Color(0xFF4FA98B),
    this.height = 44,
    this.bars = 56,
    this.seed = 7,
    this.semanticLabel = 'نمودار صدا',
  });

  final List<double> peaks;
  final double progress;
  final Duration duration;
  final ValueChanged<double>? onSeekFraction;
  final Color color;
  final Color playedColor;
  final double height;
  final int bars;
  final int seed;
  final String semanticLabel;

  @override
  State<WaveformScrubber> createState() => _WaveformScrubberState();
}

class _WaveformScrubberState extends State<WaveformScrubber> {
  double? _dragFraction;

  void _update(double fraction) {
    final double safe = fraction.clamp(0.0, 1.0);
    if (_dragFraction == safe) return;
    setState(() => _dragFraction = safe);
  }

  void _commit() {
    final double? fraction = _dragFraction;
    if (fraction == null) return;
    widget.onSeekFraction?.call(fraction);
  }

  void _seekTo(double dx, double width) {
    if (width <= 0) return;
    _update(dx / width);
    _commit();
    setState(() => _dragFraction = null);
  }

  @override
  Widget build(BuildContext context) {
    final Duration safeDuration = widget.duration.isNegative
        ? Duration.zero
        : widget.duration;
    final bool enabled =
        widget.onSeekFraction != null && safeDuration > Duration.zero;
    final double progress = (_dragFraction ?? widget.progress).clamp(0.0, 1.0);
    final Duration shown = Duration(
      milliseconds: (safeDuration.inMilliseconds * progress).round(),
    );
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth;
        return Semantics(
          label: widget.semanticLabel,
          value: formatDuration(shown),
          slider: true,
          child: MouseRegion(
            cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: enabled
                  ? (TapDownDetails details) =>
                      _seekTo(details.localPosition.dx, width)
                  : null,
              onHorizontalDragStart: enabled
                  ? (DragStartDetails details) =>
                      _update(details.localPosition.dx / width)
                  : null,
              onHorizontalDragUpdate: enabled
                  ? (DragUpdateDetails details) =>
                      _update(details.localPosition.dx / width)
                  : null,
              onHorizontalDragEnd: enabled
                  ? (DragEndDetails details) {
                      _commit();
                      setState(() => _dragFraction = null);
                    }
                  : null,
              onHorizontalDragCancel: enabled
                  ? () => setState(() => _dragFraction = null)
                  : null,
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: <Widget>[
                  WaveformBars(
                    peaks: widget.peaks,
                    progress: progress,
                    height: widget.height,
                    bars: widget.bars,
                    seed: widget.seed,
                    color: widget.color,
                    playedColor: widget.playedColor,
                    showHandle: _dragFraction != null,
                  ),
                  if (_dragFraction != null)
                    Align(
                      alignment: Alignment(progress * 2 - 1, -1.6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: widget.playedColor,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          formatDuration(shown),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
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
    this.showHandle = false,
  });

  final List<double> peaks;
  final double progress;
  final Color color;
  final Color playedColor;
  final int bars;
  final int seed;
  final bool showHandle;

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
    if (showHandle) {
      canvas.drawCircle(
        Offset(playedX, size.height / 2),
        5,
        Paint()..color = playedColor,
      );
      canvas.drawCircle(
        Offset(playedX, size.height / 2),
        2,
        Paint()..color = Colors.white,
      );
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.peaks != peaks ||
      oldDelegate.color != color ||
      oldDelegate.playedColor != playedColor ||
      oldDelegate.seed != seed ||
      oldDelegate.showHandle != showHandle;
}
