import 'package:flutter_test/flutter_test.dart';
import 'package:notebook/data/models/note_block.dart';
import 'package:notebook/core/utils/preview.dart';
import 'package:notebook/data/models/rich_text.dart';

void main() {
  group('RichText styles', () {
    test('plain text stays a single run', () {
      final RichText text = RichText.plain('سلام دنیا');
      expect(text.plainText, 'سلام دنیا');
      expect(text.runs.length, 1);
      expect(text.isEmpty, isFalse);
    });

    test('applying bold splits the run and keeps the rest intact', () {
      final RichText text = RichText.plain('hello world');
      final RichText styled = text.applyStyle(start: 0, end: 5, bold: true);
      expect(styled.plainText, 'hello world');
      expect(styled.runs.length, 2);
      expect(styled.runs[0].text, 'hello');
      expect(styled.runs[0].bold, isTrue);
      expect(styled.runs[1].text, ' world');
      expect(styled.runs[1].bold, isFalse);
    });

    test('styles do not leak into text typed later', () {
      final RichText text =
          RichText.plain('ab').applyStyle(start: 0, end: 1, bold: true);
      final RichText typed = text.syncTo('abc');
      expect(typed.plainText, 'abc');
      expect(typed.styleAt(0)!.bold, isTrue);
      expect(typed.styleAt(2)!.bold, isFalse);
    });

    test('deleting a range removes its style only', () {
      final RichText text = RichText.plain('abcdef')
          .applyStyle(start: 0, end: 3, italic: true);
      final RichText edited = text.syncTo('adef');
      expect(edited.plainText, 'adef');
      expect(edited.styleAt(0)!.italic, isTrue);
      expect(edited.styleAt(1)!.italic, isFalse);
    });

    test('typing inside a styled span inherits that style', () {
      final RichText text = RichText.plain('ab')
          .applyStyle(start: 0, end: 1, underline: true);
      final RichText edited = text.syncTo('aXb');
      expect(edited.plainText, 'aXb');
      expect(edited.styleAt(1)!.underline, isTrue);
    });

    test('colour can be set and cleared', () {
      final RichText coloured = RichText.plain('رنگ')
          .applyStyle(start: 0, end: 3, color: 0xFF7B6BD9);
      expect(coloured.runs.single.color, 0xFF7B6BD9);
      final RichText cleared =
          coloured.applyStyle(start: 0, end: 3, color: null);
      expect(cleared.runs.single.color, isNull);
    });

    test('highlight and bold can coexist and merge runs back', () {
      final RichText text = RichText.plain('abcd')
          .applyStyle(start: 0, end: 2, bold: true)
          .applyStyle(start: 0, end: 2, highlight: 0xFFFFF09A);
      expect(text.runs.length, 2);
      expect(text.runs.first.bold, isTrue);
      expect(text.runs.first.highlight, 0xFFFFF09A);
    });

    test('replaceRange keeps the style of the replaced position', () {
      final RichText text = RichText.plain('hi')
          .applyStyle(start: 1, end: 2, bold: true);
      final RichText replaced = text.replaceRange(1, 2, ' there');
      expect(replaced.plainText, 'h there');
      expect(replaced.styleAt(1)!.bold, isTrue);
    });

    test('subText extracts a styled slice', () {
      final RichText text = RichText.plain('one two')
          .applyStyle(start: 4, end: 7, strike: true);
      final RichText tail = text.subText(3, 7);
      expect(tail.plainText, ' two');
      expect(tail.styleAt(1)!.strike, isTrue);
    });

    test('JSON round trip preserves every attribute', () {
      final RichText original = RichText.plain('abc')
          .applyStyle(
            start: 0,
            end: 1,
            bold: true,
            italic: true,
            underline: true,
            strike: true,
            color: 0xFF26253A,
            highlight: 0xFFFFF09A,
          );
      final RichText restored = RichText.fromJson(original.toJson());
      expect(restored, original);
      expect(restored.plainText, 'abc');
    });

    test('a plain string payload is tolerated when importing', () {
      final RichText restored = RichText.fromJson('متن قدیمی');
      expect(restored.plainText, 'متن قدیمی');
    });

    test('allMatching reports per-run styling', () {
      final RichText text = RichText.plain('abcd')
          .applyStyle(start: 0, end: 4, bold: true);
      expect(text.allMatching(0, 4, (TextRun run) => run.bold), isTrue);
      expect(text.allMatching(0, 4, (TextRun run) => run.italic), isFalse);
    });
  });

  group('block search and previews', () {
    test('preview joins text blocks and skips media', () {
      final List<NoteBlock> blocks = <NoteBlock>[
        NoteBlock(id: '1', type: BlockType.heading1, text: RichText.plain('عنوان')),
        NoteBlock(id: '2', type: BlockType.paragraph, text: RichText.plain('متن اول')),
        NoteBlock(id: '3', type: BlockType.image, mediaId: 'm1'),
        NoteBlock(
          id: '4',
          type: BlockType.paragraph,
          text: RichText.plain('متن دوم با جزئیات'),
          meta: const <String, Object?>{'x': 1},
        ),
      ];
      final String preview = buildPreview(blocks, maxLength: 200);
      expect(preview.contains('عنوان'), isTrue);
      expect(preview.contains('متن دوم'), isTrue);
      expect(preview.contains('image'), isFalse);
    });

    test('search text includes captions', () {
      final NoteBlock block = NoteBlock(
        id: 'b',
        type: BlockType.image,
        mediaId: 'm',
        meta: const <String, Object?>{'caption': 'عکس سفر'},
      );
      expect(buildSearchText(<NoteBlock>[block]), contains('عکس سفر'));
    });

    test('derived title takes the first non-empty text', () {
      final List<NoteBlock> blocks = <NoteBlock>[
        NoteBlock(id: '1', type: BlockType.paragraph),
        NoteBlock(id: '2', type: BlockType.paragraph, text: RichText.plain('عنوان واقعی')),
      ];
      expect(deriveTitle(blocks), 'عنوان واقعی');
    });
  });
}
