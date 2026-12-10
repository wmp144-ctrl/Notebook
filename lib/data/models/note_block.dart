import 'package:flutter/foundation.dart';

import 'rich_text.dart';

/// The block kinds supported by the editor.
///
/// Stored by name (not by index) so new kinds can be added later without
/// breaking existing notes or archives.
enum BlockType {
  paragraph,
  heading1,
  heading2,
  heading3,
  bulletList,
  numberedList,
  quote,
  divider,
  image,
  video,
  audio;

  bool get isMedia =>
      this == BlockType.image || this == BlockType.video || this == BlockType.audio;

  bool get isTextual =>
      this == BlockType.paragraph ||
      this == BlockType.heading1 ||
      this == BlockType.heading2 ||
      this == BlockType.heading3 ||
      this == BlockType.bulletList ||
      this == BlockType.numberedList ||
      this == BlockType.quote;

  bool get isHeading =>
      this == BlockType.heading1 ||
      this == BlockType.heading2 ||
      this == BlockType.heading3;

  bool get isList =>
      this == BlockType.bulletList || this == BlockType.numberedList;

  /// Type of the block that Enter adds after a block of this type: list rows
  /// stay in their list, every other text block continues as a paragraph.
  BlockType get continuation => isList ? this : BlockType.paragraph;

  String get label {
    switch (this) {
      case BlockType.paragraph:
        return 'متن';
      case BlockType.heading1:
        return 'عنوان ۱';
      case BlockType.heading2:
        return 'عنوان ۲';
      case BlockType.heading3:
        return 'عنوان ۳';
      case BlockType.bulletList:
        return 'لیست نشانه‌دار';
      case BlockType.numberedList:
        return 'لیست شماره‌ای';
      case BlockType.quote:
        return 'نقل‌قول';
      case BlockType.divider:
        return 'جداکننده';
      case BlockType.image:
        return 'تصویر';
      case BlockType.video:
        return 'ویدئو';
      case BlockType.audio:
        return 'صدا';
    }
  }

  static BlockType parse(Object? value) {
    if (value is BlockType) return value;
    final String raw = value?.toString() ?? '';
    for (final BlockType type in BlockType.values) {
      if (type.name == raw) return type;
    }
    return BlockType.paragraph;
  }
}

const Object _unsetBlockField = Object();

/// One immutable block of a note.
///
/// Text blocks carry rich text; media blocks carry a [mediaId] that points at a
/// row in the `note_media` table (and therefore at a real file on disk).
@immutable
class NoteBlock {
  const NoteBlock({
    required this.id,
    required this.type,
    this.text = RichText.empty,
    this.mediaId,
    this.meta = const <String, Object?>{},
  });

  final String id;
  final BlockType type;
  final RichText text;
  final String? mediaId;

  /// Extra, schema-tolerant options (image width factor, caption, alignment…).
  final Map<String, Object?> meta;

  bool get isTextual => type.isTextual;

  bool get isMedia => type.isMedia;

  bool get isEmptyText => text.isEmpty;

  double get mediaWidthFactor {
    final Object? value = meta['width'];
    if (value is num) return value.toDouble().clamp(0.3, 1.0);
    return 1.0;
  }

  String? get caption {
    final Object? value = meta['caption'];
    return value is String && value.isNotEmpty ? value : null;
  }

  String? get altText {
    final Object? value = meta['alt'];
    return value is String && value.isNotEmpty ? value : null;
  }

  /// Text alignment of a text block: `left`, `center`, `right`, or null for
  /// automatic (the start side of the text's own language).
  String? get align {
    final Object? value = meta['align'];
    return value == 'left' || value == 'center' || value == 'right'
        ? value as String
        : null;
  }

  NoteBlock copyWith({
    String? id,
    BlockType? type,
    RichText? text,
    Object? mediaId = _unsetBlockField,
    Map<String, Object?>? meta,
  }) {
    return NoteBlock(
      id: id ?? this.id,
      type: type ?? this.type,
      text: text ?? this.text,
      mediaId:
          identical(mediaId, _unsetBlockField) ? this.mediaId : mediaId as String?,
      meta: meta ?? this.meta,
    );
  }

  NoteBlock withMeta(String key, Object? value) {
    final Map<String, Object?> next = Map<String, Object?>.of(meta);
    if (value == null) {
      next.remove(key);
    } else {
      next[key] = value;
    }
    return copyWith(meta: Map<String, Object?>.unmodifiable(next));
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'type': type.name,
        if (text.isNotEmpty) 'text': text.toJson(),
        if (mediaId != null) 'mediaId': mediaId,
        if (meta.isNotEmpty) 'meta': meta,
      };

  static NoteBlock? fromJson(Object? json) {
    if (json is! Map) return null;
    final Map<String, dynamic> map = json.map<String, dynamic>(
      (Object? key, Object? value) =>
          MapEntry<String, dynamic>(key.toString(), value),
    );
    final String id = map['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    final BlockType type = BlockType.parse(map['type']);
    final Object? rawMeta = map['meta'];
    return NoteBlock(
      id: id,
      type: type,
      text: RichText.fromJson(map['text']),
      mediaId: map['mediaId']?.toString(),
      meta: rawMeta is Map
          ? Map<String, Object?>.unmodifiable(
              rawMeta.map<String, Object?>(
                (Object? key, Object? value) =>
                    MapEntry<String, Object?>(key.toString(), value),
              ),
            )
          : const <String, Object?>{},
    );
  }

  /// Plain text of this block, used for previews and full-text search.
  String get searchableText {
    final String body = text.plainText;
    final String? note = caption;
    return note == null ? body : '$body $note';
  }

  @override
  bool operator ==(Object other) =>
      other is NoteBlock &&
      other.id == id &&
      other.type == type &&
      other.text == text &&
      other.mediaId == mediaId &&
      mapEquals(other.meta, meta);

  @override
  int get hashCode => Object.hash(id, type, text, mediaId, meta.length);

  @override
  String toString() => 'NoteBlock(${type.name}, "$searchableText")';
}
