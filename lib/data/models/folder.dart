import 'package:flutter/foundation.dart';

@immutable
class Folder {
  const Folder({
    required this.id,
    required this.name,
    this.color = 0xFFEDE9FF,
    this.position = 0,
    required this.createdAt,
    this.noteCount = 0,
  });

  final String id;
  final String name;
  final int color;
  final int position;
  final DateTime createdAt;

  /// Filled by list queries; not persisted on the folder row itself.
  final int noteCount;

  Folder copyWith({String? name, int? color, int? position, int? noteCount}) {
    return Folder(
      id: id,
      name: name ?? this.name,
      color: color ?? this.color,
      position: position ?? this.position,
      createdAt: createdAt,
      noteCount: noteCount ?? this.noteCount,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'color': color,
        'position': position,
        'createdAt': createdAt.millisecondsSinceEpoch,
      };

  static Folder? fromJson(Object? json) {
    if (json is! Map) return null;
    final Map<String, dynamic> map = json.map<String, dynamic>(
      (Object? key, Object? value) =>
          MapEntry<String, dynamic>(key.toString(), value),
    );
    final String id = map['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    return Folder(
      id: id,
      name: map['name']?.toString() ?? 'پوشه',
      color: (map['color'] as num?)?.toInt() ?? 0xFFEDE9FF,
      position: (map['position'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (map['createdAt'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Folder &&
      other.id == id &&
      other.name == name &&
      other.color == color &&
      other.position == position &&
      other.noteCount == noteCount;

  @override
  int get hashCode => Object.hash(id, name, color, position, noteCount);
}
