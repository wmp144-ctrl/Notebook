import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notebook/data/db/app_database.dart';
import 'package:notebook/data/media/media_store.dart';
import 'package:notebook/data/models/folder.dart';
import 'package:notebook/data/models/note.dart';
import 'package:notebook/data/models/note_block.dart';
import 'package:notebook/data/models/note_media.dart';
import 'package:notebook/data/models/note_tag.dart';
import 'package:notebook/data/models/rich_text.dart';
import 'package:notebook/data/repositories/folder_repository.dart';
import 'package:notebook/data/repositories/note_repository.dart';
import 'package:notebook/data/repositories/tag_repository.dart';
import 'package:notebook/data/transfer/transfer_service.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const String kTinyPngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Directory temp;
  late AppDatabase sourceDb;
  late MediaStore sourceMedia;
  late NoteRepository sourceNotes;
  late TransferService sourceTransfer;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('notebook_transfer_');
    sourceDb = await AppDatabase.openInMemory();
    sourceMedia = await MediaStore.open(Directory(p.join(temp.path, 'media-src')));
    sourceNotes = NoteRepository(sourceDb);
    sourceTransfer = TransferService(
      notes: sourceNotes,
      folders: FolderRepository(sourceDb),
      tags: TagRepository(sourceDb),
      mediaStore: sourceMedia,
      exportDirectory: Directory(p.join(temp.path, 'exports')),
    );
  });

  tearDown(() async {
    await sourceDb.close();
    if (await temp.exists()) {
      await temp.delete(recursive: true);
    }
  });

  Future<File> writePng() async {
    final File file = File(p.join(temp.path, 'shot.png'));
    await file.writeAsBytes(base64Decode(kTinyPngBase64));
    return file;
  }

  test('notezip export and import keep order, text and media', () async {
    final Note note = await sourceNotes.createNote();
    final NoteMedia media = await sourceMedia.importFile(
      noteId: note.id,
      sourcePath: (await writePng()).path,
      kind: MediaKind.image,
      originalName: 'shot.png',
    );
    await sourceNotes.insertMedia(media);

    final RichText styled = RichText.plain('متن مهم')
        .applyStyle(start: 0, end: 4, bold: true);
    final List<NoteBlock> blocks = <NoteBlock>[
      NoteBlock(id: 't1', type: BlockType.heading1, text: RichText.plain('عنوان')),
      NoteBlock(id: 't2', type: BlockType.paragraph, text: styled),
      NoteBlock(id: 't3', type: BlockType.image, mediaId: media.id),
      NoteBlock(id: 't4', type: BlockType.audio, mediaId: media.id),
      const NoteBlock(id: 't5', type: BlockType.divider),
      NoteBlock(
        id: 't6',
        type: BlockType.paragraph,
        text: RichText.plain('پایان'),
        meta: const <String, Object?>{'note': true},
      ),
    ];
    await sourceNotes.saveNote(
      note: note.copyWith(title: 'یادداشت سفر'),
      blocks: blocks,
    );

    final File archive =
        await sourceTransfer.exportNotesToArchive(<String>[note.id]);
    expect(await archive.exists(), isTrue);
    expect(archive.path.endsWith('.notezip'), isTrue);

    // Import into a completely separate installation.
    final AppDatabase targetDb = await AppDatabase.openInMemory();
    final MediaStore targetMedia =
        await MediaStore.open(Directory(p.join(temp.path, 'media-dst')));
    final NoteRepository targetNotes = NoteRepository(targetDb);
    final TransferService targetTransfer = TransferService(
      notes: targetNotes,
      folders: FolderRepository(targetDb),
      tags: TagRepository(targetDb),
      mediaStore: targetMedia,
      exportDirectory: Directory(p.join(temp.path, 'exports-dst')),
    );

    final ImportResult result =
        await targetTransfer.importArchive(archive.path);
    expect(result.imported, 1, reason: result.messages.join('\n'));
    expect(result.failed, 0);
    expect(result.mediaCount, 1);

    final List<Note> imported =
        await targetNotes.queryNotes(const NoteQuery());
    expect(imported, hasLength(1));
    expect(imported.single.title, 'یادداشت سفر');

    final List<NoteBlock> importedBlocks =
        await targetNotes.loadBlocks(imported.single.id);
    expect(importedBlocks.map((NoteBlock b) => b.id).toList(),
        <String>['t1', 't2', 't3', 't4', 't5', 't6']);
    expect(importedBlocks[1].text.runs.first.bold, isTrue);
    expect(importedBlocks[1].text.plainText, 'متن مهم');
    expect(importedBlocks[2].mediaId, isNot(media.id));

    final List<NoteMedia> importedMedia =
        await targetNotes.loadMedia(imported.single.id);
    expect(importedMedia, hasLength(1));
    expect(importedBlocks[2].mediaId, importedMedia.single.id);
    expect(
      await targetMedia.fileFor(importedMedia.single.relativePath).exists(),
      isTrue,
    );

    // Importing the same archive twice must not duplicate the note.
    final ImportResult second =
        await targetTransfer.importArchive(archive.path);
    expect(second.imported, 0);
    expect(second.skipped, 1);
    expect(await targetNotes.queryNotes(const NoteQuery()), hasLength(1));

    await targetDb.close();
  });

  test('folder and tag names survive the round trip', () async {
    final FolderRepository folders = FolderRepository(sourceDb);
    final TagRepository tags = TagRepository(sourceDb);
    final folder = await folders.create('پروژه‌ها');
    final tag = await tags.create('کاری');
    final Note note = await sourceNotes.createNote(folderId: folder.id);
    await sourceNotes.saveNote(
      note: note.copyWith(title: 'گزارش'),
      blocks: <NoteBlock>[
        NoteBlock(id: 'g1', type: BlockType.paragraph, text: RichText.plain('محتوا')),
      ],
    );
    await sourceNotes.setTagsForNote(note.id, <String>[tag.id]);

    final File archive = await sourceTransfer.exportBackup();

    final AppDatabase targetDb = await AppDatabase.openInMemory();
    final MediaStore targetMedia =
        await MediaStore.open(Directory(p.join(temp.path, 'media-dst2')));
    final FolderRepository targetFolders = FolderRepository(targetDb);
    final TagRepository targetTags = TagRepository(targetDb);
    final TransferService targetTransfer = TransferService(
      notes: NoteRepository(targetDb),
      folders: targetFolders,
      tags: targetTags,
      mediaStore: targetMedia,
      exportDirectory: Directory(p.join(temp.path, 'exports-dst2')),
    );
    final ImportResult result = await targetTransfer.importArchive(archive.path);
    expect(result.imported, 1);
    final List<Folder> importedFolders = await targetFolders.list();
    expect(importedFolders.map((Folder f) => f.name), contains('پروژه‌ها'));
    final List<NoteTag> importedTags = await targetTags.list();
    expect(importedTags.map((NoteTag t) => t.name), contains('کاری'));
    await targetDb.close();
  });

  test('text, HTML and JSON exports contain the note content', () async {
    final Note note = await sourceNotes.createNote();
    await sourceNotes.saveNote(
      note: note.copyWith(title: 'خروجی'),
      blocks: <NoteBlock>[
        NoteBlock(id: 'e1', type: BlockType.heading1, text: RichText.plain('سرتیتر')),
        NoteBlock(
          id: 'e2',
          type: BlockType.paragraph,
          text: RichText.plain('متن <خاص> & مهم'),
        ),
      ],
    );

    final File txt = await sourceTransfer.exportNoteAsText(note.id);
    expect(await txt.readAsString(), contains('سرتیتر'));
    expect(await txt.readAsString(), contains('متن <خاص> & مهم'));

    final File html = await sourceTransfer.exportNoteAsHtml(note.id);
    final String htmlContent = await html.readAsString();
    // Text blocks carry dir="auto" so mixed Persian/English keeps its order.
    expect(htmlContent, contains('<h1 dir="auto">سرتیتر</h1>'));
    expect(htmlContent, contains('&lt;خاص&gt;'));
    expect(htmlContent, contains('<p dir="auto">'));
    expect(htmlContent, contains('dir="rtl"'));

    final File jsonFile = await sourceTransfer.exportNoteAsJson(note.id);
    final Map<String, dynamic> decoded =
        jsonDecode(await jsonFile.readAsString()) as Map<String, dynamic>;
    expect(decoded['format'], 'note-json');
    expect((decoded['blocks'] as List<dynamic>), hasLength(2));
  });

  test('Word export packs the pictures and the audio into one docx', () async {
    final Note note = await sourceNotes.createNote();
    final NoteMedia picture = await sourceMedia.importFile(
      noteId: note.id,
      sourcePath: (await writePng()).path,
      kind: MediaKind.image,
      originalName: 'shot.png',
    );
    final NoteMedia sound = await sourceMedia.importFile(
      noteId: note.id,
      sourcePath: (await writePng()).path,
      kind: MediaKind.audio,
      originalName: 'voice.mp3',
    );
    await sourceNotes.insertMedia(picture);
    await sourceNotes.insertMedia(sound);

    final List<NoteBlock> blocks = <NoteBlock>[
      NoteBlock(id: 'w1', type: BlockType.heading1, text: RichText.plain('گزارش')),
      NoteBlock(
        id: 'w2',
        type: BlockType.paragraph,
        text: RichText.plain('سلام Hello')
            .applyStyle(start: 0, end: 4, bold: true),
        meta: const <String, Object?>{'align': 'center'},
      ),
      NoteBlock(id: 'w3', type: BlockType.bulletList, text: RichText.plain('نشانه')),
      NoteBlock(id: 'w4', type: BlockType.numberedList, text: RichText.plain('اول')),
      NoteBlock(id: 'w5', type: BlockType.numberedList, text: RichText.plain('دوم')),
      NoteBlock(id: 'w6', type: BlockType.image, mediaId: picture.id),
      NoteBlock(id: 'w7', type: BlockType.audio, mediaId: sound.id),
    ];
    await sourceNotes.saveNote(
      note: note.copyWith(title: 'گزارش هفتگی'),
      blocks: blocks,
    );

    final File docx = await sourceTransfer.exportNoteAsWord(note.id);
    expect(docx.path.endsWith('.docx'), isTrue);

    final List<int> bytes = await docx.readAsBytes();
    expect(bytes.take(2).toList(), <int>[0x50, 0x4B]); // ZIP header

    final Archive archive = ZipDecoder().decodeBytes(bytes);
    final Map<String, String> textParts = <String, String>{
      for (final ArchiveFile entry in archive)
        if (entry.name.endsWith('.xml') || entry.name.endsWith('.rels'))
          entry.name: utf8.decode(entry.content as List<int>),
    };
    expect(textParts.keys, contains('[Content_Types].xml'));
    expect(textParts.keys, contains('word/document.xml'));
    expect(textParts.keys, contains('word/_rels/document.xml.rels'));

    final List<String> mediaParts = <String>[
      for (final ArchiveFile entry in archive)
        if (entry.name.startsWith('word/media/')) entry.name,
    ];
    expect(mediaParts, contains('word/media/image1.png'));
    // The fixture is a PNG file stored as audio, so it keeps the .png part.
    expect(mediaParts, contains('word/media/voice.png'));

    final String document = textParts['word/document.xml']!;
    expect(document, contains('گزارش هفتگی'));
    // Bold run and plain run stay apart, so check both halves.
    expect(document, contains('>سلام</w:t>'));
    expect(document, contains('> Hello</w:t>'));
    expect(document, contains('<w:drawing>'));
    expect(document, contains('<w:jc w:val="center"/>'));
    expect(document, contains('<w:bidi/>'));
    expect(document, contains('•'));
    expect(document, contains('۲.'));

    final String rels = textParts['word/_rels/document.xml.rels']!;
    expect(rels, contains('media/image1.png'));
    expect(rels, contains('media/voice.png'));
    final String embed =
        RegExp(r'r:embed="([^"]+)"').firstMatch(document)!.group(1)!;
    expect(rels, contains('Id="$embed"'));
  });

  test('invalid archives are rejected with a clear error', () async {
    final File fake = File(p.join(temp.path, 'fake.notezip'));
    await fake.writeAsString('this is not a zip file');
    expect(
      () => sourceTransfer.importArchive(fake.path),
      throwsA(isA<TransferException>()),
    );
  });

  test('a note missing its media file still imports with a warning', () async {
    final Note note = await sourceNotes.createNote();
    await sourceNotes.saveNote(
      note: note.copyWith(title: 'بدون رسانه'),
      blocks: <NoteBlock>[
        NoteBlock(id: 'w1', type: BlockType.image, mediaId: 'missing-media'),
        NoteBlock(
          id: 'w2',
          type: BlockType.paragraph,
          text: RichText.plain('متن سالم'),
        ),
      ],
    );
    final File archive = await sourceTransfer.exportNotesToArchive(<String>[note.id]);
    final AppDatabase targetDb = await AppDatabase.openInMemory();
    final TransferService targetTransfer = TransferService(
      notes: NoteRepository(targetDb),
      folders: FolderRepository(targetDb),
      tags: TagRepository(targetDb),
      mediaStore: await MediaStore.open(Directory(p.join(temp.path, 'media-dst3'))),
      exportDirectory: Directory(p.join(temp.path, 'exports-dst3')),
    );
    final ImportResult result = await targetTransfer.importArchive(archive.path);
    expect(result.imported, 1);
    expect(result.failed, 0);
    await targetDb.close();
  });
}
