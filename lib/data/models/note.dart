import 'package:flutter/foundation.dart';

import 'note_media.dart';

/// How the home screen orders notes.
enum NoteSort {
  updatedDesc,
  updatedAsc,
  createdDesc,
  titleAsc,
  titleDesc;

  String get label {
    switch (this) {
      case NoteSort.updatedDesc:
        return 'آخرین ویرایش';
      case NoteSort.updatedAsc:
        return 'قدیمی‌ترین ویرایش';
      case NoteSort.createdDesc:
        return 'تاریخ ایجاد';
      case NoteSort.titleAsc:
        return 'عنوان (الف–ی)';
      case NoteSort.titleDesc:
        return 'عنوان (ی–الف)';
    }
  }

  String get sqlOrder {
    switch (this) {
      case NoteSort.updatedDesc:
        return 'n.updated_at DESC';
      case NoteSort.updatedAsc:
        return 'n.updated_at ASC';
      case NoteSort.createdDesc:
        return 'n.created_at DESC';
      case NoteSort.titleAsc:
        return 'n.title COLLATE NOCASE ASC';
      case NoteSort.titleDesc:
        return 'n.title COLLATE NOCASE DESC';
    }
  }
}

/// A query for the note list. Kept immutable so it can be compared and used as
/// a Riverpod dependency.
@immutable
class NoteQuery {
  const NoteQuery({
    this.folderId,
    this.tagId,
    this.onlyFavorites = false,
    this.onlyPinned = false,
    this.onlyTrash = false,
    this.search = '',
    this.sort = NoteSort.updatedDesc,
  });

  final String? folderId;
  final String? tagId;
  final bool onlyFavorites;
  final bool onlyPinned;
  final bool onlyTrash;
  final String search;
  final NoteSort sort;

  bool get isFiltering =>
      search.trim().isNotEmpty ||
      onlyFavorites ||
      onlyPinned ||
      folderId != null ||
      tagId != null;

  NoteQuery copyWith({
    Object? folderId = _unset,
    Object? tagId = _unset,
    bool? onlyFavorites,
    bool? onlyPinned,
    bool? onlyTrash,
    String? search,
    NoteSort? sort,
  }) {
    return NoteQuery(
      folderId: identical(folderId, _unset) ? this.folderId : folderId as String?,
      tagId: identical(tagId, _unset) ? this.tagId : tagId as String?,
      onlyFavorites: onlyFavorites ?? this.onlyFavorites,
      onlyPinned: onlyPinned ?? this.onlyPinned,
      onlyTrash: onlyTrash ?? this.onlyTrash,
      search: search ?? this.search,
      sort: sort ?? this.sort,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is NoteQuery &&
      other.folderId == folderId &&
      other.tagId == tagId &&
      other.onlyFavorites == onlyFavorites &&
      other.onlyPinned == onlyPinned &&
      other.onlyTrash == onlyTrash &&
      other.search.trim() == search.trim() &&
      other.sort == sort;

  @override
  int get hashCode => Object.hash(
        folderId,
        tagId,
        onlyFavorites,
        onlyPinned,
        onlyTrash,
        search.trim(),
        sort,
      );
}

const Object _unset = Object();

/// A note as shown in lists (blocks are loaded separately when opening).
@immutable
class Note {
  const Note({
    required this.id,
    required this.title,
    this.folderId,
    this.color = 0xFFF7F5FF,
    this.isFavorite = false,
    this.isPinned = false,
    this.isLocked = false,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.previewText = '',
    this.blockCount = 0,
    this.media = const <NoteMedia>[],
  });

  final String id;
  final String title;
  final String? folderId;

  /// ARGB colour of the card.
  final int color;
  final bool isFavorite;
  final bool isPinned;
  final bool isLocked;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  /// Short plain-text excerpt used on cards and in search results.
  final String previewText;
  final int blockCount;
  final List<NoteMedia> media;

  bool get isTrashed => deletedAt != null;

  bool get isEmpty => title.trim().isEmpty && previewText.trim().isEmpty;

  String get displayTitle => title.trim().isEmpty ? 'یادداشت بی‌عنوان' : title.trim();

  Iterable<NoteMedia> get images => media.where((NoteMedia m) => m.isImage);

  bool get hasImage => media.any((NoteMedia m) => m.isImage);

  bool get hasVideo => media.any((NoteMedia m) => m.kind == MediaKind.video);

  bool get hasAudio => media.any((NoteMedia m) => m.kind == MediaKind.audio);

  NoteMedia? get coverImage {
    for (final NoteMedia item in media) {
      if (item.isImage) return item;
    }
    return null;
  }

  Note copyWith({
    String? title,
    Object? folderId = _unset,
    int? color,
    bool? isFavorite,
    bool? isPinned,
    bool? isLocked,
    DateTime? updatedAt,
    Object? deletedAt = _unset,
    String? previewText,
    int? blockCount,
    List<NoteMedia>? media,
  }) {
    return Note(
      id: id,
      title: title ?? this.title,
      folderId: identical(folderId, _unset) ? this.folderId : folderId as String?,
      color: color ?? this.color,
      isFavorite: isFavorite ?? this.isFavorite,
      isPinned: isPinned ?? this.isPinned,
      isLocked: isLocked ?? this.isLocked,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt:
          identical(deletedAt, _unset) ? this.deletedAt : deletedAt as DateTime?,
      previewText: previewText ?? this.previewText,
      blockCount: blockCount ?? this.blockCount,
      media: media ?? this.media,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title,
        if (folderId != null) 'folderId': folderId,
        'color': color,
        'favorite': isFavorite,
        'pinned': isPinned,
        'locked': isLocked,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
        if (deletedAt != null) 'deletedAt': deletedAt!.millisecondsSinceEpoch,
        'preview': previewText,
      };

  static Note? fromJson(Object? json) {
    if (json is! Map) return null;
    final Map<String, dynamic> map = json.map<String, dynamic>(
      (Object? key, Object? value) =>
          MapEntry<String, dynamic>(key.toString(), value),
    );
    final String id = map['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    final int created = (map['createdAt'] as num?)?.toInt() ?? 0;
    final int updated = (map['updatedAt'] as num?)?.toInt() ?? created;
    final int? deleted = (map['deletedAt'] as num?)?.toInt();
    return Note(
      id: id,
      title: map['title']?.toString() ?? '',
      folderId: map['folderId']?.toString(),
      color: (map['color'] as num?)?.toInt() ?? 0xFFF7F5FF,
      isFavorite: map['favorite'] == true,
      isPinned: map['pinned'] == true,
      isLocked: map['locked'] == true,
      createdAt: DateTime.fromMillisecondsSinceEpoch(created),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(updated),
      deletedAt:
          deleted == null ? null : DateTime.fromMillisecondsSinceEpoch(deleted),
      previewText: map['preview']?.toString() ?? '',
      blockCount: (map['blockCount'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Note &&
      other.id == id &&
      other.title == title &&
      other.folderId == folderId &&
      other.color == color &&
      other.isFavorite == isFavorite &&
      other.isPinned == isPinned &&
      other.isLocked == isLocked &&
      other.updatedAt == updatedAt &&
      other.deletedAt == deletedAt &&
      other.previewText == previewText;

  @override
  int get hashCode => Object.hash(
        id,
        title,
        folderId,
        color,
        isFavorite,
        isPinned,
        isLocked,
        updatedAt,
        deletedAt,
        previewText,
      );

  @override
  String toString() => 'Note($id, "$title")';
}
