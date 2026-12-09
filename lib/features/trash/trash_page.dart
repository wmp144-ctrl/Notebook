import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_palette.dart';
import '../../core/utils/formatting.dart';
import '../../data/models/note.dart';
import '../../data/models/note_media.dart';
import '../../state/app_providers.dart';
import '../../state/library_controllers.dart';
import '../../state/notes_controller.dart';

class TrashPage extends ConsumerStatefulWidget {
  const TrashPage({super.key});

  @override
  ConsumerState<TrashPage> createState() => _TrashPageState();
}

class _TrashPageState extends ConsumerState<TrashPage> {
  bool _purging = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _purgeOldItems());
  }

  /// Deletes notes that stayed in the trash longer than the retention period.
  Future<void> _purgeOldItems() async {
    final int retentionDays =
        ref.read(settingsControllerProvider).trashRetentionDays;
    if (retentionDays <= 0) return;
    setState(() => _purging = true);
    try {
      final List<NoteMedia> removed =
          await ref.read(noteRepositoryProvider).purgeTrash(
                olderThan: Duration(days: retentionDays),
              );
      if (!mounted) return;
      if (removed.isNotEmpty) {
        await ref.read(mediaStoreProvider).deleteAll(
          removed.map((NoteMedia item) => item.relativePath),
        );
        if (!mounted) return;
        ref.invalidate(trashNotesProvider);
        ref.invalidate(noteCountsProvider);
        ref.invalidate(notesProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${faNumber(removed.length)} یادداشت قدیمی از سطل زباله پاک شد.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('پاک‌سازی خودکار ناموفق بود: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _purging = false);
    }
  }

  Future<void> _restore(List<String> ids) async {
    await ref.read(notesProvider.notifier).restore(ids);
    ref.invalidate(trashNotesProvider);
  }

  Future<void> _deleteForever(List<String> ids) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('حذف همیشگی'),
        content: const Text(
          'این یادداشت و همه رسانه‌های آن برای همیشه حذف می‌شود. این کار قابل بازگشت نیست.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(backgroundColor: AppPalette.danger),
            child: const Text('حذف همیشگی'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(notesProvider.notifier).deleteForever(ids);
    ref.invalidate(trashNotesProvider);
  }

  Future<void> _emptyTrash() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('خالی‌کردن سطل زباله'),
        content: const Text(
          'همه یادداشت‌های داخل سطل زباله و رسانه‌های آن‌ها برای همیشه حذف می‌شوند.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(backgroundColor: AppPalette.danger),
            child: const Text('خالی کن'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final int removedFiles =
        await ref.read(notesProvider.notifier).emptyTrash();
    ref.invalidate(trashNotesProvider);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('سطل زباله خالی شد ($removedFiles فایل رسانه حذف شد).')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<List<Note>> trash = ref.watch(trashNotesProvider);
    final int retention = ref.watch(settingsControllerProvider).trashRetentionDays;
    return Scaffold(
      appBar: AppBar(
        title: const Text('سطل زباله'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        actions: <Widget>[
          IconButton(
            onPressed: () => _emptyTrash(),
            icon: const Icon(Icons.delete_sweep_rounded),
            tooltip: 'خالی‌کردن سطل زباله',
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          if (_purging) const LinearProgressIndicator(minHeight: 2),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
            child: Row(
              children: <Widget>[
                Icon(Icons.info_outline_rounded, size: 16, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    retention > 0
                        ? 'یادداشت‌های حذف‌شده پس از ${faNumber(retention)} روز به‌طور خودکار پاک می‌شوند.'
                        : 'پاک‌سازی خودکار سطل زباله خاموش است.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: trash.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (Object error, StackTrace stack) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('خواندن سطل زباله ناموفق بود: $error'),
                ),
              ),
              data: (List<Note> notes) {
                if (notes.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.delete_outline_rounded,
                          size: 46,
                          color: theme.colorScheme.onSurfaceVariant.withOpacity(0.5),
                        ),
                        const SizedBox(height: 12),
                        Text('سطل زباله خالی است.', style: theme.textTheme.titleMedium),
                      ],
                    ),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  itemCount: notes.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (BuildContext context, int index) {
                    final Note note = notes[index];
                    return Container(
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: theme.colorScheme.outlineVariant),
                      ),
                      padding: const EdgeInsets.fromLTRB(14, 12, 6, 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            note.displayTitle,
                            style: theme.textTheme.titleSmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            note.previewText.isEmpty
                                ? 'بدون متن'
                                : note.previewText,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall,
                          ),
                          const SizedBox(height: 4),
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
                                  note.deletedAt == null
                                      ? 'در سطل زباله'
                                      : 'حذف‌شده ${formatRelative(note.deletedAt!)}',
                                  style: theme.textTheme.labelSmall,
                                ),
                              ),
                              TextButton.icon(
                                onPressed: () => _restore(<String>[note.id]),
                                icon: const Icon(Icons.restore_rounded, size: 16),
                                label: const Text('بازیابی'),
                              ),
                              IconButton(
                                onPressed: () => _deleteForever(<String>[note.id]),
                                icon: Icon(
                                  Icons.delete_forever_rounded,
                                  color: theme.colorScheme.error,
                                ),
                                tooltip: 'حذف همیشگی',
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
