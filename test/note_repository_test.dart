import 'package:flutter_test/flutter_test.dart';
import 'package:notebook/data/db/app_database.dart';
import 'package:notebook/data/models/folder.dart';
import 'package:notebook/data/models/note.dart';
import 'package:notebook/data/models/note_block.dart';
import 'package:notebook/data/models/note_media.dart';
import 'package:notebook/data/models/note_version.dart';
import 'package:notebook/data/models/rich_text.dart';
import 'package:notebook/data/repositories/folder_repository.dart';
import 'package:notebook/data/repositories/note_repository.dart';
import 'package:notebook/data/repositories/tag_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late AppDatabase database;
  late NoteRepository repository;

  setUp(() async {
    database = await AppDatabase.openInMemory();
    repository = NoteRepository(database);
  });

  tearDown(() async {
    await database.close();
  });

  NoteBlock textBlock(String id, String value, {BlockType type = BlockType.paragraph}) =>
      NoteBlock(id: id, type: type, text: RichText.plain(value));

  test('created notes start with one editable block', () async {
    final Note note = await repository.createNote();
    final List<NoteBlock> blocks = await repository.loadBlocks(note.id);
    expect(blocks, hasLength(1));
    expect(blocks.single.type, BlockType.paragraph);
    expect(blocks.single.text.isEmpty, isTrue);
  });

  test('block order and types survive a save/load round trip', () async {
    final Note note = await repository.createNote();
    final String noteId = note.id;
    await repository.insertMedia(
      NoteMedia(
        id: 'media-1',
        noteId: noteId,
        kind: MediaKind.image,
        relativePath: 'images/a.jpg',
        createdAt: DateTime.now(),
        width: 640,
        height: 480,
        sizeBytes: 2048,
      ),
    );

    final List<NoteBlock> blocks = <NoteBlock>[
      textBlock('b1', 'مقدمه'),
      textBlock('b2', 'عنوان اصلی', type: BlockType.heading1),
      NoteBlock(id: 'b3', type: BlockType.image, mediaId: 'media-1'),
      textBlock('b4', 'متن میانی'),
      NoteBlock(
        id: 'b5',
        type: BlockType.audio,
        mediaId: 'media-1',
        meta: const <String, Object?>{'title': 'یادداشت صوتی'},
      ),
      const NoteBlock(id: 'b6', type: BlockType.divider),
      textBlock('b7', 'پایان', type: BlockType.quote),
    ];

    await repository.saveNote(
      note: note.copyWith(title: 'یادداشت آزمایشی'),
      blocks: blocks,
    );

    final List<NoteBlock> loaded = await repository.loadBlocks(noteId);
    expect(loaded.map((NoteBlock b) => b.id).toList(),
        <String>['b1', 'b2', 'b3', 'b4', 'b5', 'b6', 'b7']);
    expect(loaded.map((NoteBlock b) => b.type).toList(), <BlockType>[
      BlockType.paragraph,
      BlockType.heading1,
      BlockType.image,
      BlockType.paragraph,
      BlockType.audio,
      BlockType.divider,
      BlockType.quote,
    ]);
    expect(loaded[4].meta['title'], 'یادداشت صوتی');
    final Note reloaded = (await repository.getNote(noteId))!;
    expect(reloaded.title, 'یادداشت آزمایشی');
    expect(reloaded.blockCount, 7);
    expect(reloaded.previewText.contains('مقدمه'), isTrue);
  });

  test('rich formatting is stored and restored', () async {
    final Note note = await repository.createNote();
    final RichText styled = RichText.plain('کلمه مهم')
        .applyStyle(start: 0, end: 4, bold: true, color: 0xFF7B6BD9);
    await repository.saveNote(
      note: note,
      blocks: <NoteBlock>[
        NoteBlock(id: 'x1', type: BlockType.paragraph, text: styled),
      ],
    );
    final List<NoteBlock> loaded = await repository.loadBlocks(note.id);
    expect(loaded.single.text.runs.first.bold, isTrue);
    expect(loaded.single.text.runs.first.color, 0xFF7B6BD9);
    expect(loaded.single.text.plainText, 'کلمه مهم');
  });

  test('removing a media block cleans up its metadata row', () async {
    final Note note = await repository.createNote();
    final NoteMedia media = await repository.insertMedia(
      NoteMedia(
        id: 'media-orphan',
        noteId: note.id,
        kind: MediaKind.audio,
        relativePath: 'audio/sound.m4a',
        createdAt: DateTime.now(),
      ),
    );
    final SaveResult withMedia = await repository.saveNote(
      note: note,
      blocks: <NoteBlock>[
        textBlock('t1', 'متن'),
        NoteBlock(id: 'm1', type: BlockType.audio, mediaId: media.id),
      ],
    );
    expect(withMedia.orphanedMedia, isEmpty);

    final SaveResult withoutMedia = await repository.saveNote(
      note: note,
      blocks: <NoteBlock>[textBlock('t1', 'متن')],
    );
    expect(withoutMedia.orphanedMedia, hasLength(1));
    expect(withoutMedia.orphanedMedia.single.relativePath, 'audio/sound.m4a');
    expect(await repository.loadMedia(note.id), isEmpty);
  });

  test('search matches title and body, and trash is excluded', () async {
    final Note first = await repository.createNote();
    await repository.saveNote(
      note: first.copyWith(title: 'خرید هفتگی'),
      blocks: <NoteBlock>[textBlock('a', 'شیر و نان')],
    );
    final Note second = await repository.createNote();
    await repository.saveNote(
      note: second.copyWith(title: 'کار'),
      blocks: <NoteBlock>[textBlock('b', 'جلسه ساعت ده')],
    );

    final List<Note> byTitle =
        await repository.queryNotes(const NoteQuery(search: 'خرید'));
    expect(byTitle.map((Note n) => n.id), <String>[first.id]);

    final List<Note> byBody =
        await repository.queryNotes(const NoteQuery(search: 'جلسه'));
    expect(byBody.map((Note n) => n.id), <String>[second.id]);

    await repository.softDelete(<String>[first.id]);
    expect(
      (await repository.queryNotes(const NoteQuery())).map((Note n) => n.id),
      <String>[second.id],
    );
    expect(
      (await repository.queryNotes(const NoteQuery(onlyTrash: true))).map((Note n) => n.id),
      <String>[first.id],
    );

    await repository.restoreNotes(<String>[first.id]);
    expect(
      (await repository.queryNotes(const NoteQuery())).length,
      2,
    );
  });

  test('pinned notes come first and favourites can be filtered', () async {
    final Note a = await repository.createNote();
    await repository.saveNote(note: a, blocks: <NoteBlock>[textBlock('a1', 'اول')]);
    final Note b = await repository.createNote();
    await repository.saveNote(note: b, blocks: <NoteBlock>[textBlock('b1', 'دوم')]);
    await repository.setPinned(b.id, true);
    await repository.setFavorite(a.id, true);

    final List<Note> ordered = await repository.queryNotes(const NoteQuery());
    expect(ordered.first.id, b.id);
    final List<Note> favourites =
        await repository.queryNotes(const NoteQuery(onlyFavorites: true));
    expect(favourites.map((Note n) => n.id), <String>[a.id]);
    final NoteCounts counts = await repository.counts();
    expect(counts.notes, 2);
    expect(counts.favorites, 1);
  });

  test('versions are recorded and can be restored', () async {
    final Note note = await repository.createNote();
    await repository.saveNote(
      note: note.copyWith(title: 'نسخه یک'),
      blocks: <NoteBlock>[textBlock('v1', 'متن نسخه اول')],
    );
    await repository.saveNote(
      note: note.copyWith(title: 'نسخه دو'),
      blocks: <NoteBlock>[textBlock('v1', 'متن نسخه دوم')],
    );

    final List<NoteVersion> versions = await repository.versions(note.id);
    expect(versions.length, greaterThanOrEqualTo(2));
    final NoteVersion oldest = versions.last;
    final VersionRestore? content = await repository.versionContent(oldest.id);
    expect(content, isNotNull);
    expect(content!.blocks.single.text.plainText, isNotEmpty);
  });

  test('duplicate saves do not spam version history', () async {
    final Note note = await repository.createNote();
    final List<NoteBlock> blocks = <NoteBlock>[textBlock('s1', 'ثابت')];
    await repository.saveNote(note: note, blocks: blocks);
    await repository.saveNote(note: note, blocks: blocks);
    await repository.saveNote(note: note, blocks: blocks);
    final List<NoteVersion> versions = await repository.versions(note.id);
    expect(versions.length, 1);
  });

  test('folders and tags keep their links', () async {
    final FolderRepository folders = FolderRepository(database);
    final TagRepository tags = TagRepository(database);
    final folder = await folders.create('پروژه');
    final tag = await tags.create('مهم');
    final Note note = await repository.createNote(folderId: folder.id);
    await repository.saveNote(
      note: note.copyWith(title: 'کار پروژه'),
      blocks: <NoteBlock>[textBlock('f1', 'محتوا')],
    );
    await repository.setTagsForNote(note.id, <String>[tag.id]);

    final List<Folder> folderList = await folders.list();
    expect(folderList.single.noteCount, 1);
    expect((await repository.tagsForNote(note.id)).single.name, 'مهم');
    expect(
      (await repository.queryNotes(NoteQuery(tagId: tag.id))).single.id,
      note.id,
    );
    expect(
      (await repository.queryNotes(NoteQuery(folderId: folder.id))).single.id,
      note.id,
    );

    // Deleting a folder must not delete its notes.
    await folders.delete(folder.id);
    expect(await repository.getNote(note.id), isNotNull);
    expect((await repository.counts()).notes, 1);
  });

  test('permanent delete removes the note and reports media', () async {
    final Note note = await repository.createNote();
    await repository.insertMedia(
      NoteMedia(
        id: 'del-media',
        noteId: note.id,
        kind: MediaKind.image,
        relativePath: 'images/del.jpg',
        createdAt: DateTime.now(),
      ),
    );
    await repository.saveNote(
      note: note,
      blocks: <NoteBlock>[
        NoteBlock(id: 'd1', type: BlockType.image, mediaId: 'del-media'),
      ],
    );
    final List<NoteMedia> media = await repository.deleteForever(<String>[note.id]);
    expect(media.map((NoteMedia m) => m.relativePath), <String>['images/del.jpg']);
    expect(await repository.getNote(note.id), isNull);
  });

  test('purgeTrash only removes notes older than the retention window', () async {
    final Note old = await repository.createNote();
    await repository.saveNote(note: old, blocks: <NoteBlock>[textBlock('p1', 'قدیمی')]);
    final Note recent = await repository.createNote();
    await repository.saveNote(
      note: recent,
      blocks: <NoteBlock>[textBlock('p2', 'تازه')],
    );
    await repository.softDelete(<String>[old.id, recent.id]);
    // Move the first note's deletion date far into the past.
    await database.db.update(
      'notes',
      <String, Object?>{
        'deleted_at': DateTime.now()
            .subtract(const Duration(days: 40))
            .millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: <Object?>[old.id],
    );
    final List<NoteMedia> removed =
        await repository.purgeTrash(olderThan: const Duration(days: 30));
    expect(removed, isEmpty);
    expect(await repository.getNote(old.id), isNull);
    expect(await repository.getNote(recent.id), isNotNull);
  });

  test('a recording keeps its peaks and lands at the end of the note', () async {
    final Note note = await repository.createNote();
    final NoteMedia media = NoteMedia(
      id: 'rec-1',
      noteId: note.id,
      kind: MediaKind.audio,
      relativePath: 'audio/rec-1.m4a',
      durationMs: 1500,
      waveform: const <double>[0, 0.5, 1],
      createdAt: DateTime.now(),
    );
    final bool added = await repository.appendMediaBlock(
      noteId: note.id,
      media: media,
    );
    expect(added, isTrue);

    final List<NoteBlock> blocks = await repository.loadBlocks(note.id);
    expect(blocks.last.type, BlockType.audio);
    expect(blocks.last.mediaId, 'rec-1');

    final List<NoteMedia> stored = await repository.loadMedia(note.id);
    final NoteMedia loaded =
        stored.firstWhere((NoteMedia item) => item.id == 'rec-1');
    expect(loaded.durationMs, 1500);
    expect(loaded.waveform, hasLength(3));
    expect(loaded.waveform[0], 0);
    expect(loaded.waveform[1], closeTo(0.5, 0.01));
    expect(loaded.waveform[2], closeTo(1, 0.01));
    expect(loaded.waveformEncoded, NoteMedia.encodeWaveform(media.waveform));
  });
}
