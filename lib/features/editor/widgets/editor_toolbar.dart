import 'package:flutter/material.dart' hide RichText;
import 'package:flutter/services.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/note_block.dart';
import '../../../data/models/rich_text.dart';
import '../editor_controller.dart';

const List<int> kTextColors = <int>[
  0xFF26253A,
  0xFF7B6BD9,
  0xFF4FA98B,
  0xFF5686C9,
  0xFFE08A62,
  0xFFD9645C,
];

const List<int> kHighlightColors = <int>[
  0xFFFFF09A,
  0xFFCDEFE0,
  0xFFD9E6FF,
  0xFFFFD9C4,
  0xFFF3D6F0,
  0xFFE4E1F0,
];

/// The formatting bar shown under the editor.
///
/// Buttons are disabled (not hidden) when they cannot act so the layout never
/// jumps, and every button performs a real operation on the selected text or
/// block.
class EditorToolbar extends StatelessWidget {
  const EditorToolbar({
    super.key,
    required this.controller,
    required this.activeBlockId,
    required this.selection,
    required this.onInsert,
  });

  final EditorController controller;
  final String? activeBlockId;
  final TextSelection? selection;
  final VoidCallback onInsert;

  bool get _hasTextSelection {
    final TextSelection? current = selection;
    return current != null && !current.isCollapsed && current.start >= 0;
  }

  NoteBlock? get _activeBlock =>
      activeBlockId == null ? null : controller.blockById(activeBlockId!);

  TextSelection get _safeSelection =>
      selection ?? const TextSelection.collapsed(offset: 0);

  bool _isBold() {
    final NoteBlock? block = _activeBlock;
    if (block == null || !_hasTextSelection) return false;
    return block.text.allMatching(
      _safeSelection.start,
      _safeSelection.end,
      (TextRun run) => run.bold,
    );
  }

  bool _isItalic() {
    final NoteBlock? block = _activeBlock;
    if (block == null || !_hasTextSelection) return false;
    return block.text.allMatching(
      _safeSelection.start,
      _safeSelection.end,
      (TextRun run) => run.italic,
    );
  }

  bool _isUnderline() {
    final NoteBlock? block = _activeBlock;
    if (block == null || !_hasTextSelection) return false;
    return block.text.allMatching(
      _safeSelection.start,
      _safeSelection.end,
      (TextRun run) => run.underline,
    );
  }

  bool _isStrike() {
    final NoteBlock? block = _activeBlock;
    if (block == null || !_hasTextSelection) return false;
    return block.text.allMatching(
      _safeSelection.start,
      _safeSelection.end,
      (TextRun run) => run.strike,
    );
  }

  Future<void> _pickColor(BuildContext context, {required bool highlight}) async {
    final int? color = await showColorPalette(
      context,
      title: highlight ? 'رنگ برجسته‌سازی' : 'رنگ متن',
      colors: highlight ? kHighlightColors : kTextColors,
    );
    if (color == null || activeBlockId == null) return;
    if (highlight) {
      controller.applyInlineStyle(
        activeBlockId!,
        _safeSelection,
        highlight: color,
      );
    } else {
      controller.applyInlineStyle(activeBlockId!, _safeSelection, color: color);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final NoteBlock? block = _activeBlock;
    final bool textual = activeBlockId != null && (block?.isTextual ?? false);

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(top: BorderSide(color: theme.colorScheme.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            children: <Widget>[
              _ToolbarButton(
                icon: Icons.add_rounded,
                tooltip: 'افزودن رسانه یا ساختار',
                onPressed: onInsert,
                emphasized: true,
              ),
              const _Separator(),
              _ToolbarButton(
                icon: Icons.undo_rounded,
                tooltip: 'واگرد',
                onPressed: controller.canUndo ? controller.undo : null,
              ),
              _ToolbarButton(
                icon: Icons.redo_rounded,
                tooltip: 'ازنو',
                onPressed: controller.canRedo ? controller.redo : null,
              ),
              const _Separator(),
              _ToolbarButton(
                icon: Icons.format_bold_rounded,
                tooltip: 'ضخیم (Ctrl+B)',
                active: _isBold(),
                onPressed: textual && _hasTextSelection
                    ? () => controller.toggleBold(activeBlockId!, _safeSelection)
                    : null,
              ),
              _ToolbarButton(
                icon: Icons.format_italic_rounded,
                tooltip: 'ایتالیک (Ctrl+I)',
                active: _isItalic(),
                onPressed: textual && _hasTextSelection
                    ? () => controller.toggleItalic(activeBlockId!, _safeSelection)
                    : null,
              ),
              _ToolbarButton(
                icon: Icons.format_underlined_rounded,
                tooltip: 'زیرخط (Ctrl+U)',
                active: _isUnderline(),
                onPressed: textual && _hasTextSelection
                    ? () =>
                        controller.toggleUnderline(activeBlockId!, _safeSelection)
                    : null,
              ),
              _ToolbarButton(
                icon: Icons.format_strikethrough_rounded,
                tooltip: 'خط‌خورده',
                active: _isStrike(),
                onPressed: textual && _hasTextSelection
                    ? () => controller.toggleStrike(activeBlockId!, _safeSelection)
                    : null,
              ),
              const _Separator(),
              _ToolbarButton(
                icon: Icons.title_rounded,
                tooltip: 'عنوان ۱',
                active: block?.type == BlockType.heading1,
                onPressed: textual
                    ? () => controller.toggleBlockType(
                          activeBlockId!,
                          BlockType.heading1,
                        )
                    : null,
              ),
              _ToolbarButton(
                icon: Icons.text_fields_rounded,
                tooltip: 'عنوان ۲',
                active: block?.type == BlockType.heading2,
                onPressed: textual
                    ? () => controller.toggleBlockType(
                          activeBlockId!,
                          BlockType.heading2,
                        )
                    : null,
              ),
              _ToolbarButton(
                icon: Icons.short_text_rounded,
                tooltip: 'عنوان ۳',
                active: block?.type == BlockType.heading3,
                onPressed: textual
                    ? () => controller.toggleBlockType(
                          activeBlockId!,
                          BlockType.heading3,
                        )
                    : null,
              ),
              const _Separator(),
              _ToolbarButton(
                icon: Icons.format_list_bulleted_rounded,
                tooltip: 'لیست نشانه‌دار',
                active: block?.type == BlockType.bulletList,
                onPressed: textual
                    ? () => controller.toggleBlockType(
                          activeBlockId!,
                          BlockType.bulletList,
                        )
                    : null,
              ),
              _ToolbarButton(
                icon: Icons.format_list_numbered_rounded,
                tooltip: 'لیست شماره‌ای',
                active: block?.type == BlockType.numberedList,
                onPressed: textual
                    ? () => controller.toggleBlockType(
                          activeBlockId!,
                          BlockType.numberedList,
                        )
                    : null,
              ),
              _ToolbarButton(
                icon: Icons.format_quote_rounded,
                tooltip: 'نقل‌قول',
                active: block?.type == BlockType.quote,
                onPressed: textual
                    ? () => controller.toggleBlockType(
                          activeBlockId!,
                          BlockType.quote,
                        )
                    : null,
              ),
              const _Separator(),
              _ToolbarButton(
                icon: Icons.format_align_right_rounded,
                tooltip: 'راست‌چین',
                active: block?.align == 'right',
                onPressed: textual
                    ? () => controller.setTextAlign(
                          activeBlockId!,
                          block?.align == 'right' ? null : 'right',
                        )
                    : null,
              ),
              _ToolbarButton(
                icon: Icons.format_align_center_rounded,
                tooltip: 'وسط‌چین',
                active: block?.align == 'center',
                onPressed: textual
                    ? () => controller.setTextAlign(
                          activeBlockId!,
                          block?.align == 'center' ? null : 'center',
                        )
                    : null,
              ),
              _ToolbarButton(
                icon: Icons.format_align_left_rounded,
                tooltip: 'چپ‌چین',
                active: block?.align == 'left',
                onPressed: textual
                    ? () => controller.setTextAlign(
                          activeBlockId!,
                          block?.align == 'left' ? null : 'left',
                        )
                    : null,
              ),
              const _Separator(),
              _ToolbarButton(
                icon: Icons.format_color_text_rounded,
                tooltip: 'رنگ متن',
                onPressed: textual && _hasTextSelection
                    ? () => _pickColor(context, highlight: false)
                    : null,
              ),
              _ToolbarButton(
                icon: Icons.border_color_rounded,
                tooltip: 'برجسته‌سازی',
                onPressed: textual && _hasTextSelection
                    ? () => _pickColor(context, highlight: true)
                    : null,
              ),
              _ToolbarButton(
                icon: Icons.format_clear_rounded,
                tooltip: 'حذف قالب‌بندی',
                onPressed: textual && _hasTextSelection
                    ? () =>
                        controller.clearFormatting(activeBlockId!, _safeSelection)
                    : null,
              ),
              const _Separator(),
              _ToolbarButton(
                icon: Icons.copy_rounded,
                tooltip: 'کپی',
                onPressed: textual && _hasTextSelection
                    ? () async {
                        final String? text = block?.text.subText(
                          _safeSelection.start,
                          _safeSelection.end,
                        ).plainText;
                        if (text != null) {
                          await Clipboard.setData(ClipboardData(text: text));
                        }
                      }
                    : null,
              ),
              _ToolbarButton(
                icon: Icons.cut_rounded,
                tooltip: 'برش',
                onPressed: textual && _hasTextSelection
                    ? () async {
                        final NoteBlock current = block!;
                        final String selected = current.text
                            .subText(_safeSelection.start, _safeSelection.end)
                            .plainText;
                        await Clipboard.setData(ClipboardData(text: selected));
                        final RichText updated = current.text.replaceRange(
                          _safeSelection.start,
                          _safeSelection.end,
                          '',
                        );
                        controller.updateBlockText(current.id, updated);
                      }
                    : null,
              ),
              _ToolbarButton(
                icon: Icons.content_paste_rounded,
                tooltip: 'چسباندن',
                onPressed: textual
                    ? () async {
                        final ClipboardData? data =
                            await Clipboard.getData(Clipboard.kTextPlain);
                        final String? text = data?.text;
                        if (text == null || text.isEmpty) return;
                        final NoteBlock current = block!;
                        final int start = _safeSelection.start < 0
                            ? current.text.length
                            : _safeSelection.start;
                        final int end = _safeSelection.isCollapsed
                            ? start
                            : _safeSelection.end;
                        final RichText updated = current.text.replaceRange(
                          start,
                          end,
                          text.replaceAll('\r\n', '\n'),
                        );
                        controller.updateBlockText(current.id, updated);
                      }
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToolbarButton extends StatelessWidget {
  const _ToolbarButton({
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.active = false,
    this.emphasized = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool active;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool enabled = onPressed != null;
    final Color foreground = active
        ? theme.colorScheme.primary
        : emphasized
            ? theme.colorScheme.onPrimary
            : enabled
                ? theme.colorScheme.onSurfaceVariant
                : theme.colorScheme.onSurfaceVariant.withOpacity(0.35);
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 400),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 6),
        child: Material(
          color: emphasized
              ? theme.colorScheme.primary
              : active
                  ? theme.colorScheme.primaryContainer
                  : Colors.transparent,
          borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
            onTap: onPressed,
            child: SizedBox(
              width: 38,
              height: 38,
              child: Icon(icon, size: 20, color: foreground),
            ),
          ),
        ),
      ),
    );
  }
}

class _Separator extends StatelessWidget {
  const _Separator();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
      child: VerticalDivider(
        width: 1,
        color: Theme.of(context).colorScheme.outlineVariant,
      ),
    );
  }
}

/// Shared colour palette dialog used by the toolbar and note colour picker.
Future<int?> showColorPalette(
  BuildContext context, {
  required String title,
  required List<int> colors,
  int? selected,
}) {
  return showDialog<int>(
    context: context,
    builder: (BuildContext context) {
      final ThemeData theme = Theme.of(context);
      return AlertDialog(
        title: Text(title, style: theme.textTheme.titleLarge),
        content: SizedBox(
          width: 320,
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: <Widget>[
              for (final int color in colors)
                InkWell(
                  borderRadius: BorderRadius.circular(24),
                  onTap: () => Navigator.of(context).pop(color),
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: Color(color),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected == color
                            ? theme.colorScheme.primary
                            : theme.colorScheme.outlineVariant,
                        width: selected == color ? 2.5 : 1,
                      ),
                    ),
                    child: selected == color
                        ? Icon(
                            Icons.check_rounded,
                            size: 20,
                            color: ThemeData.estimateBrightnessForColor(Color(color)) ==
                                    Brightness.dark
                                ? Colors.white
                                : Colors.black87,
                          )
                        : null,
                  ),
                ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('انصراف'),
          ),
        ],
      );
    },
  );
}
