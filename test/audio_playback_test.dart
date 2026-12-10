import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notebook/core/utils/formatting.dart';
import 'package:notebook/features/audio/waveform.dart';

void main() {
  test('playback speed snaps to 0.1 between 0.5 and 3.0', () {
    expect(snapPlaybackSpeed(1.04), 1.0);
    expect(snapPlaybackSpeed(1.06), 1.1);
    expect(snapPlaybackSpeed(2.94), 2.9);
    expect(snapPlaybackSpeed(0.01), minPlaybackSpeed);
    expect(snapPlaybackSpeed(9), maxPlaybackSpeed);
    expect(snapPlaybackSpeed(double.nan), 1.0);
    expect((maxPlaybackSpeed - minPlaybackSpeed) / playbackSpeedStep, 25);
  });

  test('speed is written with Persian digits', () {
    expect(formatPlaybackSpeed(1), '۱٫۰×');
    expect(formatPlaybackSpeed(1.5), '۱٫۵×');
    expect(formatPlaybackSpeed(3), '۳٫۰×');
  });

  testWidgets('tapping the waveform seeks to that part of the file', (
    WidgetTester tester,
  ) async {
    double? fraction;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              child: WaveformScrubber(
                peaks: const <double>[0.3, 0.6, 0.2, 0.9, 0.4],
                progress: 0,
                duration: const Duration(seconds: 100),
                onSeekFraction: (double value) => fraction = value,
              ),
            ),
          ),
        ),
      ),
    );

    final Rect box = tester.getRect(find.byType(WaveformScrubber));
    await tester.tapAt(Offset(box.left + box.width * 0.75, box.center.dy));
    await tester.pump();

    expect(fraction, isNotNull);
    expect(fraction!, closeTo(0.75, 0.05));
  });
}
