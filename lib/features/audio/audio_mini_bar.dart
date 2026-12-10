import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_palette.dart';
import '../../core/utils/formatting.dart';
import '../../data/models/note_media.dart';
import '../../state/app_providers.dart';
import 'audio_hub.dart';
import 'speed_sheet.dart';
import 'waveform.dart';

/// The bar at the bottom of the window while audio plays or a recording runs.
///
/// It keeps working when the note is closed, which is what "in the background"
/// means here: the sound does not stop when the screen changes. The waveform in
/// this bar can be tapped or dragged to move the playback position.
class AudioMiniBar extends ConsumerWidget {
  const AudioMiniBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AudioHub hub = ref.watch(audioHubProvider);
    return AnimatedBuilder(
      animation: hub,
      builder: (BuildContext context, Widget? child) {
        if (hub.isRecording) return _RecordingBar(hub: hub);
        if (hub.hasTrack) return _PlaybackBar(hub: hub);
        return const SizedBox.shrink();
      },
    );
  }
}

class _RecordingBar extends StatelessWidget {
  const _RecordingBar({required this.hub});

  final AudioHub hub;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<double> peaks = hub.recordingPeaks;
    final List<double> tail =
        peaks.length > 48 ? peaks.sublist(peaks.length - 48) : peaks;
    return Material(
      color: theme.colorScheme.surface,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 56,
          child: Row(
            children: <Widget>[
              const SizedBox(width: 14),
              const Icon(Icons.fiber_manual_record,
                  color: AppPalette.danger, size: 14),
              const SizedBox(width: 8),
              Text(
                formatDuration(hub.recordingElapsed),
                style: theme.textTheme.labelLarge,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: WaveformBars(
                  peaks: tail,
                  progress: 1,
                  height: 26,
                  bars: 40,
                  color: AppPalette.danger.withOpacity(0.35),
                  playedColor: AppPalette.danger,
                ),
              ),
              IconButton(
                tooltip: hub.isRecordingPaused ? 'ادامه ضبط' : 'توقف موقت',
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
              ),
              FilledButton.tonalIcon(
                onPressed:
                    hub.isSavingRecording ? null : () => hub.stopRecording(),
                icon: hub.isSavingRecording
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.stop_rounded, size: 18),
                label: const Text('پایان'),
              ),
              IconButton(
                tooltip: 'حذف ضبط',
                onPressed: hub.isSavingRecording
                    ? null
                    : () => hub.stopRecording(discard: true),
                icon: const Icon(Icons.delete_outline_rounded),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlaybackBar extends StatelessWidget {
  const _PlaybackBar({required this.hub});

  final AudioHub hub;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final NoteMedia? media = hub.current;
    final List<double> peaks = media?.waveform ?? const <double>[];
    final Duration duration =
        hub.duration > Duration.zero ? hub.duration : Duration.zero;
    final bool seekable = duration > Duration.zero;
    return Material(
      color: theme.colorScheme.surface,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            LinearProgressIndicator(
              value: seekable ? hub.progress : null,
              minHeight: 2,
              backgroundColor: theme.colorScheme.outlineVariant.withOpacity(0.4),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 8, 0),
              child: WaveformScrubber(
                peaks: peaks,
                progress: hub.progress,
                duration: duration,
                seed: media?.id.hashCode ?? 7,
                height: 34,
                bars: 80,
                color: theme.colorScheme.onSurfaceVariant.withOpacity(0.24),
                playedColor: AppPalette.mintAccent,
                onSeekFraction: seekable ? hub.seekFraction : null,
                semanticLabel: 'جابه‌جایی زمان پخش',
              ),
            ),
            SizedBox(
              height: 56,
              child: Row(
                children: <Widget>[
                  IconButton.filled(
                    onPressed: hub.togglePlay,
                    icon: Icon(
                      hub.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                    ),
                    tooltip: hub.isPlaying ? 'توقف' : 'پخش',
                  ),
                  IconButton(
                    onPressed: () => hub.skip(const Duration(seconds: -10)),
                    icon: const Icon(Icons.replay_10_rounded),
                    tooltip: '۱۰ ثانیه عقب',
                    visualDensity: VisualDensity.compact,
                  ),
                  IconButton(
                    onPressed: () => hub.skip(const Duration(seconds: 10)),
                    icon: const Icon(Icons.forward_10_rounded),
                    tooltip: '۱۰ ثانیه جلو',
                    visualDensity: VisualDensity.compact,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Text(
                          hub.currentTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall,
                        ),
                        Text(
                          '${formatDuration(hub.position)} / ${formatDuration(duration)}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  PlaybackSpeedButton(hub: hub),
                  IconButton(
                    onPressed: hub.closeTrack,
                    icon: const Icon(Icons.close_rounded),
                    tooltip: 'بستن پخش‌کننده',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
