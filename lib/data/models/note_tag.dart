import 'package:flutter/foundation.dart';

@immutable
class NoteTag {
  const NoteTag({
    required this.id,
    required this.name,
    this.color = 0xFFE8F4EE,
    this.noteCount = 0,
  });

  final String id;
  final String name;
  final int color;
  final int noteCount;

  NoteTag copyWith({String? name, int? color, int? noteCount}) => NoteTag(
        id: id,
        name: name ?? this.name,
        color: color ?? this.color,
        noteCount: noteCount ?? this.noteCount,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'color': color,
      };

  static NoteTag? fromJson(Object? json) {
    if (json is! Map) return null;
    final Map<String, dynamic> map = json.map<String, dynamic>(
      (Object? key, Object? value) =>
          MapEntry<String, dynamic>(key.toString(), value),
    );
    final String id = map['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    return NoteTag(
      id: id,
      name: map['name']?.toString() ?? '',
      color: (map['color'] as num?)?.toInt() ?? 0xFFE8F4EE,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is NoteTag &&
      other.id == id &&
      other.name == name &&
      other.color == color;

  @override
  int get hashCode => Object.hash(id, name, color);
}
