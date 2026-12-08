import 'package:flutter/material.dart';

enum InsertAction {
  paragraph,
  heading1,
  heading2,
  heading3,
  bulletList,
  numberedList,
  quote,
  divider,
  imageGallery,
  imageCamera,
  videoGallery,
  videoCamera,
  audioFile,
  recordAudio,
}

/// Bottom sheet that lists every block the editor can create.
Future<InsertAction?> showBlockInsertSheet(
  BuildContext context, {
  required bool cameraSupported,
  required bool inMediaBlock,
}) {
  return showModalBottomSheet<InsertAction>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext context) {
      final ThemeData theme = Theme.of(context);
      final List<_InsertItem> textItems = <_InsertItem>[
        const _InsertItem(InsertAction.paragraph, 'متن', Icons.notes_rounded),
        const _InsertItem(InsertAction.heading1, 'عنوان ۱', Icons.title_rounded),
        const _InsertItem(InsertAction.heading2, 'عنوان ۲', Icons.text_fields_rounded),
        const _InsertItem(InsertAction.heading3, 'عنوان ۳', Icons.short_text_rounded),
        const _InsertItem(
          InsertAction.bulletList,
          'لیست نشانه‌دار',
          Icons.format_list_bulleted_rounded,
        ),
        const _InsertItem(
          InsertAction.numberedList,
          'لیست شماره‌ای',
          Icons.format_list_numbered_rounded,
        ),
        const _InsertItem(InsertAction.quote, 'نقل‌قول', Icons.format_quote_rounded),
        const _InsertItem(InsertAction.divider, 'جداکننده', Icons.horizontal_rule_rounded),
      ];
      final List<_InsertItem> mediaItems = <_InsertItem>[
        const _InsertItem(InsertAction.imageGallery, 'تصویر از گالری', Icons.photo_library_outlined),
        if (cameraSupported)
          const _InsertItem(InsertAction.imageCamera, 'ثبت عکس', Icons.photo_camera_outlined),
        const _InsertItem(InsertAction.videoGallery, 'ویدئو از دستگاه', Icons.video_library_outlined),
        if (cameraSupported)
          const _InsertItem(InsertAction.videoCamera, 'ضبط ویدئو', Icons.videocam_outlined),
        const _InsertItem(InsertAction.audioFile, 'فایل صوتی', Icons.audio_file_outlined),
        const _InsertItem(InsertAction.recordAudio, 'ضبط صدا', Icons.mic_none_rounded),
      ];

      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  inMediaBlock ? 'جایگزینی رسانه' : 'افزودن بلوک',
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  inMediaBlock
                      ? 'یک فایل تازه انتخاب کنید تا جای فایل فعلی بنشیند.'
                      : 'هر جا که لازم است متن، تصویر، صدا و ویدئو را کنار هم بچینید.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 18),
                if (!inMediaBlock) ...<Widget>[
                  Text('متن و ساختار', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 10),
                  _InsertGrid(items: textItems),
                  const SizedBox(height: 18),
                ],
                Text(inMediaBlock ? 'فایل تازه' : 'رسانه', style: theme.textTheme.titleSmall),
                const SizedBox(height: 10),
                _InsertGrid(items: mediaItems),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _InsertGrid extends StatelessWidget {
  const _InsertGrid({required this.items});

  final List<_InsertItem> items;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final int columns = constraints.maxWidth > 560 ? 4 : 3;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: items.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.05,
          ),
          itemBuilder: (BuildContext context, int index) {
            final _InsertItem item = items[index];
            return _InsertTile(item: item);
          },
        );
      },
    );
  }
}

class _InsertTile extends StatelessWidget {
  const _InsertTile({required this.item});

  final _InsertItem item;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.of(context).pop(item.action),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(item.icon, size: 24, color: theme.colorScheme.primary),
              const SizedBox(height: 8),
              Text(
                item.label,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: theme.textTheme.labelMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InsertItem {
  const _InsertItem(this.action, this.label, this.icon);

  final InsertAction action;
  final String label;
  final IconData icon;
}
