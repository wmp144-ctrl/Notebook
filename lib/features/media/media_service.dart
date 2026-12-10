import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:record/record.dart';

import '../../data/media/media_store.dart';
import '../../data/models/note_media.dart';
import '../../data/repositories/note_repository.dart';
import 'image_ops.dart';

/// Picks media, records audio and stores everything inside the app folder.
///
/// The Windows build uses the native file dialog (no camera, because the
/// desktop plugin has no camera surface); Android uses the gallery, the camera
/// and the document picker.
class MediaService {
  MediaService({required MediaStore store, required NoteRepository notes})
      : _store = store,
        _notes = notes;

  final MediaStore _store;
  final NoteRepository _notes;
  final ImagePicker _picker = ImagePicker();

  bool get isMobile => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  bool get supportsCamera => isMobile;

  String pathOf(NoteMedia media) => _store.absolutePath(media.relativePath);

  File fileOf(NoteMedia media) => _store.fileFor(media.relativePath);

  /// Image size as the screen shows it, with the EXIF rotation applied.
  ///
  /// Crop rectangles are computed from this size, so they match the picture the
  /// user sees even when the camera stored it sideways.
  Future<MediaSize> displaySize(NoteMedia media) =>
      _store.readDisplaySize(fileOf(media));

  Future<List<String>> pickImagePaths({bool fromCamera = false, bool multiple = true}) async {
    if (fromCamera) {
      if (!supportsCamera) {
        throw MediaException('ثبت عکس فقط روی دستگاه‌های اندروید پشتیبانی می‌شود.');
      }
      final XFile? shot = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 95,
      );
      return shot == null ? const <String>[] : <String>[shot.path];
    }
    if (isMobile) {
      if (multiple) {
        final List<XFile> files = await _picker.pickMultiImage(imageQuality: 95);
        return <String>[for (final XFile file in files) file.path];
      }
      final XFile? file = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 95);
      return file == null ? const <String>[] : <String>[file.path];
    }
    final FilePickerResult? result = await FilePicker.platform.pickFiles(
      allowMultiple: multiple,
      type: FileType.custom,
      allowedExtensions: <String>[...MediaStore.imageExtensions],
    );
    if (result == null) return const <String>[];
    return <String>[
      for (final PlatformFile file in result.files)
        if (file.path != null) file.path!,
    ];
  }

  Future<String?> pickVideoPath({bool fromCamera = false}) async {
    if (fromCamera) {
      if (!supportsCamera) {
        throw MediaException('ضبط ویدئو فقط روی دستگاه‌های اندروید پشتیبانی می‌شود.');
      }
      final XFile? file = await _picker.pickVideo(
        source: ImageSource.camera,
        maxDuration: const Duration(minutes: 15),
      );
      return file?.path;
    }
    if (isMobile) {
      final XFile? file = await _picker.pickVideo(source: ImageSource.gallery);
      return file?.path;
    }
    final FilePickerResult? result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: <String>[...MediaStore.videoExtensions],
    );
    if (result == null || result.files.isEmpty) return null;
    return result.files.first.path;
  }

  Future<List<String>> pickAudioPaths() async {
    final FilePickerResult? result = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: <String>[...MediaStore.audioExtensions],
    );
    if (result == null) return const <String>[];
    return <String>[
      for (final PlatformFile file in result.files)
        if (file.path != null) file.path!,
    ];
  }

  /// Classification used by desktop drag & drop.
  MediaKind? kindForPath(String path) {
    final String extension = p.extension(path).replaceFirst('.', '').toLowerCase();
    if (extension.isEmpty) return null;
    if (MediaStore.imageExtensions.contains(extension)) return MediaKind.image;
    if (MediaStore.videoExtensions.contains(extension)) return MediaKind.video;
    if (MediaStore.audioExtensions.contains(extension)) return MediaKind.audio;
    return null;
  }

  Future<NoteMedia> importPath({
    required String noteId,
    required String sourcePath,
    required MediaKind kind,
  }) async {
    final NoteMedia media = await _store.importFile(
      noteId: noteId,
      sourcePath: sourcePath,
      kind: kind,
    );
    await _notes.insertMedia(media);
    return media;
  }

  Future<List<NoteMedia>> importImages(
    String noteId, {
    bool fromCamera = false,
  }) async {
    final List<String> paths =
        await pickImagePaths(fromCamera: fromCamera);
    final List<NoteMedia> imported = <NoteMedia>[];
    for (final String path in paths) {
      imported.add(await importPath(
        noteId: noteId,
        sourcePath: path,
        kind: MediaKind.image,
      ));
    }
    return imported;
  }

  Future<NoteMedia?> importVideo(String noteId, {bool fromCamera = false}) async {
    final String? path = await pickVideoPath(fromCamera: fromCamera);
    if (path == null) return null;
    return importPath(noteId: noteId, sourcePath: path, kind: MediaKind.video);
  }

  Future<List<NoteMedia>> importAudioFiles(String noteId) async {
    final List<String> paths = await pickAudioPaths();
    final List<NoteMedia> imported = <NoteMedia>[];
    for (final String path in paths) {
      imported.add(await importPath(
        noteId: noteId,
        sourcePath: path,
        kind: MediaKind.audio,
      ));
    }
    return imported;
  }

  /// Imports a finished recording and deletes the temporary file afterwards.
  ///
  /// [waveform] holds the peaks the recorder measured, 0..1 each, so the note
  /// can draw the same shape later.
  Future<NoteMedia?> importRecording(
    String noteId,
    String temporaryPath, {
    Duration? duration,
    List<double> waveform = const <double>[],
  }) async {
    try {
      final NoteMedia media = await importPath(
        noteId: noteId,
        sourcePath: temporaryPath,
        kind: MediaKind.audio,
      );
      final NoteMedia updated = media.copyWith(
        durationMs: duration?.inMilliseconds ?? 0,
        waveform: waveform,
      );
      await _notes.updateMediaMeta(
        media.id,
        durationMs: updated.durationMs,
        waveform: updated.waveform,
      );
      return updated;
    } finally {
      try {
        final File temp = File(temporaryPath);
        if (await temp.exists()) await temp.delete();
      } on FileSystemException {
        // Temporary files are cleaned up on next launch anyway.
      }
    }
  }

  /// Rotates, flips, crops and adjusts the colours of an image.
  Future<NoteMedia> transformImage(
    NoteMedia media, {
    int rotateQuarterTurns = 0,
    bool flipHorizontal = false,
    bool flipVertical = false,
    CropBox? crop,
    CropRegion? cropRegion,
    ColorAdjust adjust = const ColorAdjust(),
  }) async {
    if (media.kind != MediaKind.image) {
      throw MediaException('این فایل تصویر نیست.');
    }
    final File source = fileOf(media);
    if (!await source.exists()) {
      throw MediaException('فایل تصویر پیدا نشد.');
    }
    final Uint8List bytes = await source.readAsBytes();
    final _TransformRequest request = _TransformRequest(
      bytes: bytes,
      rotateQuarterTurns: rotateQuarterTurns % 4,
      flipHorizontal: flipHorizontal,
      flipVertical: flipVertical,
      cropLeft: crop?.left,
      cropTop: crop?.top,
      cropWidth: crop?.width,
      cropHeight: crop?.height,
      cropRegion: cropRegion,
      colorMatrix: adjust.isDefault ? null : adjust.matrix(),
      extension: media.extension == 'png' ? 'png' : 'jpg',
    );
    final _TransformResult result = await compute(_transformImageInIsolate, request);
    if (result.bytes == null) {
      throw MediaException('پردازش تصویر ناموفق بود.');
    }
    final NoteMedia updated = await _store.writeBytes(
      noteId: media.noteId,
      bytes: result.bytes!,
      kind: MediaKind.image,
      extension: media.extension == 'png' ? 'png' : 'jpg',
      originalName: media.originalName,
    );
    // The new row already carries its own size; the old row and file are
    // removed by the next save, which keeps the note consistent.
    await _notes.insertMedia(updated);
    return updated;
  }

  Future<void> deleteMedia(NoteMedia media) async {
    await _store.deleteRelative(media.relativePath);
  }

  Future<AudioRecorderHandle> startRecording() async {
    final AudioRecorder recorder = AudioRecorder();
    if (!await recorder.hasPermission()) {
      await recorder.dispose();
      throw MediaException('دسترسی به میکروفون داده نشده است.');
    }
    await _store.ensureLayout();
    final String path = p.join(
      _store.tempDirectory().path,
      'rec-${DateTime.now().millisecondsSinceEpoch}.m4a',
    );
    await recorder.start(
      const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 128000),
      path: path,
    );
    return AudioRecorderHandle._(recorder, path);
  }
}

/// Crop rectangle as fractions (0..1) of the rotated picture.
///
/// Fractions keep the crop exact whatever the real pixel size is, so the
/// editor never needs to decode the full image just to place the box.
class CropRegion {
  const CropRegion({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  final double left;
  final double top;
  final double width;
  final double height;

  bool get isFullPicture =>
      left <= 0.0005 &&
      top <= 0.0005 &&
      width >= 0.999 &&
      height >= 0.999;
}

/// Crop rectangle in source-image pixels.
class CropBox {
  const CropBox({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  final int left;
  final int top;
  final int width;
  final int height;
}

class AudioRecorderHandle {
  AudioRecorderHandle._(this._recorder, this.temporaryPath);

  final AudioRecorder _recorder;
  final String temporaryPath;
  final DateTime startedAt = DateTime.now();
  DateTime? _pausedAt;
  Duration _pausedTotal = Duration.zero;
  bool _paused = false;

  bool get isPaused => _paused;

  /// Level of the microphone, 0 (silence) to 1 (loud), about eight times a
  /// second. The recorder screen draws it as a live waveform.
  Stream<double> amplitudes() {
    return _recorder.onAmplitudeChanged(const Duration(milliseconds: 120)).map(
      (Amplitude value) {
        final double db = value.current.clamp(-60.0, 0.0);
        return ((db + 60) / 60).clamp(0.0, 1.0);
      },
    );
  }

  Future<void> pause() async {
    if (_paused) return;
    await _recorder.pause();
    _paused = true;
    _pausedAt = DateTime.now();
  }

  Future<void> resume() async {
    if (!_paused) return;
    await _recorder.resume();
    _paused = false;
    final DateTime? pausedAt = _pausedAt;
    if (pausedAt != null) {
      _pausedTotal += DateTime.now().difference(pausedAt);
    }
    _pausedAt = null;
  }

  Future<String?> stop() async {
    final String? path = await _recorder.stop();
    await _recorder.dispose();
    return path ?? temporaryPath;
  }

  Future<void> cancel() async {
    try {
      await _recorder.cancel();
    } finally {
      await _recorder.dispose();
    }
  }

  /// Time recorded so far, not counting paused time.
  Duration get elapsed {
    final DateTime now = _paused ? (_pausedAt ?? DateTime.now()) : DateTime.now();
    return now.difference(startedAt) - _pausedTotal;
  }
}

class _TransformRequest {
  const _TransformRequest({
    required this.bytes,
    required this.rotateQuarterTurns,
    required this.flipHorizontal,
    required this.flipVertical,
    required this.extension,
    this.cropLeft,
    this.cropTop,
    this.cropWidth,
    this.cropHeight,
    this.cropRegion,
    this.colorMatrix,
  });

  final Uint8List bytes;
  final int rotateQuarterTurns;
  final bool flipHorizontal;
  final bool flipVertical;
  final String extension;
  final int? cropLeft;
  final int? cropTop;
  final int? cropWidth;
  final int? cropHeight;
  final CropRegion? cropRegion;
  final List<double>? colorMatrix;
}

class _TransformResult {
  const _TransformResult(this.bytes, this.error);

  final Uint8List? bytes;
  final String? error;
}

/// Runs off the UI isolate so a 40 megapixel photo never freezes the app.
_TransformResult _transformImageInIsolate(_TransformRequest request) {
  try {
    img.Image? decoded = img.decodeImage(request.bytes);
    if (decoded == null) {
      return const _TransformResult(null, 'invalid image');
    }
    // Apply the EXIF rotation first, so the result matches the picture on
    // screen and the crop rectangle uses the same pixels.
    img.Image output = img.bakeOrientation(decoded);
    if (request.rotateQuarterTurns != 0) {
      output = img.copyRotate(
        output,
        angle: 90 * request.rotateQuarterTurns,
      );
    }
    if (request.flipHorizontal) {
      output = img.flipHorizontal(output);
    }
    if (request.flipVertical) {
      output = img.flipVertical(output);
    }
    final CropRegion? region = request.cropRegion;
    final int? left = region != null
        ? (region.left * output.width).round()
        : request.cropLeft;
    final int? top = region != null
        ? (region.top * output.height).round()
        : request.cropTop;
    final int? width = region != null
        ? (region.width * output.width).round()
        : request.cropWidth;
    final int? height = region != null
        ? (region.height * output.height).round()
        : request.cropHeight;
    if (left != null && top != null && width != null && height != null) {
      final int safeWidth = width.clamp(1, output.width);
      final int safeHeight = height.clamp(1, output.height);
      final int safeLeft = left.clamp(0, output.width - safeWidth);
      final int safeTop = top.clamp(0, output.height - safeHeight);
      output = img.copyCrop(
        output,
        x: safeLeft,
        y: safeTop,
        width: safeWidth,
        height: safeHeight,
      );
    }
    final List<double>? matrix = request.colorMatrix;
    if (matrix != null) {
      final ColorMatrix colors = ColorMatrix(matrix);
      for (final img.Pixel pixel in output) {
        final num r = pixel.r;
        final num g = pixel.g;
        final num b = pixel.b;
        pixel
          ..r = colors.red(r, g, b)
          ..g = colors.green(r, g, b)
          ..b = colors.blue(r, g, b);
      }
    }
    final Uint8List bytes = request.extension == 'png'
        ? Uint8List.fromList(img.encodePng(output))
        : Uint8List.fromList(img.encodeJpg(output, quality: 92));
    return _TransformResult(bytes, null);
  } catch (error) {
    return _TransformResult(null, error.toString());
  }
}
