import 'package:flutter/foundation.dart';

import 'note_block.dart';
import 'rich_text.dart';

/// A stored snapshot of a note's content, used by the version history.
@immutable
class NoteVersion {
  const NoteVersion({
    required this.id,
    required this.noteId,
    required this.title,
    required this.blocks,
    required this.createdAt,
  });

  final String id;
  final String noteId;
  final String title;
  final List<NoteBlock> blocks;
  final DateTime createdAt;

  String get summary {
    for (final NoteBlock block in blocks) {
      final String text = block.text.plainText.trim();
      if (text.isNotEmpty) {
        return text.length > 80 ? '${text.substring(0, 80)}…' : text;
      }
    }
    return 'نسخه بدون متن';
  }

  /// Rough content fingerprint used to avoid storing identical snapshots.
  String get fingerprint {
    final StringBuffer buffer = StringBuffer(title);
    for (final NoteBlock block in blocks) {
      final RichText text = block.text;
      buffer
        ..write('|')
        ..write(block.type.name)
        ..write(':')
        ..write(text.plainText)
        ..write(':')
        ..write(block.mediaId ?? '');
    }
    return buffer.toString();
  }
}
