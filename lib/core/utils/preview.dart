import 'package:notebook/data/models/note_block.dart';

/// Collapses all whitespace into single spaces and trims.
String normalizeWhitespace(String input) =>
    input.replaceAll(RegExp(r'\s+'), ' ').trim();

/// Builds the short excerpt shown on note cards.
String buildPreview(List<NoteBlock> blocks, {int maxLength = 220}) {
  final StringBuffer buffer = StringBuffer();
  for (final NoteBlock block in blocks) {
    if (!block.isTextual) continue;
    final String text = normalizeWhitespace(block.text.plainText);
    if (text.isEmpty) continue;
    if (buffer.isNotEmpty) buffer.write(' ');
    buffer.write(text);
    if (buffer.length >= maxLength) break;
  }
  final String result = buffer.toString();
  if (result.length <= maxLength) return result;
  // Cut on a word boundary when possible so the preview never ends mid-word.
  final String cut = result.substring(0, maxLength);
  final int lastSpace = cut.lastIndexOf(' ');
  final String trimmed = lastSpace > maxLength * 0.6
      ? cut.substring(0, lastSpace)
      : cut;
  return '$trimmed…';
}

/// Full searchable text of a note (title is searched separately in SQL).
String buildSearchText(List<NoteBlock> blocks) {
  final StringBuffer buffer = StringBuffer();
  for (final NoteBlock block in blocks) {
    final String text = normalizeWhitespace(block.searchableText);
    if (text.isEmpty) continue;
    buffer
      ..write(text)
      ..write(' ');
  }
  return buffer.toString().trim();
}

/// Derives a sensible title from the first non-empty text block.
String deriveTitle(List<NoteBlock> blocks) {
  for (final NoteBlock block in blocks) {
    if (!block.isTextual) continue;
    final String text = normalizeWhitespace(block.text.plainText);
    if (text.isEmpty) continue;
    if (text.length <= 80) return text;
    return '${text.substring(0, 80)}…';
  }
  return '';
}
