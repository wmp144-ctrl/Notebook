import 'package:flutter/material.dart' hide RichText;
import 'package:flutter/services.dart';

import '../../../core/utils/formatting.dart';
import '../../../data/models/note_block.dart';
import '../../../data/models/rich_text.dart';

/// A [TextEditingController] that paints styled runs while the user types.
class RichTextEditingController extends TextEditingController {
  RichTextEditingController({required RichText text})
      : _rich = text,
        super(text: text.plainText);

  RichText _rich;

  RichText get rich => _rich;

  /// Replaces the styled content. The plain text must stay in sync with the
  /// field's value; callers use [syncRich] for that.
  set rich(RichText value) => _rich = value;

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final TextStyle base = style ?? const TextStyle();
    if (_rich.plainText != text) {
      // Defensive: never let a stale style map hide typed characters.
      return TextSpan(text: text, style: base);
    }
    return _rich.toTextSpan(base);
  }
}

/// A single editable text block (paragraph, heading, list item or quote).
class TextBlockWidget extends StatefulWidget {
  const TextBlockWidget({
    super.key,
    required this.block,
    required this.autofocus,
    required this.numberMarker,
    required this.onChanged,
    required this.onSplit,
    required this.onEnter,
    required this.onFocus,
    required this.onSelectionChanged,
    required this.onEmptyBackspace,
    this.readOnly = false,
  });

  final NoteBlock block;
  final bool autofocus;

  /// Number shown for numbered list items; ignored for other types.
  final String? numberMarker;
  final ValueChanged<RichText> onChanged;
  final void Function(RichText head, RichText tail) onSplit;
  final VoidCallback onEnter;
  final VoidCallback onFocus;
  final ValueChanged<TextSelection> onSelectionChanged;
  final VoidCallback onEmptyBackspace;

  /// Study mode: the text can be read and selected, but not changed.
  final bool readOnly;

  @override
  State<TextBlockWidget> createState() => _TextBlockWidgetState();
}

class _TextBlockWidgetState extends State<TextBlockWidget> {
  late final RichTextEditingController _controller;
  final FocusNode _focusNode = FocusNode();
  bool _silent = false;

  /// Base direction of the block, taken from its first letter.
  TextFlow _flow = TextFlow.rtl;

  @override
  void initState() {
    super.initState();
    _controller = RichTextEditingController(text: widget.block.text);
    _flow = textFlowFor(_controller.text);
    _controller.addListener(_handleSelection);
    _focusNode.addListener(() {
      if (_focusNode.hasFocus) widget.onFocus();
    });
    if (widget.autofocus && !widget.readOnly) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusNode.requestFocus();
      });
    }
  }

  @override
  void didUpdateWidget(covariant TextBlockWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.block.text != widget.block.text &&
        widget.block.text != _controller.rich) {
      _silent = true;
      _controller.rich = widget.block.text;
      _controller.value = TextEditingValue(
        text: widget.block.text.plainText,
        selection: TextSelection.collapsed(
          offset: _controller.selection.baseOffset
              .clamp(0, widget.block.text.plainText.length),
        ),
      );
      _silent = false;
      _flow = textFlowFor(widget.block.text.plainText);
    }
    if (widget.autofocus && !oldWidget.autofocus && !widget.readOnly) {
      _focusNode.requestFocus();
      // Put the caret at the end so typing continues the existing sentence.
      final int end = _controller.text.length;
      _controller.selection = TextSelection.collapsed(offset: end);
    }
  }

  void _handleSelection() {
    if (_silent) return;
    _syncFlow();
    widget.onSelectionChanged(_controller.selection);
  }

  /// Follows the language of the typed text without rebuilding on every key.
  void _syncFlow() {
    if (!mounted) return;
    final TextFlow next = textFlowFor(_controller.text);
    if (next == _flow) return;
    setState(() => _flow = next);
  }

  void _handleChanged(String value) {
    if (_silent) return;
    final RichText full = _controller.rich.syncTo(value);
    _controller.rich = full;
    widget.onChanged(full);
    if (!value.contains('\n')) return;
    // A newline means "start a new block": split at the caret position when it
    // is adjacent to the break, otherwise at the first break.
    final int caret = _controller.selection.baseOffset;
    int splitAt = value.indexOf('\n');
    if (caret > 0 && caret - 1 <= value.length && value[caret - 1] == '\n') {
      splitAt = caret - 1;
    }
    final String head = value.substring(0, splitAt);
    final String tail = value.substring(splitAt + 1);
    _silent = true;
    _controller.value = TextEditingValue(
      text: head,
      selection: TextSelection.collapsed(offset: head.length),
    );
    final RichText headRich = full.subText(0, splitAt);
    _controller.rich = headRich;
    widget.onChanged(headRich);
    _silent = false;
    widget.onSplit(headRich, full.subText(splitAt + 1, value.length));
    if (tail.isEmpty) _focusNode.requestFocus();
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (widget.readOnly) return KeyEventResult.ignored;
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey != LogicalKeyboardKey.enter) {
      return KeyEventResult.ignored;
    }
    if (HardwareKeyboard.instance.isShiftPressed) return KeyEventResult.ignored;
    final String text = _controller.text;
    final TextSelection selection = _controller.selection;
    final bool caretAtEnd = selection.isCollapsed && selection.baseOffset >= text.length;
    if (!text.contains('\n') && caretAtEnd) {
      widget.onEnter();
      return KeyEventResult.handled;
    }
    // Otherwise let the newline arrive so the text mode splits the block.
    return KeyEventResult.ignored;
  }

  KeyEventResult _handleBackspace(FocusNode node, KeyEvent event) {
    if (widget.readOnly) return KeyEventResult.ignored;
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.backspace) {
      return KeyEventResult.ignored;
    }
    if (_controller.text.isEmpty) {
      widget.onEmptyBackspace();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  TextStyle _styleFor(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextTheme text = theme.textTheme;
    switch (widget.block.type) {
      case BlockType.heading1:
        return text.headlineLarge!.copyWith(height: 1.4);
      case BlockType.heading2:
        return text.headlineSmall!.copyWith(height: 1.4);
      case BlockType.heading3:
        return text.titleLarge!;
      case BlockType.quote:
        // Uses the theme colour so quotes stay readable in dark mode too.
        return text.bodyLarge!.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontStyle: FontStyle.italic,
        );
      default:
        return text.bodyLarge!;
    }
  }

  String _hintFor(BlockType type) {
    switch (type) {
      case BlockType.heading1:
        return 'عنوان ۱';
      case BlockType.heading2:
        return 'عنوان ۲';
      case BlockType.heading3:
        return 'عنوان ۳';
      case BlockType.quote:
        return 'نقل‌قول…';
      case BlockType.bulletList:
      case BlockType.numberedList:
        return 'مورد جدید…';
      default:
        return 'متن خود را بنویسید…';
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextStyle style = _styleFor(context);
    final bool isList = widget.block.type.isList;
    final TextDirection direction =
        _flow == TextFlow.ltr ? TextDirection.ltr : TextDirection.rtl;
    final TextAlign align = switch (widget.block.align) {
      'left' => TextAlign.left,
      'center' => TextAlign.center,
      'right' => TextAlign.right,
      _ => TextAlign.start,
    };
    final Widget field = Focus(
      onKeyEvent: (FocusNode node, KeyEvent event) {
        final KeyEventResult enter = _handleKey(node, event);
        if (enter == KeyEventResult.handled) return enter;
        return _handleBackspace(node, event);
      },
      child: TextField(
        controller: _controller,
        focusNode: _focusNode,
        readOnly: widget.readOnly,
        showCursor: !widget.readOnly,
        style: style,
        textAlign: align,
        cursorColor: theme.colorScheme.primary,
        maxLines: null,
        keyboardType: TextInputType.multiline,
        textCapitalization: TextCapitalization.sentences,
        scrollPadding: const EdgeInsets.only(bottom: 220, top: 80),
        decoration: InputDecoration(
          isDense: true,
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: EdgeInsets.zero,
          hintText: widget.block.text.isEmpty && !widget.readOnly
              ? _hintFor(widget.block.type)
              : null,
          hintStyle: style.copyWith(
            color: theme.colorScheme.onSurfaceVariant.withOpacity(0.65),
          ),
        ),
        onChanged: _handleChanged,
      ),
    );

    Widget content;
    if (widget.block.type == BlockType.quote) {
      content = Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          border: BorderDirectional(
            start: BorderSide(color: theme.colorScheme.primary, width: 3),
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: field,
      );
    } else if (isList) {
      content = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 26,
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                widget.numberMarker ??
                    (widget.block.type == BlockType.bulletList ? '•' : '۱.'),
                style: style.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
          ),
          Expanded(child: field),
        ],
      );
    } else {
      content = field;
    }

    final EdgeInsets padding = switch (widget.block.type) {
      BlockType.heading1 => const EdgeInsets.only(top: 22, bottom: 8),
      BlockType.heading2 => const EdgeInsets.only(top: 18, bottom: 6),
      BlockType.heading3 => const EdgeInsets.only(top: 14, bottom: 4),
      BlockType.quote => const EdgeInsets.only(top: 6, bottom: 6),
      BlockType.bulletList ||
      BlockType.numberedList =>
        const EdgeInsets.only(top: 2, bottom: 2),
      _ => const EdgeInsets.only(top: 3, bottom: 3),
    };
    return Padding(
      padding: padding,
      child: Directionality(textDirection: direction, child: content),
    );
  }

  @override
  void dispose() {
    _controller.removeListener(_handleSelection);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }
}
