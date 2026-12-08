import 'package:flutter/foundation.dart';

enum MediaKind {
  image,
  video,
  audio;

  String get label {
    switch (this) {
      case MediaKind.image:
        return 'تصویر';
      case MediaKind.video:
        return 'ویدئو';
      case MediaKind.audio:
        return 'صدا';
    }
  }

  static MediaKind parse(Object? value) {
    final String raw = value?.toString() ?? '';
    for (final MediaKind kind in MediaKind.values) {
      if (kind.name == raw) return kind;
    }
    return MediaKind.image;
  }
}

/// Metadata for a media file owned by the app.
///
/// [relativePath] is always relative to the app's media root, so a backup or a
/// restored database keeps working even if the absolute app folder changes.
@immutable
class NoteMedia {
  const NoteMedia({
    required this.id,
    required this.noteId,
    required this.kind,
    required this.relativePath,
    this.originalName = '',
    this.mimeType = '',
    this.durationMs = 0,
    this.width = 0,
    this.height = 0,
    this.sizeBytes = 0,
    required this.createdAt,
  });

  final String id;
  final String noteId;
  final MediaKind kind;

  /// Path relative to the media root directory, e.g. `images/ab12.jpg`.
  final String relativePath;
  final String originalName;
  final String mimeType;
  final int durationMs;
  final int width;
  final int height;
  final int sizeBytes;
  final DateTime createdAt;

  bool get isImage => kind == MediaKind.image;

  String get extension {
    final int dot = relativePath.lastIndexOf('.');
    if (dot < 0 || dot == relativePath.length - 1) return '';
    return relativePath.substring(dot + 1).toLowerCase();
  }

  NoteMedia copyWith({
    String? noteId,
    String? relativePath,
    String? originalName,
    int? durationMs,
    int? width,
    int? height,
    int? sizeBytes,
  }) {
    return NoteMedia(
      id: id,
      noteId: noteId ?? this.noteId,
      kind: kind,
      relativePath: relativePath ?? this.relativePath,
      originalName: originalName ?? this.originalName,
      mimeType: mimeType,
      durationMs: durationMs ?? this.durationMs,
      width: width ?? this.width,
      height: height ?? this.height,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'noteId': noteId,
        'kind': kind.name,
        'path': relativePath,
        if (originalName.isNotEmpty) 'originalName': originalName,
        if (mimeType.isNotEmpty) 'mime': mimeType,
        if (durationMs > 0) 'durationMs': durationMs,
        if (width > 0) 'width': width,
        if (height > 0) 'height': height,
        if (sizeBytes > 0) 'size': sizeBytes,
        'createdAt': createdAt.millisecondsSinceEpoch,
      };

  static NoteMedia? fromJson(Object? json) {
    if (json is! Map) return null;
    final Map<String, dynamic> map = json.map<String, dynamic>(
      (Object? key, Object? value) =>
          MapEntry<String, dynamic>(key.toString(), value),
    );
    final String id = map['id']?.toString() ?? '';
    final String path = map['path']?.toString() ?? '';
    if (id.isEmpty || path.isEmpty) return null;
    final int created = (map['createdAt'] as num?)?.toInt() ?? 0;
    return NoteMedia(
      id: id,
      noteId: map['noteId']?.toString() ?? '',
      kind: MediaKind.parse(map['kind']),
      relativePath: path,
      originalName: map['originalName']?.toString() ?? '',
      mimeType: map['mime']?.toString() ?? '',
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
      width: (map['width'] as num?)?.toInt() ?? 0,
      height: (map['height'] as num?)?.toInt() ?? 0,
      sizeBytes: (map['size'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        created == 0 ? DateTime.now().millisecondsSinceEpoch : created,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is NoteMedia &&
      other.id == id &&
      other.relativePath == relativePath &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(id, relativePath, kind);

  @override
  String toString() => 'NoteMedia(${kind.name}, $relativePath)';
}
