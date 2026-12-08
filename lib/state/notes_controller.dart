import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/note.dart';
import '../data/models/note_media.dart';
import '../data/repositories/note_repository.dart';
import 'app_providers.dart';
import 'library_controllers.dart';

/// The note list for the current [NoteQuery].
///
/// Mutations update the visible list immediately instead of flashing a loading
/// state, which keeps the home screen calm while the user works.
class NotesController extends AsyncNotifier<List<Note>> {
  NoteRepository get _repository => ref.read(noteRepositoryProvider);

  @override
  Future<List<Note>> build() {
    final NoteQuery query = ref.watch(homeQueryProvider);
    return ref.watch(noteRepositoryProvider).queryNotes(query);
  }

  Future<void> reload() async {
    final NoteQuery query = ref.read(homeQueryProvider);
    try {
      final List<Note> notes = await _repository.queryNotes(query);
      state = AsyncData<List<Note>>(notes);
    } catch (error, stack) {
      state = AsyncError<List<Note>>(error, stack);
    }
    ref.invalidate(noteCountsProvider);
    ref.invalidate(trashNotesProvider);
  }

  Future<Note?> createNote({String? folderId, int color = 0xFFF7F5FF}) async {
    try {
      final Note note = await _repository.createNote(
        folderId: folderId,
        color: color,
      );
      await reload();
      return note;
    } catch (error, stack) {
      state = AsyncError<List<Note>>(error, stack);
      return null;
    }
  }

  Future<void> toggleFavorite(Note note) async {
    await _repository.setFavorite(note.id, !note.isFavorite);
    await reload();
  }

  Future<void> togglePin(Note note) async {
    await _repository.setPinned(note.id, !note.isPinned);
    await reload();
  }

  Future<void> setColor(String noteId, int color) async {
    await _repository.setColor(noteId, color);
    await reload();
  }

  Future<void> rename(String noteId, String title) async {
    await _repository.rename(noteId, title);
    await reload();
  }

  Future<void> moveToFolder(List<String> noteIds, String? folderId) async {
    await _repository.moveToFolder(noteIds, folderId);
    await reload();
    ref.invalidate(foldersProvider);
  }

  Future<void> softDelete(List<String> noteIds) async {
    await _repository.softDelete(noteIds);
    await reload();
  }

  Future<void> restore(List<String> noteIds) async {
    await _repository.restoreNotes(noteIds);
    await reload();
  }

  Future<int> deleteForever(List<String> noteIds) async {
    final List<NoteMedia> media = await _repository.deleteForever(noteIds);
    await ref
        .read(mediaStoreProvider)
        .deleteAll(media.map((NoteMedia item) => item.relativePath));
    await reload();
    return media.length;
  }

  Future<int> emptyTrash() async {
    final List<NoteMedia> media = await _repository.emptyTrash();
    await ref
        .read(mediaStoreProvider)
        .deleteAll(media.map((NoteMedia item) => item.relativePath));
    await reload();
    return media.length;
  }
}

final notesProvider =
    AsyncNotifierProvider<NotesController, List<Note>>(NotesController.new);
