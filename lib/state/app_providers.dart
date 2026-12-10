import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/db/app_database.dart';
import '../data/media/media_store.dart';
import '../data/repositories/folder_repository.dart';
import '../data/repositories/note_repository.dart';
import '../data/repositories/settings_repository.dart';
import '../data/repositories/tag_repository.dart';
import '../data/transfer/transfer_service.dart';
import '../features/audio/audio_hub.dart';
import '../features/media/media_service.dart';
import 'settings_controller.dart';

/// Overridden during bootstrap in `main.dart` with the real instances.
final Provider<AppDatabase> appDatabaseProvider = Provider<AppDatabase>(
  (Ref ref) => throw UnimplementedError('AppDatabase was not provided'),
);

final Provider<MediaStore> mediaStoreProvider = Provider<MediaStore>(
  (Ref ref) => throw UnimplementedError('MediaStore was not provided'),
);

final Provider<Directory> exportDirectoryProvider = Provider<Directory>(
  (Ref ref) => throw UnimplementedError('Export directory was not provided'),
);

final Provider<Map<String, String>> initialSettingsProvider =
    Provider<Map<String, String>>((Ref ref) => const <String, String>{});

final Provider<NoteRepository> noteRepositoryProvider =
    Provider<NoteRepository>(
  (Ref ref) => NoteRepository(ref.watch(appDatabaseProvider)),
);

final Provider<FolderRepository> folderRepositoryProvider =
    Provider<FolderRepository>(
  (Ref ref) => FolderRepository(ref.watch(appDatabaseProvider)),
);

final Provider<TagRepository> tagRepositoryProvider = Provider<TagRepository>(
  (Ref ref) => TagRepository(ref.watch(appDatabaseProvider)),
);

final Provider<SettingsRepository> settingsRepositoryProvider =
    Provider<SettingsRepository>(
  (Ref ref) => SettingsRepository(ref.watch(appDatabaseProvider)),
);

final Provider<TransferService> transferServiceProvider =
    Provider<TransferService>(
  (Ref ref) => TransferService(
    notes: ref.watch(noteRepositoryProvider),
    folders: ref.watch(folderRepositoryProvider),
    tags: ref.watch(tagRepositoryProvider),
    mediaStore: ref.watch(mediaStoreProvider),
    exportDirectory: ref.watch(exportDirectoryProvider),
  ),
);

final Provider<MediaService> mediaServiceProvider = Provider<MediaService>(
  (Ref ref) => MediaService(
    store: ref.watch(mediaStoreProvider),
    notes: ref.watch(noteRepositoryProvider),
  ),
);

/// One audio player and one recorder for the whole app, so sound keeps going
/// when the user leaves the note.
final Provider<AudioHub> audioHubProvider = Provider<AudioHub>((Ref ref) {
  final AudioHub hub = AudioHub(
    media: ref.watch(mediaServiceProvider),
    notes: ref.watch(noteRepositoryProvider),
  );
  ref.onDispose(hub.dispose);
  return hub;
});

final StateNotifierProvider<SettingsController, AppSettings>
    settingsControllerProvider =
    StateNotifierProvider<SettingsController, AppSettings>((Ref ref) {
  return SettingsController(
    ref.watch(settingsRepositoryProvider),
    AppSettings.parse(ref.watch(initialSettingsProvider)),
  );
});
