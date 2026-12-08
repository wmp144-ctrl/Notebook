import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/app_palette.dart';
import '../../../data/media/media_store.dart';
import '../../../core/utils/formatting.dart';
import '../../media/media_service.dart';

class RecordingResult {
  const RecordingResult(this.path, this.duration);

  final String path;
  final Duration duration;
}

/// Records audio and hands the saved file back to the editor.
Future<RecordingResult?> showAudioRecorderSheet(
  BuildContext context, {
  required MediaService mediaService,
}) {
  return showModalBottomSheet<RecordingResult>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    builder: (BuildContext context) => _AudioRecorderSheet(mediaService: mediaService),
  );
}

class _AudioRecorderSheet extends StatefulWidget {
  const _AudioRecorderSheet({required this.mediaService});

  final MediaService mediaService;

  @override
  State<_AudioRecorderSheet> createState() => _AudioRecorderSheetState();
}

class _AudioRecorderSheetState extends State<_AudioRecorderSheet> {
  AudioRecorderHandle? _handle;
  Timer? _ticker;
  Duration _elapsed = Duration.zero;
  String? _error;
  bool _finishing = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final AudioRecorderHandle handle = await widget.mediaService.startRecording();
      if (!mounted) {
        await handle.cancel();
        return;
      }
      setState(() => _handle = handle);
      _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
        if (!mounted) return;
        setState(() => _elapsed = handle.elapsed);
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = error is MediaException ? error.message : '$error');
      }
    }
  }

  Future<void> _stopAndSave() async {
    final AudioRecorderHandle? handle = _handle;
    if (handle == null || _finishing) return;
    setState(() => _finishing = true);
    _ticker?.cancel();
    try {
      final String? path = await handle.stop();
      if (!mounted) return;
      if (path == null) {
        setState(() {
          _finishing = false;
          _error = 'ذخیره ضبط ناموفق بود';
        });
        return;
      }
      Navigator.of(context).pop(RecordingResult(path, _elapsed));
    } catch (error) {
      if (mounted) {
        setState(() {
          _finishing = false;
          _error = 'ذخیره ضبط ناموفق بود: $error';
        });
      }
    }
  }

  Future<void> _cancel() async {
    _ticker?.cancel();
    final AudioRecorderHandle? handle = _handle;
    _handle = null;
    if (handle != null) {
      try {
        await handle.cancel();
      } catch (_) {
        // Nothing else to do; the temporary file is ignored.
      }
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text('ضبط صدا', style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              _error ?? 'برای پایان ضبط، دکمه ذخیره را بزنید.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: _error == null ? null : theme.colorScheme.error,
              ),
            ),
            const SizedBox(height: 24),
            AnimatedContainer(
              duration: const Duration(milliseconds: 400),
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                color: _error == null
                    ? AppPalette.danger.withOpacity(0.12)
                    : theme.colorScheme.surfaceContainerHighest,
                shape: BoxShape.circle,
              ),
              child: Icon(
                _error == null ? Icons.mic_rounded : Icons.mic_off_rounded,
                size: 42,
                color: _error == null ? AppPalette.danger : theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              formatDuration(_elapsed),
              style: theme.textTheme.displaySmall,
            ),
            const SizedBox(height: 22),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _finishing ? null : _cancel,
                    icon: const Icon(Icons.close_rounded),
                    label: const Text('انصراف'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _error == null && _handle != null && !_finishing
                        ? _stopAndSave
                        : null,
                    icon: _finishing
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
    );
  }
}
