import 'package:sqflite/sqflite.dart';

import '../../core/utils/ids.dart';
import '../db/app_database.dart';
import '../models/folder.dart';

class FolderRepository {
  FolderRepository(this._database);

  final AppDatabase _database;

  Database get _db => _database.db;

  Future<List<Folder>> list() async {
    final List<Map<String, Object?>> rows = await _db.rawQuery(
      'SELECT f.*, (SELECT COUNT(*) FROM notes n '
      'WHERE n.folder_id = f.id AND n.deleted_at IS NULL) AS note_count '
      'FROM folders f ORDER BY f.position ASC, f.name COLLATE NOCASE ASC',
    );
    return <Folder>[
      for (final Map<String, Object?> row in rows)
        Folder(
          id: row['id'] as String,
          name: (row['name'] as String?) ?? '',
          color: (row['color'] as num?)?.toInt() ?? 0xFFEDE9FF,
          position: (row['position'] as num?)?.toInt() ?? 0,
          createdAt: DateTime.fromMillisecondsSinceEpoch(
            (row['created_at'] as num?)?.toInt() ?? 0,
          ),
          noteCount: (row['note_count'] as num?)?.toInt() ?? 0,
        ),
    ];
  }

  Future<Folder> create(
    String name, {
    int color = 0xFFEDE9FF,
  }) async {
    final String trimmed = name.trim();
    if (trimmed.isEmpty) throw ArgumentError('نام پوشه نمی‌تواند خالی باشد');
    final List<Map<String, Object?>> maxRows =
        await _db.rawQuery('SELECT COALESCE(MAX(position), -1) AS max_pos FROM folders');
    final int position =
        ((maxRows.first['max_pos'] as num?)?.toInt() ?? 0) + 1;
    final DateTime now = DateTime.now();
    final Folder folder = Folder(
      id: newId(),
      name: trimmed,
      color: color,
      position: position,
      createdAt: now,
    );
    await _db.insert('folders', <String, Object?>{
      'id': folder.id,
      'name': folder.name,
      'color': folder.color,
      'position': folder.position,
      'created_at': folder.createdAt.millisecondsSinceEpoch,
    });
    return folder;
  }

  Future<void> rename(String id, String name) async {
    final String trimmed = name.trim();
    if (trimmed.isEmpty) throw ArgumentError('نام پوشه نمی‌تواند خالی باشد');
    await _db.update(
      'folders',
      <String, Object?>{'name': trimmed},
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  Future<void> setColor(String id, int color) async {
    await _db.update(
      'folders',
      <String, Object?>{'color': color},
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  /// Deletes the folder. Notes stay safe: their `folder_id` becomes NULL
  /// through the foreign key, so they simply move to "همه یادداشت‌ها".
  Future<void> delete(String id) async {
    await _db.delete('folders', where: 'id = ?', whereArgs: <Object?>[id]);
  }

  Future<void> reorder(List<String> orderedIds) async {
    if (orderedIds.isEmpty) return;
    final Batch batch = _db.batch();
    for (int i = 0; i < orderedIds.length; i++) {
      batch.update(
        'folders',
        <String, Object?>{'position': i},
        where: 'id = ?',
        whereArgs: <Object?>[orderedIds[i]],
      );
    }
    await batch.commit(noResult: true);
  }
}
