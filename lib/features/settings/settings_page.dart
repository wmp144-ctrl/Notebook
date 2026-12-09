import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_palette.dart';
import '../../core/utils/formatting.dart';
import '../../data/models/note.dart';
import '../../data/repositories/note_repository.dart';
import '../../data/transfer/transfer_service.dart';
import '../../state/app_providers.dart';
import '../../state/library_controllers.dart';
import '../../state/notes_controller.dart';
import '../../state/settings_controller.dart';
import '../lock/pin_dialogs.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  bool _busy = false;
  String? _busyLabel;
  Future<int>? _mediaSizeFuture;

  @override
  void initState() {
    super.initState();
    _mediaSizeFuture = ref.read(mediaStoreProvider).totalSizeBytes();
  }

  /// Re-measures the media folder (called after files are deleted).
  void _refreshMediaSize() {
    setState(() {
      _mediaSizeFuture = ref.read(mediaStoreProvider).totalSizeBytes();
    });
  }

  Future<void> _run(String label, Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _busyLabel = label;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$label ناموفق بود: $error')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyLabel = null;
        });
      }
    }
  }

  Future<void> _backup() async {
    await _run('پشتیبان‌گیری', () async {
      final String path =
          (await ref.read(transferServiceProvider).exportBackup()).path;
      if (!mounted) return;
      await _showPathDialog('پشتیبان کامل ساخته شد', path);
    });
  }

  Future<void> _importBackup() async {
    final FilePickerResult? result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      allowMultiple: false,
      dialogTitle: 'انتخاب فایل notezip',
    );
    final String? path = result?.files.first.path;
    if (path == null) return;
    await _run('واردکردن پشتیبان', () async {
      final ImportResult imported =
          await ref.read(transferServiceProvider).importArchive(path);
      ref.invalidate(notesProvider);
      ref.invalidate(trashNotesProvider);
      ref.invalidate(noteCountsProvider);
      ref.invalidate(foldersProvider);
      ref.invalidate(tagsProvider);
      if (!mounted) return;
      await _showImportResult(imported);
    });
  }

  Future<void> _cleanupOrphans() async {
    await _run('پاک‌سازی فایل‌ها', () async {
      final int removed = await ref.read(mediaStoreProvider).removeOrphans(
            await ref.read(noteRepositoryProvider).referencedMediaPaths(),
            minAge: Duration.zero,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            removed == 0
                ? 'فایل بدون استفاده‌ای پیدا نشد.'
                : '${faNumber(removed)} فایل بدون استفاده پاک شد.',
          ),
        ),
      );
      _refreshMediaSize();
    });
  }

  Future<void> _configurePin() async {
    final AppSettings settings = ref.read(settingsControllerProvider);
    if (settings.hasPin) {
      final bool ok = await showVerifyPinDialog(
        context,
        ref,
        title: 'تغییر یا حذف رمز',
      );
      if (!ok || !mounted) return;
      final String? action = await showDialog<String>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          title: const Text('رمز قفل'),
          content: const Text('می‌خواهید رمز را تغییر دهید یا حذف کنید؟'),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('انصراف'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop('remove'),
              child: const Text('حذف رمز'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop('change'),
              child: const Text('تغییر رمز'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (action == 'remove') {
        await ref.read(settingsControllerProvider.notifier).removePin();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('رمز حذف شد.')),
        );
      } else if (action == 'change') {
        final String? pin = await showCreatePinDialog(context);
        if (pin == null) return;
        await ref.read(settingsControllerProvider.notifier).setPin(pin);
      }
      return;
    }
    final String? pin = await showCreatePinDialog(context);
    if (pin == null) return;
    await ref.read(settingsControllerProvider.notifier).setPin(pin);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('رمز قفل تنظیم شد.')),
    );
  }

  Future<void> _showPathDialog(String title, String path) {
    return showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        final ThemeData theme = Theme.of(context);
        return AlertDialog(
          title: Text(title, style: theme.textTheme.titleLarge),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('مسیر فایل:', style: theme.textTheme.bodySmall),
              const SizedBox(height: 6),
              SelectableText(path, style: theme.textTheme.bodySmall),
              const SizedBox(height: 10),
              Text(
                'این فایل را می‌توانید روی دستگاه دیگر (اندروید یا ویندوز) وارد کنید.',
                style: theme.textTheme.bodySmall,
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
  }

  Future<void> _showImportResult(ImportResult result) {
    return showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        final ThemeData theme = Theme.of(context);
        return AlertDialog(
          title: Text('نتیجه واردسازی', style: theme.textTheme.titleLarge),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(result.summary, style: theme.textTheme.bodyMedium),
                if (result.mediaCount > 0)
                  Text(
                    '${faNumber(result.mediaCount)} فایل رسانه بازیابی شد.',
                    style: theme.textTheme.bodySmall,
                  ),
                if (result.messages.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 180),
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          for (final String message in result.messages.take(12))
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text('• $message', style: theme.textTheme.bodySmall),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: <Widget>[
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('باشه'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppSettings settings = ref.watch(settingsControllerProvider);
    final AsyncValue<NoteCounts> counts = ref.watch(noteCountsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('تنظیمات'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
      ),
      body: Stack(
        children: <Widget>[
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
            children: <Widget>[
              _SettingsCard(
                title: 'ظاهر',
                icon: Icons.palette_outlined,
                children: <Widget>[
                  _SettingLabel(label: 'تم برنامه', theme: theme),
                  const SizedBox(height: 8),
                  SegmentedButton<ThemeMode>(
                    segments: const <ButtonSegment<ThemeMode>>[
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.system,
                        label: Text('سیستم'),
                        icon: Icon(Icons.brightness_auto_rounded, size: 16),
                      ),
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.light,
                        label: Text('روشن'),
                        icon: Icon(Icons.light_mode_rounded, size: 16),
                      ),
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.dark,
                        label: Text('تاریک'),
                        icon: Icon(Icons.dark_mode_rounded, size: 16),
                      ),
                    ],
                    selected: <ThemeMode>{settings.themeMode},
                    onSelectionChanged: (Set<ThemeMode> value) =>
                        ref.read(settingsControllerProvider.notifier).setThemeMode(value.first),
                  ),
                  const SizedBox(height: 18),
                  _SettingLabel(label: 'چیدمان صفحه اصلی', theme: theme),
                  const SizedBox(height: 8),
                  SegmentedButton<HomeViewMode>(
                    segments: const <ButtonSegment<HomeViewMode>>[
                      ButtonSegment<HomeViewMode>(
                        value: HomeViewMode.grid,
                        label: Text('شبکه‌ای'),
                        icon: Icon(Icons.grid_view_rounded, size: 16),
                      ),
                      ButtonSegment<HomeViewMode>(
                        value: HomeViewMode.list,
                        label: Text('فهرستی'),
                        icon: Icon(Icons.view_list_rounded, size: 16),
                      ),
                    ],
                    selected: <HomeViewMode>{settings.viewMode},
                    onSelectionChanged: (Set<HomeViewMode> value) =>
                        ref.read(settingsControllerProvider.notifier).setViewMode(value.first),
                  ),
                  const SizedBox(height: 18),
                  DropdownButtonFormField<NoteSort>(
                    value: settings.sort,
                    decoration: const InputDecoration(labelText: 'ترتیب پیش‌فرض یادداشت‌ها'),
                    items: <DropdownMenuItem<NoteSort>>[
                      for (final NoteSort sort in NoteSort.values)
                        DropdownMenuItem<NoteSort>(value: sort, child: Text(sort.label)),
                    ],
                    onChanged: (NoteSort? value) {
                      if (value == null) return;
                      ref.read(settingsControllerProvider.notifier).setSort(value);
                      ref.read(homeQueryProvider.notifier).setSort(value);
                    },
                  ),
                ],
              ),
              _SettingsCard(
                title: 'امنیت',
                icon: Icons.lock_outline_rounded,
                children: <Widget>[
                  Text(
                    settings.hasPin
                        ? 'رمز قفل فعال است. یادداشت‌های قفل‌شده فقط با این رمز باز می‌شوند.'
                        : 'با تعیین رمز می‌توانید یادداشت‌های حساس را قفل کنید.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  FilledButton.tonalIcon(
                    onPressed: _configurePin,
                    icon: Icon(
                      settings.hasPin ? Icons.password_rounded : Icons.lock_rounded,
                      size: 18,
                    ),
                    label: Text(settings.hasPin ? 'مدیریت رمز' : 'تعیین رمز قفل'),
                  ),
                ],
              ),
              _SettingsCard(
                title: 'پشتیبان‌گیری و انتقال',
                icon: Icons.inventory_2_outlined,
                children: <Widget>[
                  Text(
                    'پشتیبان کامل شامل همه یادداشت‌ها، ترتیب بلوک‌ها و همه فایل‌های رسانه است.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: <Widget>[
                      FilledButton.icon(
                        onPressed: _busy ? null : _backup,
                        icon: const Icon(Icons.backup_outlined, size: 18),
                        label: const Text('پشتیبان کامل'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _importBackup,
                        icon: const Icon(Icons.restore_rounded, size: 18),
                        label: const Text('واردکردن notezip'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text('پوشه خروجی:', style: theme.textTheme.labelMedium),
                  const SizedBox(height: 4),
                  SelectableText(
                    ref.read(exportDirectoryProvider).path,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
              _SettingsCard(
                title: 'ذخیره‌سازی',
                icon: Icons.sd_storage_outlined,
                children: <Widget>[
                  counts.when(
                    data: (NoteCounts value) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        _StatRow(label: 'یادداشت‌ها', value: faNumber(value.notes)),
                        _StatRow(label: 'علاقه‌مندی‌ها', value: faNumber(value.favorites)),
                        _StatRow(label: 'رسانه‌ها', value: faNumber(value.media)),
                        _StatRow(label: 'در سطل زباله', value: faNumber(value.trash)),
                      ],
                    ),
                    error: (Object error, StackTrace stack) =>
                        Text('خطا: $error', style: theme.textTheme.bodySmall),
                    loading: () => const LinearProgressIndicator(minHeight: 2),
                  ),
                  const SizedBox(height: 8),
                  FutureBuilder<int>(
                    future: _mediaSizeFuture,
                    builder: (BuildContext context, AsyncSnapshot<int> snapshot) {
                      return _StatRow(
                        label: 'حجم رسانه‌ها',
                        value: snapshot.hasData ? formatFileSize(snapshot.data!) : '…',
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _cleanupOrphans,
                    icon: const Icon(Icons.cleaning_services_outlined, size: 18),
                    label: const Text('پاک‌سازی فایل‌های بدون استفاده'),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<int>(
                    value: settings.trashRetentionDays,
                    decoration: const InputDecoration(
                      labelText: 'نگه‌داری سطل زباله',
                    ),
                    items: const <DropdownMenuItem<int>>[
                      DropdownMenuItem<int>(value: 0, child: Text('بدون پاک‌سازی خودکار')),
                      DropdownMenuItem<int>(value: 7, child: Text('۷ روز')),
                      DropdownMenuItem<int>(value: 30, child: Text('۳۰ روز')),
                      DropdownMenuItem<int>(value: 90, child: Text('۹۰ روز')),
                    ],
                    onChanged: (int? value) {
                      if (value == null) return;
                      ref.read(settingsControllerProvider.notifier).setTrashRetention(value);
                    },
                  ),
                ],
              ),
              _SettingsCard(
                title: 'درباره برنامه',
                icon: Icons.info_outline_rounded,
                children: <Widget>[
                  Text(
                    'یادداشت نسخه ۱٫۰٫۰\n'
                    'نرم‌افزار یادداشت‌برداری چندرسانه‌ای، کاملاً آفلاین برای اندروید و ویندوز.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      Icon(Icons.cloud_off_rounded, size: 16, color: AppPalette.mintAccent),
                      const SizedBox(width: 6),
                      Text(
                        'هیچ داده‌ای از دستگاه خارج نمی‌شود.',
                        style: theme.textTheme.labelSmall,
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          if (_busy)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.black.withOpacity(0.08),
                child: Center(
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2.2),
                          ),
                          const SizedBox(width: 14),
                          Text(_busyLabel ?? 'در حال انجام…'),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({
    required this.title,
    required this.icon,
    required this.children,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: 18, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Text(title, style: theme.textTheme.titleMedium),
            ],
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }
}

class _SettingLabel extends StatelessWidget {
  const _SettingLabel({required this.label, required this.theme});

  final String label;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Text(label, style: theme.textTheme.labelMedium);
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: <Widget>[
          Expanded(child: Text(label, style: theme.textTheme.bodySmall)),
          Text(value, style: theme.textTheme.titleSmall),
        ],
      ),
    );
  }
}
