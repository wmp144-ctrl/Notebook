import 'package:uuid/uuid.dart';

const Uuid _uuid = Uuid();

/// Generates a new, globally unique identifier for notes, blocks and media.
String newId() => _uuid.v4();

/// Shorter, still unique id used for file names.
String newShortId() => _uuid.v4().replaceAll('-', '').substring(0, 16);

/// Validates ids coming from imported files before they touch the database.
bool isValidId(String value) {
  if (value.isEmpty || value.length > 64) return false;
  return RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(value);
}
