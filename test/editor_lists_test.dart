import 'package:flutter_test/flutter_test.dart';
import 'package:notebook/core/utils/formatting.dart';
import 'package:notebook/data/models/note_block.dart';

void main() {
  group('list rows', () {
    test('Enter keeps the same list type', () {
      expect(BlockType.bulletList.continuation, BlockType.bulletList);
      expect(BlockType.numberedList.continuation, BlockType.numberedList);
    });

    test('Enter after other text starts a paragraph', () {
      expect(BlockType.paragraph.continuation, BlockType.paragraph);
      expect(BlockType.heading1.continuation, BlockType.paragraph);
      expect(BlockType.heading3.continuation, BlockType.paragraph);
      expect(BlockType.quote.continuation, BlockType.paragraph);
    });
  });

  group('mixed Persian and English', () {
    test('Persian first letter means right-to-left', () {
      expect(textFlowFor('سلام Hello'), TextFlow.rtl);
      expect(textFlowFor('  سلام'), TextFlow.rtl);
    });

    test('English first letter means left-to-right', () {
      expect(textFlowFor('Hello سلام'), TextFlow.ltr);
      expect(textFlowFor('123 hello سلام'), TextFlow.ltr);
    });

    test('empty text falls back to right-to-left', () {
      expect(textFlowFor(''), TextFlow.rtl);
      expect(textFlowFor('…?!'), TextFlow.rtl);
    });
  });

  group('alignment', () {
    const NoteBlock base = NoteBlock(id: 'a', type: BlockType.paragraph);

    test('default is automatic', () {
      expect(base.align, isNull);
    });

    test('left, center and right are read from the block', () {
      expect(base.withMeta('align', 'left').align, 'left');
      expect(base.withMeta('align', 'center').align, 'center');
      expect(base.withMeta('align', 'right').align, 'right');
    });

    test('unknown values are ignored', () {
      expect(base.withMeta('align', 'justify').align, isNull);
      expect(base.withMeta('align', 3).align, isNull);
    });
  });
}
