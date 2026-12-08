import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Sentinel used by [TextRun.mergeStyle] for "leave this attribute alone".
const Object _unset = Object();

/// A styled run of characters inside a text block.
///
/// The editor stores rich text as a small list of runs instead of an opaque
/// HTML blob. That keeps the data portable (pure JSON), easy to validate and
/// cheap to render on both Android and Windows.
@immutable
class TextRun {
  const TextRun({
    required this.text,
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strike = false,
    this.color,
    this.highlight,
  });

  const TextRun.plain(this.text)
      : bold = false,
        italic = false,
        underline = false,
        strike = false,
        color = null,
        highlight = null;

  final String text;
  final bool bold;
  final bool italic;
  final bool underline;
  final bool strike;

  /// Foreground colour as ARGB int, or null for the theme's text colour.
  final int? color;

  /// Highlight (background) colour as ARGB int, or null.
  final int? highlight;

  bool get hasStyle =>
      bold ||
      italic ||
      underline ||
      strike ||
      color != null ||
      highlight != null;

  TextRun withText(String value) => TextRun(
        text: value,
        bold: bold,
        italic: italic,
        underline: underline,
        strike: strike,
        color: color,
        highlight: highlight,
      );

  TextRun mergeStyle({
    bool? bold,
    bool? italic,
    bool? underline,
    bool? strike,
    Object? color = _unset,
    Object? highlight = _unset,
  }) {
    return TextRun(
      text: text,
      bold: bold ?? this.bold,
      italic: italic ?? this.italic,
      underline: underline ?? this.underline,
      strike: strike ?? this.strike,
      color: identical(color, _unset) ? this.color : color as int?,
      highlight:
          identical(highlight, _unset) ? this.highlight : highlight as int?,
    );
  }

  /// Two runs can be merged when they paint identically.
  bool sameStyle(TextRun other) =>
      bold == other.bold &&
      italic == other.italic &&
      underline == other.underline &&
      strike == other.strike &&
      color == other.color &&
      highlight == other.highlight;

  TextStyle applyTo(TextStyle base) {
    final List<TextDecoration> decorations = <TextDecoration>[
      if (underline) TextDecoration.underline,
      if (strike) TextDecoration.lineThrough,
    ];
    return base.copyWith(
      fontWeight: bold ? FontWeight.w700 : null,
      fontStyle: italic ? FontStyle.italic : null,
      decoration: decorations.isEmpty
          ? TextDecoration.none
          : TextDecoration.combine(decorations),
      decorationColor: base.color,
      color: color == null ? null : Color(color!),
      backgroundColor: highlight == null
          ? null
          : Color(highlight!).withOpacity(0.42),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        't': text,
        if (bold) 'b': 1,
        if (italic) 'i': 1,
        if (underline) 'u': 1,
        if (strike) 's': 1,
        if (color != null) 'c': color,
        if (highlight != null) 'h': highlight,
      };

  factory TextRun.fromJson(Map<String, dynamic> json) => TextRun(
        text: (json['t'] as String?) ?? '',
        bold: _flag(json['b']),
        italic: _flag(json['i']),
        underline: _flag(json['u']),
        strike: _flag(json['s']),
        color: (json['c'] as num?)?.toInt(),
        highlight: (json['h'] as num?)?.toInt(),
      );

  static bool _flag(Object? value) =>
      value == true || value == 1 || value == '1';

  @override
  bool operator ==(Object other) =>
      other is TextRun &&
      other.text == text &&
      sameStyle(other);

  @override
  int get hashCode => Object.hash(
        text,
        bold,
        italic,
        underline,
        strike,
        color,
        highlight,
      );

  @override
  String toString() => 'TextRun("$text")';
}

/// Immutable rich text: an ordered list of [TextRun]s.
@immutable
class RichText {
  const RichText(this.runs);

  static const RichText empty = RichText(<TextRun>[]);

  /// Sentinel used by callers to mean "do not change this attribute".
  static const Object unchanged = _unset;

  factory RichText.plain(String text) =>
      text.isEmpty ? empty : RichText(<TextRun>[TextRun.plain(text)]);

  final List<TextRun> runs;

  String get plainText {
    if (runs.isEmpty) return '';
    if (runs.length == 1) return runs.first.text;
    final StringBuffer buffer = StringBuffer();
    for (final TextRun run in runs) {
      buffer.write(run.text);
    }
    return buffer.toString();
  }

  int get length => plainText.length;

  bool get isEmpty => plainText.isEmpty;

  bool get isNotEmpty => !isEmpty;

  /// Merges neighbouring runs that share a style and drops empty runs.
  RichText normalized() {
    if (runs.isEmpty) return empty;
    final List<TextRun> merged = <TextRun>[];
    for (final TextRun run in runs) {
      if (run.text.isEmpty) continue;
      if (merged.isNotEmpty && merged.last.sameStyle(run)) {
        merged[merged.length - 1] =
            merged.last.withText(merged.last.text + run.text);
      } else {
        merged.add(run);
      }
    }
    if (merged.isEmpty) return empty;
    return RichText(List<TextRun>.unmodifiable(merged));
  }

  /// Style that applies at [index] (the character starting at that offset).
  TextRun? styleAt(int index) {
    if (runs.isEmpty) return null;
    int offset = 0;
    for (final TextRun run in runs) {
      offset += run.text.length;
      if (index < offset) return run;
    }
    return runs.last;
  }

  /// True when every character in `[start, end)` already has [test].
  bool allMatching(int start, int end, bool Function(TextRun run) test) {
    if (end <= start) {
      final TextRun? run = styleAt(start);
      return run != null && test(run);
    }
    int offset = 0;
    bool seen = false;
    for (final TextRun run in runs) {
      final int runStart = offset;
      final int runEnd = offset + run.text.length;
      offset = runEnd;
      if (runEnd <= start || runStart >= end) continue;
      seen = true;
      if (!test(run)) return false;
    }
    return seen;
  }

  List<TextRun> _slice(int start, int end) {
    if (end <= start || runs.isEmpty) return const <TextRun>[];
    final List<TextRun> result = <TextRun>[];
    int offset = 0;
    for (final TextRun run in runs) {
      final int runEnd = offset + run.text.length;
      if (runEnd > start && offset < end) {
        final int from = math.max(0, start - offset);
        final int to = math.min(run.text.length, end - offset);
        if (to > from) result.add(run.withText(run.text.substring(from, to)));
      }
      offset = runEnd;
      if (offset >= end) break;
    }
    return result;
  }

  /// Applies inline styling to `[start, end)`.
  ///
  /// Pass null for [color] / [highlight] to clear them; omit the argument to
  /// keep the existing value.
  RichText applyStyle({
    required int start,
    required int end,
    bool? bold,
    bool? italic,
    bool? underline,
    bool? strike,
    Object? color = _unset,
    Object? highlight = _unset,
  }) {
    final int total = length;
    final int from = start.clamp(0, total);
    final int to = end.clamp(0, total);
    if (to <= from) return this;
    final List<TextRun> result = <TextRun>[
      ..._slice(0, from),
      for (final TextRun run in _slice(from, to))
        run.mergeStyle(
          bold: bold,
          italic: italic,
          underline: underline,
          strike: strike,
          color: color,
          highlight: highlight,
        ),
      ..._slice(to, total),
    ];
    return RichText(result).normalized();
  }

  RichText replaceRange(int start, int end, String replacement) {
    final int total = length;
    final int from = start.clamp(0, total);
    final int to = end.clamp(0, total);
    final List<TextRun> inserted = replacement.isEmpty
        ? const <TextRun>[]
        : <TextRun>[
            (styleAt(from) ?? const TextRun.plain('')).withText(replacement),
          ];
    return RichText(<TextRun>[
      ..._slice(0, from),
      ...inserted,
      ..._slice(to, total),
    ]).normalized();
  }

  /// A styled excerpt, used when a block is split at a newline.
  RichText subText(int start, int end) {
    final int total = length;
    return RichText(_slice(
      start.clamp(0, total),
      end.clamp(0, total),
    )).normalized();
  }

  /// Reconciles the runs with new plain text coming from a text field.
  ///
  /// Only the edited span is touched, so formatting applied elsewhere is kept
  /// while the user types, pastes or deletes.
  RichText syncTo(String target) {
    final String old = plainText;
    if (old == target) return this;
    final int maxPrefix = math.min(old.length, target.length);
    int prefix = 0;
    while (prefix < maxPrefix &&
        old.codeUnitAt(prefix) == target.codeUnitAt(prefix)) {
      prefix++;
    }
    int suffix = 0;
    while (suffix < maxPrefix - prefix &&
        old.codeUnitAt(old.length - 1 - suffix) ==
            target.codeUnitAt(target.length - 1 - suffix)) {
      suffix++;
    }
    final String insertedText = target.substring(prefix, target.length - suffix);
    final TextRun style =
        styleAt(prefix > 0 ? prefix - 1 : 0) ?? const TextRun.plain('');
    return RichText(<TextRun>[
      ..._slice(0, prefix),
      if (insertedText.isNotEmpty) style.withText(insertedText),
      ..._slice(old.length - suffix, old.length),
    ]).normalized();
  }

  TextSpan toTextSpan(TextStyle base) {
    if (runs.isEmpty) return TextSpan(text: '', style: base);
    return TextSpan(
      children: <InlineSpan>[
        for (final TextRun run in runs)
          TextSpan(text: run.text, style: run.applyTo(base)),
      ],
    );
  }

  String toPlainWithMarkers() {
    // Used by TXT / HTML exporters: styles degrade gracefully.
    return plainText;
  }

  List<Map<String, dynamic>> toJson() =>
      <Map<String, dynamic>>[for (final TextRun run in runs) run.toJson()];

  static RichText fromJson(Object? json) {
    if (json is String) {
      // Tolerate a plain string (older exports / hand edited backups).
      return RichText.plain(json);
    }
    if (json is! List) return empty;
    final List<TextRun> parsed = <TextRun>[];
    for (final Object? item in json) {
      if (item is Map) {
        parsed.add(TextRun.fromJson(
          item.map<String, dynamic>(
            (Object? key, Object? value) => MapEntry<String, dynamic>(
              key.toString(),
              value,
            ),
          ),
        ));
      } else if (item is String) {
        parsed.add(TextRun.plain(item));
      }
    }
    return RichText(parsed).normalized();
  }

  @override
  bool operator ==(Object other) {
    if (other is! RichText) return false;
    if (other.runs.length != runs.length) return false;
    for (int i = 0; i < runs.length; i++) {
      if (runs[i] != other.runs[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(runs);

  @override
  String toString() => 'RichText(${runs.length} runs, "${plainText}")';
}
