import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_widgets.dart';
import '../../../core/utils/formatting.dart';
import '../../../data/models/folder.dart';
import '../../../data/models/note.dart';
import '../../../data/models/note_tag.dart';
import '../../../data/repositories/note_repository.dart';
import '../../../state/library_controllers.dart';
import '../../editor/widgets/editor_toolbar.dart' show showColorPalette;

/// Folders, tags and quick filters.
///
/// Shown permanently on wide windows and inside a drawer on phones.
class HomeSidebar extends ConsumerWidget {
  const HomeSidebar({
    super.key,
    required this.query,
    required this.onSelectAll,
    required this.onSelectFavorites,
    required this.onSelectPinned,
    required this.onSelectFolder,
    required this.onSelectTag,
    required this.onCreateNote,
    required this.onOpenTrash,
    required this.onOpenSettings,
  });

  final NoteQuery query;
  final VoidCallback onSelectAll;
  final VoidCallback onSelectFavorites;
  final VoidCallback onSelectPinned;
  final ValueChanged<String?> onSelectFolder;
  final ValueChanged<String?> onSelectTag;
  final VoidCallback onCreateNote;
  final VoidCallback onOpenTrash;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<List<Folder>> folders = ref.watch(foldersProvider);
    final AsyncValue<List<NoteTag>> tags = ref.watch(tagsProvider);
    final AsyncValue<NoteCounts> counts = ref.watch(noteCountsProvider);
    final int noteCount = counts.maybeWhen(
      data: (NoteCounts value) => value.notes,
      orElse: () => 0,
    );
    final int favoriteCount = counts.maybeWhen(
      data: (NoteCounts value) => value.favorites,
      orElse: () => 0,
    );
    final int trashCount = counts.maybeWhen(
      data: (NoteCounts value) => value.trash,
      orElse: () => 0,
    );

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: BorderDirectional(
          end: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(18, 22, 18, 16),
            child: Row(
              children: <Widget>[
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.auto_stories_rounded,
                    size: 20,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text('Notebook', style: theme.textTheme.titleLarge),
                      Text(
                        'یادداشت آفلاین شما',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
            child: FilledButton.icon(
              onPressed: onCreateNote,
              icon: const Icon(Icons.add_rounded, size: 19),
              label: const Text('یادداشت جدید'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(44),
                alignment: AlignmentDirectional.centerStart,
                padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 14, 10),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
              children: <Widget>[
                _SidebarTile(
                  icon: Icons.grid_view_rounded,
                  label: 'همه یادداشت‌ها',
                  count: noteCount,
                  selected: !query.onlyFavorites &&
                      !query.onlyPinned &&
                      query.folderId == null &&
                      query.tagId == null &&
                      !query.onlyTrash,
                  onTap: onSelectAll,
                ),
                _SidebarTile(
                  icon: Icons.star_rounded,
                  label: 'علاقه‌مندی‌ها',
                  count: favoriteCount,
                  selected: query.onlyFavorites,
                  onTap: onSelectFavorites,
                  iconColor: AppPalette.peachAccent,
                ),
                _SidebarTile(
                  icon: Icons.push_pin_rounded,
                  label: 'سنجاق‌شده‌ها',
                  selected: query.onlyPinned,
                  onTap: onSelectPinned,
                  iconColor: AppPalette.blueAccent,
                ),
                const SizedBox(height: 10),
                AppSectionLabel(
                  label: 'پوشه‌ها',
                  actionTooltip: 'پوشه جدید',
                  onAction: () => _createFolder(context, ref),
                ),
                folders.when(
                  data: (List<Folder> items) {
                    if (items.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
                        child: Text(
                          'پوشه‌ای ساخته نشده است.',
                          style: theme.textTheme.labelSmall,
                        ),
                      );
                    }
                    return Column(
                      children: <Widget>[
                        for (final Folder folder in items)
                          _FolderTile(
                            folder: folder,
                            selected: query.folderId == folder.id,
                            onTap: () => onSelectFolder(folder.id),
                            onLongPress: () => _folderMenu(context, ref, folder),
                          ),
                      ],
                    );
                  },
                  error: (Object error, StackTrace stack) => Padding(
                    padding: const EdgeInsets.all(10),
                    child: Text('خطا: $error', style: theme.textTheme.labelSmall),
                  ),
                  loading: () => const Padding(
                    padding: EdgeInsets.all(10),
                    child: LinearProgressIndicator(minHeight: 2),
                  ),
                ),
                const SizedBox(height: 10),
                AppSectionLabel(
                  label: 'برچسب‌ها',
                  actionTooltip: 'برچسب جدید',
                  onAction: () => _createTag(context, ref),
                ),
                tags.when(
                  data: (List<NoteTag> items) {
                    if (items.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
                        child: Text(
                          'برچسبی ساخته نشده است.',
                          style: theme.textTheme.labelSmall,
                        ),
                      );
                    }
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: <Widget>[
                          for (final NoteTag tag in items)
                            ChoiceChip(
                              label: Text(
                                '#${tag.name}',
                                style: theme.textTheme.labelSmall,
                              ),
                              selected: query.tagId == tag.id,
                              onSelected: (bool selected) =>
                                  onSelectTag(selected ? tag.id : null),
                            ),
                        ],
                      ),
                    );
                  },
                  error: (Object error, StackTrace stack) => Padding(
                    padding: const EdgeInsets.all(10),
                    child: Text('خطا: $error', style: theme.textTheme.labelSmall),
                  ),
                  loading: () => const SizedBox(height: 4),
                ),
              ],
            ),
          ),
          Divider(color: theme.colorScheme.outlineVariant, height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Column(
              children: <Widget>[
                _SidebarTile(
                  icon: Icons.delete_outline_rounded,
                  label: 'سطل زباله',
                  count: trashCount,
                  selected: query.onlyTrash,
                  onTap: onOpenTrash,
                ),
                _SidebarTile(
                  icon: Icons.settings_outlined,
                  label: 'تنظیمات',
                  selected: false,
                  onTap: onOpenSettings,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _createFolder(BuildContext context, WidgetRef ref) async {
    final String? name = await promptForName(
      context,
      title: 'پوشه جدید',
      hint: 'نام پوشه',
    );
    if (name == null) return;
    final Folder? folder = await ref.read(foldersProvider.notifier).create(name);
    if (folder == null || !context.mounted) return;
    onSelectFolder(folder.id);
  }

  Future<void> _createTag(BuildContext context, WidgetRef ref) async {
    final String? name = await promptForName(
      context,
      title: 'برچسب جدید',
      hint: 'نام برچسب',
    );
    if (name == null) return;
    final NoteTag? tag = await ref.read(tagsProvider.notifier).create(name);
    if (tag == null || !context.mounted) return;
    onSelectTag(tag.id);
  }

  Future<void> _folderMenu(
    BuildContext context,
    WidgetRef ref,
    Folder folder,
  ) async {
    final String? action = await showModalBottomSheet<String>(
      context: context,
      builder: (BuildContext context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(Icons.drive_file_rename_outline_rounded),
              title: const Text('تغییر نام'),
              onTap: () => Navigator.of(context).pop('rename'),
            ),
            ListTile(
              leading: const Icon(Icons.palette_outlined),
              title: const Text('رنگ پوشه'),
              onTap: () => Navigator.of(context).pop('color'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded),
              title: const Text('حذف پوشه'),
              subtitle: const Text('یادداشت‌ها حذف نمی‌شوند و به «همه یادداشت‌ها» می‌روند.'),
              onTap: () => Navigator.of(context).pop('delete'),
            ),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case 'rename':
        final String? name = await promptForName(
          context,
          title: 'تغییر نام پوشه',
          hint: 'نام پوشه',
          initial: folder.name,
        );
        if (name == null || !context.mounted) return;
        await ref.read(foldersProvider.notifier).rename(folder.id, name);
        break;
      case 'color':
        final int? color = await showColorPalette(
          context,
          title: 'رنگ پوشه',
          colors: AppPalette.noteColors,
          selected: folder.color,
        );
        if (color == null || !context.mounted) return;
        await ref.read(foldersProvider.notifier).setColor(folder.id, color);
        break;
      case 'delete':
        final bool? confirmed = await showDialog<bool>(
          context: context,
          builder: (BuildContext context) => AlertDialog(
            title: const Text('حذف پوشه'),
            content: Text(
              'پوشه «${folder.name}» حذف شود؟ یادداشت‌های داخل آن حفظ می‌شوند.',
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('انصراف'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                style: FilledButton.styleFrom(backgroundColor: AppPalette.danger),
                child: const Text('حذف پوشه'),
              ),
            ],
          ),
        );
        if (confirmed == true && context.mounted) {
          await ref.read(foldersProvider.notifier).delete(folder.id);
          if (query.folderId == folder.id) onSelectAll();
        }
        break;
    }
  }
}

/// Small reusable text prompt used by folders, tags and renames.
Future<String?> promptForName(
  BuildContext context, {
  required String title,
  required String hint,
  String initial = '',
}) async {
  final TextEditingController controller = TextEditingController(text: initial);
  final String? result = await showDialog<String>(
    context: context,
    builder: (BuildContext context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: InputDecoration(hintText: hint),
        onSubmitted: (String value) =>
            Navigator.of(context).pop(value.trim().isEmpty ? null : value.trim()),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('انصراف'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context)
              .pop(controller.text.trim().isEmpty ? null : controller.text.trim()),
          child: const Text('ذخیره'),
        ),
      ],
    ),
  );
  controller.dispose();
  return result;
}

class _SidebarTile extends StatelessWidget {
  const _SidebarTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
    this.iconColor,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int? count;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color foreground = selected
        ? theme.colorScheme.onPrimaryContainer
        : theme.colorScheme.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          color: selected
              ? theme.colorScheme.primaryContainer
              : Colors.transparent,
          borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              child: Row(
                children: <Widget>[
                  Icon(
                    icon,
                    size: 18,
                    color: iconColor ??
                        (selected
                            ? theme.colorScheme.onPrimaryContainer
                            : theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w400,
                        color: foreground,
                      ),
                    ),
                  ),
                  if (count != null && count! > 0)
                    Text(
                      faNumber(count!),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: selected
                            ? theme.colorScheme.onPrimaryContainer
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FolderTile extends StatelessWidget {
  const _FolderTile({
    required this.folder,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  final Folder folder;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return GestureDetector(
      onLongPress: onLongPress,
      onSecondaryTap: onLongPress,
      child: _SidebarTile(
        icon: Icons.folder_rounded,
        iconColor: _folderColor(theme.brightness),
        label: folder.name,
        count: folder.noteCount,
        selected: selected,
        onTap: onTap,
      ),
    );
  }

  Color _folderColor(Brightness brightness) {
    final HSLColor hsl = HSLColor.fromColor(Color(folder.color));
    if (brightness == Brightness.dark) {
      return hsl.withLightness(0.72).toColor();
    }
    return hsl
        .withLightness((hsl.lightness * 0.7).clamp(0.35, 0.6))
        .withSaturation((hsl.saturation + 0.1).clamp(0.0, 1.0))
        .toColor();
  }
}
