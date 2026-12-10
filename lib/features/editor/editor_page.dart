import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatting.dart';
import '../../data/media/media_store.dart';
import '../../data/models/note.dart';
import '../../data/models/note_block.dart';
import '../../data/models/note_media.dart';
import '../../data/models/note_tag.dart';
import '../../data/repositories/note_repository.dart';
import '../../state/app_providers.dart';
import '../../state/library_controllers.dart';
import '../../state/notes_controller.dart';
import '../../state/settings_controller.dart';
import '../lock/pin_dialogs.dart';
import '../media/media_service.dart';
import 'editor_controller.dart';
import 'editor_sheets.dart';
import '../audio/audio_hub.dart';
import '../audio/audio_recorder_page.dart';
import '../media/image_editor_page.dart';
import 'widgets/block_insert_sheet.dart';
import 'widgets/editable_block.dart';
import 'widgets/editor_toolbar.dart';
import 'widgets/media_blocks.dart';

enum _BlockAction {
  insertAbove,
  insertBelow,
  paragraph,
  heading1,
  heading2,
  heading3,
  bulletList,
  numberedList,
  quote,
  divider,
  replace,
  editImage,
  width,
  caption,
  rename,
  duplicate,
  delete,
}

enum _NoteMenuAction { tags, versions, lock, export, info, delete }

/// Word count of the textual part of the note, shown in the meta row.
int _countWords(List<NoteBlock> blocks) {
  int total = 0;
  for (final NoteBlock block in blocks) {
    if (!block.isTextual) continue;
    final String text = block.text.plainText.trim();
    if (text.isEmpty) continue;
    total += text.split(RegExp(r'\s+')).length;
  }
  return total;
}

/// The block editor for a single note.
///
/// Used as a full page on phones and as the right-hand pane on wide windows.
class NoteEditorPage extends ConsumerStatefulWidget {
  const NoteEditorPage({
    super.key,
    required this.noteId,
    this.embedded = false,
    this.onClosed,
  });

  final String noteId;
  final bool embedded;
  final VoidCallback? onClosed;

  @override
  ConsumerState<NoteEditorPage> createState() => _NoteEditorPageState();
}

class _NoteEditorPageState extends ConsumerState<NoteEditorPage> {
  EditorController? _controller;
  final TextEditingController _titleController = TextEditingController();
  final FocusNode _titleFocus = FocusNode();
  AppLifecycleListener? _lifecycle;
  AudioHub? _audioHub;
  bool _loading = true;
  String? _loadError;
  TextSelection? _selection;
  String? _activeBlockId;
  bool _allowPop = false;
  bool _draggingFiles = false;

  /// Study (reading) mode: the note is shown without any editing control.
  bool _readOnly = false;

  /// Guards [_close] so that a repeated back press cannot run it twice.
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _audioHub = ref.read(audioHubProvider);
    _lifecycle = AppLifecycleListener(
      onPause: () => unawaited(_controller?.save() ?? Future<void>.value()),
    );
    _load();
  }

  Future<void> _load() async {
    final NoteRepository repository = ref.read(noteRepositoryProvider);
    try {
      final Note? note = await repository.getNote(widget.noteId);
      if (note == null) {
        if (mounted) {
          setState(() {
            _loading = false;
            _loadError = 'این یادداشت پیدا نشد. ممکن است حذف شده باشد.';
          });
        }
        return;
      }
      final List<NoteBlock> blocks = await repository.loadBlocks(note.id);
      final List<NoteMedia> media = await repository.loadMedia(note.id);
      if (!mounted) return;
      final EditorController controller = EditorController(
        repository: repository,
        mediaService: ref.read(mediaServiceProvider),
        mediaStore: ref.read(mediaStoreProvider),
        note: note,
        blocks: blocks,
        media: media,
      );
      controller.addListener(_onControllerChanged);
      _titleController.text = note.title;
      setState(() {
        _controller = controller;
        _loading = false;
        _loadError = null;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = 'بازکردن یادداشت ناموفق بود: $error';
        });
      }
    }
  }

  void _onControllerChanged() {
    final EditorController? controller = _controller;
    if (controller == null || !mounted) return;
    if (!_titleFocus.hasFocus && _titleController.text != controller.note.title) {
      _titleController.text = controller.note.title;
    }
    final String? message = controller.errorMessage ?? controller.noticeMessage;
    if (message == null) return;
    final bool isError = controller.errorMessage != null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      controller.consumeMessages();
      final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
      messenger?.hideCurrentSnackBar();
      messenger?.showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? AppPalette.danger : null,
        ),
      );
    });
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    // A running recording still belongs to the hub: it saves into the note
    // itself once the editor is gone.
    _audioHub?.onRecordingSaved = null;
    final EditorController? controller = _controller;
    if (controller != null) {
      controller.removeListener(_onControllerChanged);
      if (controller.isDirty) {
        // Fire and forget: the repository owns the write, so it completes even
        // though this widget is going away.
        unawaited(controller.flush());
      }
      controller.dispose();
    }
    _titleController.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    final EditorController? controller = _controller;
    // The navigator is read before the await: the widget may be gone after it.
    final NavigatorState navigator = Navigator.of(context);
    if (controller != null) {
      // A slow disk write must never freeze the back action. The save keeps
      // running in the background after this page closes.
      await controller
          .flush()
          .timeout(const Duration(seconds: 3), onTimeout: () {});
    }
    if (!mounted) return;
    if (widget.embedded) {
      _closing = false;
      ref.read(notesProvider.notifier).reload();
      widget.onClosed?.call();
      return;
    }
    // pop() (not maybePop()) removes the route directly. A PopScope that still
    // reports canPop=false is bypassed, so the back press cannot loop.
    _allowPop = true;
    ref.read(notesProvider.notifier).reload();
    navigator.pop();
  }

  void _handleShortcut(String action) {
    final EditorController? controller = _controller;
    if (controller == null) return;
    final String? blockId = _activeBlockId;
    final TextSelection? selection = _selection;
    switch (action) {
      case 'bold':
        if (blockId != null && selection != null) {
          controller.toggleBold(blockId, selection);
        }
        break;
      case 'italic':
        if (blockId != null && selection != null) {
          controller.toggleItalic(blockId, selection);
        }
        break;
      case 'underline':
        if (blockId != null && selection != null) {
          controller.toggleUnderline(blockId, selection);
        }
        break;
      case 'undo':
        controller.undo();
        break;
      case 'redo':
        controller.redo();
        break;
      case 'save':
        unawaited(controller.save(force: true));
        break;
      case 'duplicate':
        if (blockId != null) controller.duplicateBlock(blockId);
        break;
      case 'delete':
        if (blockId != null) controller.deleteBlock(blockId);
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final String? error = _loadError;
    if (error != null) {
      return _ErrorView(message: error, onRetry: () {
        setState(() {
          _loading = true;
          _loadError = null;
        });
        _load();
      });
    }
    final EditorController controller = _controller!;
    return AnimatedBuilder(
      animation: controller,
      builder: (BuildContext context, Widget? _) {
        final Widget body = CallbackShortcuts(
          bindings: _readOnly
              ? const <ShortcutActivator, VoidCallback>{}
              : <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.keyB, control: true): () =>
                _handleShortcut('bold'),
            const SingleActivator(LogicalKeyboardKey.keyI, control: true): () =>
                _handleShortcut('italic'),
            const SingleActivator(LogicalKeyboardKey.keyU, control: true): () =>
                _handleShortcut('underline'),
            const SingleActivator(LogicalKeyboardKey.keyZ, control: true): () =>
                _handleShortcut('undo'),
            const SingleActivator(LogicalKeyboardKey.keyZ, control: true, shift: true):
                () => _handleShortcut('redo'),
            const SingleActivator(LogicalKeyboardKey.keyY, control: true): () =>
                _handleShortcut('redo'),
            const SingleActivator(LogicalKeyboardKey.keyS, control: true): () =>
                _handleShortcut('save'),
            const SingleActivator(LogicalKeyboardKey.keyD, control: true): () =>
                _handleShortcut('duplicate'),
            const SingleActivator(LogicalKeyboardKey.delete): () =>
                _handleShortcut('delete'),
          },
          child: Column(
            children: <Widget>[
              _buildTopBar(context, controller),
              if (controller.isBusy) const LinearProgressIndicator(minHeight: 2),
              Expanded(child: _buildBlockList(context, controller)),
              if (!_readOnly)
                EditorToolbar(
                  controller: controller,
                  activeBlockId: _activeBlockId,
                  selection: _selection,
                  onInsert: () => _insertAt(context, controller, null),
                ),
            ],
          ),
        );

        final Widget content = widget.embedded
            ? Material(
                color: Theme.of(context).scaffoldBackgroundColor,
                child: body,
              )
            : Scaffold(body: SafeArea(child: body));

        return PopScope(
          canPop: widget.embedded || _allowPop,
          onPopInvokedWithResult: (bool didPop, Object? result) {
            if (didPop || widget.embedded) return;
            unawaited(_close());
          },
          child: content,
        );
      },
    );
  }

  Widget _buildTopBar(BuildContext context, EditorController controller) {
    final ThemeData theme = Theme.of(context);
    final Note note = controller.note;
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(10, 10, 10, 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: Row(
        children: <Widget>[
          if (!widget.embedded)
            IconButton(
              onPressed: _close,
              icon: const Icon(Icons.arrow_back_rounded),
              tooltip: 'بازگشت',
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Text(
                  controller.displayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 1),
                _SaveStatusLine(controller: controller, readOnly: _readOnly),
              ],
            ),
          ),
          IconButton(
            tooltip: _readOnly
                ? 'خروج از حالت مطالعه'
                : 'حالت مطالعه (ویرایش غیرفعال می‌شود)',
            onPressed: () => setState(() => _readOnly = !_readOnly),
            isSelected: _readOnly,
            icon: Icon(
              _readOnly ? Icons.edit_note_rounded : Icons.menu_book_outlined,
              color: _readOnly ? theme.colorScheme.primary : null,
            ),
          ),
          if (!_readOnly)
            IconButton(
            tooltip: note.isFavorite ? 'حذف از علاقه‌مندی' : 'افزودن به علاقه‌مندی',
            onPressed: controller.toggleFavorite,
            icon: Icon(
              note.isFavorite ? Icons.star_rounded : Icons.star_border_rounded,
              color: note.isFavorite ? AppPalette.peachAccent : null,
            ),
          ),
          if (!_readOnly)
            IconButton(
            tooltip: note.isPinned ? 'برداشتن سنجاق' : 'سنجاق کردن',
            onPressed: controller.togglePinned,
            icon: Icon(
              note.isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
              color: note.isPinned ? theme.colorScheme.primary : null,
            ),
          ),
          if (!_readOnly)
            IconButton(
            tooltip: 'رنگ کارت',
            onPressed: () => _pickNoteColor(context, controller),
            icon: const Icon(Icons.palette_outlined),
          ),
          PopupMenuButton<_NoteMenuAction>(
            tooltip: 'بیشتر',
            icon: const Icon(Icons.more_horiz_rounded),
            onSelected: (value) => _handleNoteMenu(context, controller, value),
            itemBuilder: (BuildContext context) => <PopupMenuEntry<_NoteMenuAction>>[
              const PopupMenuItem<_NoteMenuAction>(
                value: _NoteMenuAction.tags,
                child: _MenuRow(icon: Icons.sell_outlined, label: 'برچسب‌ها'),
              ),
              const PopupMenuItem<_NoteMenuAction>(
                value: _NoteMenuAction.versions,
                child: _MenuRow(icon: Icons.history_rounded, label: 'تاریخچه نسخه‌ها'),
              ),
              PopupMenuItem<_NoteMenuAction>(
                value: _NoteMenuAction.lock,
                child: _MenuRow(
                  icon: note.isLocked ? Icons.lock_open_rounded : Icons.lock_outline_rounded,
                  label: note.isLocked ? 'برداشتن قفل' : 'قفل کردن یادداشت',
                ),
              ),
              const PopupMenuItem<_NoteMenuAction>(
                value: _NoteMenuAction.export,
                child: _MenuRow(icon: Icons.ios_share_rounded, label: 'خروجی'),
              ),
              const PopupMenuItem<_NoteMenuAction>(
                value: _NoteMenuAction.info,
                child: _MenuRow(icon: Icons.info_outline_rounded, label: 'اطلاعات'),
              ),
              if (!_readOnly) ...<PopupMenuEntry<_NoteMenuAction>>[
                const PopupMenuDivider(),
                const PopupMenuItem<_NoteMenuAction>(
                  value: _NoteMenuAction.delete,
                  child: _MenuRow(
                    icon: Icons.delete_outline_rounded,
                    label: 'انتقال به سطل زباله',
                    danger: true,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBlockList(BuildContext context, EditorController controller) {
    // Long lines are hard to read: keep the writing column centred and narrow
    // on wide windows while the list still scrolls full height.
    final double width = MediaQuery.sizeOf(context).width;
    // Wide windows get a paper-like writing sheet: white surface, soft border
    // and a controlled column width that is comfortable to read.
    final ThemeData theme = Theme.of(context);
    final Widget list = width > 1100
        ? Center(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 900),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
                    border: Border.all(color: theme.colorScheme.outlineVariant),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
                    child: _buildReorderableList(context, controller),
                  ),
                ),
              ),
            ),
          )
        : _buildReorderableList(context, controller);
    if (_readOnly ||
        !(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      return list;
    }
    return DropTarget(
      onDragEntered: (DropEventDetails details) =>
          setState(() => _draggingFiles = true),
      onDragExited: (DropEventDetails details) =>
          setState(() => _draggingFiles = false),
      onDragDone: (DropDoneDetails details) {
        setState(() => _draggingFiles = false);
        unawaited(
          controller.importPaths(
            details.files.map((file) => file.path).toList(),
          ),
        );
      },
      child: Stack(
        children: <Widget>[
          list,
          if (_draggingFiles)
            Positioned.fill(
              child: IgnorePointer(
                child: ColoredBox(
                  color: Theme.of(context).colorScheme.primary.withOpacity(0.08),
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 16,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surface,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Text('فایل را برای افزودن رها کنید'),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildReorderableList(BuildContext context, EditorController controller) {
    final List<NoteBlock> blocks = controller.blocks;
    if (_readOnly) {
      // Study mode: one plain, scrollable document. Nothing can be moved,
      // inserted or deleted, and the text fields do not take input.
      return ListView.builder(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
        itemCount: blocks.length + 2,
        itemBuilder: (BuildContext context, int index) {
          if (index == 0) return _buildTitleSection(context, controller);
          if (index > blocks.length) return _buildReadOnlyFooter(context);
          return _buildBlockRow(
            context,
            controller,
            blocks[index - 1],
            index - 1,
          );
        },
      );
    }
    return ReorderableListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 12, 160),
      header: _buildTitleSection(context, controller),
      footer: _buildFooter(context, controller),
      itemCount: blocks.length,
      buildDefaultDragHandles: false,
      onReorder: controller.moveBlock,
      proxyDecorator: (Widget child, int index, Animation<double> animation) {
        return Material(
          elevation: 6,
          borderRadius: BorderRadius.circular(14),
          color: Theme.of(context).colorScheme.surface,
          child: child,
        );
      },
      itemBuilder: (BuildContext context, int index) {
        final NoteBlock block = blocks[index];
        return _buildBlockRow(context, controller, block, index);
      },
    );
  }

  Widget _buildTitleSection(BuildContext context, EditorController controller) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<List<NoteTag>> tags = ref.watch(noteTagsProvider(widget.noteId));
    final int mediaCount = controller.media.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SizedBox(height: 8),
        TextField(
          controller: _titleController,
          focusNode: _titleFocus,
          readOnly: _readOnly,
          showCursor: !_readOnly,
          style: theme.textTheme.headlineLarge,
          decoration: const InputDecoration(
            filled: false,
            hintText: 'عنوان یادداشت',
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: EdgeInsets.zero,
            isDense: true,
          ),
          textInputAction: TextInputAction.next,
          onChanged: controller.setTitle,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            _MetaChip(
              icon: Icons.schedule_rounded,
              label: 'ویرایش ${formatRelative(controller.note.updatedAt)}',
            ),
            _MetaChip(
              icon: Icons.subject_rounded,
              label: '${faNumber(_countWords(controller.blocks))} واژه',
            ),
            if (_readOnly)
              const _MetaChip(
                icon: Icons.menu_book_rounded,
                label: 'حالت مطالعه',
              ),
            if (mediaCount > 0)
              _MetaChip(
                icon: Icons.perm_media_outlined,
                label: '${faNumber(mediaCount)} رسانه',
              ),
            if (controller.note.isLocked)
              const _MetaChip(icon: Icons.lock_outline_rounded, label: 'قفل‌شده'),
          ],
        ),
        tags.maybeWhen(
          data: (List<NoteTag> items) {
            if (items.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  for (final NoteTag tag in items)
                    Chip(
                      label: Text('#${tag.name}'),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                ],
              ),
            );
          },
          orElse: () => const SizedBox.shrink(),
        ),
        const SizedBox(height: 10),
        Divider(color: theme.colorScheme.outlineVariant),
        const SizedBox(height: 4),
      ],
    );
  }

  Widget _buildFooter(BuildContext context, EditorController controller) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          OutlinedButton.icon(
            onPressed: () => _insertAt(context, controller, null),
            icon: const Icon(Icons.add_rounded),
            label: const Text('افزودن رسانه یا ساختار'),
          ),
          const SizedBox(height: 12),
          Text(
            'ذخیره خودکار فعال است • ${faNumber(_countWords(controller.blocks))} واژه',
            textAlign: TextAlign.center,
            style: theme.textTheme.labelSmall,
          ),
        ],
      ),
    );
  }

  Widget _buildReadOnlyFooter(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(
            Icons.menu_book_rounded,
            size: 14,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 6),
          Text(
            'حالت مطالعه • ویرایش غیرفعال است',
            style: theme.textTheme.labelSmall,
          ),
        ],
      ),
    );
  }

  Widget _buildBlockRow(
    BuildContext context,
    EditorController controller,
    NoteBlock block,
    int index,
  ) {
    final ThemeData theme = Theme.of(context);
    if (!block.isMedia) {
      // Headings, paragraphs, lists, quotes and dividers are one flowing
      // document. They get no frame, no drag handle and no block menu; the
      // toolbar and the text itself handle structure.
      return Container(
        key: ValueKey<String>(block.id),
        child: _buildBlockContent(context, controller, block, index),
      );
    }
    final bool isActive = block.id == _activeBlockId;
    final Widget handle = Padding(
      padding: const EdgeInsets.only(top: 12, left: 4, right: 2),
      child: Icon(
        Icons.drag_indicator_rounded,
        size: 18,
        color: theme.colorScheme.onSurfaceVariant.withOpacity(0.6),
      ),
    );
    final bool wide = MediaQuery.sizeOf(context).width > 760;
    final Widget draggable = _readOnly
        ? const SizedBox(width: 24)
        : wide
            ? ReorderableDragStartListener(index: index, child: handle)
            : ReorderableDelayedDragStartListener(index: index, child: handle);

    return Container(
      key: ValueKey<String>(block.id),
      margin: const EdgeInsets.only(top: 4, bottom: 8),
      padding: const EdgeInsets.fromLTRB(2, 4, 2, 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isActive
              ? theme.colorScheme.primary.withOpacity(0.45)
              : theme.colorScheme.outlineVariant,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          draggable,
          const SizedBox(width: 2),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: _buildBlockContent(context, controller, block, index),
            ),
          ),
          if (!_readOnly)
            PopupMenuButton<_BlockAction>(
              tooltip: 'گزینه‌های رسانه',
              padding: EdgeInsets.zero,
              iconSize: 18,
              icon: Icon(
                Icons.more_vert_rounded,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              onSelected: (value) =>
                  _handleBlockAction(context, controller, block, index, value),
              itemBuilder: (BuildContext context) => _blockMenuItems(block),
            ),
        ],
      ),
    );
  }

  List<PopupMenuEntry<_BlockAction>> _blockMenuItems(NoteBlock block) {
    final List<PopupMenuEntry<_BlockAction>> items = <PopupMenuEntry<_BlockAction>>[
      const PopupMenuItem<_BlockAction>(
        value: _BlockAction.insertAbove,
        child: _MenuRow(icon: Icons.arrow_upward_rounded, label: 'افزودن بلوک در بالا'),
      ),
      const PopupMenuItem<_BlockAction>(
        value: _BlockAction.insertBelow,
        child: _MenuRow(icon: Icons.arrow_downward_rounded, label: 'افزودن بلوک در پایین'),
      ),
      const PopupMenuDivider(),
    ];
    if (block.isTextual) {
      items.addAll(<PopupMenuEntry<_BlockAction>>[
        const PopupMenuItem<_BlockAction>(
          value: _BlockAction.paragraph,
          child: _MenuRow(icon: Icons.notes_rounded, label: 'تبدیل به متن'),
        ),
        const PopupMenuItem<_BlockAction>(
          value: _BlockAction.heading1,
          child: _MenuRow(icon: Icons.title_rounded, label: 'تبدیل به عنوان ۱'),
        ),
        const PopupMenuItem<_BlockAction>(
          value: _BlockAction.heading2,
          child: _MenuRow(icon: Icons.text_fields_rounded, label: 'تبدیل به عنوان ۲'),
        ),
        const PopupMenuItem<_BlockAction>(
          value: _BlockAction.heading3,
          child: _MenuRow(icon: Icons.short_text_rounded, label: 'تبدیل به عنوان ۳'),
        ),
        const PopupMenuItem<_BlockAction>(
          value: _BlockAction.bulletList,
          child: _MenuRow(icon: Icons.format_list_bulleted_rounded, label: 'لیست نشانه‌دار'),
        ),
        const PopupMenuItem<_BlockAction>(
          value: _BlockAction.numberedList,
          child: _MenuRow(icon: Icons.format_list_numbered_rounded, label: 'لیست شماره‌ای'),
        ),
        const PopupMenuItem<_BlockAction>(
          value: _BlockAction.quote,
          child: _MenuRow(icon: Icons.format_quote_rounded, label: 'نقل‌قول'),
        ),
        const PopupMenuItem<_BlockAction>(
          value: _BlockAction.divider,
          child: _MenuRow(icon: Icons.horizontal_rule_rounded, label: 'جداکننده'),
        ),
      ]);
    }
    if (block.isMedia) {
      items.addAll(<PopupMenuEntry<_BlockAction>>[
        const PopupMenuDivider(),
        const PopupMenuItem<_BlockAction>(
          value: _BlockAction.replace,
          child: _MenuRow(icon: Icons.swap_horiz_rounded, label: 'جایگزینی فایل'),
        ),
        if (block.type == BlockType.image)
          const PopupMenuItem<_BlockAction>(
            value: _BlockAction.editImage,
            child: _MenuRow(icon: Icons.crop_rotate_rounded, label: 'ویرایش'),
          ),
        if (block.type == BlockType.image)
          const PopupMenuItem<_BlockAction>(
            value: _BlockAction.width,
            child: _MenuRow(icon: Icons.open_in_full_rounded, label: 'عرض نمایش'),
          ),
        if (block.type == BlockType.audio)
          const PopupMenuItem<_BlockAction>(
            value: _BlockAction.rename,
            child: _MenuRow(icon: Icons.drive_file_rename_outline_rounded, label: 'تغییر نام'),
          ),
        const PopupMenuItem<_BlockAction>(
          value: _BlockAction.caption,
          child: _MenuRow(icon: Icons.closed_caption_outlined, label: 'توضیح رسانه'),
        ),
      ]);
    }
    items.addAll(<PopupMenuEntry<_BlockAction>>[
      const PopupMenuDivider(),
      const PopupMenuItem<_BlockAction>(
        value: _BlockAction.duplicate,
        child: _MenuRow(icon: Icons.copy_all_rounded, label: 'تکثیر بلوک'),
      ),
      const PopupMenuItem<_BlockAction>(
        value: _BlockAction.delete,
        child: _MenuRow(icon: Icons.delete_outline_rounded, label: 'حذف بلوک', danger: true),
      ),
    ]);
    return items;
  }

  Widget _buildBlockContent(
    BuildContext context,
    EditorController controller,
    NoteBlock block,
    int index,
  ) {
    final ThemeData theme = Theme.of(context);
    switch (block.type) {
      case BlockType.divider:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Divider(color: theme.colorScheme.outlineVariant, thickness: 1.4),
        );
      case BlockType.image:
      case BlockType.video:
      case BlockType.audio:
        final NoteMedia? media = controller.mediaById(block.mediaId);
        if (media == null) {
          return Container(
            margin: const EdgeInsets.symmetric(vertical: 8),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: <Widget>[
                Icon(Icons.link_off_rounded, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text('فایل این بلوک پیدا نشد. می‌توانید فایل تازه‌ای جایگزین کنید.'),
                ),
                TextButton(
                  onPressed: () => _handleBlockAction(
                    context,
                    controller,
                    block,
                    index,
                    _BlockAction.replace,
                  ),
                  child: const Text('جایگزینی'),
                ),
              ],
            ),
          );
        }
        final MediaService mediaService = ref.read(mediaServiceProvider);
        final String path = mediaService.pathOf(media);
        if (block.type == BlockType.image) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: ImageBlockContent(
              media: media,
              absolutePath: path,
              widthFactor: block.mediaWidthFactor,
              caption: block.caption,
              onOpen: () => _previewFile(context, media, path),
            ),
          );
        }
        if (block.type == BlockType.video) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                VideoBlockContent(
                  media: media,
                  absolutePath: path,
                  onDurationKnown: (Duration duration) =>
                      unawaited(controller.setMediaDuration(media, duration)),
                ),
                if (block.caption != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(block.caption!, style: theme.textTheme.bodySmall),
                  ),
              ],
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              AudioBlockContent(
                media: media,
                absolutePath: path,
                title: block.meta['title']?.toString().isNotEmpty == true
                    ? block.meta['title']!.toString()
                    : media.originalName.isEmpty
                        ? 'فایل صوتی'
                        : media.originalName,
                onDurationKnown: (Duration duration) =>
                    unawaited(controller.setMediaDuration(media, duration)),
              ),
              if (block.caption != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(block.caption!, style: theme.textTheme.bodySmall),
                ),
            ],
          ),
        );
      default:
        final int listNumber = block.type == BlockType.numberedList
            ? _numberFor(controller, index)
            : 0;
        return TextBlockWidget(
          key: ValueKey<String>('text-${block.id}'),
          block: block,
          autofocus: !_readOnly && controller.autoFocusBlockId == block.id,
          readOnly: _readOnly,
          numberMarker:
              block.type == BlockType.numberedList ? '${faNumber(listNumber)}.' : null,
          onChanged: (text) => controller.updateBlockText(block.id, text),
          onFocus: () {
            controller.clearAutoFocus();
            if (_activeBlockId != block.id) {
              setState(() => _activeBlockId = block.id);
            }
          },
          onSelectionChanged: (selection) {
            if (!mounted) return;
            setState(() {
              _activeBlockId = block.id;
              _selection = selection;
            });
          },
          onSplit: (head, tail) {
            controller.updateBlockText(block.id, head);
            final int currentIndex = controller.indexOfBlock(block.id);
            final String? newId = controller.insertBlock(
              block.type.continuation,
              index: currentIndex + 1,
            );
            if (newId != null) controller.updateBlockText(newId, tail);
          },
          onEnter: () {
            if (block.type.isList && block.text.isEmpty) {
              // Enter on an empty list row leaves the list.
              controller.setBlockType(block.id, BlockType.paragraph);
              return;
            }
            final int currentIndex = controller.indexOfBlock(block.id);
            controller.insertBlock(
              block.type.continuation,
              index: currentIndex + 1,
            );
          },
          onEmptyBackspace: () {
            // Empty text block: turn a styled block back into a paragraph
            // first, then remove it and continue in the previous block.
            if (block.type != BlockType.paragraph) {
              controller.setBlockType(block.id, BlockType.paragraph);
              return;
            }
            final int currentIndex = controller.indexOfBlock(block.id);
            if (currentIndex <= 0) return;
            final NoteBlock previous = controller.blocks[currentIndex - 1];
            controller.deleteBlock(block.id);
            if (previous.isTextual) controller.focusBlock(previous.id);
          },
        );
    }
  }

  int _numberFor(EditorController controller, int index) {
    int count = 0;
    for (int i = index; i >= 0; i--) {
      if (controller.blocks[i].type == BlockType.numberedList) {
        count++;
      } else {
        break;
      }
    }
    return count;
  }

  // ------------------------------------------------------------- actions

  Future<void> _pickNoteColor(
    BuildContext context,
    EditorController controller,
  ) async {
    final int? color = await showColorPalette(
      context,
      title: 'رنگ کارت یادداشت',
      colors: AppPalette.noteColors,
      selected: controller.note.color,
    );
    if (color != null) controller.setNoteColor(color);
  }

  Future<void> _handleNoteMenu(
    BuildContext context,
    EditorController controller,
    _NoteMenuAction action,
  ) async {
    switch (action) {
      case _NoteMenuAction.tags:
        await showTagsSheet(context, ref, widget.noteId);
        break;
      case _NoteMenuAction.versions:
        await showVersionsSheet(context, controller);
        break;
      case _NoteMenuAction.lock:
        await _toggleLock(controller);
        break;
      case _NoteMenuAction.export:
        await showExportSheet(context, ref, widget.noteId);
        break;
      case _NoteMenuAction.info:
        await showNoteInfoDialog(context, controller);
        break;
      case _NoteMenuAction.delete:
        await _deleteNote(controller);
        break;
    }
  }

  Future<void> _toggleLock(EditorController controller) async {
    if (controller.note.isLocked) {
      final bool ok = await showVerifyPinDialog(
        context,
        ref,
        title: 'برداشتن قفل یادداشت',
      );
      if (!ok || !mounted) return;
      controller.setLocked(false);
      return;
    }
    final AppSettings settings = ref.read(settingsControllerProvider);
    if (!settings.hasPin) {
      final String? pin = await showCreatePinDialog(context);
      if (pin == null || !mounted) return;
      await ref.read(settingsControllerProvider.notifier).setPin(pin);
    }
    if (!mounted) return;
    controller.setLocked(true);
    await controller.save(force: true);
  }

  Future<void> _deleteNote(EditorController controller) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('انتقال به سطل زباله'),
        content: const Text(
          'این یادداشت به سطل زباله منتقل می‌شود و تا زمان خالی‌کردن آن قابل بازیابی است.',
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
    await ref.read(notesProvider.notifier).softDelete(<String>[widget.noteId]);
    if (!mounted) return;
    if (widget.embedded) {
      widget.onClosed?.call();
    } else {
      _allowPop = true;
      Navigator.of(context).pop();
    }
  }

  Future<void> _handleBlockAction(
    BuildContext context,
    EditorController controller,
    NoteBlock block,
    int index,
    _BlockAction action,
  ) async {
    switch (action) {
      case _BlockAction.insertAbove:
        await _insertAt(context, controller, index);
        break;
      case _BlockAction.insertBelow:
        await _insertAt(context, controller, index + 1);
        break;
      case _BlockAction.paragraph:
        controller.setBlockType(block.id, BlockType.paragraph);
        break;
      case _BlockAction.heading1:
        controller.setBlockType(block.id, BlockType.heading1);
        break;
      case _BlockAction.heading2:
        controller.setBlockType(block.id, BlockType.heading2);
        break;
      case _BlockAction.heading3:
        controller.setBlockType(block.id, BlockType.heading3);
        break;
      case _BlockAction.bulletList:
        controller.setBlockType(block.id, BlockType.bulletList);
        break;
      case _BlockAction.numberedList:
        controller.setBlockType(block.id, BlockType.numberedList);
        break;
      case _BlockAction.quote:
        controller.setBlockType(block.id, BlockType.quote);
        break;
      case _BlockAction.divider:
        controller.insertBlock(BlockType.divider, index: index + 1);
        break;
      case _BlockAction.replace:
        await _replaceMedia(context, controller, block);
        break;
      case _BlockAction.editImage:
        await _editImage(context, controller, block);
        break;
      case _BlockAction.width:
        await _editWidth(context, controller, block);
        break;
      case _BlockAction.caption:
        await _editCaption(context, controller, block);
        break;
      case _BlockAction.rename:
        await _renameMedia(context, controller, block);
        break;
      case _BlockAction.duplicate:
        controller.duplicateBlock(block.id);
        break;
      case _BlockAction.delete:
        controller.deleteBlock(block.id);
        break;
    }
  }

  Future<void> _insertAt(
    BuildContext context,
    EditorController controller,
    int? index,
  ) async {
    final MediaService mediaService = ref.read(mediaServiceProvider);
    final InsertAction? action = await showBlockInsertSheet(
      context,
      cameraSupported: mediaService.supportsCamera,
      inMediaBlock: false,
    );
    if (action == null || !mounted) return;
    switch (action) {
      case InsertAction.paragraph:
        controller.insertBlock(BlockType.paragraph, index: index);
        break;
      case InsertAction.heading1:
        controller.insertBlock(BlockType.heading1, index: index);
        break;
      case InsertAction.heading2:
        controller.insertBlock(BlockType.heading2, index: index);
        break;
      case InsertAction.heading3:
        controller.insertBlock(BlockType.heading3, index: index);
        break;
      case InsertAction.bulletList:
        controller.insertBlock(BlockType.bulletList, index: index);
        break;
      case InsertAction.numberedList:
        controller.insertBlock(BlockType.numberedList, index: index);
        break;
      case InsertAction.quote:
        controller.insertBlock(BlockType.quote, index: index);
        break;
      case InsertAction.divider:
        controller.insertBlock(BlockType.divider, index: index);
        break;
      case InsertAction.imageGallery:
        await controller.addImages(atIndex: index);
        break;
      case InsertAction.imageCamera:
        await controller.addImages(fromCamera: true, atIndex: index);
        break;
      case InsertAction.videoGallery:
        await controller.addVideo(atIndex: index);
        break;
      case InsertAction.videoCamera:
        await controller.addVideo(fromCamera: true, atIndex: index);
        break;
      case InsertAction.audioFile:
        await controller.addAudioFiles(atIndex: index);
        break;
      case InsertAction.recordAudio:
        if (!mounted) return;
        final AudioHub hub = _audioHub ?? ref.read(audioHubProvider);
        hub.onRecordingSaved = (RecordingFinish finish) async {
          await controller.addRecording(
            finish.path,
            finish.duration,
            waveform: finish.peaks,
            atIndex: index,
          );
        };
        await openAudioRecorderPage(
          context,
          hub: hub,
          noteId: controller.note.id,
        );
        break;
    }
  }

  Future<void> _replaceMedia(
    BuildContext context,
    EditorController controller,
    NoteBlock block,
  ) async {
    final MediaService mediaService = ref.read(mediaServiceProvider);
    final InsertAction? action = await showBlockInsertSheet(
      context,
      cameraSupported: mediaService.supportsCamera,
      inMediaBlock: true,
    );
    if (action == null || !mounted) return;
    switch (action) {
      case InsertAction.imageGallery:
      case InsertAction.imageCamera:
        await controller.importReplacement(
          block.id,
          fromCamera: action == InsertAction.imageCamera,
        );
        break;
      case InsertAction.videoGallery:
      case InsertAction.videoCamera:
        await controller.importReplacement(
          block.id,
          fromCamera: action == InsertAction.videoCamera,
        );
        break;
      case InsertAction.audioFile:
        await controller.importReplacement(block.id);
        break;
      case InsertAction.recordAudio:
        final AudioHub hub = _audioHub ?? ref.read(audioHubProvider);
        hub.onRecordingSaved = (RecordingFinish finish) async {
          await controller.recordAndReplace(
            block.id,
            finish.path,
            finish.duration,
            waveform: finish.peaks,
          );
        };
        await openAudioRecorderPage(
          context,
          hub: hub,
          noteId: controller.note.id,
        );
        break;
      default:
        break;
    }
  }

  Future<void> _editImage(
    BuildContext context,
    EditorController controller,
    NoteBlock block,
  ) async {
    final NoteMedia? media = controller.mediaById(block.mediaId);
    if (media == null) return;
    final MediaService mediaService = ref.read(mediaServiceProvider);
    final String path = mediaService.pathOf(media);
    final MediaSize displaySize = await mediaService.displaySize(media);
    if (!mounted) return;
    if (displaySize.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('این تصویر باز نمی‌شود؛ ویرایش ممکن نیست.')),
      );
      return;
    }
    final ImageEditResult? result = await openImageEditor(
      context,
      imagePath: path,
      imageSize: displaySize,
    );
    if (result == null || result.isEmpty || !mounted) return;
    await controller.editImage(
      block,
      media,
      rotateQuarterTurns: result.quarterTurns,
      flipHorizontal: result.flipHorizontal,
      flipVertical: result.flipVertical,
      cropRegion: result.crop,
      adjust: result.adjust,
    );
  }

  Future<void> _editWidth(
    BuildContext context,
    EditorController controller,
    NoteBlock block,
  ) async {
    double value = block.mediaWidthFactor;
    final double? result = await showDialog<double>(
      context: context,
      builder: (BuildContext context) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setDialogState) => AlertDialog(
          title: const Text('عرض تصویر'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text('${faNumber((value * 100).round())}٪'),
              Slider(
                value: value,
                min: 0.3,
                max: 1,
                divisions: 14,
                onChanged: (double next) => setDialogState(() => value = next),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('انصراف'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(value),
              child: const Text('اعمال'),
            ),
          ],
        ),
      ),
    );
    if (result != null) controller.setBlockMeta(block.id, 'width', result);
  }

  Future<void> _editCaption(
    BuildContext context,
    EditorController controller,
    NoteBlock block,
  ) async {
    final TextEditingController textController =
        TextEditingController(text: block.caption ?? '');
    final String? result = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('توضیح رسانه'),
        content: TextField(
          controller: textController,
          autofocus: true,
          maxLines: 3,
          decoration: const InputDecoration(hintText: 'توضیح کوتاه (اختیاری)'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(textController.text.trim()),
            child: const Text('ذخیره'),
          ),
        ],
      ),
    );
    textController.dispose();
    if (result == null) return;
    controller.setBlockMeta(
      block.id,
      'caption',
      result.isEmpty ? null : result,
    );
  }

  Future<void> _renameMedia(
    BuildContext context,
    EditorController controller,
    NoteBlock block,
  ) async {
    final TextEditingController textController = TextEditingController(
      text: block.meta['title']?.toString() ?? '',
    );
    final String? result = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('نام فایل صوتی'),
        content: TextField(
          controller: textController,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'نام نمایشی'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(textController.text.trim()),
            child: const Text('ذخیره'),
          ),
        ],
      ),
    );
    textController.dispose();
    if (result == null) return;
    controller.setBlockMeta(
      block.id,
      'title',
      result.isEmpty ? null : result,
    );
  }

  Future<void> _previewFile(
    BuildContext context,
    NoteMedia media,
    String path,
  ) async {
    if (media.kind != MediaKind.image) return;
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black,
      builder: (BuildContext context) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: InteractiveViewer(
                maxScale: 5,
                child: Image.file(
                  File(path),
                  fit: BoxFit.contain,
                  errorBuilder:
                      (BuildContext context, Object error, StackTrace? stack) =>
                          const Center(
                    child: Text(
                      'تصویر باز نشد',
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Align(
                alignment: AlignmentDirectional.topEnd,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: IconButton.filledTonal(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SaveStatusLine extends StatelessWidget {
  const _SaveStatusLine({required this.controller, this.readOnly = false});

  final EditorController controller;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    late final IconData icon;
    late final String label;
    late final Color color;
    if (readOnly) {
      icon = Icons.menu_book_rounded;
      label = 'حالت مطالعه • ویرایش غیرفعال است';
      color = theme.colorScheme.onSurfaceVariant;
    } else if (controller.errorMessage != null) {
      icon = Icons.error_outline_rounded;
      label = 'خطا در ذخیره‌سازی';
      color = theme.colorScheme.error;
    } else {
      switch (controller.status) {
        case SaveStatus.saving:
          icon = Icons.sync_rounded;
          label = 'در حال ذخیره…';
          color = AppPalette.blueAccent;
          break;
        case SaveStatus.pending:
          icon = Icons.edit_note_rounded;
          label = 'تغییرات ذخیره می‌شود…';
          color = AppPalette.peachAccent;
          break;
        case SaveStatus.error:
          icon = Icons.error_outline_rounded;
          label = 'خطا در ذخیره‌سازی';
          color = theme.colorScheme.error;
          break;
        case SaveStatus.saved:
        case SaveStatus.idle:
          icon = Icons.check_circle_outline_rounded;
          label = controller.lastSavedAt == null
              ? 'همه‌چیز ذخیره شده'
              : 'ذخیره شد • ${formatRelative(controller.lastSavedAt!)}';
          color = AppPalette.mintAccent;
          break;
      }
    }
    return Row(
      children: <Widget>[
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(color: color),
          ),
        ),
        if (controller.isDirty)
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: AppPalette.peachAccent,
                shape: BoxShape.circle,
              ),
            ),
          ),
      ],
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 14, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: 4),
        Text(label, style: theme.textTheme.labelSmall),
      ],
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.icon, required this.label, this.danger = false});

  final IconData icon;
  final String label;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color color = danger ? theme.colorScheme.error : theme.colorScheme.onSurface;
    return Row(
      children: <Widget>[
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 10),
        Text(label, style: theme.textTheme.bodyMedium?.copyWith(color: color)),
      ],
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.error_outline_rounded, size: 42, color: theme.colorScheme.error),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('تلاش دوباره'),
            ),
          ],
        ),
      ),
    );
  }
}
