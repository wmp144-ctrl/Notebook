import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:notebook/data/db/app_database.dart';
import 'package:notebook/data/media/media_store.dart';
import 'package:notebook/data/models/note.dart';
import 'package:notebook/data/models/note_block.dart';
import 'package:notebook/data/models/note_media.dart';
import 'package:notebook/data/repositories/note_repository.dart';
import 'package:notebook/features/editor/editor_controller.dart';
import 'package:notebook/features/media/media_service.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Directory temp;
  late AppDatabase database;
  late NoteRepository notes;
  late MediaStore store;
  late MediaService mediaService;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('notebook_image_edit_');
    database = await AppDatabase.openInMemory();
    notes = NoteRepository(database);
    store = await MediaStore.open(Directory(p.join(temp.path, 'media')));
    mediaService = MediaService(store: store, notes: notes);
  });

  tearDown(() async {
    await database.close();
    if (await temp.exists()) {
      await temp.delete(recursive: true);
    }
  });

  test('editing an image keeps the new file and removes the old one', () async {
    final Note note = await notes.createNote();
    final Uint8List bytes = Uint8List.fromList(
      img.encodePng(img.Image(width: 40, height: 20)),
    );
    final NoteMedia media = await store.writeBytes(
      noteId: note.id,
      bytes: bytes,
      kind: MediaKind.image,
      extension: 'png',
      originalName: 'shot.png',
    );
    await notes.insertMedia(media);

    final NoteBlock block = NoteBlock(
      id: 'image-1',
      type: BlockType.image,
      mediaId: media.id,
    );
    final EditorController controller = EditorController(
      repository: notes,
      mediaService: mediaService,
      mediaStore: store,
      note: note,
      blocks: <NoteBlock>[block],
      media: <NoteMedia>[media],
    );

    await controller.editImage(block, media, rotateQuarterTurns: 1);

    expect(controller.errorMessage, isNull);
    final NoteMedia? rotated =
        controller.mediaById(controller.blocks.single.mediaId);
    expect(rotated, isNotNull);
    expect(rotated!.id, isNot(media.id));
    expect(rotated.width, 20);
    expect(rotated.height, 40);
    expect(await store.fileFor(rotated.relativePath).exists(), isTrue);
    expect(controller.isDirty, isTrue);

    await controller.flush();

    final List<NoteBlock> saved = await notes.loadBlocks(note.id);
    expect(saved.single.mediaId, rotated.id);
    final List<NoteMedia> savedMedia = await notes.loadMedia(note.id);
    expect(
      savedMedia.map((NoteMedia item) => item.id).toList(),
      <String>[rotated.id],
    );
    expect(await store.fileFor(media.relativePath).exists(), isFalse);
  });

  test('cropping an image applies the rectangle to the stored file', () async {
    final Note note = await notes.createNote();
    final Uint8List bytes = Uint8List.fromList(
      img.encodePng(img.Image(width: 40, height: 20)),
    );
    final NoteMedia media = await store.writeBytes(
      noteId: note.id,
      bytes: bytes,
      kind: MediaKind.image,
      extension: 'png',
      originalName: 'shot.png',
    );
    await notes.insertMedia(media);
    final NoteBlock block = NoteBlock(
      id: 'image-2',
      type: BlockType.image,
      mediaId: media.id,
    );
    final EditorController controller = EditorController(
      repository: notes,
      mediaService: mediaService,
      mediaStore: store,
      note: note,
      blocks: <NoteBlock>[block],
      media: <NoteMedia>[media],
    );

    await controller.editImage(
      block,
      media,
      crop: const CropBox(left: 10, top: 5, width: 20, height: 10),
    );

    expect(controller.errorMessage, isNull);
    final NoteMedia? cropped =
        controller.mediaById(controller.blocks.single.mediaId);
    expect(cropped, isNotNull);
    expect(cropped!.width, 20);
    expect(cropped.height, 10);
  });
}
