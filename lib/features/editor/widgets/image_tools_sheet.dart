import 'dart:io';

import 'package:flutter/material.dart';

import '../../media/media_service.dart';

enum ImageToolAction { rotateRight, rotateLeft, flipHorizontal, flipVertical, crop }

Future<ImageToolAction?> showImageToolsSheet(
  BuildContext context, {
  required String previewPath,
}) {
  return showModalBottomSheet<ImageToolAction>(
    context: context,
    builder: (BuildContext context) {
      final ThemeData theme = Theme.of(context);
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('ویرایش تصویر', style: theme.textTheme.titleLarge),
              const SizedBox(height: 12),
              Center(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.file(
                    File(previewPath),
                    height: 120,
                    cacheWidth: 480,
                    fit: BoxFit.cover,
                    errorBuilder: (BuildContext context, Object error, StackTrace? stack) =>
                        const SizedBox(height: 120),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: <Widget>[
                  _ActionChip(
                    icon: Icons.rotate_right_rounded,
                    label: 'چرخش راست',
                    onTap: () => Navigator.of(context).pop(ImageToolAction.rotateRight),
                  ),
                  _ActionChip(
                    icon: Icons.rotate_left_rounded,
                    label: 'چرخش چپ',
                    onTap: () => Navigator.of(context).pop(ImageToolAction.rotateLeft),
                  ),
                  _ActionChip(
                    icon: Icons.flip_rounded,
                    label: 'آینه افقی',
                    onTap: () => Navigator.of(context).pop(ImageToolAction.flipHorizontal),
                  ),
                  _ActionChip(
                    icon: Icons.flip_rounded,
                    label: 'آینه عمودی',
                    onTap: () => Navigator.of(context).pop(ImageToolAction.flipVertical),
                    rotated: true,
                  ),
                  _ActionChip(
                    icon: Icons.crop_rounded,
                    label: 'برش',
                    onTap: () => Navigator.of(context).pop(ImageToolAction.crop),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _ActionChip extends StatelessWidget {
  const _ActionChip({
    required this.icon,
    required this.label,
    required this.onTap,
    this.rotated = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool rotated;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              RotatedBox(
                quarterTurns: rotated ? 1 : 0,
                child: Icon(icon, size: 20, color: theme.colorScheme.primary),
              ),
              const SizedBox(width: 8),
              Text(label, style: theme.textTheme.labelLarge),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lets the user drag a rectangle over the image and returns it in pixels.
Future<CropBox?> showCropSheet(
  BuildContext context, {
  required String imagePath,
  required int imageWidth,
  required int imageHeight,
}) {
  return showDialog<CropBox>(
    context: context,
    barrierColor: Colors.black87,
    builder: (BuildContext context) => _CropDialog(
      imagePath: imagePath,
      imageWidth: imageWidth,
      imageHeight: imageHeight,
    ),
  );
}

class _CropDialog extends StatefulWidget {
  const _CropDialog({
    required this.imagePath,
    required this.imageWidth,
    required this.imageHeight,
  });

  final String imagePath;
  final int imageWidth;
  final int imageHeight;

  @override
  State<_CropDialog> createState() => _CropDialogState();
}

class _CropDialogState extends State<_CropDialog> {
  Rect? _selection;
  Offset? _dragStart;
  Size _viewport = Size.zero;

  void _updateSelection(Rect rect) {
    final Rect normalized = Rect.fromLTRB(
      rect.left.clamp(0.0, 1.0),
      rect.top.clamp(0.0, 1.0),
      rect.right.clamp(0.0, 1.0),
      rect.bottom.clamp(0.0, 1.0),
    );
    setState(() {
      _selection = normalized.width < 0.04 || normalized.height < 0.04
          ? null
          : normalized;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final double aspect = widget.imageHeight == 0
        ? 1
        : widget.imageWidth / widget.imageHeight;
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      backgroundColor: Colors.transparent,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Flexible(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: AspectRatio(
                aspectRatio: aspect <= 0 ? 1 : aspect,
                child: LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints constraints) {
                    _viewport = Size(constraints.maxWidth, constraints.maxHeight);
                    final Size size = _viewport;
                    return GestureDetector(
                      onPanStart: (DragStartDetails details) {
                        _dragStart = details.localPosition;
                        _updateSelection(Rect.fromPoints(_dragStart!, _dragStart!));
                      },
                      onPanUpdate: (DragUpdateDetails details) {
                        final Offset? start = _dragStart;
                        if (start == null) return;
                        final Rect rect = Rect.fromPoints(start, details.localPosition);
                        // Convert pixels to 0..1 so the crop is resolution
                        // independent.
                        _updateSelection(
                          Rect.fromLTRB(
                            rect.left / size.width,
                            rect.top / size.height,
                            rect.right / size.width,
                            rect.bottom / size.height,
                          ),
                        );
                      },
                      child: Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          Image.file(
                            File(widget.imagePath),
                            fit: BoxFit.cover,
                            filterQuality: FilterQuality.medium,
                          ),
                          CustomPaint(
                            painter: _CropOverlayPainter(_selection),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            _selection == null
                ? 'روی تصویر بکشید تا کادر برش ساخته شود.'
                : 'کادر انتخاب شد؛ دکمه برش را بزنید.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: Colors.white70),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('انصراف', style: TextStyle(color: Colors.white)),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: _selection == null
                    ? null
                    : () {
                        final Rect rect = _selection!;
                        final int left = (rect.left * widget.imageWidth).round();
                        final int top = (rect.top * widget.imageHeight).round();
                        final int width =
                            (rect.width * widget.imageWidth).round().clamp(1, widget.imageWidth);
                        final int height =
                            (rect.height * widget.imageHeight).round().clamp(1, widget.imageHeight);
                        Navigator.of(context).pop(
                          CropBox(
                            left: left,
                            top: top,
                            width: width,
                            height: height,
                          ),
                        );
                      },
                icon: const Icon(Icons.crop_rounded),
                label: const Text('برش'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CropOverlayPainter extends CustomPainter {
  _CropOverlayPainter(this.selection);

  final Rect? selection;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint scrim = Paint()..color = Colors.black.withOpacity(0.55);
    final Rect? normalized = selection;
    if (normalized == null) {
      canvas.drawRect(Offset.zero & size, scrim);
      return;
    }
    final Rect rect = Rect.fromLTRB(
      normalized.left * size.width,
      normalized.top * size.height,
      normalized.right * size.width,
      normalized.bottom * size.height,
    );
    final Path path = Path()
      ..addRect(Offset.zero & size)
      ..addRect(rect)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(path, scrim);
    final Paint border = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawRect(rect, border);
  }

  @override
  bool shouldRepaint(_CropOverlayPainter oldDelegate) =>
      oldDelegate.selection != selection;
}
