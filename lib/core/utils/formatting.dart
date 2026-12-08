/// Formatting helpers for Persian UI text.
///
/// Deliberately dependency-free: dates are rendered from the local time in the
/// user's locale-independent numeric form with Persian digits, which is both
/// unambiguous and stable on Android and Windows.
library;

const String _faDigits = '۰۱۲۳۴۵۶۷۸۹';

String faNumber(Object value) {
  final String input = value.toString();
  final StringBuffer buffer = StringBuffer();
  for (final int code in input.codeUnits) {
    if (code >= 0x30 && code <= 0x39) {
      buffer.write(_faDigits[code - 0x30]);
    } else {
      buffer.writeCharCode(code);
    }
  }
  return buffer.toString();
}

String twoDigits(int value) => value.toString().padLeft(2, '0');

String formatDate(DateTime date) {
  final DateTime local = date.toLocal();
  return faNumber('${local.year}/${twoDigits(local.month)}/${twoDigits(local.day)}');
}

String formatTime(DateTime date) {
  final DateTime local = date.toLocal();
  return faNumber('${twoDigits(local.hour)}:${twoDigits(local.minute)}');
}

String formatDateTime(DateTime date) => '${formatDate(date)} • ${formatTime(date)}';

/// Human friendly "last edited" label, e.g. «۵ دقیقه پیش».
String formatRelative(DateTime date, {DateTime? now}) {
  final DateTime reference = now ?? DateTime.now();
  final Duration diff = reference.difference(date);
  if (diff.inSeconds < 45) return 'همین حالا';
  if (diff.inMinutes < 60) return '${faNumber(diff.inMinutes)} دقیقه پیش';
  if (diff.inHours < 24) return '${faNumber(diff.inHours)} ساعت پیش';

  final DateTime today = DateTime(reference.year, reference.month, reference.day);
  final DateTime day = DateTime(date.year, date.month, date.day);
  final int days = today.difference(day).inDays;
  if (days == 0) return 'امروز';
  if (days == 1) return 'دیروز';
  if (days < 7) return '${faNumber(days)} روز پیش';
  if (days < 30 && days >= 7) return '${faNumber(days ~/ 7)} هفته پیش';
  return formatDate(date);
}

/// `mm:ss` (or `h:mm:ss` for long media) in Persian digits.
String formatDuration(Duration duration, {bool padHours = false}) {
  final Duration safe = duration.isNegative ? Duration.zero : duration;
  final int hours = safe.inHours;
  final int minutes = safe.inMinutes.remainder(60);
  final int seconds = safe.inSeconds.remainder(60);
  if (hours > 0) {
    return faNumber('$hours:${twoDigits(minutes)}:${twoDigits(seconds)}');
  }
  return faNumber('${padHours ? twoDigits(minutes) : minutes}:${twoDigits(seconds)}');
}

String formatFileSize(int bytes) {
  if (bytes <= 0) return '۰';
  const List<String> units = <String>['بایت', 'کیلوبایت', 'مگابایت', 'گیگابایت'];
  double size = bytes.toDouble();
  int unit = 0;
  while (size >= 1024 && unit < units.length - 1) {
    size /= 1024;
    unit++;
  }
  final String value = unit == 0 ? size.toStringAsFixed(0) : size.toStringAsFixed(1);
  return '${faNumber(value)} ${units[unit]}';
}

String truncate(String text, int maxLength) {
  if (text.length <= maxLength) return text;
  return '${text.substring(0, maxLength)}…';
}
