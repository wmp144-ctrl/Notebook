import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Owns the SQLite connection and the schema.
///
/// All writes that touch more than one table go through [transaction] so a
/// crash or a power loss can never leave a note half written: SQLite commits
/// the whole unit or nothing.
class AppDatabase {
  AppDatabase._(this.db);

  final Database db;

  static const int schemaVersion = 2;

  /// Opens (and migrates) the database file inside [directory].
  static Future<AppDatabase> open({
    required String directory,
    String fileName = 'notebook.db',
  }) async {
    final String path = p.join(directory, fileName);
    final Database database = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onConfigure: _configure,
        onCreate: (Database db, int version) => _createSchema(db),
        onUpgrade: _upgrade,
        onDowngrade: onDatabaseDowngradeDelete,
      ),
    );
    return AppDatabase._(database);
  }

  /// In-memory database used by unit tests.
  static Future<AppDatabase> openInMemory() async {
    final Database database = await databaseFactory.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        // Each in-memory database must be isolated; without this flag two
        // `:memory:` opens would return the very same connection.
        singleInstance: false,
        onConfigure: _configure,
        onCreate: (Database db, int version) => _createSchema(db),
      ),
    );
    return AppDatabase._(database);
  }

  static Future<void> _configure(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON');
  }

  Future<T> transaction<T>(Future<T> Function(Transaction txn) action) =>
      db.transaction<T>(action);

  Future<void> close() => db.close();

  static Future<void> _createSchema(Database db) async {
    final Batch batch = db.batch();
    batch.execute('''
      CREATE TABLE folders (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        color INTEGER NOT NULL,
        position INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL
      )
    ''');
    batch.execute('''
      CREATE TABLE notes (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL DEFAULT '',
        folder_id TEXT REFERENCES folders(id) ON DELETE SET NULL,
        color INTEGER NOT NULL,
        is_favorite INTEGER NOT NULL DEFAULT 0,
        is_pinned INTEGER NOT NULL DEFAULT 0,
        is_locked INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        preview TEXT NOT NULL DEFAULT '',
        search_text TEXT NOT NULL DEFAULT '',
        block_count INTEGER NOT NULL DEFAULT 0
      )
    ''');
    batch.execute(
      'CREATE INDEX idx_notes_list ON notes(deleted_at, is_pinned, updated_at)',
    );
    batch.execute(
      'CREATE INDEX idx_notes_folder ON notes(folder_id, deleted_at)',
    );
    batch.execute('''
      CREATE TABLE blocks (
        id TEXT PRIMARY KEY,
        note_id TEXT NOT NULL REFERENCES notes(id) ON DELETE CASCADE,
        position INTEGER NOT NULL,
        type TEXT NOT NULL,
        text TEXT NOT NULL DEFAULT '[]',
        media_id TEXT,
        meta TEXT NOT NULL DEFAULT '{}'
      )
    ''');
    batch.execute('CREATE INDEX idx_blocks_note ON blocks(note_id, position)');
    batch.execute('''
      CREATE TABLE note_media (
        id TEXT PRIMARY KEY,
        note_id TEXT NOT NULL REFERENCES notes(id) ON DELETE CASCADE,
        kind TEXT NOT NULL,
        relative_path TEXT NOT NULL,
        original_name TEXT NOT NULL DEFAULT '',
        mime_type TEXT NOT NULL DEFAULT '',
        duration_ms INTEGER NOT NULL DEFAULT 0,
        width INTEGER NOT NULL DEFAULT 0,
        height INTEGER NOT NULL DEFAULT 0,
        size_bytes INTEGER NOT NULL DEFAULT 0,
        waveform TEXT NOT NULL DEFAULT '',
        created_at INTEGER NOT NULL
      )
    ''');
    batch.execute('CREATE INDEX idx_media_note ON note_media(note_id)');
    batch.execute('''
      CREATE TABLE tags (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL UNIQUE COLLATE NOCASE,
        color INTEGER NOT NULL
      )
    ''');
    batch.execute('''
      CREATE TABLE note_tags (
        note_id TEXT NOT NULL REFERENCES notes(id) ON DELETE CASCADE,
        tag_id TEXT NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
        PRIMARY KEY (note_id, tag_id)
      )
    ''');
    batch.execute('''
      CREATE TABLE note_versions (
        id TEXT PRIMARY KEY,
        note_id TEXT NOT NULL REFERENCES notes(id) ON DELETE CASCADE,
        title TEXT NOT NULL DEFAULT '',
        payload TEXT NOT NULL,
        fingerprint TEXT NOT NULL,
        created_at INTEGER NOT NULL
      )
    ''');
    batch.execute(
      'CREATE INDEX idx_versions_note ON note_versions(note_id, created_at)',
    );
    batch.execute('''
      CREATE TABLE settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
    await batch.commit(noResult: true);
  }

  /// Future schema upgrades are applied here step by step. Each step runs in
  /// its own transaction by SQLite, so a failed upgrade keeps the old data.
  static Future<void> _upgrade(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    // v1 is the initial schema; later versions append `if (oldVersion < N)`
    // blocks here.
    if (oldVersion < 2) {
      // Recorded audio keeps its peaks so the note can draw the waveform.
      await db.execute(
        "ALTER TABLE note_media ADD COLUMN waveform TEXT NOT NULL DEFAULT ''",
      );
    }
  }
}
