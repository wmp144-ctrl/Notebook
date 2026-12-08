import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'app.dart';
import 'data/db/app_database.dart';
import 'data/media/media_store.dart';
import 'data/repositories/note_repository.dart';
import 'data/repositories/settings_repository.dart';
import 'state/app_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _configureDatabaseFactory();
  try {
    final Directory support = await getApplicationSupportDirectory();
    final Directory dataDirectory = Directory(p.join(support.path, 'data'));
    await dataDirectory.create(recursive: true);
    final Directory mediaRoot = Directory(p.join(support.path, 'media'));
    final Directory exportDirectory = Directory(p.join(support.path, 'exports'));
    await exportDirectory.create(recursive: true);

    final AppDatabase database = await AppDatabase.open(directory: dataDirectory.path);
    final MediaStore mediaStore = await MediaStore.open(mediaRoot);
    final Map<String, String> settings =
        await SettingsRepository(database).loadAll();

    // Remove files whose database row disappeared (for example after a crash
    // during the previous run). Fresh files are protected by the age guard.
    await mediaStore.removeOrphans(
      await NoteRepository(database).referencedMediaPaths(),
    );

    runApp(
      ProviderScope(
        overrides: <Override>[
          appDatabaseProvider.overrideWithValue(database),
          mediaStoreProvider.overrideWithValue(mediaStore),
          exportDirectoryProvider.overrideWithValue(exportDirectory),
          initialSettingsProvider.overrideWithValue(settings),
        ],
        child: const NotebookApp(),
      ),
    );
  } catch (error) {
    runApp(StartupFailureApp(message: error.toString()));
  }
}

/// Windows and Linux need the FFI SQLite implementation; Android uses the
/// platform SQLite that ships with the OS.
void _configureDatabaseFactory() {
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
}
