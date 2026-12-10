import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../core/utils/ids.dart';
import '../../core/utils/preview.dart';
import '../db/app_database.dart';
import '../models/note.dart';
import '../models/note_block.dart';
import '../models/note_media.dart';
import '../models/note_tag.dart';
import '../models/note_version.dart';
import '../models/rich_text.dart';

/// Result of saving a note: the refreshed note plus any media rows that became
/// unreachable and whose files should be removed from disk.
class SaveResult {
  const SaveResult({required this.note, required this.orphanedMedia});

  final Note note;
  final List<NoteMedia> orphanedMedia;
}

class NoteCounts {
  const NoteCounts({
    required this.notes,
    required this.favorites,
    required this.trash,
    required this.media,
  });

  static const NoteCounts empty =
      NoteCounts(notes: 0, favorites: 0, trash: 0, media: 0);

  final int notes;
  final int favorites;
  final int trash;
  final int media;
}

class VersionRestore {
  const VersionRestore({required this.title, required this.blocks});

  final String title;
  final List<NoteBlock> blocks;
}

/// All reads and writes for notes, blocks, media metadata, tags and versions.
///
/// The repository never touches the file system: media files are owned by
/// `MediaStore`, which receives the orphaned rows returned by [saveNote] and
/// deletes the matching files after the transaction is committed safely.
class NoteRepository {
  NoteRepository(this._database);

  final AppDatabase _database;

  static const int maxVersionsPerNote = 20;

  Database get _db => _database.db;

  // ---------------------------------------------------------------- queries

  Future<List<Note>> queryNotes(NoteQuery query) async {
    final List<String> where = <String>[];
    final List<Object?> args = <Object?>[];

    where.add(query.onlyTrash ? 'n.deleted_at IS NOT NULL' : 'n.deleted_at IS NULL');
    if (query.onlyFavorites) where.add('n.is_favorite = 1');
    if (query.onlyPinned) where.add('n.is_pinned = 1');
    if (query.folderId != null) {
      where.add('n.folder_id = ?');
      args.add(query.folderId);
    }
    if (query.tagId != null) {
      where.add(
        'EXISTS (SELECT 1 FROM note_tags nt WHERE nt.note_id = n.id AND nt.tag_id = ?)',
      );
      args.add(query.tagId);
    }
    final String term = query.search.trim();
    if (term.isNotEmpty) {
      where.add(
        "(n.title LIKE ? ESCAPE '\\' OR n.search_text LIKE ? ESCAPE '\\')",
      );
      final String pattern = '%${_escapeLike(term)}%';
      args
        ..add(pattern)
        ..add(pattern);
    }

    final String orderBy = query.onlyTrash
        ? 'n.deleted_at DESC'
        : 'n.is_pinned DESC, ${query.sort.sqlOrder}';

    final List<Map<String, Object?>> rows = await _db.rawQuery(
      'SELECT n.* FROM notes n WHERE ${where.join(' AND ')} ORDER BY $orderBy',
      args,
    );
    final List<Note> notes = <Note>[
      for (final Map<String, Object?> row in rows) _noteFromRow(row),
    ];
    return _attachMedia(notes);
  }

  Future<Note?> getNote(String id) async {
    final List<Map<String, Object?>> rows =
        await _db.query('notes', where: 'id = ?', whereArgs: <Object?>[id], limit: 1);
    if (rows.isEmpty) return null;
    final Note note = _noteFromRow(rows.first);
    final List<Note> withMedia = await _attachMedia(<Note>[note]);
    return withMedia.first;
  }

  Future<List<Note>> notesByIds(List<String> ids) async {
    if (ids.isEmpty) return const <Note>[];
    final String placeholders = List<String>.filled(ids.length, '?').join(',');
    final List<Map<String, Object?>> rows = await _db.query(
      'notes',
      where: 'id IN ($placeholders)',
      whereArgs: ids,
    );
    return _attachMedia(<Note>[
      for (final Map<String, Object?> row in rows) _noteFromRow(row),
    ]);
  }

  Future<List<NoteBlock>> loadBlocks(String noteId) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'blocks',
      where: 'note_id = ?',
      whereArgs: <Object?>[noteId],
      orderBy: 'position ASC',
    );
    return <NoteBlock>[
      for (final Map<String, Object?> row in rows) _blockFromRow(row),
    ];
  }

  Future<List<NoteMedia>> loadMedia(String noteId) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'note_media',
      where: 'note_id = ?',
      whereArgs: <Object?>[noteId],
      orderBy: 'created_at ASC',
    );
    return <NoteMedia>[
      for (final Map<String, Object?> row in rows) _mediaFromRow(row),
    ];
  }

  Future<NoteCounts> counts() async {
    Future<int> count(String sql) async {
      final List<Map<String, Object?>> rows = await _db.rawQuery(sql);
      final Object? value = rows.isEmpty ? null : rows.first.values.first;
      return (value as num?)?.toInt() ?? 0;
    }

    return NoteCounts(
      notes: await count('SELECT COUNT(*) FROM notes WHERE deleted_at IS NULL'),
      favorites: await count(
        'SELECT COUNT(*) FROM notes WHERE deleted_at IS NULL AND is_favorite = 1',
      ),
      trash: await count(
        'SELECT COUNT(*) FROM notes WHERE deleted_at IS NOT NULL',
      ),
      media: await count('SELECT COUNT(*) FROM note_media'),
    );
  }

  /// Number of non-trashed notes per folder (null key = "without folder").
  Future<Map<String?, int>> folderCounts() async {
    final List<Map<String, Object?>> rows = await _db.rawQuery(
      'SELECT folder_id, COUNT(*) AS total FROM notes '
      'WHERE deleted_at IS NULL GROUP BY folder_id',
    );
    final Map<String?, int> result = <String?, int>{};
    for (final Map<String, Object?> row in rows) {
      result[row['folder_id'] as String?] = (row['total'] as num?)?.toInt() ?? 0;
    }
    return result;
  }

  // ---------------------------------------------------------------- writes

  Future<Note> createNote({String? folderId, int color = 0xFFF7F5FF}) async {
    final DateTime now = DateTime.now();
    final String noteId = newId();
    final NoteBlock firstBlock = NoteBlock(
      id: newId(),
      type: BlockType.paragraph,
    );
    await _db.transaction((Transaction txn) async {
      await txn.insert('notes', <String, Object?>{
        'id': noteId,
        'title': '',
        'folder_id': folderId,
        'color': color,
        'is_favorite': 0,
        'is_pinned': 0,
        'is_locked': 0,
        'created_at': now.millisecondsSinceEpoch,
        'updated_at': now.millisecondsSinceEpoch,
        'preview': '',
        'search_text': '',
        'block_count': 1,
      });
      await txn.insert('blocks', <String, Object?>{
        'id': firstBlock.id,
        'note_id': noteId,
        'position': 0,
        'type': firstBlock.type.name,
        'text': '[]',
        'media_id': null,
        'meta': '{}',
      });
    });
    return Note(
      id: noteId,
      title: '',
      folderId: folderId,
      color: color,
      createdAt: now,
      updatedAt: now,
      blockCount: 1,
    );
  }

  /// Persists title, blocks and metadata in one transaction.
  ///
  /// Blocks are rewritten in order, which guarantees that the editor's exact
  /// block sequence survives closing and reopening a note.
  Future<SaveResult> saveNote({
    required Note note,
    required List<NoteBlock> blocks,
    bool keepVersion = true,
  }) async {
    if (blocks.isEmpty) {
      throw ArgumentError('A note must keep at least one block');
    }
    final DateTime now = DateTime.now();
    final String title = note.title.trim();
    final String preview = buildPreview(blocks);
    final String searchText = buildSearchText(blocks);
    final List<NoteMedia> orphaned = <NoteMedia>[];

    await _db.transaction((Transaction txn) async {
      final int updated = await txn.update(
        'notes',
        <String, Object?>{
          'title': title,
          'folder_id': note.folderId,
          'color': note.color,
          'is_favorite': note.isFavorite ? 1 : 0,
          'is_pinned': note.isPinned ? 1 : 0,
          'is_locked': note.isLocked ? 1 : 0,
          'updated_at': now.millisecondsSinceEpoch,
          'preview': preview,
          'search_text': searchText,
          'block_count': blocks.length,
        },
        where: 'id = ?',
        whereArgs: <Object?>[note.id],
      );
      if (updated == 0) {
        throw StateError('این یادداشت دیگر وجود ندارد');
      }

      final List<Map<String, Object?>> previousMedia = await txn.query(
        'note_media',
        where: 'note_id = ?',
        whereArgs: <Object?>[note.id],
      );

      await txn.delete('blocks', where: 'note_id = ?', whereArgs: <Object?>[note.id]);
      final Batch batch = txn.batch();
      for (int index = 0; index < blocks.length; index++) {
        final NoteBlock block = blocks[index];
        batch.insert(
          'blocks',
          <String, Object?>{
            'id': block.id,
            'note_id': note.id,
            'position': index,
            'type': block.type.name,
            'text': jsonEncode(block.text.toJson()),
            'media_id': block.mediaId,
            'meta': jsonEncode(block.meta),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);

      final Set<String> referenced = <String>{
        for (final NoteBlock block in blocks)
          if (block.mediaId != null) block.mediaId!,
      };
      for (final Map<String, Object?> row in previousMedia) {
        final String mediaId = row['id'] as String;
        if (referenced.contains(mediaId)) continue;
        orphaned.add(_mediaFromRow(row));
        await txn.delete('note_media', where: 'id = ?', whereArgs: <Object?>[mediaId]);
      }

      if (keepVersion) {
        await _writeVersion(
          txn,
          noteId: note.id,
          title: title,
          blocks: blocks,
          now: now,
        );
      }
    });

    return SaveResult(
      note: note.copyWith(
        title: title,
        updatedAt: now,
        previewText: preview,
        blockCount: blocks.length,
        deletedAt: null,
      ),
      orphanedMedia: orphaned,
    );
  }

  /// Inserts a complete note (used by the importer) in a single transaction.
  Future<void> importNote({
    required Note note,
    required List<NoteBlock> blocks,
  }) async {
    await _db.transaction((Transaction txn) async {
      await txn.insert('notes', <String, Object?>{
        'id': note.id,
        'title': note.title,
        'folder_id': note.folderId,
        'color': note.color,
        'is_favorite': note.isFavorite ? 1 : 0,
        'is_pinned': note.isPinned ? 1 : 0,
        'is_locked': note.isLocked ? 1 : 0,
        'created_at': note.createdAt.millisecondsSinceEpoch,
        'updated_at': note.updatedAt.millisecondsSinceEpoch,
        'deleted_at': note.deletedAt?.millisecondsSinceEpoch,
        'preview': buildPreview(blocks),
        'search_text': buildSearchText(blocks),
        'block_count': blocks.length,
      });
      final Batch batch = txn.batch();
      for (int index = 0; index < blocks.length; index++) {
        final NoteBlock block = blocks[index];
        batch.insert('blocks', <String, Object?>{
          'id': block.id,
          'note_id': note.id,
          'position': index,
          'type': block.type.name,
          'text': jsonEncode(block.text.toJson()),
          'media_id': block.mediaId,
          'meta': jsonEncode(block.meta),
        });
      }
      await batch.commit(noResult: true);
      await _writeVersion(
        txn,
        noteId: note.id,
        title: note.title,
        blocks: blocks,
        now: DateTime.now(),
      );
    });
  }

  Future<void> updateNoteFields(
    String id,
    Map<String, Object?> values, {
    bool touchUpdatedAt = false,
  }) async {
    final Map<String, Object?> data = Map<String, Object?>.of(values);
    if (touchUpdatedAt) {
      data['updated_at'] = DateTime.now().millisecondsSinceEpoch;
    }
    await _db.update(
      'notes',
      data,
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  Future<void> setFavorite(String id, bool value) =>
      updateNoteFields(id, <String, Object?>{'is_favorite': value ? 1 : 0});

  Future<void> setPinned(String id, bool value) =>
      updateNoteFields(id, <String, Object?>{'is_pinned': value ? 1 : 0});

  Future<void> setLocked(String id, bool value) =>
      updateNoteFields(id, <String, Object?>{'is_locked': value ? 1 : 0});

  Future<void> setColor(String id, int color) =>
      updateNoteFields(id, <String, Object?>{'color': color});

  Future<void> rename(String id, String title) => updateNoteFields(
        id,
        <String, Object?>{'title': title.trim()},
        touchUpdatedAt: true,
      );

  Future<void> moveToFolder(List<String> ids, String? folderId) async {
    if (ids.isEmpty) return;
    final String placeholders = List<String>.filled(ids.length, '?').join(',');
    await _db.update(
      'notes',
      <String, Object?>{'folder_id': folderId},
      where: 'id IN ($placeholders)',
      whereArgs: <Object?>[...ids],
    );
  }

  Future<void> softDelete(List<String> ids) async {
    if (ids.isEmpty) return;
    final String placeholders = List<String>.filled(ids.length, '?').join(',');
    await _db.update(
      'notes',
      <String, Object?>{
        'deleted_at': DateTime.now().millisecondsSinceEpoch,
        'is_pinned': 0,
      },
      where: 'id IN ($placeholders)',
      whereArgs: <Object?>[...ids],
    );
  }

  Future<void> restoreNotes(List<String> ids) async {
    if (ids.isEmpty) return;
    final String placeholders = List<String>.filled(ids.length, '?').join(',');
    await _db.update(
      'notes',
      <String, Object?>{'deleted_at': null},
      where: 'id IN ($placeholders)',
      whereArgs: <Object?>[...ids],
    );
  }

  /// Permanently removes notes and returns the media rows that were attached,
  /// so the caller can delete their files.
  Future<List<NoteMedia>> deleteForever(List<String> ids) async {
    if (ids.isEmpty) return const <NoteMedia>[];
    final String placeholders = List<String>.filled(ids.length, '?').join(',');
    final List<NoteMedia> media = <NoteMedia>[];
    await _db.transaction((Transaction txn) async {
      final List<Map<String, Object?>> rows = await txn.query(
        'note_media',
        where: 'note_id IN ($placeholders)',
        whereArgs: <Object?>[...ids],
      );
      for (final Map<String, Object?> row in rows) {
        media.add(_mediaFromRow(row));
      }
      await txn.delete(
        'notes',
        where: 'id IN ($placeholders)',
        whereArgs: <Object?>[...ids],
      );
    });
    return media;
  }

  /// Deletes notes that have been in the trash longer than [olderThan].
  Future<List<NoteMedia>> purgeTrash({required Duration olderThan}) async {
    final int threshold =
        DateTime.now().subtract(olderThan).millisecondsSinceEpoch;
    final List<Map<String, Object?>> rows = await _db.query(
      'notes',
      columns: <String>['id'],
      where: 'deleted_at IS NOT NULL AND deleted_at < ?',
      whereArgs: <Object?>[threshold],
    );
    if (rows.isEmpty) return const <NoteMedia>[];
    return deleteForever(<String>[
      for (final Map<String, Object?> row in rows) row['id'] as String,
    ]);
  }

  Future<List<NoteMedia>> emptyTrash() async {
    final List<Map<String, Object?>> rows = await _db.query(
      'notes',
      columns: <String>['id'],
      where: 'deleted_at IS NOT NULL',
    );
    return deleteForever(<String>[
      for (final Map<String, Object?> row in rows) row['id'] as String,
    ]);
  }

  // ---------------------------------------------------------------- media

  Future<NoteMedia> insertMedia(NoteMedia media) async {
    await _db.insert(
      'note_media',
      <String, Object?>{
        'id': media.id,
        'note_id': media.noteId,
        'kind': media.kind.name,
        'relative_path': media.relativePath,
        'original_name': media.originalName,
        'mime_type': media.mimeType,
        'duration_ms': media.durationMs,
        'width': media.width,
        'height': media.height,
        'size_bytes': media.sizeBytes,
        'waveform': media.waveformEncoded,
        'created_at': media.createdAt.millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return media;
  }

  /// Updates only the given fields. An empty call is a no-op, because SQLite
  /// rejects an UPDATE without a SET list.
  Future<void> updateMediaMeta(
    String mediaId, {
    int? durationMs,
    int? width,
    int? height,
    List<double>? waveform,
  }) async {
    final Map<String, Object?> values = <String, Object?>{
      if (durationMs != null) 'duration_ms': durationMs,
      if (width != null) 'width': width,
      if (height != null) 'height': height,
      if (waveform != null) 'waveform': NoteMedia.encodeWaveform(waveform),
    };
    if (values.isEmpty) return;
    await _db.update(
      'note_media',
      values,
      where: 'id = ?',
      whereArgs: <Object?>[mediaId],
    );
  }

  /// Adds [media] as a new audio block at the end of a note.
  ///
  /// Used by background recording: the note can be closed while the recorder
  /// runs, so no editor is open to insert the block.
  Future<bool> appendMediaBlock({
    required String noteId,
    required NoteMedia media,
  }) async {
    final Note? note = await getNote(noteId);
    if (note == null) return false;
    final List<NoteBlock> blocks = await loadBlocks(noteId);
    await insertMedia(media);
    await saveNote(
      note: note,
      blocks: <NoteBlock>[
        ...blocks,
        NoteBlock(id: newId(), type: BlockType.audio, mediaId: media.id),
      ],
    );
    return true;
  }

  Future<List<NoteMedia>> allMedia() async {
    final List<Map<String, Object?>> rows =
        await _db.query('note_media', orderBy: 'created_at ASC');
    return <NoteMedia>[
      for (final Map<String, Object?> row in rows) _mediaFromRow(row),
    ];
  }

  Future<Set<String>> referencedMediaPaths() async {
    final List<Map<String, Object?>> rows =
        await _db.query('note_media', columns: <String>['relative_path']);
    return <String>{
      for (final Map<String, Object?> row in rows) row['relative_path'] as String,
    };
  }

  // ---------------------------------------------------------------- tags

  Future<List<NoteTag>> tagsForNote(String noteId) async {
    final List<Map<String, Object?>> rows = await _db.rawQuery(
      'SELECT t.* FROM tags t JOIN note_tags nt ON nt.tag_id = t.id '
      'WHERE nt.note_id = ? ORDER BY t.name COLLATE NOCASE',
      <Object?>[noteId],
    );
    return <NoteTag>[
      for (final Map<String, Object?> row in rows)
        NoteTag(
          id: row['id'] as String,
          name: row['name'] as String,
          color: (row['color'] as num?)?.toInt() ?? 0xFFE8F4EE,
        ),
    ];
  }

  Future<void> setTagsForNote(String noteId, List<String> tagIds) async {
    await _db.transaction((Transaction txn) async {
      await txn.delete('note_tags', where: 'note_id = ?', whereArgs: <Object?>[noteId]);
      final Batch batch = txn.batch();
      for (final String tagId in tagIds.toSet()) {
        batch.insert(
          'note_tags',
          <String, Object?>{'note_id': noteId, 'tag_id': tagId},
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
      await batch.commit(noResult: true);
    });
  }

  // ---------------------------------------------------------------- versions

  Future<List<NoteVersion>> versions(String noteId) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'note_versions',
      where: 'note_id = ?',
      whereArgs: <Object?>[noteId],
      orderBy: 'created_at DESC',
      limit: maxVersionsPerNote,
    );
    return <NoteVersion>[
      for (final Map<String, Object?> row in rows) _versionFromRow(row),
    ];
  }

  Future<VersionRestore?> versionContent(String versionId) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'note_versions',
      where: 'id = ?',
      whereArgs: <Object?>[versionId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final NoteVersion version = _versionFromRow(rows.first);
    return VersionRestore(title: version.title, blocks: version.blocks);
  }

  Future<void> deleteVersion(String versionId) async {
    await _db.delete('note_versions', where: 'id = ?', whereArgs: <Object?>[versionId]);
  }

  Future<void> _writeVersion(
    Transaction txn, {
    required String noteId,
    required String title,
    required List<NoteBlock> blocks,
    required DateTime now,
  }) async {
    final String fingerprint = _fingerprint(title, blocks);
    final List<Map<String, Object?>> last = await txn.query(
      'note_versions',
      columns: <String>['fingerprint'],
      where: 'note_id = ?',
      whereArgs: <Object?>[noteId],
      orderBy: 'created_at DESC',
      limit: 1,
    );
    if (last.isNotEmpty && last.first['fingerprint'] == fingerprint) return;
    await txn.insert('note_versions', <String, Object?>{
      'id': newId(),
      'note_id': noteId,
      'title': title,
      'payload': jsonEncode(<String, Object?>{
        'blocks': <Object?>[for (final NoteBlock block in blocks) block.toJson()],
      }),
      'fingerprint': fingerprint,
      'created_at': now.millisecondsSinceEpoch,
    });
    await txn.rawDelete(
      'DELETE FROM note_versions WHERE note_id = ? AND id NOT IN ('
      'SELECT id FROM note_versions WHERE note_id = ? ORDER BY created_at DESC LIMIT ?)',
      <Object?>[noteId, noteId, maxVersionsPerNote],
    );
  }

  // ---------------------------------------------------------------- mapping

  Note _noteFromRow(Map<String, Object?> row) {
    final int created = (row['created_at'] as num?)?.toInt() ?? 0;
    final int updated = (row['updated_at'] as num?)?.toInt() ?? created;
    final int? deleted = (row['deleted_at'] as num?)?.toInt();
    return Note(
      id: row['id'] as String,
      title: (row['title'] as String?) ?? '',
      folderId: row['folder_id'] as String?,
      color: (row['color'] as num?)?.toInt() ?? 0xFFF7F5FF,
      isFavorite: ((row['is_favorite'] as num?)?.toInt() ?? 0) == 1,
      isPinned: ((row['is_pinned'] as num?)?.toInt() ?? 0) == 1,
      isLocked: ((row['is_locked'] as num?)?.toInt() ?? 0) == 1,
      createdAt: DateTime.fromMillisecondsSinceEpoch(created),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(updated),
      deletedAt:
          deleted == null ? null : DateTime.fromMillisecondsSinceEpoch(deleted),
      previewText: (row['preview'] as String?) ?? '',
      blockCount: (row['block_count'] as num?)?.toInt() ?? 0,
    );
  }

  NoteBlock _blockFromRow(Map<String, Object?> row) {
    RichText text = RichText.empty;
    final Object? rawText = row['text'];
    if (rawText is String && rawText.isNotEmpty) {
      try {
        text = RichText.fromJson(jsonDecode(rawText));
      } on FormatException {
        text = RichText.plain(rawText);
      }
    }
    Map<String, Object?> meta = const <String, Object?>{};
    final Object? rawMeta = row['meta'];
    if (rawMeta is String && rawMeta.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(rawMeta);
        if (decoded is Map) {
          meta = Map<String, Object?>.unmodifiable(
            decoded.map<String, Object?>(
              (Object? key, Object? value) =>
                  MapEntry<String, Object?>(key.toString(), value),
            ),
          );
        }
      } on FormatException {
        meta = const <String, Object?>{};
      }
    }
    return NoteBlock(
      id: row['id'] as String,
      type: BlockType.parse(row['type']),
      text: text,
      mediaId: row['media_id'] as String?,
      meta: meta,
    );
  }

  NoteMedia _mediaFromRow(Map<String, Object?> row) => NoteMedia(
        id: row['id'] as String,
        noteId: (row['note_id'] as String?) ?? '',
        kind: MediaKind.parse(row['kind']),
        relativePath: (row['relative_path'] as String?) ?? '',
        originalName: (row['original_name'] as String?) ?? '',
        mimeType: (row['mime_type'] as String?) ?? '',
        durationMs: (row['duration_ms'] as num?)?.toInt() ?? 0,
        width: (row['width'] as num?)?.toInt() ?? 0,
        height: (row['height'] as num?)?.toInt() ?? 0,
        sizeBytes: (row['size_bytes'] as num?)?.toInt() ?? 0,
        waveform: NoteMedia.decodeWaveform(row['waveform']),
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          (row['created_at'] as num?)?.toInt() ?? 0,
        ),
      );

  NoteVersion _versionFromRow(Map<String, Object?> row) {
    final List<NoteBlock> blocks = <NoteBlock>[];
    final Object? payload = row['payload'];
    if (payload is String) {
      try {
        final Object? decoded = jsonDecode(payload);
        if (decoded is Map && decoded['blocks'] is List) {
          for (final Object? item in decoded['blocks'] as List<Object?>) {
            final NoteBlock? block = NoteBlock.fromJson(item);
            if (block != null) blocks.add(block);
          }
        }
      } on FormatException {
        // A corrupt snapshot is skipped instead of breaking the whole history.
      }
    }
    return NoteVersion(
      id: row['id'] as String,
      noteId: row['note_id'] as String,
      title: (row['title'] as String?) ?? '',
      blocks: blocks,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (row['created_at'] as num?)?.toInt() ?? 0,
      ),
    );
  }

  Future<List<Note>> _attachMedia(List<Note> notes) async {
    if (notes.isEmpty) return notes;
    final List<String> ids = <String>[for (final Note note in notes) note.id];
    final String placeholders = List<String>.filled(ids.length, '?').join(',');
    final List<Map<String, Object?>> rows = await _db.query(
      'note_media',
      where: 'note_id IN ($placeholders)',
      whereArgs: <Object?>[...ids],
      orderBy: 'created_at ASC',
    );
    final Map<String, List<NoteMedia>> byNote = <String, List<NoteMedia>>{};
    for (final Map<String, Object?> row in rows) {
      final NoteMedia media = _mediaFromRow(row);
      byNote.putIfAbsent(media.noteId, () => <NoteMedia>[]).add(media);
    }
    return <Note>[
      for (final Note note in notes)
        byNote.containsKey(note.id)
            ? note.copyWith(media: byNote[note.id]!)
            : note,
    ];
  }

  String _fingerprint(String title, List<NoteBlock> blocks) {
    final StringBuffer buffer = StringBuffer(title);
    for (final NoteBlock block in blocks) {
      buffer
        ..write('|')
        ..write(block.type.name)
        ..write(':')
        ..write(block.text.plainText)
        ..write(':')
        ..write(block.mediaId ?? '')
        ..write(':')
        ..write(jsonEncode(block.meta));
    }
    return buffer.toString();
  }

  String _escapeLike(String input) => input
      .replaceAll(r'\', r'\\')
      .replaceAll('%', r'\%')
      .replaceAll('_', r'\_');
}
