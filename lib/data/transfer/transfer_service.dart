import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import '../../core/utils/formatting.dart';
import '../../core/utils/ids.dart';
import '../../core/utils/preview.dart';
import 'docx_export.dart';
import '../media/media_store.dart';
import '../models/folder.dart';
import '../models/note.dart';
import '../models/note_block.dart';
import '../models/note_media.dart';
import '../models/note_tag.dart';
import '../models/rich_text.dart';
import '../repositories/folder_repository.dart';
import '../repositories/note_repository.dart';
import '../repositories/tag_repository.dart';

class TransferException implements Exception {
  TransferException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ImportResult {
  ImportResult();

  int imported = 0;
  int skipped = 0;
  int failed = 0;
  int mediaCount = 0;
  final List<String> messages = <String>[];

  bool get hasFailures => failed > 0;

  String get summary =>
      'وارد شد: $imported • تکراری/رد شد: $skipped • ناموفق: $failed';
}

class ExportOptions {
  const ExportOptions({
    this.includeTrashed = false,
    this.includeFolders = true,
  });

  final bool includeTrashed;
  final bool includeFolders;
}

class ImportOptions {
  const ImportOptions({this.skipDuplicates = true, this.importTags = true});

  final bool skipDuplicates;
  final bool importTags;
}

/// A note ready to be serialised, with its blocks, media and tag names.
class _ExportNote {
  _ExportNote({
    required this.note,
    required this.blocks,
    required this.media,
    required this.tagNames,
    required this.folderName,
  });

  final Note note;
  final List<NoteBlock> blocks;
  final List<NoteMedia> media;
  final List<String> tagNames;
  final String? folderName;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'note': note.toJson(),
        'blocks': <Map<String, dynamic>>[
          for (final NoteBlock block in blocks) block.toJson(),
        ],
        'media': <Map<String, dynamic>>[
          for (final NoteMedia item in media) item.toJson(),
        ],
        if (tagNames.isNotEmpty) 'tags': tagNames,
        if (folderName != null) 'folder': folderName,
      };
}

/// Exports notes to portable files and imports them back.
///
/// The archive format (`.notezip`) is a ZIP that contains a JSON manifest plus
/// the original media files, so nothing is lost when moving between Android
/// and Windows. Import is defensive: every entry is validated and one corrupt
/// note cannot abort the rest of the import.
class TransferService {
  TransferService({
    required NoteRepository notes,
    required FolderRepository folders,
    required TagRepository tags,
    required MediaStore mediaStore,
    required Directory exportDirectory,
  })  : _notes = notes,
        _folders = folders,
        _tags = tags,
        _media = mediaStore,
        _exportDirectory = exportDirectory;

  static const String appTag = 'notebook';
  static const String archiveFormat = 'notebook-archive';
  static const int archiveVersion = 1;
  static const int maxArchiveEntries = 20000;
  static const int maxArchiveBytes = 2 * 1024 * 1024 * 1024; // 2 GiB

  final NoteRepository _notes;
  final FolderRepository _folders;
  final TagRepository _tags;
  final MediaStore _media;
  final Directory _exportDirectory;

  Directory get exportDirectory => _exportDirectory;

  Future<void> ensureExportDirectory() async {
    if (!await _exportDirectory.exists()) {
      await _exportDirectory.create(recursive: true);
    }
  }

  // -------------------------------------------------------------- exports

  Future<File> exportNotesToArchive(
    List<String> noteIds, {
    String? destinationDirectory,
  }) async {
    final List<_ExportNote> items = await _collect(noteIds);
    if (items.isEmpty) {
      throw TransferException('یادداشتی برای خروجی انتخاب نشده است.');
    }
    final Archive archive = Archive();
    final Map<String, dynamic> manifest = <String, dynamic>{
      'app': appTag,
      'format': archiveFormat,
      'version': archiveVersion,
      'exportedAt': DateTime.now().millisecondsSinceEpoch,
      'notes': <Map<String, dynamic>>[],
    };
    final List<Folder> folders = await _folders.list();
    if (items.any((_ExportNote item) => item.folderName != null)) {
      manifest['folders'] = <Map<String, dynamic>>[
        for (final Folder folder in folders) folder.toJson(),
      ];
    }

    final Set<String> addedMedia = <String>{};
    for (final _ExportNote item in items) {
      (manifest['notes'] as List<Map<String, dynamic>>).add(item.toJson());
      for (final NoteMedia media in item.media) {
        if (!addedMedia.add(media.relativePath)) continue;
        final File file = _media.fileFor(media.relativePath);
        if (!await file.exists()) continue;
        final Uint8List bytes = await file.readAsBytes();
        archive.addFile(
          ArchiveFile(
            'media/${media.relativePath}',
            bytes.length,
            bytes,
          ),
        );
      }
    }
    final Uint8List manifestBytes =
        Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent('  ').convert(manifest)));
    archive.addFile(
      ArchiveFile('manifest.json', manifestBytes.length, manifestBytes),
    );
    final List<int>? encoded = ZipEncoder().encode(archive);
    if (encoded == null) {
      throw TransferException('ساخت فایل خروجی ناموفق بود.');
    }
    final Directory directory =
        destinationDirectory == null ? _exportDirectory : Directory(destinationDirectory);
    await directory.create(recursive: true);
    final String baseName = items.length == 1
        ? _safeFileName(items.first.note.displayTitle)
        : 'notebook-${items.length}-notes';
    final File target = _uniqueFile(directory, baseName, 'notezip');
    await target.writeAsBytes(encoded, flush: true);
    return target;
  }

  Future<File> exportBackup({ExportOptions options = const ExportOptions()}) async {
    final NoteQuery query = NoteQuery(onlyTrash: options.includeTrashed);
    final List<Note> notes = await _notes.queryNotes(query);
    final List<Note> trashed =
        options.includeTrashed ? const <Note>[] : await _notes.queryNotes(const NoteQuery(onlyTrash: true));
    final List<Note> all = <Note>[...notes, ...trashed];
    final File file = await exportNotesToArchive(
      <String>[for (final Note note in all) note.id],
    );
    return file;
  }

  Future<File> exportNoteAsJson(String noteId) async {
    final List<_ExportNote> items = await _collect(<String>[noteId]);
    if (items.isEmpty) throw TransferException('یادداشت پیدا نشد.');
    final _ExportNote item = items.first;
    await ensureExportDirectory();
    final File target =
        _uniqueFile(_exportDirectory, _safeFileName(item.note.displayTitle), 'json');
    final Map<String, dynamic> payload = <String, dynamic>{
      'app': appTag,
      'format': 'note-json',
      'version': archiveVersion,
      'exportedAt': DateTime.now().millisecondsSinceEpoch,
      ...item.toJson(),
    };
    await target.writeAsString(
      const JsonEncoder.withIndent('  ').convert(payload),
      flush: true,
    );
    return target;
  }

  Future<File> exportNoteAsText(String noteId) async {
    final List<_ExportNote> items = await _collect(<String>[noteId]);
    if (items.isEmpty) throw TransferException('یادداشت پیدا نشد.');
    final _ExportNote item = items.first;
    await ensureExportDirectory();
    final File target =
        _uniqueFile(_exportDirectory, _safeFileName(item.note.displayTitle), 'txt');
    await target.writeAsString(_toPlainText(item), flush: true);
    return target;
  }

  /// Writes a self-contained HTML page plus an `assets` folder next to it.
  Future<File> exportNoteAsHtml(String noteId) async {
    final List<_ExportNote> items = await _collect(<String>[noteId]);
    if (items.isEmpty) throw TransferException('یادداشت پیدا نشد.');
    final _ExportNote item = items.first;
    await ensureExportDirectory();
    final File target =
        _uniqueFile(_exportDirectory, _safeFileName(item.note.displayTitle), 'html');
    final Directory assets =
        Directory(p.join(_exportDirectory.path, '${p.basenameWithoutExtension(target.path)}-assets'));
    await assets.create(recursive: true);
    for (final NoteMedia media in item.media) {
      final File source = _media.fileFor(media.relativePath);
      if (!await source.exists()) continue;
      await source.copy(p.join(assets.path, p.basename(media.relativePath)));
    }
    await target.writeAsString(_toHtml(item, p.basename(assets.path)), flush: true);
    return target;
  }

  /// Writes a Word (`.docx`) file of one note.
  ///
  /// Pictures are placed on the page, and every audio or video file of the
  /// note is packed inside the same document so the file stays complete.
  Future<File> exportNoteAsWord(String noteId) async {
    final List<_ExportNote> items = await _collect(<String>[noteId]);
    if (items.isEmpty) throw TransferException('یادداشت پیدا نشد.');
    final _ExportNote item = items.first;
    await ensureExportDirectory();
    final File target = _uniqueFile(
      _exportDirectory,
      _safeFileName(item.note.displayTitle),
      'docx',
    );
    await target.writeAsBytes(await _toDocx(item), flush: true);
    return target;
  }

  Future<Uint8List> _toDocx(_ExportNote item) async {
    final List<DocxBlock> blocks = <DocxBlock>[];
    int listNumber = 0;
    for (final NoteBlock block in item.blocks) {
      listNumber = block.type == BlockType.numberedList ? listNumber + 1 : 0;
      if (block.type.isMedia) {
        final NoteMedia? media = _mediaFor(item, block.mediaId);
        if (media == null) continue;
        final File file = _media.fileFor(media.relativePath);
        if (!await file.exists()) continue;
        final Uint8List bytes = await file.readAsBytes();
        final String name = media.originalName.isNotEmpty
            ? media.originalName
            : p.basename(media.relativePath);
        if (media.kind == MediaKind.image) {
          final img.Image? decoded = img.decodeImage(bytes);
          if (decoded == null) {
            blocks.add(
              DocxBlock(
                style: DocxStyle.body,
                spans: <DocxSpan>[DocxSpan('تصویر: $name')],
              ),
            );
            continue;
          }
          String extension = media.extension;
          Uint8List pictureBytes = bytes;
          if (extension != 'png' &&
              extension != 'jpeg' &&
              extension != 'jpg' &&
              extension != 'gif' &&
              extension != 'bmp') {
            // Word reads these four formats only; anything else becomes PNG.
            pictureBytes = Uint8List.fromList(img.encodePng(decoded));
            extension = 'png';
          }
          blocks.add(
            DocxBlock(
              style: DocxStyle.body,
              picture: DocxPicture(
                bytes: pictureBytes,
                extension: extension,
                width: decoded.width,
                height: decoded.height,
              ),
              spans: block.caption == null
                  ? const <DocxSpan>[]
                  : <DocxSpan>[
                      DocxSpan(block.caption!, italic: true),
                    ],
              align: _docxAlign(block.align),
            ),
          );
          continue;
        }
        blocks.add(
          DocxBlock(
            style: DocxStyle.body,
            spans: <DocxSpan>[
              DocxSpan('${media.kind.label}: $name', bold: true),
              if (media.durationMs > 0)
                DocxSpan(
                  ' — ${formatDuration(Duration(milliseconds: media.durationMs))}',
                ),
              if (media.sizeBytes > 0)
                DocxSpan(' — ${formatFileSize(media.sizeBytes)}'),
              const DocxSpan(' (داخل همین فایل ورد ذخیره شده است)'),
              if (block.caption != null)
                DocxSpan(' — ${block.caption!}', italic: true),
            ],
            align: _docxAlign(block.align),
            attachment: DocxAttachment(
              name: name,
              extension: media.extension.isEmpty ? 'bin' : media.extension,
              bytes: bytes,
            ),
          ),
        );
        continue;
      }
      if (block.type == BlockType.divider) {
        blocks.add(
          const DocxBlock(
            style: DocxStyle.body,
            spans: <DocxSpan>[DocxSpan('────────────')],
            align: DocxAlign.center,
          ),
        );
        continue;
      }
      final DocxStyle style = switch (block.type) {
        BlockType.heading1 => DocxStyle.heading1,
        BlockType.heading2 => DocxStyle.heading2,
        BlockType.heading3 => DocxStyle.heading3,
        BlockType.quote => DocxStyle.quote,
        BlockType.bulletList || BlockType.numberedList => DocxStyle.listItem,
        _ => DocxStyle.body,
      };
      final String? marker = switch (block.type) {
        BlockType.bulletList => '•',
        BlockType.numberedList => '${faNumber(listNumber)}.',
        _ => null,
      };
      blocks.add(
        DocxBlock(
          style: style,
          marker: marker,
          align: _docxAlign(block.align),
          spans: <DocxSpan>[
            for (final TextRun run in block.text.runs)
              DocxSpan(
                run.text,
                bold: run.bold,
                italic: run.italic,
                underline: run.underline,
                strike: run.strike,
                color: run.color,
                highlight: run.highlight,
              ),
          ],
        ),
      );
    }
    return DocxWriter(
      title: item.note.displayTitle,
      subtitle: _formatTimestamp(item.note.updatedAt),
    ).build(blocks);
  }

  DocxAlign? _docxAlign(String? align) => switch (align) {
        'left' => DocxAlign.left,
        'center' => DocxAlign.center,
        'right' => DocxAlign.right,
        _ => null,
      };

  // -------------------------------------------------------------- import

  Future<ImportResult> importArchive(
    String path, {
    ImportOptions options = const ImportOptions(),
  }) async {
    final File file = File(path);
    if (!await file.exists()) {
      throw TransferException('فایل انتخاب‌شده وجود ندارد.');
    }
    final int size = await file.length();
    if (size > maxArchiveBytes) {
      throw TransferException('حجم فایل بیش از حد مجاز است.');
    }
    Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(await file.readAsBytes());
    } catch (_) {
      throw TransferException('فایل معتبر نیست یا با پسوند notezip ذخیره نشده است.');
    }
    if (archive.length > maxArchiveEntries) {
      throw TransferException('تعداد فایل‌های داخل آرشیو بیش از حد مجاز است.');
    }

    ArchiveFile? manifestFile;
    for (final ArchiveFile entry in archive) {
      if (p.posix.basename(entry.name) == 'manifest.json') {
        manifestFile = entry;
        break;
      }
    }
    if (manifestFile == null) {
      throw TransferException('فایل manifest.json در آرشیو پیدا نشد.');
    }
    Map<String, dynamic> manifest;
    try {
      final Object? decoded =
          jsonDecode(utf8.decode(manifestFile.content as List<int>));
      if (decoded is! Map) throw const FormatException();
      manifest = decoded.cast<String, dynamic>();
    } catch (_) {
      throw TransferException('ساختار manifest.json معتبر نیست.');
    }
    if (manifest['app'] != appTag) {
      throw TransferException('این فایل مربوط به برنامه دیگری است.');
    }
    final int version = (manifest['version'] as num?)?.toInt() ?? 0;
    if (version < 1 || version > archiveVersion) {
      throw TransferException('نسخه آرشیو پشتیبانی نمی‌شود (نسخه $version).');
    }
    final Object? rawNotes = manifest['notes'];
    if (rawNotes is! List || rawNotes.isEmpty) {
      throw TransferException('یادداشتی در آرشیو وجود ندارد.');
    }

    // Index archive media by the relative path inside the archive.
    final Map<String, ArchiveFile> mediaEntries = <String, ArchiveFile>{};
    for (final ArchiveFile entry in archive) {
      if (!entry.isFile) continue;
      final String name = entry.name.replaceAll(r'\', '/');
      if (name.contains('..')) continue;
      if (name.startsWith('media/')) {
        mediaEntries[name.substring('media/'.length)] = entry;
      }
    }

    final ImportResult result = ImportResult();
    final Map<String, String> folderNameToId = <String, String>{};
    for (final Folder folder in await _folders.list()) {
      folderNameToId[folder.name] = folder.id;
    }
    final Map<String, NoteTag> existingTags = <String, NoteTag>{
      for (final NoteTag tag in await _tags.list()) tag.name: tag,
    };

    final Map<String, Folder> archiveFolders = <String, Folder>{};
    final Object? rawFolders = manifest['folders'];
    if (rawFolders is List) {
      for (final Object? raw in rawFolders) {
        final Folder? folder = Folder.fromJson(raw);
        if (folder != null) archiveFolders[folder.id] = folder;
      }
    }

    for (final Object? rawNote in rawNotes) {
      try {
        if (rawNote is! Map) throw const FormatException('note entry');
        final Map<String, dynamic> entry = rawNote.cast<String, dynamic>();
        final Note? parsedNote = Note.fromJson(entry['note']);
        if (parsedNote == null) throw const FormatException('note');
        final List<NoteBlock> blocks = <NoteBlock>[];
        final Object? rawBlocks = entry['blocks'];
        if (rawBlocks is! List) throw const FormatException('blocks');
        for (final Object? rawBlock in rawBlocks) {
          final NoteBlock? block = NoteBlock.fromJson(rawBlock);
          if (block != null) blocks.add(block);
        }
        if (blocks.isEmpty) {
          blocks.add(NoteBlock(id: newId(), type: BlockType.paragraph));
        }
        final List<NoteMedia> media = <NoteMedia>[];
        final Object? rawMedia = entry['media'];
        if (rawMedia is List) {
          for (final Object? item in rawMedia) {
            final NoteMedia? parsed = NoteMedia.fromJson(item);
            if (parsed != null) media.add(parsed);
          }
        }

        // Duplicate detection by id and by content fingerprint.
        final bool idTaken = (await _notes.getNote(parsedNote.id)) != null;
        final String fingerprint = _fingerprint(parsedNote.title, blocks);
        if (options.skipDuplicates) {
          final bool duplicate = await _hasDuplicate(fingerprint, parsedNote.title);
          if (duplicate) {
            result.skipped++;
            result.messages.add('تکراری: ${parsedNote.displayTitle}');
            continue;
          }
        }

        final String newNoteId = idTaken ? newId() : parsedNote.id;
        final String? folderName = entry['folder']?.toString() ??
            (parsedNote.folderId != null
                ? archiveFolders[parsedNote.folderId]?.name
                : null);
        String? folderId;
        if (folderName != null && folderName.isNotEmpty) {
          folderId = folderNameToId[folderName];
          if (folderId == null) {
            final Folder created = await _folders.create(folderName);
            folderId = created.id;
            folderNameToId[folderName] = created.id;
          }
        }

        // Restore media files first, then rewrite block references.
        final Map<String, String> mediaIdMap = <String, String>{};
        final Set<String> referencedMedia = <String>{
          for (final NoteBlock block in blocks)
            if (block.mediaId != null) block.mediaId!,
        };
        final List<NoteMedia> importedMedia = <NoteMedia>[];
        for (final NoteMedia item in media) {
          if (!referencedMedia.contains(item.id)) continue;
          final ArchiveFile? source = mediaEntries[item.relativePath];
          if (source == null) {
            result.messages.add(
              'فایل رسانه‌ای «${item.originalName.isEmpty ? item.relativePath : item.originalName}» در آرشیو نبود.',
            );
            continue;
          }
          final Directory parent =
              File(_media.absolutePath(item.relativePath)).parent;
          await parent.create(recursive: true);
          final String relativePath =
              await _uniqueMediaPath(item.relativePath, _media);
          final File destination = await _media.copyIntoFolder(
            relativePath: relativePath,
            bytes: source.content as List<int>,
          );
          final String mediaId = newId();
          mediaIdMap[item.id] = mediaId;
          final NoteMedia stored = NoteMedia(
            id: mediaId,
            noteId: newNoteId,
            kind: item.kind,
            relativePath: relativePath,
            originalName: item.originalName,
            mimeType: item.mimeType,
            durationMs: item.durationMs,
            width: item.width,
            height: item.height,
            sizeBytes: await destination.length(),
            createdAt: DateTime.now(),
          );
          importedMedia.add(stored);
          result.mediaCount++;
        }

        final List<NoteBlock> remapped = <NoteBlock>[
          for (final NoteBlock block in blocks)
            block.copyWith(
              id: idTaken ? newId() : block.id,
              mediaId: block.mediaId == null
                  ? null
                  : mediaIdMap[block.mediaId] ?? block.mediaId,
            ),
        ];

        final Note note = parsedNote.copyWith(
          title: parsedNote.title,
          folderId: folderId,
          updatedAt: DateTime.now(),
          deletedAt: null,
          previewText: buildPreview(remapped),
        );
        final Note toSave = Note(
          id: newNoteId,
          title: note.title,
          folderId: folderId,
          color: note.color,
          isFavorite: note.isFavorite,
          isPinned: false,
          isLocked: note.isLocked,
          createdAt: note.createdAt,
          updatedAt: DateTime.now(),
          previewText: note.previewText,
        );
        await _notes.importNote(note: toSave, blocks: remapped);
        // Media rows are inserted after the note exists so the foreign key is
        // always satisfied, even inside a partially failed import.
        for (final NoteMedia item in importedMedia) {
          await _notes.insertMedia(item);
        }

        if (options.importTags) {
          final Object? rawTags = entry['tags'];
          final List<String> tagNames = rawTags is List
              ? <String>[
                  for (final Object? tag in rawTags)
                    if (tag?.toString().trim().isNotEmpty ?? false) tag.toString().trim(),
                ]
              : <String>[];
          if (tagNames.isNotEmpty) {
            final List<String> tagIds = <String>[];
            for (final String name in tagNames) {
              NoteTag? tag = existingTags[name];
              if (tag == null) {
                tag = await _tags.create(name);
                existingTags[name] = tag;
              }
              tagIds.add(tag.id);
            }
            await _notes.setTagsForNote(newNoteId, tagIds);
          }
        }

        result.imported++;
      } catch (error) {
        result.failed++;
        result.messages.add('خطا در وارد کردن یک یادداشت: $error');
      }
    }
    return result;
  }

  // -------------------------------------------------------------- helpers

  Future<List<_ExportNote>> _collect(List<String> noteIds) async {
    final List<Note> notes = await _notes.notesByIds(noteIds);
    final List<NoteTag> allTags = await _tags.list();
    final List<Folder> allFolders = await _folders.list();
    final Map<String, String> folderNames = <String, String>{
      for (final Folder folder in allFolders) folder.id: folder.name,
    };
    final List<_ExportNote> items = <_ExportNote>[];
    for (final Note note in notes) {
      final List<NoteBlock> blocks = await _notes.loadBlocks(note.id);
      final List<NoteMedia> media = await _notes.loadMedia(note.id);
      final List<NoteTag> noteTags = await _notes.tagsForNote(note.id);
      items.add(
        _ExportNote(
          note: note.copyWith(media: media),
          blocks: blocks,
          media: media,
          tagNames: <String>[
            for (final NoteTag tag in noteTags)
              if (allTags.any((NoteTag item) => item.id == tag.id)) tag.name,
          ],
          folderName: note.folderId == null ? null : folderNames[note.folderId],
        ),
      );
    }
    return items;
  }

  Future<bool> _hasDuplicate(String fingerprint, String title) async {
    final List<Note> existing = await _notes.queryNotes(
      NoteQuery(search: title, sort: NoteSort.updatedDesc),
    );
    for (final Note note in existing) {
      final List<NoteBlock> blocks = await _notes.loadBlocks(note.id);
      if (_fingerprint(note.title, blocks) == fingerprint) return true;
    }
    return false;
  }

  /// Content fingerprint used for duplicate detection.
  ///
  /// Media ids are intentionally ignored: the same note re-imported gets new
  /// media ids, but is still the same note.
  String _fingerprint(String title, List<NoteBlock> blocks) {
    final StringBuffer buffer = StringBuffer(title.trim());
    for (final NoteBlock block in blocks) {
      buffer
        ..write('|')
        ..write(block.type.name)
        ..write(':')
        ..write(block.text.plainText)
        ..write(':')
        ..write(block.caption ?? '');
    }
    return buffer.toString();
  }

  Future<String> _uniqueMediaPath(String desired, MediaStore store) async {
    String candidate = desired;
    int counter = 1;
    while (await store.fileFor(candidate).exists()) {
      final String extension = p.extension(desired);
      final String base = p.basenameWithoutExtension(desired);
      final String folder = p.posix.dirname(desired);
      candidate = p.posix.join(folder, '$base-$counter$extension');
      counter++;
      if (counter > 500) {
        candidate = p.posix.join(folder, '${newShortId()}$extension');
        break;
      }
    }
    return candidate;
  }

  String _safeFileName(String input) {
    final String cleaned = input
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final String shortened =
        cleaned.length > 60 ? cleaned.substring(0, 60).trim() : cleaned;
    return shortened.isEmpty ? 'note' : shortened;
  }

  File _uniqueFile(Directory directory, String baseName, String extension) {
    File candidate = File(p.join(directory.path, '$baseName.$extension'));
    int counter = 2;
    while (candidate.existsSync()) {
      candidate = File(p.join(directory.path, '$baseName-$counter.$extension'));
      counter++;
    }
    return candidate;
  }

  String _toPlainText(_ExportNote item) {
    final StringBuffer buffer = StringBuffer();
    if (item.note.title.trim().isNotEmpty) {
      buffer
        ..writeln(item.note.title.trim())
        ..writeln('=' * 24)
        ..writeln();
    }
    for (final NoteBlock block in item.blocks) {
      switch (block.type) {
        case BlockType.divider:
          buffer
            ..writeln('—' * 12)
            ..writeln();
          break;
        case BlockType.image:
          buffer.writeln('[تصویر${_captionSuffix(block)}]');
          break;
        case BlockType.video:
          buffer.writeln('[ویدئو${_captionSuffix(block)}]');
          break;
        case BlockType.audio:
          buffer.writeln('[صدا${_captionSuffix(block)}]');
          break;
        case BlockType.heading1:
          buffer
            ..writeln(block.text.plainText)
            ..writeln('-' * block.text.length.clamp(3, 40));
          break;
        case BlockType.bulletList:
          buffer.writeln('• ${block.text.plainText}');
          break;
        case BlockType.numberedList:
          buffer.writeln('1. ${block.text.plainText}');
          break;
        case BlockType.quote:
          buffer.writeln('> ${block.text.plainText}');
          break;
        default:
          buffer.writeln(block.text.plainText);
      }
    }
    return '${buffer.toString().trimRight()}\n';
  }

  String _captionSuffix(NoteBlock block) =>
      block.caption == null ? '' : ': ${block.caption}';

  /// `dir="auto"` keeps mixed Persian/English text in the right order, and the
  /// chosen alignment is written out when the block has one.
  String _textAttrs(NoteBlock block) {
    final String? align = block.align;
    return align == null
        ? ' dir="auto"'
        : ' dir="auto" style="text-align:$align"';
  }

  String _toHtml(_ExportNote item, String assetsFolder) {
    final StringBuffer body = StringBuffer();
    for (final NoteBlock block in item.blocks) {
      switch (block.type) {
        case BlockType.paragraph:
          body.writeln('<p${_textAttrs(block)}>${_inlineHtml(block.text)}</p>');
          break;
        case BlockType.heading1:
          body.writeln('<h1${_textAttrs(block)}>${_inlineHtml(block.text)}</h1>');
          break;
        case BlockType.heading2:
          body.writeln('<h2${_textAttrs(block)}>${_inlineHtml(block.text)}</h2>');
          break;
        case BlockType.heading3:
          body.writeln('<h3${_textAttrs(block)}>${_inlineHtml(block.text)}</h3>');
          break;
        case BlockType.bulletList:
          body.writeln(
            '<ul${_textAttrs(block)}><li>${_inlineHtml(block.text)}</li></ul>',
          );
          break;
        case BlockType.numberedList:
          body.writeln(
            '<ol${_textAttrs(block)}><li>${_inlineHtml(block.text)}</li></ol>',
          );
          break;
        case BlockType.quote:
          body.writeln(
            '<blockquote${_textAttrs(block)}>${_inlineHtml(block.text)}</blockquote>',
          );
          break;
        case BlockType.divider:
          body.writeln('<hr>');
          break;
        case BlockType.image:
        case BlockType.video:
        case BlockType.audio:
          final NoteMedia? media = _mediaFor(item, block.mediaId);
          if (media == null) break;
          final String src = '$assetsFolder/${p.basename(media.relativePath)}';
          final String caption = block.caption == null
              ? ''
              : '<figcaption>${_escape(block.caption!)}</figcaption>';
          if (media.kind == MediaKind.image) {
            body.writeln(
              '<figure><img src="${_escape(src)}" alt="${_escape(block.altText ?? "")}">$caption</figure>',
            );
          } else if (media.kind == MediaKind.video) {
            body.writeln(
              '<figure><video src="${_escape(src)}" controls></video>$caption</figure>',
            );
          } else {
            body.writeln(
              '<figure><audio src="${_escape(src)}" controls></audio>$caption</figure>',
            );
          }
          break;
      }
    }

    final String title = item.note.displayTitle;
    return '''
<!DOCTYPE html>
<html lang="fa" dir="rtl">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${_escape(title)}</title>
<style>
  :root { color-scheme: light dark; }
  body {
    font-family: "Vazirmatn", "Segoe UI", Tahoma, sans-serif;
    line-height: 1.9;
    margin: 0 auto;
    max-width: 760px;
    padding: 48px 20px 80px;
    background: #F7F5FF;
    color: #26253A;
  }
  h1, h2, h3 { line-height: 1.5; margin: 1.4em 0 0.4em; }
  p { margin: 0.6em 0; }
  blockquote {
    border-inline-start: 4px solid #7B6BD9;
    background: #FFFFFF;
    margin: 1em 0;
    padding: 0.6em 1em;
    border-radius: 12px;
    color: #55526B;
  }
  img, video { max-width: 100%; border-radius: 16px; display: block; }
  figure { margin: 1.4em 0; }
  figcaption { color: #8A87A0; font-size: 0.85em; margin-top: 0.5em; }
  ul, ol { padding-inline-start: 1.6em; }
  hr { border: none; border-top: 1px solid #E4E1F0; margin: 2em 0; }
  .meta { color: #8A87A0; font-size: 0.85em; margin-bottom: 2.4em; }
  @media (prefers-color-scheme: dark) {
    body { background: #14131C; color: #F2F1F8; }
    blockquote { background: #1D1C28; color: #B9B6CC; }
    hr { border-color: #333146; }
  }
</style>
</head>
<body>
<article>
<h1>${_escape(title)}</h1>
<p class="meta">${_escape(_formatTimestamp(item.note.updatedAt))}</p>
$body
</article>
</body>
</html>
''';
  }

  String _formatTimestamp(DateTime date) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${date.year}/${two(date.month)}/${two(date.day)} — '
        '${two(date.hour)}:${two(date.minute)}';
  }

  NoteMedia? _mediaFor(_ExportNote item, String? mediaId) {
    if (mediaId == null) return null;
    for (final NoteMedia media in item.media) {
      if (media.id == mediaId) return media;
    }
    return null;
  }

  String _inlineHtml(RichText text) {
    final StringBuffer buffer = StringBuffer();
    for (final TextRun run in text.runs) {
      String value = _escape(run.text).replaceAll('\n', '<br>');
      if (run.bold) value = '<strong>$value</strong>';
      if (run.italic) value = '<em>$value</em>';
      if (run.underline) value = '<u>$value</u>';
      if (run.strike) value = '<s>$value</s>';
      if (run.color != null) {
        value = '<span style="color:${_cssColor(run.color!)}">$value</span>';
      }
      if (run.highlight != null) {
        value =
            '<span style="background-color:${_cssColor(run.highlight!)}">$value</span>';
      }
      buffer.write(value);
    }
    return buffer.toString();
  }

  String _cssColor(int argb) {
    final int red = (argb >> 16) & 0xFF;
    final int green = (argb >> 8) & 0xFF;
    final int blue = argb & 0xFF;
    return '#${red.toRadixString(16).padLeft(2, '0')}'
        '${green.toRadixString(16).padLeft(2, '0')}'
        '${blue.toRadixString(16).padLeft(2, '0')}';
  }

  String _escape(String input) => input
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');
}
