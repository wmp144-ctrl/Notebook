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

/// Playback speed limits and step: 0.5x to 3x in steps of 0.1.
const double minPlaybackSpeed = 0.5;
const double maxPlaybackSpeed = 3.0;
const double playbackSpeedStep = 0.1;

/// Clamps [value] to the allowed range and snaps it to a 0.1 step.
double snapPlaybackSpeed(double value) {
  if (value.isNaN || value.isInfinite) return 1;
  final double clamped = value.clamp(minPlaybackSpeed, maxPlaybackSpeed);
  return (clamped * 10).round() / 10;
}

/// `۱٫۵×` in Persian digits.
String formatPlaybackSpeed(double speed) {
  final String text = snapPlaybackSpeed(speed).toStringAsFixed(1);
  return '${faNumber(text.replaceAll('.', '٫'))}×';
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

/// Base writing direction of a line, read from its letters.
enum TextFlow { rtl, ltr }

/// Picks the base direction from the first letter of [text].
///
/// Persian and Arabic letters mean right-to-left, Latin letters mean
/// left-to-right. Digits, spaces and punctuation are skipped, so a line that
/// starts with a number still follows the language of its first word. This
/// keeps mixed Persian/English lines in the order the writer expects.
TextFlow textFlowFor(String text) {
  for (final int rune in text.runes) {
    if (_isPersianLetter(rune)) return TextFlow.rtl;
    if (_isLatinLetter(rune)) return TextFlow.ltr;
  }
  return TextFlow.rtl;
}

bool _isPersianLetter(int rune) =>
    (rune >= 0x0590 && rune <= 0x05FF) ||
    (rune >= 0x0600 && rune <= 0x06FF) ||
    (rune >= 0x0750 && rune <= 0x077F) ||
    (rune >= 0x08A0 && rune <= 0x08FF) ||
    (rune >= 0xFB50 && rune <= 0xFDFF) ||
    (rune >= 0xFE70 && rune <= 0xFEFF);

bool _isLatinLetter(int rune) =>
    (rune >= 0x41 && rune <= 0x5A) ||
    (rune >= 0x61 && rune <= 0x7A) ||
    (rune >= 0x00C0 && rune <= 0x024F) ||
    (rune >= 0x0370 && rune <= 0x03FF) ||
    (rune >= 0x0400 && rune <= 0x04FF);
