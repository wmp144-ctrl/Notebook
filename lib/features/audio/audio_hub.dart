import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/utils/formatting.dart';
import '../../data/media/media_store.dart';
import '../../data/models/note_media.dart';
import '../../data/repositories/note_repository.dart';
import '../media/media_service.dart';

/// A finished recording, before it is added to a note.
class RecordingFinish {
  const RecordingFinish({
    required this.path,
    required this.duration,
    required this.peaks,
    required this.noteId,
  });

  final String path;
  final Duration duration;

  /// Peaks measured while recording, 0..1 each.
  final List<double> peaks;
  final String noteId;
}

/// Owns the one audio player and the one recorder of the app.
///
/// Because the player and the recorder live outside any screen, playback keeps
/// going when the user closes the note, and a recording keeps running while
/// the user reads or writes other parts of the app. The small bar at the
/// bottom of the window controls both.
class AudioHub extends ChangeNotifier {
  AudioHub({required MediaService media, required NoteRepository notes})
      : _media = media,
        _notes = notes {
    _stateSubscription = _player.playerStateStream.listen((PlayerState state) {
      if (_disposed) return;
      if (state.processingState == ProcessingState.completed) {
        _playing = false;
        unawaited(_player.pause());
        unawaited(_player.seek(Duration.zero));
      } else {
        _playing = state.playing;
      }
      notifyListeners();
    });
    _positionSubscription = _player.positionStream.listen((Duration value) {
      if (_disposed) return;
      _position = value;
      notifyListeners();
    });
    _durationSubscription = _player.durationStream.listen((Duration? value) {
      if (_disposed || value == null) return;
      _duration = value;
      notifyListeners();
    });
  }

  final MediaService _media;
  final NoteRepository _notes;
  final AudioPlayer _player = AudioPlayer();

  StreamSubscription<PlayerState>? _stateSubscription;
  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<Duration?>? _durationSubscription;
  StreamSubscription<double>? _amplitudeSubscription;
  Timer? _recordingTicker;

  bool _disposed = false;

  // ------------------------------------------------------------- playback

  NoteMedia? current;
  String? currentPath;
  String currentTitle = '';
  bool _playing = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  String? _playerError;
  double _speed = 1.0;

  bool get hasTrack => current != null;
  bool get isPlaying => _playing;
  Duration get position => _position;
  Duration get duration => _duration;
  String? get playerError => _playerError;

  /// Playback speed, 0.5 to 3.0 in steps of 0.1. It is a player setting, so it
  /// stays the same for the next file the user plays.
  double get speed => _speed;

  bool isCurrent(NoteMedia media) => current?.id == media.id;

  double get progress {
    if (_duration.inMilliseconds <= 0) return 0;
    return (_position.inMilliseconds / _duration.inMilliseconds).clamp(0.0, 1.0);
  }

  Future<void> play(NoteMedia media, String path, String title) async {
    if (current?.id == media.id) {
      if (!_playing) await _player.play();
      return;
    }
    _playerError = null;
    try {
      await _player.setFilePath(path);
      await _player.setSpeed(_speed);
      current = media;
      currentPath = path;
      currentTitle = title;
      _position = Duration.zero;
      await _player.play();
    } catch (error) {
      _playerError = 'پخش این فایل صوتی ممکن نیست';
      await closeTrack();
    }
    notifyListeners();
  }

  Future<void> togglePlay() async {
    if (!hasTrack) return;
    if (_playing) {
      await _player.pause();
    } else {
      await _player.play();
    }
  }

  Future<void> seek(Duration position) async {
    if (!hasTrack) return;
    final int total = _duration.inMilliseconds;
    Duration target = position;
    if (target.isNegative) target = Duration.zero;
    if (total > 0 && target.inMilliseconds > total) {
      target = Duration(milliseconds: total);
    }
    await _player.seek(target);
  }

  /// Seeks to [fraction] (0..1) of the file. The waveform uses it.
  Future<void> seekFraction(double fraction) async {
    if (!hasTrack) return;
    final int total = _duration.inMilliseconds;
    if (total <= 0) return;
    final double safe = fraction.clamp(0.0, 1.0);
    await seek(Duration(milliseconds: (total * safe).round()));
  }

  /// Jumps [offset] from the current position. A negative offset rewinds.
  Future<void> skip(Duration offset) async {
    if (!hasTrack) return;
    await seek(_position + offset);
  }

  /// Changes the playback speed. A value outside 0.5..3.0 is clamped, and the
  /// value snaps to the nearest 0.1 step.
  Future<void> setSpeed(double value) async {
    final double next = snapPlaybackSpeed(value);
    if (next == _speed) return;
    _speed = next;
    notifyListeners();
    if (!hasTrack) return;
    try {
      await _player.setSpeed(next);
    } catch (_) {
      // Some platform decoders refuse a speed; the stored value is still shown.
    }
  }

  Future<void> closeTrack() async {
    await _player.stop();
    current = null;
    currentPath = null;
    currentTitle = '';
    _position = Duration.zero;
    _duration = Duration.zero;
    _playing = false;
    notifyListeners();
  }

  // ------------------------------------------------------------ recording

  AudioRecorderHandle? _handle;
  String? _recordingNoteId;
  final List<double> _peaks = <double>[];
  Duration _recordingElapsed = Duration.zero;
  bool _savingRecording = false;
  String? _recordingError;

  /// Called when a recording finishes while an editor is open. The editor adds
  /// the file to the note at the place it was inserted. Without a callback the
  /// hub adds the file to the end of the note itself.
  Future<void> Function(RecordingFinish finish)? onRecordingSaved;

  bool get isRecording => _handle != null;
  bool get isSavingRecording => _savingRecording;
  bool get isRecordingPaused => _handle?.isPaused ?? false;
  Duration get recordingElapsed => _recordingElapsed;
  List<double> get recordingPeaks => List<double>.unmodifiable(_peaks);
  String? get recordingError => _recordingError;
  String? get recordingNoteId => _recordingNoteId;

  Future<void> startRecording(String noteId) async {
    if (_handle != null) return;
    _recordingError = null;
    try {
      final AudioRecorderHandle handle = await _media.startRecording();
      _handle = handle;
      _recordingNoteId = noteId;
      _peaks.clear();
      _recordingElapsed = Duration.zero;
      _amplitudeSubscription = handle.amplitudes().listen((double level) {
        if (_disposed) return;
        _peaks.add(level);
        // Keep the list bounded: about 13 minutes at eight samples a second.
        if (_peaks.length > 6400) _peaks.removeAt(0);
        notifyListeners();
      });
      _recordingTicker = Timer.periodic(const Duration(milliseconds: 250), (_) {
        final AudioRecorderHandle? current = _handle;
        if (current == null || current.isPaused) return;
        _recordingElapsed = current.elapsed;
        notifyListeners();
      });
      notifyListeners();
    } catch (error) {
      _recordingError = error is MediaException ? error.message : '$error';
      _handle = null;
      notifyListeners();
    }
  }

  Future<void> pauseRecording() async {
    final AudioRecorderHandle? handle = _handle;
    if (handle == null || handle.isPaused) return;
    await handle.pause();
    _recordingElapsed = handle.elapsed;
    notifyListeners();
  }

  Future<void> resumeRecording() async {
    final AudioRecorderHandle? handle = _handle;
    if (handle == null || !handle.isPaused) return;
    await handle.resume();
    notifyListeners();
  }

  Future<RecordingFinish?> stopRecording({bool discard = false}) async {
    final AudioRecorderHandle? handle = _handle;
    if (handle == null) return null;
    _recordingTicker?.cancel();
    _recordingTicker = null;
    await _amplitudeSubscription?.cancel();
    _amplitudeSubscription = null;
    _handle = null;
    final String noteId = _recordingNoteId ?? '';
    final List<double> peaks = List<double>.of(_peaks);
    _peaks.clear();
    final Duration length = handle.elapsed;
    if (discard) {
      _recordingNoteId = null;
      _recordingElapsed = Duration.zero;
      notifyListeners();
      try {
        await handle.cancel();
      } catch (_) {
        // The temporary file is removed with the temp folder.
      }
      return null;
    }
    _savingRecording = true;
    notifyListeners();
    try {
      final String? path = await handle.stop();
      if (path == null) {
        throw MediaException('ذخیره ضبط ناموفق بود.');
      }
      final RecordingFinish finish = RecordingFinish(
        path: path,
        duration: length,
        peaks: peaks,
        noteId: noteId,
      );
      final Future<void> Function(RecordingFinish)? callback = onRecordingSaved;
      if (callback != null) {
        await callback(finish);
      } else if (noteId.isNotEmpty) {
        final NoteMedia? media = await _media.importRecording(
          noteId,
          finish.path,
          duration: finish.duration,
          waveform: finish.peaks,
        );
        if (media != null) {
          await _notes.appendMediaBlock(noteId: noteId, media: media);
        }
      }
      return finish;
    } catch (error) {
      _recordingError = error is MediaException ? error.message : '$error';
      return null;
    } finally {
      _savingRecording = false;
      _recordingElapsed = Duration.zero;
      _recordingNoteId = null;
      notifyListeners();
    }
  }

  void clearRecordingError() {
    if (_recordingError == null) return;
    _recordingError = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _recordingTicker?.cancel();
    _amplitudeSubscription?.cancel();
    _handle?.cancel();
    _stateSubscription?.cancel();
    _positionSubscription?.cancel();
    _durationSubscription?.cancel();
    _player.dispose();
    super.dispose();
  }
}
