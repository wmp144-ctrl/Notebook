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
  Future<NoteMedia?> importRecording(
    String noteId,
    String temporaryPath, {
    Duration? duration,
  }) async {
    try {
      final NoteMedia media = await importPath(
        noteId: noteId,
        sourcePath: temporaryPath,
        kind: MediaKind.audio,
      );
      final NoteMedia updated = media.copyWith(
        durationMs: duration?.inMilliseconds ?? 0,
      );
      if (updated.durationMs != media.durationMs) {
        await _notes.updateMediaMeta(media.id, durationMs: updated.durationMs);
      }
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

  /// Rotates, flips and/or crops an image, replacing the stored file.
  Future<NoteMedia> transformImage(
    NoteMedia media, {
    int rotateQuarterTurns = 0,
    bool flipHorizontal = false,
    bool flipVertical = false,
    CropBox? crop,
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

  Duration get elapsed => DateTime.now().difference(startedAt);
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
    final int? left = request.cropLeft;
    final int? top = request.cropTop;
    final int? width = request.cropWidth;
    final int? height = request.cropHeight;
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
    final Uint8List bytes = request.extension == 'png'
        ? Uint8List.fromList(img.encodePng(output))
        : Uint8List.fromList(img.encodeJpg(output, quality: 92));
    return _TransformResult(bytes, null);
  } catch (error) {
    return _TransformResult(null, error.toString());
  }
}
