import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:video_player/video_player.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/utils/formatting.dart';
import '../../../data/models/note_media.dart';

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

/// Audio block with play/pause, progress and duration.
class AudioBlockContent extends StatefulWidget {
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
  State<AudioBlockContent> createState() => _AudioBlockContentState();
}

class _AudioBlockContentState extends State<AudioBlockContent> {
  final AudioPlayer _player = AudioPlayer();
  StreamSubscription<PlayerState>? _stateSubscription;
  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<Duration?>? _durationSubscription;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _playing = false;
  bool _ready = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _setup();
  }

  Future<void> _setup() async {
    if (!File(widget.absolutePath).existsSync()) {
      setState(() => _error = 'فایل صوتی پیدا نشد');
      return;
    }
    try {
      final Duration? duration = await _player.setFilePath(widget.absolutePath);
      _stateSubscription = _player.playerStateStream.listen((PlayerState state) {
        if (!mounted) return;
        setState(() => _playing = state.playing);
        if (state.processingState == ProcessingState.completed) {
          _player.pause();
          _player.seek(Duration.zero);
        }
      });
      _positionSubscription = _player.positionStream.listen((Duration value) {
        if (!mounted) return;
        setState(() => _position = value);
      });
      _durationSubscription = _player.durationStream.listen((Duration? value) {
        if (!mounted || value == null) return;
        setState(() => _duration = value);
        widget.onDurationKnown?.call(value);
      });
      if (!mounted) return;
      setState(() {
        _ready = true;
        _duration = duration ?? Duration.zero;
      });
      if (duration != null && duration > Duration.zero) {
        widget.onDurationKnown?.call(duration);
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'پخش این فایل صوتی ممکن نیست');
    }
  }

  @override
  void dispose() {
    _stateSubscription?.cancel();
    _positionSubscription?.cancel();
    _durationSubscription?.cancel();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 14, 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: _error != null
          ? Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: <Widget>[
                  Icon(Icons.error_outline, color: theme.colorScheme.error, size: 20),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_error!, style: theme.textTheme.bodySmall)),
                ],
              ),
            )
          : Row(
              children: <Widget>[
                IconButton.filledTonal(
                  onPressed: !_ready
                      ? null
                      : () async {
                          if (_playing) {
                            await _player.pause();
                          } else {
                            await _player.play();
                          }
                        },
                  icon: Icon(
                    _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  ),
                  tooltip: _playing ? 'توقف' : 'پخش',
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall,
                      ),
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 2.5,
                          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                          overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                        ),
                        child: Slider(
                          value: _duration.inMilliseconds == 0
                              ? 0
                              : _position.inMilliseconds
                                  .clamp(0, _duration.inMilliseconds)
                                  .toDouble(),
                          max: _duration.inMilliseconds.toDouble().clamp(1, double.infinity),
                          onChanged: !_ready
                              ? null
                              : (double value) => _player
                                  .seek(Duration(milliseconds: value.round())),
                        ),
                      ),
                      Row(
                        children: <Widget>[
                          Text(
                            formatDuration(_position),
                            style: theme.textTheme.labelSmall,
                          ),
                          const Spacer(),
                          Text(
                            formatDuration(_duration),
                            style: theme.textTheme.labelSmall,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(Icons.graphic_eq_rounded, color: AppPalette.mintAccent.withOpacity(0.9)),
              ],
            ),
    );
  }
}
