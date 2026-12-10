import 'package:flutter/material.dart';

import '../../core/theme/app_palette.dart';
import '../../core/utils/formatting.dart';
import 'audio_hub.dart';
import 'waveform.dart';

/// Opens the recorder screen for [noteId].
///
/// The recording belongs to [hub], so closing this screen does not stop it.
/// The bar at the bottom of the window keeps the controls at hand.
Future<void> openAudioRecorderPage(
  BuildContext context, {
  required AudioHub hub,
  required String noteId,
}) async {
  if (!hub.isRecording) {
    await hub.startRecording(noteId);
    if (hub.recordingError != null) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(hub.recordingError!)),
        );
      }
      hub.clearRecordingError();
      return;
    }
  }
  if (!context.mounted) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (BuildContext context) => AudioRecorderPage(hub: hub),
    ),
  );
}

class AudioRecorderPage extends StatelessWidget {
  const AudioRecorderPage({super.key, required this.hub});

  final AudioHub hub;

  Future<void> _finish(BuildContext context) async {
    // Read the navigator and the messenger before the await: this page closes
    // itself once the file is saved.
    final NavigatorState navigator = Navigator.of(context);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final RecordingFinish? finish = await hub.stopRecording();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          finish == null
              ? (hub.recordingError ?? 'ذخیره ضبط ناموفق بود.')
              : 'ضبط صدا ذخیره شد.',
        ),
      ),
    );
    navigator.pop();
  }

  Future<void> _discard(BuildContext context) async {
    final NavigatorState navigator = Navigator.of(context);
    await hub.stopRecording(discard: true);
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AnimatedBuilder(
      animation: hub,
      builder: (BuildContext context, Widget? child) {
        final List<double> peaks = hub.recordingPeaks;
        final List<double> tail =
            peaks.length > 160 ? peaks.sublist(peaks.length - 160) : peaks;
        final double level = peaks.isEmpty ? 0 : peaks.last;
        return Scaffold(
          appBar: AppBar(
            title: const Text('ضبط صدا'),
            leading: IconButton(
              icon: const Icon(Icons.keyboard_arrow_down_rounded),
              tooltip: 'بستن (ضبط ادامه دارد)',
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: Column(
                children: <Widget>[
                  const Spacer(flex: 2),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    width: 88 + 34 * level,
                    height: 88 + 34 * level,
                    decoration: BoxDecoration(
                      color: AppPalette.danger.withOpacity(0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      hub.isRecordingPaused ? Icons.pause_rounded : Icons.mic_rounded,
                      size: 40,
                      color: AppPalette.danger,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    formatDuration(hub.recordingElapsed),
                    style: theme.textTheme.displayMedium?.copyWith(
                      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    hub.isRecordingPaused
                        ? 'ضبط متوقف شده است'
                        : 'ضبط در جریان است',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 22),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: WaveformBars(
                      peaks: tail,
                      progress: 1,
                      height: 88,
                      bars: 72,
                      color: theme.colorScheme.onSurfaceVariant.withOpacity(0.25),
                      playedColor: AppPalette.mintAccent,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'این نمودار صدای دریافتی میکروفون را در لحظه نشان می‌دهد.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const Spacer(flex: 3),
                  Text(
                    'اگر این صفحه را ببندید، ضبط ادامه می‌یابد و از نوار پایین '
                    'صفحه می‌توانید آن را متوقف کنید.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: hub.isSavingRecording
                              ? null
                              : () => _discard(context),
                          icon: const Icon(Icons.delete_outline_rounded),
                          label: const Text('حذف'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      IconButton.filledTonal(
                        onPressed: hub.isSavingRecording
                            ? null
                            : hub.isRecordingPaused
                                ? hub.resumeRecording
                                : hub.pauseRecording,
                        icon: Icon(
                          hub.isRecordingPaused
                              ? Icons.play_arrow_rounded
                              : Icons.pause_rounded,
                        ),
                        tooltip: hub.isRecordingPaused ? 'ادامه' : 'توقف موقت',
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: FilledButton.icon(
                          onPressed: hub.isSavingRecording
                              ? null
                              : () => _finish(context),
                          icon: hub.isSavingRecording
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.stop_rounded),
                          label: const Text('پایان و ذخیره'),
                        ),
                      ),
                    ],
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
