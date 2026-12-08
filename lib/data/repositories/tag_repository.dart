import 'package:sqflite/sqflite.dart';

import '../../core/utils/ids.dart';
import '../db/app_database.dart';
import '../models/note_tag.dart';

class TagRepository {
  TagRepository(this._database);

  final AppDatabase _database;

  Database get _db => _database.db;

  Future<List<NoteTag>> list() async {
    final List<Map<String, Object?>> rows = await _db.rawQuery(
      'SELECT t.*, (SELECT COUNT(*) FROM note_tags nt JOIN notes n ON n.id = nt.note_id '
      'WHERE nt.tag_id = t.id AND n.deleted_at IS NULL) AS note_count '
      'FROM tags t ORDER BY t.name COLLATE NOCASE ASC',
    );
    return <NoteTag>[
      for (final Map<String, Object?> row in rows)
        NoteTag(
          id: row['id'] as String,
          name: (row['name'] as String?) ?? '',
          color: (row['color'] as num?)?.toInt() ?? 0xFFE8F4EE,
          noteCount: (row['note_count'] as num?)?.toInt() ?? 0,
        ),
    ];
  }

  /// Creates a tag or returns the existing one with the same name
  /// (case-insensitive), so the tag list never contains duplicates.
  Future<NoteTag> create(String name, {int color = 0xFFE8F4EE}) async {
    final String trimmed = name.trim();
    if (trimmed.isEmpty) throw ArgumentError('نام برچسب نمی‌تواند خالی باشد');
    final List<Map<String, Object?>> existing = await _db.query(
      'tags',
      where: 'name = ? COLLATE NOCASE',
      whereArgs: <Object?>[trimmed],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      final Map<String, Object?> row = existing.first;
      return NoteTag(
        id: row['id'] as String,
        name: row['name'] as String,
        color: (row['color'] as num?)?.toInt() ?? color,
      );
    }
    final NoteTag tag = NoteTag(id: newId(), name: trimmed, color: color);
    await _db.insert('tags', <String, Object?>{
      'id': tag.id,
      'name': tag.name,
      'color': tag.color,
    });
    return tag;
  }

  Future<void> rename(String id, String name) async {
    final String trimmed = name.trim();
    if (trimmed.isEmpty) throw ArgumentError('نام برچسب نمی‌تواند خالی باشد');
    await _db.update(
      'tags',
      <String, Object?>{'name': trimmed},
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  Future<void> setColor(String id, int color) async {
    await _db.update(
      'tags',
      <String, Object?>{'color': color},
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  Future<void> delete(String id) async {
    await _db.delete('tags', where: 'id = ?', whereArgs: <Object?>[id]);
  }
}
