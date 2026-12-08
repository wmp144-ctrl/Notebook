import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';

/// Key/value store for small preferences (theme, view mode, PIN hash…).
class SettingsRepository {
  SettingsRepository(this._database);

  final AppDatabase _database;

  static const String themeModeKey = 'theme_mode';
  static const String viewModeKey = 'home_view_mode';
  static const String sortKey = 'note_sort';
  static const String lastFolderKey = 'last_folder';
  static const String pinHashKey = 'pin_hash';
  static const String pinSaltKey = 'pin_salt';
  static const String lockEnabledKey = 'lock_enabled';
  static const String trashRetentionKey = 'trash_retention_days';

  Database get _db => _database.db;

  Future<Map<String, String>> loadAll() async {
    final List<Map<String, Object?>> rows =
        await _db.query('settings', columns: <String>['key', 'value']);
    return <String, String>{
      for (final Map<String, Object?> row in rows)
        row['key'] as String: row['value'] as String,
    };
  }

  Future<String?> read(String key) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'settings',
      columns: <String>['value'],
      where: 'key = ?',
      whereArgs: <Object?>[key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  Future<void> write(String key, String value) async {
    await _db.insert(
      'settings',
      <String, Object?>{'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> writeAll(Map<String, String> values) async {
    if (values.isEmpty) return;
    final Batch batch = _db.batch();
    values.forEach((String key, String value) {
      batch.insert(
        'settings',
        <String, Object?>{'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
    await batch.commit(noResult: true);
  }

  Future<void> remove(String key) async {
    await _db.delete('settings', where: 'key = ?', whereArgs: <Object?>[key]);
  }
}
