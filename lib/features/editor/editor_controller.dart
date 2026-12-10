import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/utils/debouncer.dart';
import '../../core/utils/ids.dart';
import '../../core/utils/preview.dart';
import '../../data/media/media_store.dart';
import '../../data/models/note_media.dart';
import '../../data/models/note.dart';
import '../../data/models/note_block.dart';
import '../../data/models/note_version.dart';
import '../../data/models/rich_text.dart';
import '../../data/repositories/note_repository.dart';
import '../media/image_ops.dart';
import '../media/media_service.dart';

enum SaveStatus { idle, pending, saving, saved, error }

class _HistoryEntry {
  const _HistoryEntry(this.title, this.blocks);

  final String title;
  final List<NoteBlock> blocks;
}

/// Editing state for one note.
///
/// This is a plain [ChangeNotifier] on purpose: the editor owns short-lived
/// controllers (text fields, players) that must be created and disposed with
/// the widget tree, while app-wide state lives in Riverpod. Persistence still
/// flows through the repository, so both layers stay separated.
class EditorController extends ChangeNotifier {
  EditorController({
    required NoteRepository repository,
    required MediaService mediaService,
    required MediaStore mediaStore,
    required Note note,
    required List<NoteBlock> blocks,
    required List<NoteMedia> media,
    this.autosaveDelay = const Duration(milliseconds: 700),
  })  : _repository = repository,
        _mediaService = mediaService,
        _mediaStore = mediaStore,
        _note = note,
        _blocks = List<NoteBlock>.of(_ensureOneBlock(blocks)),
        _savedTitle = note.title,
        _media = <String, NoteMedia>{
          for (final NoteMedia item in media) item.id: item,
        } {
    _savedBlocks = List<NoteBlock>.of(_blocks);
    _debouncer = Debouncer(autosaveDelay);
  }

  final NoteRepository _repository;
  final MediaService _mediaService;
  final MediaStore _mediaStore;
  final Duration autosaveDelay;
  late final Debouncer _debouncer;

  Note _note;
  List<NoteBlock> _blocks;
  final Map<String, NoteMedia> _media;
  late List<NoteBlock> _savedBlocks;
  String _savedTitle;

  final List<_HistoryEntry> _undo = <_HistoryEntry>[];
  final List<_HistoryEntry> _redo = <_HistoryEntry>[];
  static const int _maxHistory = 60;

  SaveStatus _status = SaveStatus.idle;
  String? _errorMessage;
  String? _noticeMessage;
  bool _saving = false;
  bool _saveQueued = false;
  bool _disposed = false;
  bool _busy = false;
  String? _autoFocusBlockId;
  DateTime? _lastSavedAt;
  String? _selectedBlockId;

  Note get note => _note;
  List<NoteBlock> get blocks => List<NoteBlock>.unmodifiable(_blocks);
  Map<String, NoteMedia> get media => Map<String, NoteMedia>.unmodifiable(_media);
  SaveStatus get status => _status;
  String? get errorMessage => _errorMessage;
  String? get noticeMessage => _noticeMessage;
  String? get autoFocusBlockId => _autoFocusBlockId;
  String? get selectedBlockId => _selectedBlockId;
  bool get isBusy => _busy;
  DateTime? get lastSavedAt => _lastSavedAt;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  bool get isDirty {
    if (_note.title != _savedTitle) return true;
    if (_blocks.length != _savedBlocks.length) return true;
    for (int i = 0; i < _blocks.length; i++) {
      if (_blocks[i] != _savedBlocks[i]) return true;
    }
    return false;
  }

  String get displayTitle => _note.title.trim().isEmpty
      ? deriveTitle(_blocks).trim().isEmpty
          ? 'یادداشت بی‌عنوان'
          : deriveTitle(_blocks)
      : _note.title;

  int indexOfBlock(String blockId) =>
      _blocks.indexWhere((NoteBlock block) => block.id == blockId);

  NoteBlock? blockById(String blockId) {
    final int index = indexOfBlock(blockId);
    return index < 0 ? null : _blocks[index];
  }

  NoteMedia? mediaById(String? mediaId) =>
      mediaId == null ? null : _media[mediaId];

  static List<NoteBlock> _ensureOneBlock(List<NoteBlock> blocks) {
    if (blocks.isEmpty) {
      return <NoteBlock>[NoteBlock(id: newId(), type: BlockType.paragraph)];
    }
    return blocks;
  }

  // ------------------------------------------------------------- mutation

  void _pushHistory() {
    _undo.add(
      _HistoryEntry(
        _note.title,
        List<NoteBlock>.of(_blocks),
      ),
    );
    if (_undo.length > _maxHistory) _undo.removeAt(0);
    _redo.clear();
  }

  void _afterChange({bool notify = true}) {
    if (_disposed) return;
    _status = SaveStatus.pending;
    _debouncer.run(_autoSave);
    if (notify && !_disposed) notifyListeners();
  }

  void _clearMessages() {
    _errorMessage = null;
    _noticeMessage = null;
  }

  void consumeMessages() {
    _clearMessages();
  }

  void setTitle(String title) {
    if (_note.title == title) return;
    _note = _note.copyWith(title: title);
    _afterChange();
  }

  void selectBlock(String? blockId) {
    if (_selectedBlockId == blockId) return;
    _selectedBlockId = blockId;
    if (!_disposed) notifyListeners();
  }

  void updateBlockText(String blockId, RichText text) {
    final int index = indexOfBlock(blockId);
    if (index < 0) return;
    if (_blocks[index].text == text) return;
    _blocks[index] = _blocks[index].copyWith(text: text);
    _afterChange(notify: false);
  }

  void setBlockType(String blockId, BlockType type) {
    final int index = indexOfBlock(blockId);
    if (index < 0) return;
    final NoteBlock block = _blocks[index];
    if (block.type == type) return;
    if (type.isMedia || type == BlockType.divider) {
      insertBlock(type, index: index);
      return;
    }
    _pushHistory();
    _blocks[index] = block.copyWith(type: type);
    _afterChange();
  }

  void toggleBlockType(String blockId, BlockType type) {
    final NoteBlock? block = blockById(blockId);
    if (block == null) return;
    setBlockType(
      blockId,
      block.type == type ? BlockType.paragraph : type,
    );
  }

  String? insertBlock(
    BlockType type, {
    int? index,
    String? mediaId,
    Map<String, Object?> meta = const <String, Object?>{},
  }) {
    if (type == BlockType.image ||
        type == BlockType.video ||
        type == BlockType.audio) {
      if (mediaId == null) return null;
    }
    _pushHistory();
    final NoteBlock block = NoteBlock(
      id: newId(),
      type: type,
      mediaId: mediaId,
      meta: meta,
    );
    final int target = (index ?? _blocks.length).clamp(0, _blocks.length);
    _blocks.insert(target, block);
    if (type.isTextual) {
      _autoFocusBlockId = block.id;
    }
    _afterChange();
    return block.id;
  }

  void insertTextBlockAfter(String blockId) {
    final int index = indexOfBlock(blockId);
    insertBlock(BlockType.paragraph, index: index < 0 ? null : index + 1);
  }

  void deleteBlock(String blockId) {
    if (_blocks.length <= 1) {
      _noticeMessage = 'یادداشت باید حداقل یک بلوک داشته باشد.';
      notifyListeners();
      return;
    }
    final int index = indexOfBlock(blockId);
    if (index < 0) return;
    _pushHistory();
    _blocks.removeAt(index);
    _selectedBlockId = null;
    _afterChange();
  }

  void duplicateBlock(String blockId) {
    final int index = indexOfBlock(blockId);
    if (index < 0) return;
    final NoteBlock source = _blocks[index];
    if (source.isMedia) {
      // Media files are referenced by id; duplicating the block re-uses the
      // same file instead of copying it, so the disk never fills with clones.
      _pushHistory();
      _blocks.insert(
        index + 1,
        source.copyWith(id: newId()),
      );
    } else {
      _pushHistory();
      _blocks.insert(
        index + 1,
        source.copyWith(
          id: newId(),
          text: RichText(<TextRun>[
            for (final TextRun run in source.text.runs) run,
          ]),
          meta: Map<String, Object?>.of(source.meta),
        ),
      );
    }
    _afterChange();
  }

  void moveBlock(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _blocks.length) return;
    int target = newIndex;
    if (target > oldIndex) target -= 1;
    if (target == oldIndex) return;
    _pushHistory();
    final NoteBlock block = _blocks.removeAt(oldIndex);
    _blocks.insert(target.clamp(0, _blocks.length), block);
    _afterChange();
  }

  /// Sets the text alignment of a text block; null means automatic.
  void setTextAlign(String blockId, String? align) {
    final NoteBlock? block = blockById(blockId);
    if (block == null || !block.isTextual) return;
    setBlockMeta(blockId, 'align', align);
  }

  void setBlockMeta(String blockId, String key, Object? value) {
    final int index = indexOfBlock(blockId);
    if (index < 0) return;
    final NoteBlock updated = _blocks[index].withMeta(key, value);
    if (updated == _blocks[index]) return;
    _pushHistory();
    _blocks[index] = updated;
    _afterChange();
  }

  // ------------------------------------------------------------- formatting

  TextRun? styleAt(String blockId, int offset) =>
      blockById(blockId)?.text.styleAt(offset);

  bool selectionAll(String blockId, int start, int end, bool Function(TextRun) test) {
    final NoteBlock? block = blockById(blockId);
    if (block == null) return false;
    return block.text.allMatching(start, end, test);
  }

  void applyInlineStyle(
    String blockId,
    TextSelection selection, {
    bool? bold,
    bool? italic,
    bool? underline,
    bool? strike,
    Object? color = RichText.unchanged,
    Object? highlight = RichText.unchanged,
  }) {
    final int index = indexOfBlock(blockId);
    if (index < 0) return;
    final int start = selection.start;
    final int end = selection.end;
    if (start < 0 || end < 0 || start == end) return;
    final NoteBlock block = _blocks[index];
    final RichText updated = block.text.applyStyle(
      start: start,
      end: end,
      bold: bold,
      italic: italic,
      underline: underline,
      strike: strike,
      color: color,
      highlight: highlight,
    );
    if (updated == block.text) return;
    _pushHistory();
    _blocks[index] = block.copyWith(text: updated);
    _afterChange();
  }

  void toggleBold(String blockId, TextSelection selection) {
    final bool active = selectionAll(
      blockId,
      selection.start,
      selection.end,
      (TextRun run) => run.bold,
    );
    applyInlineStyle(blockId, selection, bold: !active);
  }

  void toggleItalic(String blockId, TextSelection selection) {
    final bool active = selectionAll(
      blockId,
      selection.start,
      selection.end,
      (TextRun run) => run.italic,
    );
    applyInlineStyle(blockId, selection, italic: !active);
  }

  void toggleUnderline(String blockId, TextSelection selection) {
    final bool active = selectionAll(
      blockId,
      selection.start,
      selection.end,
      (TextRun run) => run.underline,
    );
    applyInlineStyle(blockId, selection, underline: !active);
  }

  void toggleStrike(String blockId, TextSelection selection) {
    final bool active = selectionAll(
      blockId,
      selection.start,
      selection.end,
      (TextRun run) => run.strike,
    );
    applyInlineStyle(blockId, selection, strike: !active);
  }

  void clearFormatting(String blockId, TextSelection selection) {
    applyInlineStyle(
      blockId,
      selection,
      bold: false,
      italic: false,
      underline: false,
      strike: false,
      color: null,
      highlight: null,
    );
  }

  // ------------------------------------------------------------- history

  void undo() {
    if (_undo.isEmpty) return;
    _redo.add(_HistoryEntry(_note.title, List<NoteBlock>.of(_blocks)));
    final _HistoryEntry entry = _undo.removeLast();
    _restoreHistory(entry);
  }

  void redo() {
    if (_redo.isEmpty) return;
    _undo.add(_HistoryEntry(_note.title, List<NoteBlock>.of(_blocks)));
    final _HistoryEntry entry = _redo.removeLast();
    _restoreHistory(entry);
  }

  void _restoreHistory(_HistoryEntry entry) {
    _note = _note.copyWith(title: entry.title);
    _blocks = List<NoteBlock>.of(entry.blocks);
    _afterChange();
  }

  // ------------------------------------------------------------- media

  Future<void> addImages({bool fromCamera = false, int? atIndex}) async {
    await _runBusy(() async {
      final List<NoteMedia> imported = await _mediaService.importImages(
        _note.id,
        fromCamera: fromCamera,
      );
      if (imported.isEmpty) return;
      int insertAt = atIndex ?? _blocks.length;
      for (final NoteMedia item in imported) {
        _media[item.id] = item;
        insertBlock(BlockType.image, mediaId: item.id, index: insertAt);
        insertAt++;
      }
      _noticeMessage = imported.length == 1
          ? 'تصویر افزوده شد.'
          : '${imported.length} تصویر افزوده شد.';
    });
  }

  Future<void> addVideo({bool fromCamera = false, int? atIndex}) async {
    await _runBusy(() async {
      final NoteMedia? imported =
          await _mediaService.importVideo(_note.id, fromCamera: fromCamera);
      if (imported == null) return;
      _media[imported.id] = imported;
      insertBlock(BlockType.video, mediaId: imported.id, index: atIndex);
      _noticeMessage = 'ویدئو افزوده شد.';
    });
  }

  Future<void> addAudioFiles({int? atIndex}) async {
    await _runBusy(() async {
      final List<NoteMedia> imported =
          await _mediaService.importAudioFiles(_note.id);
      if (imported.isEmpty) return;
      int insertAt = atIndex ?? _blocks.length;
      for (final NoteMedia item in imported) {
        _media[item.id] = item;
        insertBlock(BlockType.audio, mediaId: item.id, index: insertAt);
        insertAt++;
      }
      _noticeMessage = 'فایل صوتی افزوده شد.';
    });
  }

  Future<void> addRecording(
    String path,
    Duration duration, {
    int? atIndex,
    List<double> waveform = const <double>[],
  }) async {
    await _runBusy(() async {
      final NoteMedia? imported = await _mediaService.importRecording(
        _note.id,
        path,
        duration: duration,
        waveform: waveform,
      );
      if (imported == null) return;
      _media[imported.id] = imported;
      insertBlock(BlockType.audio, mediaId: imported.id, index: atIndex);
      _noticeMessage = 'ضبط صدا ذخیره شد.';
    });
  }

  Future<void> recordAndReplace(
    String blockId,
    String path,
    Duration duration, {
    List<double> waveform = const <double>[],
  }) async {
    await _runBusy(() async {
      final NoteMedia? media = await _mediaService.importRecording(
        _note.id,
        path,
        duration: duration,
        waveform: waveform,
      );
      if (media == null) return;
      await replaceMedia(blockId, media);
    });
  }

  /// Imports files dropped onto the editor window (Windows desktop).
  Future<void> importPaths(List<String> paths) async {
    if (paths.isEmpty) return;
    await _runBusy(() async {
      int added = 0;
      int skipped = 0;
      for (final String path in paths) {
        final MediaKind? kind = _mediaService.kindForPath(path);
        if (kind == null) {
          skipped++;
          continue;
        }
        final NoteMedia media = await _mediaService.importPath(
          noteId: _note.id,
          sourcePath: path,
          kind: kind,
        );
        _media[media.id] = media;
        insertBlock(
          switch (kind) {
            MediaKind.image => BlockType.image,
            MediaKind.video => BlockType.video,
            MediaKind.audio => BlockType.audio,
          },
          mediaId: media.id,
        );
        added++;
      }
      _noticeMessage = skipped == 0
          ? '${added} فایل افزوده شد.'
          : '${added} فایل افزوده شد و ${skipped} فایل ناشناخته رد شد.';
    });
  }

  Future<void> replaceMedia(String blockId, NoteMedia replacement) async {
    final int index = indexOfBlock(blockId);
    if (index < 0) return;
    _pushHistory();
    _media[replacement.id] = replacement;
    _blocks[index] = _blocks[index].copyWith(mediaId: replacement.id);
    _afterChange();
  }

  Future<void> importReplacement(
    String blockId, {
    bool fromCamera = false,
  }) async {
    final NoteBlock? block = blockById(blockId);
    if (block == null) return;
    final MediaKind? kind = block.type.isMedia
        ? switch (block.type) {
            BlockType.image => MediaKind.image,
            BlockType.video => MediaKind.video,
            _ => MediaKind.audio,
          }
        : null;
    if (kind == null) return;
    await _runBusy(() async {
      NoteMedia? imported;
      switch (kind) {
        case MediaKind.image:
          final List<NoteMedia> images =
              await _mediaService.importImages(_note.id, fromCamera: fromCamera);
          imported = images.isEmpty ? null : images.first;
          break;
        case MediaKind.video:
          imported = await _mediaService.importVideo(_note.id, fromCamera: fromCamera);
          break;
        case MediaKind.audio:
          final List<NoteMedia> audios =
              await _mediaService.importAudioFiles(_note.id);
          imported = audios.isEmpty ? null : audios.first;
          break;
      }
      if (imported == null) return;
      await replaceMedia(blockId, imported);
    });
  }

  Future<void> editImage(
    NoteBlock block,
    NoteMedia media, {
    int rotateQuarterTurns = 0,
    bool flipHorizontal = false,
    bool flipVertical = false,
    CropBox? crop,
    CropRegion? cropRegion,
    ColorAdjust adjust = const ColorAdjust(),
  }) async {
    await _runBusy(() async {
      final NoteMedia updated = await _mediaService.transformImage(
        media,
        rotateQuarterTurns: rotateQuarterTurns,
        flipHorizontal: flipHorizontal,
        flipVertical: flipVertical,
        crop: crop,
        cropRegion: cropRegion,
        adjust: adjust,
      );
      await replaceMedia(block.id, updated);
      _noticeMessage = 'تصویر ویرایش شد.';
    });
  }

  Future<void> setMediaDuration(NoteMedia media, Duration duration) async {
    if (media.durationMs == duration.inMilliseconds) return;
    final NoteMedia updated = media.copyWith(durationMs: duration.inMilliseconds);
    _media[updated.id] = updated;
    await _repository.updateMediaMeta(
      updated.id,
      durationMs: updated.durationMs,
    );
  }

  Future<void> _runBusy(Future<void> Function() action) async {
    _busy = true;
    _clearMessages();
    notifyListeners();
    try {
      await action();
    } catch (error) {
      _errorMessage = error is MediaException ? error.message : '$error';
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Called when the user closes the editor: waits for pending writes.
  Future<void> flush() async {
    _debouncer.cancel();
    await save();
  }

  // ------------------------------------------------------------- saving

  void scheduleSave() {
    _status = SaveStatus.pending;
    _debouncer.run(_autoSave);
    if (!_disposed) notifyListeners();
  }

  Future<void> _autoSave() async {
    await save();
  }

  Future<void> save({bool force = false}) async {
    if (!force && !isDirty) {
      return;
    }
    if (_saving) {
      _saveQueued = true;
      return;
    }
    _saving = true;
    _status = SaveStatus.saving;
    _clearMessages();
    if (!_disposed) notifyListeners();

    final Note noteSnapshot = _note;
    final List<NoteBlock> blockSnapshot = List<NoteBlock>.of(_blocks);
    try {
      final SaveResult result = await _repository.saveNote(
        note: noteSnapshot,
        blocks: blockSnapshot,
      );
      _note = result.note;
      _savedTitle = result.note.title;
      _savedBlocks = blockSnapshot;
      _lastSavedAt = DateTime.now();
      for (final NoteMedia orphan in result.orphanedMedia) {
        _media.remove(orphan.id);
        await _mediaService.deleteMedia(orphan);
      }
      _status = isDirty ? SaveStatus.pending : SaveStatus.saved;
    } catch (error) {
      _status = SaveStatus.error;
      _errorMessage = 'ذخیره‌سازی ناموفق بود: $error';
    } finally {
      _saving = false;
      if (!_disposed) notifyListeners();
    }
    if (_saveQueued) {
      _saveQueued = false;
      await save();
    } else if (isDirty) {
      _debouncer.run(_autoSave);
    }
  }

  // ------------------------------------------------------------- versions

  Future<List<NoteVersion>> loadVersions() => _repository.versions(_note.id);

  Future<void> restoreVersion(String versionId) async {
    final VersionRestore? content = await _repository.versionContent(versionId);
    if (content == null) {
      _errorMessage = 'این نسخه دیگر موجود نیست.';
      notifyListeners();
      return;
    }
    _pushHistory();
    _note = _note.copyWith(title: content.title);
    _blocks = List<NoteBlock>.of(_ensureOneBlock(content.blocks));
    _noticeMessage = 'نسخه قبلی بازیابی شد.';
    _afterChange();
    await save(force: true);
  }

  // ------------------------------------------------------------- note flags

  void toggleFavorite() {
    _note = _note.copyWith(isFavorite: !_note.isFavorite);
    _afterChange();
  }

  void togglePinned() {
    _note = _note.copyWith(isPinned: !_note.isPinned);
    _afterChange();
  }

  void setNoteColor(int color) {
    if (_note.color == color) return;
    _note = _note.copyWith(color: color);
    _afterChange();
  }

  void setLocked(bool locked) {
    _note = _note.copyWith(isLocked: locked);
    _afterChange();
  }

  Future<int> totalMediaBytes() async {
    int total = 0;
    for (final NoteMedia item in _media.values) {
      try {
        total += await _mediaStore.fileFor(item.relativePath).length();
      } catch (_) {
        // Missing files simply do not count.
      }
    }
    return total;
  }

  void clearAutoFocus() {
    if (_autoFocusBlockId == null) return;
    _autoFocusBlockId = null;
  }

  /// Moves the caret into [blockId].
  ///
  /// Used after a block is merged or deleted so typing continues in the
  /// neighbouring text block instead of being lost.
  void focusBlock(String blockId) {
    if (indexOfBlock(blockId) < 0) return;
    _autoFocusBlockId = blockId;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _debouncer.dispose();
    super.dispose();
  }
}

