import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/folder.dart';
import '../data/models/note.dart';
import '../data/models/note_tag.dart';
import '../data/repositories/note_repository.dart';
import 'app_providers.dart';

/// The active list filter for the home screen.
class HomeFilterController extends StateNotifier<NoteQuery> {
  HomeFilterController(NoteSort initialSort) : super(NoteQuery(sort: initialSort));

  void setSearch(String value) => state = state.copyWith(search: value);

  void setFolder(String? folderId) => state = state.copyWith(
        folderId: folderId,
        onlyFavorites: false,
        onlyPinned: false,
        onlyTrash: false,
      );

  void setTag(String? tagId) => state = state.copyWith(
        tagId: tagId,
        onlyFavorites: false,
        onlyPinned: false,
        onlyTrash: false,
      );

  void setFavoritesOnly(bool value) => state = state.copyWith(
        onlyFavorites: value,
        onlyPinned: false,
        tagId: null,
        onlyTrash: false,
      );

  void setPinnedOnly(bool value) => state = state.copyWith(
        onlyPinned: value,
        onlyFavorites: false,
        tagId: null,
        onlyTrash: false,
      );

  void setSort(NoteSort sort) => state = state.copyWith(sort: sort);

  void setTrash(bool value) => state = state.copyWith(
        onlyTrash: value,
        onlyFavorites: false,
        onlyPinned: false,
        tagId: null,
        folderId: null,
      );

  void clearFilters() => state = NoteQuery(sort: state.sort);
}

final homeQueryProvider = StateNotifierProvider<HomeFilterController, NoteQuery>(
    (Ref ref) {
  final NoteSort sort = ref.read(settingsControllerProvider).sort;
  return HomeFilterController(sort);
});

final FutureProvider<NoteCounts> noteCountsProvider =
    FutureProvider<NoteCounts>((Ref ref) {
  return ref.watch(noteRepositoryProvider).counts();
});

final FutureProvider<List<Note>> trashNotesProvider =
    FutureProvider<List<Note>>((Ref ref) {
  return ref
      .watch(noteRepositoryProvider)
      .queryNotes(const NoteQuery(onlyTrash: true));
});

final noteTagsProvider = FutureProvider.family<List<NoteTag>, String>(
    (Ref ref, String noteId) {
  return ref.watch(noteRepositoryProvider).tagsForNote(noteId);
});

class FoldersController extends AsyncNotifier<List<Folder>> {
  @override
  Future<List<Folder>> build() => ref.watch(folderRepositoryProvider).list();

  Future<void> reload() async {
    state = AsyncData(await ref.read(folderRepositoryProvider).list());
    ref.invalidate(noteCountsProvider);
  }

  Future<Folder?> create(String name) async {
    try {
      final Folder folder = await ref.read(folderRepositoryProvider).create(name);
      await reload();
      return folder;
    } catch (error, stack) {
      state = AsyncError<List<Folder>>(error, stack);
      return null;
    }
  }

  Future<void> rename(String id, String name) async {
    await ref.read(folderRepositoryProvider).rename(id, name);
    await reload();
  }

  Future<void> setColor(String id, int color) async {
    await ref.read(folderRepositoryProvider).setColor(id, color);
    await reload();
  }

  Future<void> delete(String id) async {
    await ref.read(folderRepositoryProvider).delete(id);
    await reload();
  }
}

final foldersProvider =
    AsyncNotifierProvider<FoldersController, List<Folder>>(FoldersController.new);

class TagsController extends AsyncNotifier<List<NoteTag>> {
  @override
  Future<List<NoteTag>> build() => ref.watch(tagRepositoryProvider).list();

  Future<void> reload() async {
    state = AsyncData(await ref.read(tagRepositoryProvider).list());
  }

  Future<NoteTag?> create(String name) async {
    try {
      final NoteTag tag = await ref.read(tagRepositoryProvider).create(name);
      await reload();
      return tag;
    } catch (error, stack) {
      state = AsyncError<List<NoteTag>>(error, stack);
      return null;
    }
  }

  Future<void> rename(String id, String name) async {
    await ref.read(tagRepositoryProvider).rename(id, name);
    await reload();
  }

  Future<void> delete(String id) async {
    await ref.read(tagRepositoryProvider).delete(id);
    await reload();
    ref.invalidate(noteCountsProvider);
  }
}

final tagsProvider =
    AsyncNotifierProvider<TagsController, List<NoteTag>>(TagsController.new);
