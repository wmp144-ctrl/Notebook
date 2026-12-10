import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_widgets.dart';
import '../../../core/utils/formatting.dart';
import '../../../data/models/note.dart';
import '../../../data/models/note_media.dart';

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

/// A single note in the home board.
///
/// Three shapes share one design: a picture card when the note has an image, a
/// multimedia card when it has audio or video, and a plain text card otherwise.
/// Heights follow the content, so nothing is cut off or left half empty.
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

  bool get _hasCover => coverPath != null && File(coverPath!).existsSync();

  @override
  Widget build(BuildContext context) {
    if (listMode) return _buildRow(context);
    return _hasCover ? _buildPictureCard(context) : _buildTextCard(context);
  }

  // ------------------------------------------------------------- surfaces

  Color _cardColor(ThemeData theme) {
    final Color base = AppPalette.noteColor(note.color, theme.brightness);
    if (!selected) return base;
    return Color.alphaBlend(
      theme.colorScheme.primary.withOpacity(
        theme.brightness == Brightness.light ? 0.06 : 0.14,
      ),
      base,
    );
  }

  Widget _menuButton(ThemeData theme) {
    return SizedBox(
      width: 30,
      height: 30,
      child: PopupMenuButton<NoteCardAction>(
        tooltip: 'گزینه‌های یادداشت',
        padding: EdgeInsets.zero,
        iconSize: 18,
        splashRadius: 16,
        color: theme.colorScheme.surface,
        onSelected: onAction,
        itemBuilder: _menuItems,
        icon: Icon(
          Icons.more_horiz_rounded,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _selectionDot(ThemeData theme) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? theme.colorScheme.primary : Colors.white,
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

  Widget _flags(ThemeData theme) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (note.isPinned)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4),
            child: Icon(
              Icons.push_pin_rounded,
              size: 14,
              color: theme.colorScheme.primary,
            ),
          ),
        if (note.isFavorite)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4),
            child: const Icon(
              Icons.star_rounded,
              size: 15,
              color: AppPalette.peachAccent,
            ),
          ),
        if (note.isLocked)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4),
            child: Icon(
              Icons.lock_outline_rounded,
              size: 13,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }

  /// Media markers: one small pill per kind, with a count when there is more
  /// than one file of that kind.
  Widget _mediaBadges(ThemeData theme) {
    final int images = note.media.where((m) => m.isImage).length;
    final int videos = note.media.where((m) => m.kind == MediaKind.video).length;
    final int audios = note.media.where((m) => m.kind == MediaKind.audio).length;
    final List<Widget> badges = <Widget>[
      if (images > 0)
        AppBadge(
          icon: Icons.image_outlined,
          label: images > 1 ? faNumber(images) : null,
          compact: true,
          color: AppPalette.blueAccent,
          background: theme.brightness == Brightness.light
              ? AppPalette.blue
              : AppPalette.darkSurfaceMuted,
        ),
      if (videos > 0)
        AppBadge(
          icon: Icons.videocam_outlined,
          label: videos > 1 ? faNumber(videos) : null,
          compact: true,
          color: AppPalette.peachAccent,
          background: theme.brightness == Brightness.light
              ? AppPalette.peach
              : AppPalette.darkSurfaceMuted,
        ),
      if (audios > 0)
        AppBadge(
          icon: Icons.graphic_eq_rounded,
          label: audios > 1 ? faNumber(audios) : null,
          compact: true,
          color: AppPalette.mintAccent,
          background: theme.brightness == Brightness.light
              ? AppPalette.mint
              : AppPalette.darkSurfaceMuted,
        ),
    ];
    if (badges.isEmpty) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (int i = 0; i < badges.length; i++)
          Padding(
            padding: EdgeInsetsDirectional.only(start: i == 0 ? 0 : 4),
            child: badges[i],
          ),
      ],
    );
  }

  ThemeData _menuTheme(ThemeData theme) => theme.copyWith(
        popupMenuTheme: theme.popupMenuTheme.copyWith(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
          ),
        ),
      );

  Widget _buildPictureCard(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return SoftSurface(
      color: _cardColor(theme),
      padding: EdgeInsets.zero,
      hoverable: true,
      selected: selected,
      clip: true,
      onTap: selectionMode ? onLongPress : onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Stack(
            children: <Widget>[
              AspectRatio(
                aspectRatio: 16 / 10,
                child: Image.file(
                  File(coverPath!),
                  fit: BoxFit.cover,
                  cacheWidth: 560,
                  errorBuilder: (BuildContext context, Object error,
                          StackTrace? stack) =>
                      Container(
                    color: theme.colorScheme.surfaceContainerHighest,
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.image_not_supported_outlined,
                      size: 22,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
              PositionedDirectional(
                start: 10,
                top: 10,
                child: selectionMode
                    ? _selectionDot(theme)
                    : _mediaBadges(theme),
              ),
              PositionedDirectional(
                end: 8,
                top: 6,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface.withOpacity(0.86),
                    shape: BoxShape.circle,
                  ),
                  child: _menuButton(theme),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        note.displayTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    _flags(theme),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  note.previewText.trim().isEmpty
                      ? 'بدون متن'
                      : note.previewText.trim(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Icon(
                      Icons.schedule_rounded,
                      size: 13,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        formatRelative(note.updatedAt),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall,
                      ),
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

  Widget _buildTextCard(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool multimedia = note.media.isNotEmpty;
    return SoftSurface(
      color: _cardColor(theme),
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
      hoverable: true,
      selected: selected,
      onTap: selectionMode ? onLongPress : onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (selectionMode) ...<Widget>[
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8, top: 1),
                  child: _selectionDot(theme),
                ),
              ],
              Expanded(
                child: Text(
                  note.displayTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              _flags(theme),
              const SizedBox(width: 2),
              _menuButton(theme),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            note.previewText.trim().isEmpty
                ? 'این یادداشت هنوز متنی ندارد.'
                : note.previewText.trim(),
            maxLines: multimedia ? 2 : 3,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Text(
                formatRelative(note.updatedAt),
                style: theme.textTheme.labelSmall,
              ),
              const Spacer(),
              _mediaBadges(theme),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRow(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return SoftSurface(
      color: _cardColor(theme),
      padding: const EdgeInsets.all(12),
      hoverable: true,
      selected: selected,
      radius: AppTheme.radiusMedium,
      onTap: selectionMode ? onLongPress : onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          if (selectionMode) ...<Widget>[
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 10),
              child: _selectionDot(theme),
            ),
          ],
          if (_hasCover) ...<Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.file(
                File(coverPath!),
                width: 60,
                height: 60,
                fit: BoxFit.cover,
                cacheWidth: 200,
                errorBuilder: (BuildContext context, Object error,
                        StackTrace? stack) =>
                    const SizedBox(width: 0),
              ),
            ),
            const SizedBox(width: 12),
          ],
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
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    _flags(theme),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  note.previewText.trim().isEmpty
                      ? 'بدون متن'
                      : note.previewText.trim(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 6),
                Row(
                  children: <Widget>[
                    Text(
                      formatRelative(note.updatedAt),
                      style: theme.textTheme.labelSmall,
                    ),
                    const Spacer(),
                    _mediaBadges(theme),
                  ],
                ),
              ],
            ),
          ),
          _menuButton(theme),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- menu

  List<PopupMenuEntry<NoteCardAction>> _menuItems(BuildContext context) {
    final ThemeData theme = _menuTheme(Theme.of(context));
    PopupMenuItem<NoteCardAction> item(
      NoteCardAction action,
      IconData icon,
      String label, {
      bool danger = false,
    }) {
      final Color color =
          danger ? theme.colorScheme.error : theme.colorScheme.onSurface;
      return PopupMenuItem<NoteCardAction>(
        value: action,
        height: 42,
        child: Row(
          children: <Widget>[
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 10),
            Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(color: color),
            ),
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
      item(
        NoteCardAction.rename,
        Icons.drive_file_rename_outline_rounded,
        'تغییر عنوان',
      ),
      item(NoteCardAction.export, Icons.ios_share_rounded, 'خروجی'),
      item(NoteCardAction.info, Icons.info_outline_rounded, 'اطلاعات'),
      const PopupMenuDivider(),
      item(
        NoteCardAction.delete,
        Icons.delete_outline_rounded,
        'سطل زباله',
        danger: true,
      ),
    ];
  }
}
