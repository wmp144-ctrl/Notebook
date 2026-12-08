import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_palette.dart';
import '../../core/utils/formatting.dart';
import '../../data/models/note_tag.dart';
import '../../data/models/note_version.dart';
import '../../state/app_providers.dart';
import '../../state/library_controllers.dart';
import 'editor_controller.dart';

Future<void> showTagsSheet(
  BuildContext context,
  WidgetRef ref,
  String noteId,
) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext context) => _TagsSheet(noteId: noteId),
  );
  ref.invalidate(noteTagsProvider(noteId));
}

class _TagsSheet extends ConsumerStatefulWidget {
  const _TagsSheet({required this.noteId});

  final String noteId;

  @override
  ConsumerState<_TagsSheet> createState() => _TagsSheetState();
}

class _TagsSheetState extends ConsumerState<_TagsSheet> {
  final Set<String> _selected = <String>{};
  final TextEditingController _newTagController = TextEditingController();
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final List<NoteTag> tags =
        await ref.read(noteRepositoryProvider).tagsForNote(widget.noteId);
    if (!mounted) return;
    setState(() {
      _selected.addAll(tags.map((NoteTag tag) => tag.id));
      _loading = false;
    });
  }

  Future<void> _addTag() async {
    final String name = _newTagController.text.trim();
    if (name.isEmpty) return;
    final NoteTag? tag =
        await ref.read(tagsProvider.notifier).create(name);
    if (tag == null || !mounted) return;
    setState(() {
      _selected.add(tag.id);
      _newTagController.clear();
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    await ref
        .read(noteRepositoryProvider)
        .setTagsForNote(widget.noteId, _selected.toList());
    ref.invalidate(noteTagsProvider(widget.noteId));
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _newTagController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<List<NoteTag>> tags = ref.watch(tagsProvider);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          20 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('برچسب‌ها', style: theme.textTheme.titleLarge),
            const SizedBox(height: 14),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _newTagController,
                    decoration: const InputDecoration(hintText: 'برچسب تازه'),
                    onSubmitted: (_) => _addTag(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  onPressed: _addTag,
                  icon: const Icon(Icons.add_rounded),
                  tooltip: 'افزودن برچسب',
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              tags.when(
                data: (List<NoteTag> items) {
                  if (items.isEmpty) {
                    return Text(
                      'هنوز برچسبی ساخته نشده است.',
                      style: theme.textTheme.bodySmall,
                    );
                  }
                  return Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      for (final NoteTag tag in items)
                        FilterChip(
                          label: Text(tag.name),
                          selected: _selected.contains(tag.id),
                          onSelected: (bool value) {
                            setState(() {
                              if (value) {
                                _selected.add(tag.id);
                              } else {
                                _selected.remove(tag.id);
                              }
                            });
                          },
                        ),
                    ],
                  );
                },
                error: (Object error, StackTrace stack) =>
                    Text('خطا در خواندن برچسب‌ها: $error'),
                loading: () => const LinearProgressIndicator(),
              ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving ? 'در حال ذخیره…' : 'ذخیره برچسب‌ها'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showVersionsSheet(
  BuildContext context,
  EditorController controller,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext context) => _VersionsSheet(controller: controller),
  );
}

class _VersionsSheet extends StatefulWidget {
  const _VersionsSheet({required this.controller});

  final EditorController controller;

  @override
  State<_VersionsSheet> createState() => _VersionsSheetState();
}

class _VersionsSheetState extends State<_VersionsSheet> {
  late Future<List<NoteVersion>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.controller.loadVersions();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.6,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('تاریخچه نسخه‌ها', style: theme.textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(
                'هر ذخیره‌سازی مهم یک نسخه می‌سازد؛ تا ۲۰ نسخه اخیر نگه داشته می‌شود.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 14),
              Expanded(
                child: FutureBuilder<List<NoteVersion>>(
                  future: _future,
                  builder: (BuildContext context,
                      AsyncSnapshot<List<NoteVersion>> snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError) {
                      return Center(
                        child: Text('خواندن نسخه‌ها ناموفق بود: ${snapshot.error}'),
                      );
                    }
                    final List<NoteVersion> versions =
                        snapshot.data ?? const <NoteVersion>[];
                    if (versions.isEmpty) {
                      return const Center(child: Text('نسخه‌ای ثبت نشده است.'));
                    }
                    return ListView.separated(
                      itemCount: versions.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (BuildContext context, int index) {
                        final NoteVersion version = versions[index];
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(version.summary, maxLines: 2),
                          subtitle: Text(
                            '${formatDateTime(version.createdAt)} • '
                            '${faNumber(version.blocks.length)} بلوک',
                          ),
                          trailing: TextButton(
                            onPressed: () async {
                              await widget.controller.restoreVersion(version.id);
                              if (context.mounted) Navigator.of(context).pop();
                            },
                            child: const Text('بازیابی'),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showExportSheet(
  BuildContext context,
  WidgetRef ref,
  String noteId,
) {
  return showModalBottomSheet<void>(
    context: context,
    builder: (BuildContext context) => _ExportSheet(noteId: noteId),
  );
}

class _ExportSheet extends ConsumerWidget {
  const _ExportSheet({required this.noteId});

  final String noteId;

  Future<void> _export(
    BuildContext context,
    WidgetRef ref,
    String label,
    Future<String> Function() action,
  ) async {
    final NavigatorState navigator = Navigator.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) => const _ProgressDialog(
        message: 'در حال ساخت فایل خروجی…',
      ),
    );
    try {
      final String path = await action();
      if (navigator.mounted) navigator.pop();
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (BuildContext context) {
          final ThemeData theme = Theme.of(context);
          return AlertDialog(
            title: Text('خروجی آماده شد', style: theme.textTheme.titleLarge),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('$label ساخته شد:', style: theme.textTheme.bodyMedium),
                const SizedBox(height: 8),
                SelectableText(
                  path,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: 'monospace',
                  ),
                ),
              ],
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: path));
                  if (context.mounted) Navigator.of(context).pop();
                },
                child: const Text('کپی مسیر'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('باشه'),
              ),
            ],
          );
        },
      );
    } catch (error) {
      if (navigator.mounted) navigator.pop();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('خروجی ناموفق بود: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('خروجی یادداشت', style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              'فایل‌ها در پوشه exports برنامه ساخته می‌شوند و روی اندروید و ویندوز قابل بازکردن هستند.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            ListTile(
              leading: const Icon(Icons.folder_zip_outlined, color: AppPalette.violet),
              title: const Text('بسته کامل (.notezip)'),
              subtitle: const Text('متن، ترتیب بلوک‌ها و همه رسانه‌ها'),
              onTap: () async {
                Navigator.of(context).pop();
                await _export(
                  context,
                  ref,
                  'بسته notezip',
                  () async {
                    final File file = await ref
                        .read(transferServiceProvider)
                        .exportNotesToArchive(<String>[noteId]);
                    return file.path;
                  },
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.code_rounded, color: AppPalette.blueAccent),
              title: const Text('JSON'),
              subtitle: const Text('ساختار داده برای پردازش یا آرشیو'),
              onTap: () async {
                Navigator.of(context).pop();
                await _export(
                  context,
                  ref,
                  'فایل JSON',
                  () async =>
                      (await ref.read(transferServiceProvider).exportNoteAsJson(noteId)).path,
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.html_rounded, color: AppPalette.peachAccent),
              title: const Text('HTML'),
              subtitle: const Text('صفحه قابل مشاهده با تصاویر و پخش‌کننده'),
              onTap: () async {
                Navigator.of(context).pop();
                await _export(
                  context,
                  ref,
                  'صفحه HTML',
                  () async =>
                      (await ref.read(transferServiceProvider).exportNoteAsHtml(noteId)).path,
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.text_snippet_outlined, color: AppPalette.mintAccent),
              title: const Text('متن ساده (TXT)'),
              subtitle: const Text('فقط متن، برای استفاده در هر جایی'),
              onTap: () async {
                Navigator.of(context).pop();
                await _export(
                  context,
                  ref,
                  'فایل متنی',
                  () async =>
                      (await ref.read(transferServiceProvider).exportNoteAsText(noteId)).path,
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ProgressDialog extends StatelessWidget {
  const _ProgressDialog({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      content: Row(
        children: <Widget>[
          const SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2.4),
          ),
          const SizedBox(width: 16),
          Expanded(child: Text(message)),
        ],
      ),
    );
  }
}

Future<void> showNoteInfoDialog(
  BuildContext context,
  EditorController controller,
) async {
  final int mediaCount = controller.media.length;
  final int bytes = await controller.totalMediaBytes();
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (BuildContext context) {
      final ThemeData theme = Theme.of(context);
      Widget row(String label, String value) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: <Widget>[
                SizedBox(width: 110, child: Text(label, style: theme.textTheme.bodySmall)),
                Expanded(child: Text(value, style: theme.textTheme.bodyMedium)),
              ],
            ),
          );
      return AlertDialog(
        title: Text('اطلاعات یادداشت', style: theme.textTheme.titleLarge),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            row('ایجاد', formatDateTime(controller.note.createdAt)),
            row('آخرین ویرایش', formatDateTime(controller.note.updatedAt)),
            row('بلوک‌ها', faNumber(controller.blocks.length)),
            row('رسانه‌ها', faNumber(mediaCount)),
            row('حجم رسانه‌ها', formatFileSize(bytes)),
            row(
              'شناسه',
              controller.note.id.substring(0, 8),
            ),
          ],
        ),
        actions: <Widget>[
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('بستن'),
          ),
        ],
      );
    },
  );
}
