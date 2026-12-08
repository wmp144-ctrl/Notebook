import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatting.dart';
import '../../../data/models/note.dart';

enum NoteCardAction {
  favorite,
  pin,
  color,
  move,
  tags,
  export,
  rename,
  info,
  delete,
}

/// A single note in the home grid or list.
class NoteCard extends StatelessWidget {
  const NoteCard({
    super.key,
    required this.note,
    required this.selected,
    required this.selectionMode,
    required this.listMode,
    required this.onTap,
    required this.onLongPress,
    required this.onAction,
    this.coverPath,
  });

  final Note note;
  final bool selected;
  final bool selectionMode;
  final bool listMode;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final ValueChanged<NoteCardAction> onAction;
  final String? coverPath;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color cardColor =
        AppPalette.noteColor(note.color, theme.brightness);
    final Color borderColor = selected
        ? theme.colorScheme.primary
        : theme.colorScheme.outlineVariant.withOpacity(0.6);

    final Widget content = listMode ? _buildList(context, cardColor) : _buildGrid(context, cardColor);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
        border: Border.all(
          color: borderColor,
          width: selected ? 2 : 1,
        ),
        boxShadow: <BoxShadow>[
          if (!selected)
            BoxShadow(
              color: Colors.black.withOpacity(theme.brightness == Brightness.dark ? 0.2 : 0.04),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
          onTap: selectionMode ? onLongPress : onTap,
          onLongPress: onLongPress,
          onSecondaryTap: () => _showMenu(context),
          child: content,
        ),
      ),
    );
  }

  void _showMenu(BuildContext context) {
    final RenderBox box = context.findRenderObject()! as RenderBox;
    final Offset position = box.localToGlobal(Offset.zero);
    showMenu<NoteCardAction>(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy + 40,
        position.dx + 40,
        position.dy + 240,
      ),
      items: _menuItems(context),
    ).then((NoteCardAction? action) {
      if (action != null) onAction(action);
    });
  }

  List<PopupMenuEntry<NoteCardAction>> _menuItems(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    PopupMenuItem<NoteCardAction> item(
      NoteCardAction action,
      IconData icon,
      String label, {
      bool danger = false,
    }) {
      final Color color = danger ? theme.colorScheme.error : theme.colorScheme.onSurface;
      return PopupMenuItem<NoteCardAction>(
        value: action,
        child: Row(
          children: <Widget>[
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 10),
            Text(label, style: theme.textTheme.bodyMedium?.copyWith(color: color)),
          ],
        ),
      );
    }

    return <PopupMenuEntry<NoteCardAction>>[
      item(
        NoteCardAction.favorite,
        note.isFavorite ? Icons.star_rounded : Icons.star_border_rounded,
        note.isFavorite ? 'حذف از علاقه‌مندی' : 'افزودن به علاقه‌مندی',
      ),
      item(
        NoteCardAction.pin,
        note.isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
        note.isPinned ? 'برداشتن سنجاق' : 'سنجاق کردن',
      ),
      item(NoteCardAction.color, Icons.palette_outlined, 'رنگ کارت'),
      item(NoteCardAction.move, Icons.drive_file_move_outline, 'انتقال به پوشه'),
      item(NoteCardAction.tags, Icons.sell_outlined, 'برچسب‌ها'),
      item(NoteCardAction.rename, Icons.drive_file_rename_outline_rounded, 'تغییر عنوان'),
      item(NoteCardAction.export, Icons.ios_share_rounded, 'خروجی'),
      item(NoteCardAction.info, Icons.info_outline_rounded, 'اطلاعات'),
      const PopupMenuDivider(),
      item(NoteCardAction.delete, Icons.delete_outline_rounded, 'سطل زباله', danger: true),
    ];
  }

  Widget _badges(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<Widget> badges = <Widget>[
      if (note.hasImage)
        _Badge(icon: Icons.image_outlined, color: theme.colorScheme.onSurfaceVariant),
      if (note.hasVideo)
        _Badge(icon: Icons.videocam_outlined, color: theme.colorScheme.onSurfaceVariant),
      if (note.hasAudio)
        _Badge(icon: Icons.graphic_eq_rounded, color: theme.colorScheme.onSurfaceVariant),
      if (note.isLocked)
        _Badge(icon: Icons.lock_outline_rounded, color: theme.colorScheme.onSurfaceVariant),
    ];
    if (badges.isEmpty) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (final Widget badge in badges)
          Padding(padding: const EdgeInsets.only(left: 6), child: badge),
      ],
    );
  }

  Widget _buildGrid(BuildContext context, Color cardColor) {
    final ThemeData theme = Theme.of(context);
    final bool hasCover = coverPath != null && File(coverPath!).existsSync();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (hasCover)
          ClipRRect(
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppTheme.radiusMedium - 2),
            ),
            child: Stack(
              children: <Widget>[
                Image.file(
                  File(coverPath!),
                  height: 108,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  cacheWidth: 480,
                  errorBuilder: (BuildContext context, Object error, StackTrace? stack) =>
                      const SizedBox.shrink(),
                ),
                if (selectionMode)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: _SelectionDot(selected: selected),
                  ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (selectionMode && !hasCover)
                    Padding(
                      padding: const EdgeInsets.only(left: 8, top: 2),
                      child: _SelectionDot(selected: selected),
                    ),
                  Expanded(
                    child: Text(
                      note.displayTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  if (note.isPinned)
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Icon(
                        Icons.push_pin_rounded,
                        size: 15,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  if (note.isFavorite)
                    Padding(
                      padding: const EdgeInsets.only(left: 2),
                      child: Icon(
                        Icons.star_rounded,
                        size: 15,
                        color: AppPalette.peachAccent,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                note.previewText.isEmpty ? 'بدون متن' : note.previewText,
                maxLines: hasCover ? 2 : 4,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  height: 1.6,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      formatRelative(note.updatedAt),
                      style: theme.textTheme.labelSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  _badges(context),
                  Theme(
                    data: theme.copyWith(
                      iconTheme: theme.iconTheme.copyWith(
                        size: 18,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    child: PopupMenuButton<NoteCardAction>(
                      tooltip: 'گزینه‌ها',
                      padding: EdgeInsets.zero,
                      iconSize: 18,
                      onSelected: onAction,
                      itemBuilder: _menuItems,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildList(BuildContext context, Color cardColor) {
    final ThemeData theme = Theme.of(context);
    final bool hasCover = coverPath != null && File(coverPath!).existsSync();
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (selectionMode)
            Padding(
              padding: const EdgeInsets.only(left: 8, top: 4),
              child: _SelectionDot(selected: selected),
            ),
          if (hasCover)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.file(
                File(coverPath!),
                width: 64,
                height: 64,
                fit: BoxFit.cover,
                cacheWidth: 200,
                errorBuilder: (BuildContext context, Object error, StackTrace? stack) =>
                    const SizedBox.shrink(),
              ),
            ),
          if (hasCover) const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        note.displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    if (note.isPinned)
                      Icon(Icons.push_pin_rounded, size: 14, color: theme.colorScheme.primary),
                    if (note.isFavorite)
                      Icon(Icons.star_rounded, size: 14, color: AppPalette.peachAccent),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  note.previewText.isEmpty ? 'بدون متن' : note.previewText,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: <Widget>[
                    Text(formatRelative(note.updatedAt), style: theme.textTheme.labelSmall),
                    const Spacer(),
                    _badges(context),
                    PopupMenuButton<NoteCardAction>(
                      tooltip: 'گزینه‌ها',
                      padding: EdgeInsets.zero,
                      iconSize: 18,
                      onSelected: onAction,
                      itemBuilder: _menuItems,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Icon(icon, size: 14, color: color);
}

class _SelectionDot extends StatelessWidget {
  const _SelectionDot({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? theme.colorScheme.primary : Colors.transparent,
        border: Border.all(
          color: selected ? theme.colorScheme.primary : theme.colorScheme.outline,
          width: 1.6,
        ),
      ),
      child: selected
          ? const Icon(Icons.check_rounded, size: 14, color: Colors.white)
          : null,
    );
  }
}
