import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/utils/formatting.dart';
import '../../../data/models/note_media.dart';
import '../../../state/app_providers.dart';
import '../../audio/audio_hub.dart';
import '../../audio/speed_sheet.dart';
import '../../audio/waveform.dart';

/// Image block: renders the stored file with a hard memory ceiling so a note
/// with twenty photos still scrolls smoothly.
class ImageBlockContent extends StatelessWidget {
  const ImageBlockContent({
    super.key,
    required this.media,
    required this.absolutePath,
    required this.widthFactor,
    this.caption,
    this.onOpen,
  });

  final NoteMedia media;
  final String absolutePath;
  final double widthFactor;
  final String? caption;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final File file = File(absolutePath);
    final Widget image = ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: file.existsSync()
          ? Image.file(
              file,
              fit: BoxFit.cover,
              cacheWidth: 1400,
              filterQuality: FilterQuality.medium,
              errorBuilder: (BuildContext context, Object error, StackTrace? stack) =>
                  const _BrokenMedia(label: 'تصویر قابل خواندن نیست'),
            )
          : const _BrokenMedia(label: 'فایل تصویر پیدا نشد'),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FractionallySizedBox(
            widthFactor: widthFactor,
            child: GestureDetector(
              onTap: onOpen,
              child: image,
            ),
          ),
        ),
        if (caption != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              caption!,
              style: theme.textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

class _BrokenMedia extends StatelessWidget {
  const _BrokenMedia({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      height: 140,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
      ),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.broken_image_outlined, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(height: 8),
          Text(label, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

/// Inline video player with play/pause, seek bar and duration.
class VideoBlockContent extends StatefulWidget {
  const VideoBlockContent({
    super.key,
    required this.media,
    required this.absolutePath,
    this.onDurationKnown,
  });

  final NoteMedia media;
  final String absolutePath;
  final ValueChanged<Duration>? onDurationKnown;

  @override
  State<VideoBlockContent> createState() => _VideoBlockContentState();
}

class _VideoBlockContentState extends State<VideoBlockContent> {
  VideoPlayerController? _controller;
  bool _initializing = true;
  String? _error;
  bool _showControls = true;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    final File file = File(widget.absolutePath);
    if (!file.existsSync()) {
      setState(() {
        _initializing = false;
        _error = 'فایل ویدئو پیدا نشد';
      });
      return;
    }
    final VideoPlayerController controller =
        VideoPlayerController.file(file, videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
    _controller = controller;
    try {
      await controller.initialize();
      await controller.setLooping(false);
      controller.addListener(_onPlayerChanged);
      if (mounted) {
        setState(() => _initializing = false);
        final Duration duration = controller.value.duration;
        if (duration > Duration.zero) widget.onDurationKnown?.call(duration);
      }
    } catch (error) {
      await controller.dispose();
      _controller = null;
      if (mounted) {
        setState(() {
          _initializing = false;
          _error = 'پخش این ویدئو روی این دستگاه پشتیبانی نمی‌شود';
        });
      }
    }
  }

  void _onPlayerChanged() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void dispose() {
    _controller?.removeListener(_onPlayerChanged);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    if (_initializing) {
      return AspectRatio(
        aspectRatio: widget.media.width > 0 && widget.media.height > 0
            ? widget.media.width / widget.media.height
            : 16 / 9,
        child: Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(16),
          ),
          alignment: Alignment.center,
          child: const SizedBox(
            width: 26,
            height: 26,
            child: CircularProgressIndicator(strokeWidth: 2.4),
          ),
        ),
      );
    }
    if (_error != null || _controller == null) {
      return _BrokenMedia(label: _error ?? 'ویدئو در دسترس نیست');
    }
    final VideoPlayerController controller = _controller!;
    final VideoPlayerValue value = controller.value;
    final Duration duration = value.duration;
    final Duration position = value.position;
    final bool playing = value.isPlaying;

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: ColoredBox(
        color: Colors.black,
        child: Stack(
          alignment: Alignment.bottomCenter,
          children: <Widget>[
            AspectRatio(
              aspectRatio: value.aspectRatio > 0 ? value.aspectRatio : 16 / 9,
              child: GestureDetector(
                onTap: () => setState(() => _showControls = !_showControls),
                child: VideoPlayer(controller),
              ),
            ),
            AnimatedOpacity(
              opacity: _showControls ? 1 : 0,
              duration: const Duration(milliseconds: 180),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[Colors.transparent, Colors.black54],
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                        activeTrackColor: Colors.white,
                        inactiveTrackColor: Colors.white24,
                        thumbColor: Colors.white,
                      ),
                      child: Slider(
                        value: duration.inMilliseconds == 0
                            ? 0
                            : position.inMilliseconds
                                .clamp(0, duration.inMilliseconds)
                                .toDouble(),
                        max: duration.inMilliseconds.toDouble().clamp(1, double.infinity),
                        onChanged: (double value) =>
                            controller.seekTo(Duration(milliseconds: value.round())),
                      ),
                    ),
                    Row(
                      children: <Widget>[
                        IconButton(
                          onPressed: () {
                            if (playing) {
                              controller.pause();
                            } else {
                              controller.play();
                            }
                          },
                          icon: Icon(
                            playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                            color: Colors.white,
                          ),
                          tooltip: playing ? 'توقف' : 'پخش',
                        ),
                        IconButton(
                          onPressed: () => controller.seekTo(Duration.zero),
                          icon: const Icon(Icons.replay_rounded, color: Colors.white, size: 20),
                          tooltip: 'از ابتدا',
                        ),
                        const Spacer(),
                        Text(
                          '${formatDuration(position)} / ${formatDuration(duration)}',
                          style: theme.textTheme.labelMedium?.copyWith(color: Colors.white),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Audio block: waveform, play/pause and the elapsed time.
///
/// Playback runs in the app-wide [AudioHub], so the sound keeps playing when
/// the user scrolls away or closes the note. The shape comes from the peaks
/// measured while recording.
class AudioBlockContent extends ConsumerStatefulWidget {
  const AudioBlockContent({
    super.key,
    required this.media,
    required this.absolutePath,
    required this.title,
    this.onDurationKnown,
  });

  final NoteMedia media;
  final String absolutePath;
  final String title;
  final ValueChanged<Duration>? onDurationKnown;

  @override
  ConsumerState<AudioBlockContent> createState() => _AudioBlockContentState();
}

class _AudioBlockContentState extends ConsumerState<AudioBlockContent> {
  bool _missing = false;

  @override
  void initState() {
    super.initState();
    _missing = !File(widget.absolutePath).existsSync();
  }

  Future<void> _toggle(AudioHub hub) async {
    final bool isCurrent = hub.isCurrent(widget.media);
    if (isCurrent) {
      await hub.togglePlay();
      return;
    }
    await hub.play(widget.media, widget.absolutePath, widget.title);
    final Duration length = hub.duration;
    if (length > Duration.zero) widget.onDurationKnown?.call(length);
  }

  /// Moves the playhead to [fraction] (0..1) of the file. If another block is
  /// playing, this block starts first and then jumps.
  Future<void> _seekFraction(AudioHub hub, double fraction) async {
    if (!hub.isCurrent(widget.media)) {
      await _toggle(hub);
    }
    await hub.seekFraction(fraction);
  }

  void _reportDuration(AudioHub hub) {
    if (!hub.isCurrent(widget.media)) return;
    final Duration length = hub.duration;
    if (length <= Duration.zero) return;
    if (length.inMilliseconds == widget.media.durationMs) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onDurationKnown?.call(length);
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AudioHub hub = ref.watch(audioHubProvider);
    if (_missing) {
      return _BrokenMedia(label: 'فایل صوتی پیدا نشد');
    }
    final bool isCurrent = hub.isCurrent(widget.media);
    final bool playing = isCurrent && hub.isPlaying;
    final Duration duration = isCurrent && hub.duration > Duration.zero
        ? hub.duration
        : Duration(milliseconds: widget.media.durationMs);
    final Duration position = isCurrent ? hub.position : Duration.zero;
    final double progress = duration.inMilliseconds <= 0
        ? 0
        : (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
    if (isCurrent) _reportDuration(hub);

    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 12, 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              IconButton.filledTonal(
                onPressed: () => _toggle(hub),
                icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                tooltip: playing ? 'توقف' : 'پخش',
              ),
              IconButton(
                onPressed: isCurrent
                    ? () => hub.skip(const Duration(seconds: -10))
                    : null,
                icon: const Icon(Icons.replay_10_rounded),
                tooltip: '۱۰ ثانیه عقب',
                visualDensity: VisualDensity.compact,
              ),
              IconButton(
                onPressed: isCurrent
                    ? () => hub.skip(const Duration(seconds: 10))
                    : null,
                icon: const Icon(Icons.forward_10_rounded),
                tooltip: '۱۰ ثانیه جلو',
                visualDensity: VisualDensity.compact,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
              ),
              PlaybackSpeedButton(hub: hub),
            ],
          ),
          const SizedBox(height: 4),
          WaveformScrubber(
            peaks: widget.media.waveform,
            progress: progress,
            duration: duration,
            seed: widget.media.id.hashCode,
            height: 44,
            bars: 56,
            color: theme.colorScheme.onSurfaceVariant.withOpacity(0.28),
            playedColor: AppPalette.mintAccent,
            onSeekFraction: (double fraction) => _seekFraction(hub, fraction),
            semanticLabel: 'جابه‌جایی زمان پخش',
          ),
          const SizedBox(height: 2),
          Row(
            children: <Widget>[
              Text(
                formatDuration(position),
                style: theme.textTheme.labelSmall?.copyWith(
                  fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                ),
              ),
              const Spacer(),
              Text(
                'پخش با سرعت ${formatPlaybackSpeed(hub.speed)}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              Text(
                formatDuration(duration),
                style: theme.textTheme.labelSmall?.copyWith(
                  fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          if (hub.playerError != null && isCurrent)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                hub.playerError!,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
