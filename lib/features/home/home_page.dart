import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_widgets.dart';
import '../../core/utils/formatting.dart';
import '../../data/models/folder.dart';
import '../../data/models/note.dart';
import '../../state/app_providers.dart';
import '../../state/library_controllers.dart';
import '../../state/notes_controller.dart';
import '../../state/settings_controller.dart';
import '../editor/editor_page.dart';
import '../editor/editor_sheets.dart';
import '../editor/widgets/editor_toolbar.dart' show showColorPalette;
import '../lock/pin_dialogs.dart';
import '../media/media_service.dart';
import '../settings/settings_page.dart';
import '../trash/trash_page.dart';
import 'widgets/home_sidebar.dart';
import 'widgets/note_card.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final Set<String> _selection = <String>{};
  Timer? _searchDebounce;
  String? _openNoteId;
  double _sidebarWidth = 252;
  double _listWidth = 460;

  bool get _selectionMode => _selection.isNotEmpty;

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _setSearch(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 220), () {
      if (!mounted) return;
      ref.read(homeQueryProvider.notifier).setSearch(value);
    });
  }

  Future<void> _createNote() async {
    final NoteQuery query = ref.read(homeQueryProvider);
    final Note? note = await ref.read(notesProvider.notifier).createNote(
          folderId: query.folderId,
          color: AppPalette.noteColors[
              DateTime.now().millisecondsSinceEpoch % AppPalette.noteColors.length],
        );
    if (note == null || !mounted) return;
    _openNoteId = note.id;
    setState(() {});
    _clearSelection();
    if (!_wideEditorPane) {
      await _pushEditor(note.id);
    }
  }

  bool get _wideEditorPane => MediaQuery.sizeOf(context).width >= 1350;

  Future<void> _pushEditor(String noteId) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => NoteEditorPage(noteId: noteId),
      ),
    );
    if (mounted) {
      await ref.read(notesProvider.notifier).reload();
    }
  }

  Future<void> _openNote(Note note) async {
    if (HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isShiftPressed) {
      _toggleSelection(note.id);
      return;
    }
    final AppSettings settings = ref.read(settingsControllerProvider);
    if (note.isLocked && settings.hasPin) {
      final bool ok = await showVerifyPinDialog(
        context,
        ref,
        title: 'یادداشت قفل‌شده',
      );
      if (!ok || !mounted) return;
    }
    if (_wideEditorPane) {
      setState(() => _openNoteId = note.id);
      _clearSelection();
    } else {
      await _pushEditor(note.id);
    }
  }

  void _toggleSelection(String id) {
    setState(() {
      if (!_selection.remove(id)) _selection.add(id);
    });
  }

  void _clearSelection() {
    if (_selection.isEmpty) return;
    setState(_selection.clear);
  }

  Future<void> _handleCardAction(Note note, NoteCardAction action) async {
    final NotesController controller = ref.read(notesProvider.notifier);
    switch (action) {
      case NoteCardAction.favorite:
        await controller.toggleFavorite(note);
        break;
      case NoteCardAction.pin:
        await controller.togglePin(note);
        break;
      case NoteCardAction.color:
        final int? color = await showColorPalette(
          context,
          title: 'رنگ کارت یادداشت',
          colors: AppPalette.noteColors,
          selected: note.color,
        );
        if (color != null) await controller.setColor(note.id, color);
        break;
      case NoteCardAction.move:
        final String? folderId = await _pickFolder();
        if (folderId != null) {
          await controller.moveToFolder(
            <String>[note.id],
            folderId.isEmpty ? null : folderId,
          );
        }
        break;
      case NoteCardAction.tags:
        await showTagsSheet(context, ref, note.id);
        break;
      case NoteCardAction.export:
        await showExportSheet(context, ref, note.id);
        break;
      case NoteCardAction.rename:
        final String? title = await promptForName(
          context,
          title: 'تغییر عنوان',
          hint: 'عنوان یادداشت',
          initial: note.title,
        );
        if (title != null) await controller.rename(note.id, title);
        break;
      case NoteCardAction.info:
        await _showNoteInfo(note);
        break;
      case NoteCardAction.delete:
        await _deleteNotes(<String>[note.id]);
        break;
    }
  }

  Future<void> _showNoteInfo(Note note) async {
    final int blockCount = note.blockCount;
    await showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        final ThemeData theme = Theme.of(context);
        return AlertDialog(
          title: Text('اطلاعات یادداشت', style: theme.textTheme.titleLarge),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(note.displayTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: 10),
              Text('ایجاد: ${formatDateTime(note.createdAt)}',
                  style: theme.textTheme.bodySmall),
              Text('آخرین ویرایش: ${formatDateTime(note.updatedAt)}',
                  style: theme.textTheme.bodySmall),
              Text('تعداد بخش‌های متن: ${faNumber(blockCount)}',
                  style: theme.textTheme.bodySmall),
              Text('رسانه: ${faNumber(note.media.length)} فایل',
                  style: theme.textTheme.bodySmall),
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

  Future<String?> _pickFolder() async {
    final AsyncValue<List<Folder>> folders = ref.read(foldersProvider);
    final List<Folder> items = folders.maybeWhen(
      data: (List<Folder> value) => value,
      orElse: () => const <Folder>[],
    );
    return showModalBottomSheet<String?>(
      context: context,
      builder: (BuildContext context) {
        final ThemeData theme = Theme.of(context);
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text('انتقال به پوشه', style: theme.textTheme.titleLarge),
                    ),
                  ],
                ),
              ),
              ListTile(
                leading: const Icon(Icons.folder_off_outlined),
                title: const Text('بدون پوشه'),
                onTap: () => Navigator.of(context).pop('__none__'),
              ),
              for (final Folder folder in items)
                ListTile(
                  leading: Icon(Icons.folder_rounded, color: Color(folder.color)),
                  title: Text(folder.name),
                  onTap: () => Navigator.of(context).pop(folder.id),
                ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    ).then((String? value) => value == '__none__' ? '' : value);
  }

  Future<void> _deleteNotes(List<String> ids) async {
    if (ids.isEmpty) return;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(ids.length == 1 ? 'انتقال به سطل زباله' : 'انتقال ${faNumber(ids.length)} یادداشت'),
        content: const Text(
          'یادداشت‌ها به سطل زباله منتقل می‌شوند و تا خالی‌کردن سطل قابل بازیابی هستند.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(backgroundColor: AppPalette.danger),
            child: const Text('انتقال'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await ref.read(notesProvider.notifier).softDelete(ids);
    _clearSelection();
    if (_openNoteId != null && ids.contains(_openNoteId)) {
      setState(() => _openNoteId = null);
    }
  }

  Future<void> _favoriteSelected() async {
    final NotesController controller = ref.read(notesProvider.notifier);
    final List<Note> notes = ref.read(notesProvider).maybeWhen(
          data: (List<Note> value) => value,
          orElse: () => const <Note>[],
        );
    for (final Note note in notes) {
      if (_selection.contains(note.id) && !note.isFavorite) {
        await controller.toggleFavorite(note);
      }
    }
    _clearSelection();
  }

  Future<void> _moveSelected() async {
    final String? folderId = await _pickFolder();
    if (folderId == null) return;
    await ref.read(notesProvider.notifier).moveToFolder(
          _selection.toList(),
          folderId.isEmpty ? null : folderId,
        );
    _clearSelection();
  }

  Future<void> _exportSelected() async {
    if (_selection.isEmpty) return;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) => const AlertDialog(
        content: Row(
          children: <Widget>[
            SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            ),
            SizedBox(width: 16),
            Expanded(child: Text('در حال ساخت بسته خروجی…')),
          ],
        ),
      ),
    );
    try {
      final String path = (await ref
              .read(transferServiceProvider)
              .exportNotesToArchive(_selection.toList()))
          .path;
      if (!mounted) return;
      Navigator.of(context).pop();
      await _showPathDialog('بسته خروجی ساخته شد', path);
    } catch (error) {
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('خروجی ناموفق بود: $error')),
      );
    }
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
              Text('فایل در این مسیر ذخیره شد:', style: theme.textTheme.bodySmall),
              const SizedBox(height: 6),
              SelectableText(path, style: theme.textTheme.bodySmall),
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

  void _selectAll(List<Note> notes) {
    setState(() {
      if (_selection.length == notes.length) {
        _selection.clear();
      } else {
        _selection
          ..clear()
          ..addAll(notes.map((Note note) => note.id));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final NoteQuery query = ref.watch(homeQueryProvider);
    final AppSettings settings = ref.watch(settingsControllerProvider);
    final AsyncValue<List<Note>> notes = ref.watch(notesProvider);
    final double width = MediaQuery.sizeOf(context).width;
    final bool showSidebar = width >= 1020;
    final bool showEditorPane = width >= 1350;

    final List<Note> notesList = notes.maybeWhen(
      data: (List<Note> value) => value,
      orElse: () => const <Note>[],
    );
    if (_openNoteId != null &&
        notes.hasValue &&
        !notesList.any((Note note) => note.id == _openNoteId)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _openNoteId = null);
      });
    }

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): _createNote,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
            _searchFocus.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.escape): _clearSelection,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          key: _scaffoldKey,
          drawer: showSidebar
              ? null
              : Drawer(
                  child: SafeArea(
                    child: _buildSidebar(query, closeAfter: true),
                  ),
                ),
          body: Row(
            children: <Widget>[
              if (showSidebar) ...<Widget>[
                SizedBox(
                  width: _sidebarWidth,
                  child: SafeArea(right: false, child: _buildSidebar(query)),
                ),
                _ResizeHandle(
                  onDrag: (double delta) => setState(() {
                    // The sidebar sits on the right in RTL: dragging left
                    // widens it.
                    _sidebarWidth =
                        (_sidebarWidth - delta).clamp(210.0, 360.0);
                  }),
                ),
              ],
              if (showEditorPane)
                SizedBox(
                  width: _listWidth,
                  child: SafeArea(
                    child: _buildListPane(
                      context,
                      query,
                      settings,
                      notes,
                      width,
                      showSidebar,
                    ),
                  ),
                )
              else
                Expanded(
                  child: SafeArea(
                    child: _buildListPane(
                      context,
                      query,
                      settings,
                      notes,
                      width,
                      showSidebar,
                    ),
                  ),
                ),
              if (showEditorPane) ...<Widget>[
                _ResizeHandle(
                  onDrag: (double delta) => setState(() {
                    _listWidth = (_listWidth + delta).clamp(320.0, 760.0);
                  }),
                ),
                Expanded(
                  child: _buildEditorPane(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSidebar(NoteQuery query, {bool closeAfter = false}) {
    return HomeSidebar(
      query: query,
      onSelectAll: () {
        ref.read(homeQueryProvider.notifier).setFolder(null);
        ref.read(homeQueryProvider.notifier).clearFilters();
        if (closeAfter) Navigator.of(context).pop();
      },
      onSelectFavorites: () {
        ref.read(homeQueryProvider.notifier).setFavoritesOnly(true);
        if (closeAfter) Navigator.of(context).pop();
      },
      onSelectPinned: () {
        ref.read(homeQueryProvider.notifier).setPinnedOnly(true);
        if (closeAfter) Navigator.of(context).pop();
      },
      onCreateNote: () {
        if (closeAfter) Navigator.of(context).pop();
        unawaited(_createNote());
      },
      onSelectFolder: (String? folderId) {
        ref.read(homeQueryProvider.notifier).setFolder(folderId);
        if (closeAfter) Navigator.of(context).pop();
      },
      onSelectTag: (String? tagId) {
        ref.read(homeQueryProvider.notifier).setTag(tagId);
        if (closeAfter) Navigator.of(context).pop();
      },
      onOpenTrash: () {
        if (closeAfter) Navigator.of(context).pop();
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const TrashPage()),
        );
      },
      onOpenSettings: () {
        if (closeAfter) Navigator.of(context).pop();
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
        );
      },
    );
  }

  Widget _buildListPane(
    BuildContext context,
    NoteQuery query,
    AppSettings settings,
    AsyncValue<List<Note>> notes,
    double width,
    bool showSidebar,
  ) {
    final ThemeData theme = Theme.of(context);
    final List<Note> notesList = notes.maybeWhen(
      data: (List<Note> value) => value,
      orElse: () => const <Note>[],
    );
    return Stack(
      children: <Widget>[
        Column(
          children: <Widget>[
            _buildTopBar(context, query, settings, notesList, showSidebar),
            if (query.isFiltering) _buildFilterStrip(context, query),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () => ref.read(notesProvider.notifier).reload(),
                color: theme.colorScheme.primary,
                child: notes.when(
                  loading: () => const Center(child: CircularProgressIndicator()),
                  error: (Object error, StackTrace stack) => _buildError(error),
                  data: (List<Note> data) => _buildNotesView(context, data, settings),
                ),
              ),
            ),
          ],
        ),
        // The sidebar owns the create button on wide windows, so the floating
        // button only appears when that sidebar is hidden.
        if (!showSidebar)
          Positioned(
            bottom: 20,
            left: 20,
            child: FloatingActionButton.extended(
              onPressed: _createNote,
              backgroundColor: theme.colorScheme.primary,
              foregroundColor: Colors.white,
              elevation: 3,
              extendedPadding:
                  const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
              ),
              icon: const Icon(Icons.add_rounded),
              label: const Text('یادداشت جدید'),
            ),
          ),
      ],
    );
  }

  /// One short line under the title: count plus the active filter.
  String _paneSubtitle(NoteQuery query, int count) {
    if (query.onlyPinned) return '${faNumber(count)} یادداشت سنجاق‌شده';
    if (query.onlyFavorites) return '${faNumber(count)} یادداشت مورد علاقه';
    if (query.tagId != null) return '${faNumber(count)} یادداشت با این برچسب';
    if (query.folderId != null) return '${faNumber(count)} یادداشت در این پوشه';
    return '${faNumber(count)} یادداشت • همه‌چیز روی همین دستگاه';
  }

  /// Heading shown above the note list for the active filter.
  String _paneTitle(NoteQuery query) {
    if (query.onlyPinned) return 'سنجاق‌شده‌ها';
    if (query.onlyFavorites) return 'علاقه‌مندی‌ها';
    if (query.onlyTrash) return 'سطل زباله';
    if (query.tagId != null) return 'یادداشت‌های برچسب‌دار';
    final String? folderId = query.folderId;
    if (folderId != null) {
      final List<Folder> folders = ref.watch(foldersProvider).maybeWhen(
            data: (List<Folder> value) => value,
            orElse: () => const <Folder>[],
          );
      for (final Folder folder in folders) {
        if (folder.id == folderId) return folder.name;
      }
    }
    return 'همه یادداشت‌ها';
  }

  Widget _buildTopBar(
    BuildContext context,
    NoteQuery query,
    AppSettings settings,
    List<Note> notes,
    bool showSidebar,
  ) {
    final ThemeData theme = Theme.of(context);

    final Widget titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          _paneTitle(query),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.headlineMedium,
        ),
        const SizedBox(height: 2),
        Text(
          _paneSubtitle(query, notes.length),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelSmall,
        ),
      ],
    );

    final Widget searchField = TextField(
      controller: _searchController,
      focusNode: _searchFocus,
      onChanged: _setSearch,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'جست‌وجو در یادداشت‌ها…',
        prefixIcon: const Icon(Icons.search_rounded, size: 20),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        fillColor: theme.colorScheme.surfaceContainerHighest,
        suffixIcon: _searchController.text.isEmpty
            ? null
            : IconButton(
                onPressed: () {
                  _searchController.clear();
                  ref.read(homeQueryProvider.notifier).setSearch('');
                },
                icon: const Icon(Icons.close_rounded, size: 18),
                tooltip: 'پاک‌کردن جست‌وجو',
              ),
      ),
    );

    final Widget sortButton = PopupMenuButton<NoteSort>(
      tooltip: 'مرتب‌سازی',
      icon: const Icon(Icons.sort_rounded),
      onSelected: (NoteSort sort) {
        ref.read(homeQueryProvider.notifier).setSort(sort);
        ref.read(settingsControllerProvider.notifier).setSort(sort);
      },
      itemBuilder: (BuildContext context) => <PopupMenuEntry<NoteSort>>[
        for (final NoteSort sort in NoteSort.values)
          CheckedPopupMenuItem<NoteSort>(
            value: sort,
            checked: query.sort == sort,
            child: Text(sort.label),
          ),
      ],
    );

    final Widget viewButton = IconButton(
      onPressed: () {
        final HomeViewMode next = settings.viewMode == HomeViewMode.grid
            ? HomeViewMode.list
            : HomeViewMode.grid;
        ref.read(settingsControllerProvider.notifier).setViewMode(next);
      },
      icon: Icon(
        settings.viewMode == HomeViewMode.grid
            ? Icons.view_list_rounded
            : Icons.grid_view_rounded,
      ),
      tooltip: settings.viewMode == HomeViewMode.grid
          ? 'نمایش فهرستی'
          : 'نمایش شبکه‌ای',
    );

    final List<Widget> selectionActions = <Widget>[
      IconButton(
        onPressed: () => _selectAll(notes),
        icon: const Icon(Icons.done_all_rounded),
        tooltip: 'انتخاب همه',
      ),
      Expanded(
        child: Text(
          '${faNumber(_selection.length)} انتخاب‌شده',
          style: theme.textTheme.titleMedium,
        ),
      ),
      IconButton(
        onPressed: _favoriteSelected,
        icon: const Icon(Icons.star_outline_rounded),
        tooltip: 'افزودن به علاقه‌مندی',
      ),
      IconButton(
        onPressed: _moveSelected,
        icon: const Icon(Icons.drive_file_move_outline),
        tooltip: 'انتقال به پوشه',
      ),
      IconButton(
        onPressed: _exportSelected,
        icon: const Icon(Icons.ios_share_rounded),
        tooltip: 'خروجی',
      ),
      IconButton(
        onPressed: () => _deleteNotes(_selection.toList()),
        icon: const Icon(Icons.delete_outline_rounded),
        tooltip: 'سطل زباله',
      ),
      IconButton(
        onPressed: _clearSelection,
        icon: const Icon(Icons.close_rounded),
        tooltip: 'پایان انتخاب',
      ),
    ];

    // Title first, then the search on its own line: the heading never gets
    // squeezed, whatever the pane width is.
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: _selectionMode
          ? Row(children: selectionActions)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    if (!showSidebar)
                      IconButton(
                        onPressed: () =>
                            _scaffoldKey.currentState?.openDrawer(),
                        icon: const Icon(Icons.menu_rounded),
                        tooltip: 'پوشه‌ها و برچسب‌ها',
                      ),
                    Expanded(child: titleBlock),
                    sortButton,
                    viewButton,
                  ],
                ),
                const SizedBox(height: 10),
                searchField,
              ],
            ),
    );
  }

  Widget _buildFilterStrip(BuildContext context, NoteQuery query) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<List<Folder>> folders = ref.watch(foldersProvider);
    final String? folderName = folders.maybeWhen(
      data: (List<Folder> items) {
        for (final Folder folder in items) {
          if (folder.id == query.folderId) return folder.name;
        }
        return null;
      },
      orElse: () => null,
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      color: theme.colorScheme.surface,
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          if (query.search.trim().isNotEmpty)
            _FilterChip(
              label: 'جست‌وجو: ${query.search.trim()}',
              onRemove: () {
                _searchController.clear();
                ref.read(homeQueryProvider.notifier).setSearch('');
              },
            ),
          if (query.onlyFavorites)
            _FilterChip(
              label: 'علاقه‌مندی‌ها',
              onRemove: () =>
                  ref.read(homeQueryProvider.notifier).setFavoritesOnly(false),
            ),
          if (query.onlyPinned)
            _FilterChip(
              label: 'سنجاق‌شده‌ها',
              onRemove: () =>
                  ref.read(homeQueryProvider.notifier).setPinnedOnly(false),
            ),
          if (folderName != null)
            _FilterChip(
              label: 'پوشه: $folderName',
              onRemove: () => ref.read(homeQueryProvider.notifier).setFolder(null),
            ),
          if (query.tagId != null)
            _FilterChip(
              label: 'برچسب فعال',
              onRemove: () => ref.read(homeQueryProvider.notifier).setTag(null),
            ),
          TextButton(
            onPressed: () {
              _searchController.clear();
              ref.read(homeQueryProvider.notifier).clearFilters();
            },
            child: const Text('پاک‌کردن فیلترها'),
          ),
        ],
      ),
    );
  }

  Widget _buildNotesView(
    BuildContext context,
    List<Note> notes,
    AppSettings settings,
  ) {
    final ThemeData theme = Theme.of(context);
    if (notes.isEmpty) {
      final bool filtered = ref.read(homeQueryProvider).isFiltering;
      final bool isLight = theme.brightness == Brightness.light;
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 36, 20, 120),
        children: <Widget>[
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Container(
                padding: const EdgeInsets.fromLTRB(26, 30, 26, 26),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: AlignmentDirectional.topStart,
                    end: AlignmentDirectional.bottomEnd,
                    colors: isLight
                        ? <Color>[AppPalette.white, AppPalette.lavender]
                        : <Color>[
                            AppPalette.darkSurface,
                            AppPalette.darkSurfaceMuted,
                          ],
                  ),
                  borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 62,
                      height: 62,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Icon(
                        filtered
                            ? Icons.filter_alt_off_outlined
                            : Icons.edit_note_rounded,
                        size: 30,
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      filtered
                          ? 'چیزی با این فیلترها پیدا نشد.'
                          : 'اولین یادداشت خود را بسازید.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'متن، تصویر، ویدئو و صدا را آزادانه کنار هم بچینید — همه‌چیز روی همین دستگاه می‌ماند.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 20),
                    if (filtered)
                      OutlinedButton.icon(
                        onPressed: () {
                          _searchController.clear();
                          ref.read(homeQueryProvider.notifier).clearFilters();
                        },
                        icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                        label: const Text('پاک‌کردن فیلترها'),
                      )
                    else
                      FilledButton.icon(
                        onPressed: _createNote,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('یادداشت تازه'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }

    final MediaService mediaService = ref.read(mediaServiceProvider);
    String? coverFor(Note note) {
      final cover = note.coverImage;
      return cover == null ? null : mediaService.pathOf(cover);
    }

    if (settings.viewMode == HomeViewMode.list) {
      return ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 120),
        itemCount: notes.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (BuildContext context, int index) {
          final Note note = notes[index];
          return NoteCard(
            key: ValueKey<String>(note.id),
            note: note,
            selected: _selection.contains(note.id),
            selectionMode: _selectionMode,
            listMode: true,
            coverPath: coverFor(note),
            onTap: () => _openNote(note),
            onLongPress: () => _toggleSelection(note.id),
            onAction: (NoteCardAction action) => _handleCardAction(note, action),
          );
        },
      );
    }

    // A wrapping board instead of a fixed-height grid: every card takes the
    // height its own content needs, so nothing is squeezed or cut off.
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        const double gap = 14;
        final double available = constraints.maxWidth - 24;
        final int columns =
            ((available + gap) / (276 + gap)).floor().clamp(1, 6);
        final double itemWidth =
            ((available - gap * (columns - 1)) / columns).clamp(160.0, 340.0);
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 120),
          child: Wrap(
            spacing: gap,
            runSpacing: gap,
            children: <Widget>[
              for (final Note note in notes)
                SizedBox(
                  width: itemWidth,
                  child: NoteCard(
                    key: ValueKey<String>(note.id),
                    note: note,
                    selected: _selection.contains(note.id),
                    selectionMode: _selectionMode,
                    listMode: false,
                    coverPath: coverFor(note),
                    onTap: () => _openNote(note),
                    onLongPress: () => _toggleSelection(note.id),
                    onAction: (NoteCardAction action) =>
                        _handleCardAction(note, action),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildEditorPane() {
    final String? noteId = _openNoteId;
    if (noteId == null) {
      final ThemeData theme = Theme.of(context);
      return Container(
        color: theme.scaffoldBackgroundColor,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(AppTheme.space24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              AppIconChip(
                icon: Icons.auto_stories_outlined,
                size: 62,
                tint: theme.colorScheme.primaryContainer,
                foreground: theme.colorScheme.onPrimaryContainer,
              ),
              const SizedBox(height: AppTheme.space16),
              Text(
                'یک یادداشت را انتخاب کنید',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: AppTheme.space4),
              Text(
                'متن، تصویر، ویدئو و صدا را کنار هم بنویسید. با Ctrl+N یادداشت تازه بسازید.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      );
    }
    return NoteEditorPage(
      key: ValueKey<String>('editor-$noteId'),
      noteId: noteId,
      embedded: true,
      onClosed: () => setState(() => _openNoteId = null),
    );
  }

  Widget _buildError(Object error) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.error_outline_rounded, size: 40),
            const SizedBox(height: 12),
            Text('خواندن یادداشت‌ها ناموفق بود: $error', textAlign: TextAlign.center),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () => ref.invalidate(notesProvider),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('تلاش دوباره'),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.onRemove});

  final String label;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return InputChip(
      label: Text(label, style: Theme.of(context).textTheme.labelSmall),
      onDeleted: onRemove,
      visualDensity: VisualDensity.compact,
      deleteIcon: const Icon(Icons.close_rounded, size: 14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
    );
  }
}

/// Thin draggable divider used to resize the desktop panes.
class _ResizeHandle extends StatelessWidget {
  const _ResizeHandle({required this.onDrag});

  final ValueChanged<double> onDrag;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (DragUpdateDetails details) =>
            onDrag(details.delta.dx),
        child: SizedBox(
          width: 7,
          child: Center(
            child: Container(
              width: 1,
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
        ),
      ),
    );
  }
}
