import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_palette.dart';
import '../../data/media/media_store.dart';
import 'image_ops.dart';
import 'media_service.dart';

/// What the user did in the editor. `crop` is null when the full picture is
/// kept. The rectangle is in pixels of the picture after rotation.
class ImageEditResult {
  const ImageEditResult({
    required this.quarterTurns,
    required this.flipHorizontal,
    required this.flipVertical,
    required this.crop,
    required this.adjust,
  });

  final int quarterTurns;
  final bool flipHorizontal;
  final bool flipVertical;
  final CropRegion? crop;
  final ColorAdjust adjust;

  bool get isEmpty =>
      quarterTurns % 4 == 0 &&
      !flipHorizontal &&
      !flipVertical &&
      crop == null &&
      adjust.isDefault;
}

/// Opens the full-screen picture editor.
Future<ImageEditResult?> openImageEditor(
  BuildContext context, {
  required String imagePath,
  required MediaSize imageSize,
}) {
  return Navigator.of(context).push<ImageEditResult>(
    MaterialPageRoute<ImageEditResult>(
      fullscreenDialog: true,
      builder: (BuildContext context) => ImageEditorPage(
        imagePath: imagePath,
        imageSize: imageSize,
      ),
    ),
  );
}

enum _Tool { transform, crop, color }

enum _Handle {
  none,
  move,
  draw,
  topLeft,
  top,
  topRight,
  right,
  bottomRight,
  bottom,
  bottomLeft,
  left,
}

class ImageEditorPage extends StatefulWidget {
  const ImageEditorPage({
    super.key,
    required this.imagePath,
    required this.imageSize,
  });

  final String imagePath;

  /// Size of the picture as the screen shows it (EXIF rotation applied).
  final MediaSize imageSize;

  @override
  State<ImageEditorPage> createState() => _ImageEditorPageState();
}

class _ImageEditorPageState extends State<ImageEditorPage> {
  static const double _handleHit = 26;
  static const double _minCrop = 40;

  int _quarterTurns = 0;
  bool _flipH = false;
  bool _flipV = false;
  Rect _crop = const Rect.fromLTRB(0, 0, 1, 1);
  ColorAdjust _adjust = const ColorAdjust();
  _Tool _tool = _Tool.transform;
  double? _aspect;
  _Handle _handle = _Handle.none;
  Rect _startRect = Rect.zero;
  Offset _startPoint = Offset.zero;
  Rect _imageRect = Rect.zero;

  Size get _rotatedSize {
    final Size base = Size(
      widget.imageSize.width.toDouble(),
      widget.imageSize.height.toDouble(),
    );
    if (base.width <= 0 || base.height <= 0) return const Size(1, 1);
    return _quarterTurns.isOdd ? Size(base.height, base.width) : base;
  }

  bool get _hasChanges =>
      _quarterTurns % 4 != 0 ||
      _flipH ||
      _flipV ||
      _crop != const Rect.fromLTRB(0, 0, 1, 1) ||
      !_adjust.isDefault;

  void _rotate(int turns) {
    setState(() {
      _quarterTurns = (_quarterTurns + turns) % 4;
      if (_quarterTurns < 0) _quarterTurns += 4;
      // Crop coordinates belong to the old orientation.
      _crop = const Rect.fromLTRB(0, 0, 1, 1);
    });
  }

  void _flip({required bool horizontal}) {
    setState(() {
      if (horizontal) {
        _flipH = !_flipH;
        _crop = Rect.fromLTRB(1 - _crop.right, _crop.top, 1 - _crop.left, _crop.bottom);
      } else {
        _flipV = !_flipV;
        _crop = Rect.fromLTRB(_crop.left, 1 - _crop.bottom, _crop.right, 1 - _crop.top);
      }
    });
  }

  void _reset() {
    setState(() {
      _quarterTurns = 0;
      _flipH = false;
      _flipV = false;
      _crop = const Rect.fromLTRB(0, 0, 1, 1);
      _adjust = const ColorAdjust();
      _aspect = null;
    });
  }

  Rect _cropPixels() => Rect.fromLTRB(
        _imageRect.left + _crop.left * _imageRect.width,
        _imageRect.top + _crop.top * _imageRect.height,
        _imageRect.left + _crop.right * _imageRect.width,
        _imageRect.top + _crop.bottom * _imageRect.height,
      );

  void _setCropPixels(Rect rect) {
    final Rect bounded = Rect.fromLTRB(
      rect.left.clamp(_imageRect.left, _imageRect.right),
      rect.top.clamp(_imageRect.top, _imageRect.bottom),
      rect.right.clamp(_imageRect.left, _imageRect.right),
      rect.bottom.clamp(_imageRect.top, _imageRect.bottom),
    );
    if (bounded.width < 8 || bounded.height < 8) return;
    setState(() {
      _crop = Rect.fromLTRB(
        (bounded.left - _imageRect.left) / _imageRect.width,
        (bounded.top - _imageRect.top) / _imageRect.height,
        (bounded.right - _imageRect.left) / _imageRect.width,
        (bounded.bottom - _imageRect.top) / _imageRect.height,
      );
    });
  }

  void _setAspect(double? aspect) {
    setState(() {
      _aspect = aspect;
      if (aspect == null) return;
      // Fit the current selection into the new ratio, centred in the picture.
      final double imageRatio = _imageRect.width / _imageRect.height;
      final double normalizedRatio = aspect / imageRatio;
      double width = _crop.width;
      double height = width / normalizedRatio;
      if (height > 1) {
        height = 1;
        width = height * normalizedRatio;
      }
      final double centerX = _crop.center.dx;
      final double centerY = _crop.center.dy;
      final double left = (centerX - width / 2).clamp(0.0, 1 - width);
      final double top = (centerY - height / 2).clamp(0.0, 1 - height);
      _crop = Rect.fromLTWH(left, top, width, height);
    });
  }

  _Handle _hitTest(Offset point) {
    final Rect rect = _cropPixels();
    bool near(Offset a) => (point - a).distance <= _handleHit;
    if (near(rect.topLeft)) return _Handle.topLeft;
    if (near(rect.topRight)) return _Handle.topRight;
    if (near(rect.bottomLeft)) return _Handle.bottomLeft;
    if (near(rect.bottomRight)) return _Handle.bottomRight;
    if ((point - Offset(rect.center.dx, rect.top)).distance <= _handleHit - 6) {
      return _Handle.top;
    }
    if ((point - Offset(rect.center.dx, rect.bottom)).distance <= _handleHit - 6) {
      return _Handle.bottom;
    }
    if ((point - Offset(rect.left, rect.center.dy)).distance <= _handleHit - 6) {
      return _Handle.left;
    }
    if ((point - Offset(rect.right, rect.center.dy)).distance <= _handleHit - 6) {
      return _Handle.right;
    }
    if (rect.contains(point)) return _Handle.move;
    return _Handle.none;
  }

  void _onPanStart(DragStartDetails details) {
    if (_tool != _Tool.crop) return;
    final Offset point = details.localPosition;
    final _Handle hit = _hitTest(point);
    if (hit == _Handle.none) {
      _handle = _Handle.draw;
      _startPoint = point;
      _startRect = _cropPixels();
      return;
    }
    _handle = hit;
    _startPoint = point;
    _startRect = _cropPixels();
  }

  void _onPanUpdate(DragUpdateDetails details) {
    if (_tool != _Tool.crop || _handle == _Handle.none) return;
    final Offset point = details.localPosition;
    final Rect start = _startRect;
    if (_handle == _Handle.draw) {
      Rect rect = Rect.fromPoints(_startPoint, point);
      rect = _fitAspect(rect, fromTopLeft: point.dx < _startPoint.dx, fromTop: point.dy < _startPoint.dy);
      _setCropPixels(rect);
      return;
    }
    if (_handle == _Handle.move) {
      final Offset delta = point - _startPoint;
      final Rect moved = start.shift(delta);
      final double dx = moved.left < _imageRect.left
          ? _imageRect.left - moved.left
          : moved.right > _imageRect.right
              ? _imageRect.right - moved.right
              : 0;
      final double dy = moved.top < _imageRect.top
          ? _imageRect.top - moved.top
          : moved.bottom > _imageRect.bottom
              ? _imageRect.bottom - moved.bottom
              : 0;
      _setCropPixels(moved.shift(Offset(dx, dy)));
      return;
    }
    double left = start.left;
    double top = start.top;
    double right = start.right;
    double bottom = start.bottom;
    switch (_handle) {
      case _Handle.topLeft:
        left = point.dx;
        top = point.dy;
        break;
      case _Handle.top:
        top = point.dy;
        break;
      case _Handle.topRight:
        right = point.dx;
        top = point.dy;
        break;
      case _Handle.right:
        right = point.dx;
        break;
      case _Handle.bottomRight:
        right = point.dx;
        bottom = point.dy;
        break;
      case _Handle.bottom:
        bottom = point.dy;
        break;
      case _Handle.bottomLeft:
        left = point.dx;
        bottom = point.dy;
        break;
      case _Handle.left:
        left = point.dx;
        break;
      default:
        break;
    }
    left = left.clamp(_imageRect.left, start.right - _minCrop);
    right = right.clamp(start.left + _minCrop, _imageRect.right);
    top = top.clamp(_imageRect.top, start.bottom - _minCrop);
    bottom = bottom.clamp(start.top + _minCrop, _imageRect.bottom);
    Rect rect = Rect.fromLTRB(left, top, right, bottom);
    if (_aspect != null) {
      final bool anchorRight = _handle == _Handle.topLeft ||
          _handle == _Handle.left ||
          _handle == _Handle.bottomLeft;
      final bool anchorBottom = _handle == _Handle.topLeft ||
          _handle == _Handle.top ||
          _handle == _Handle.topRight;
      rect = _withAspect(
        rect,
        anchorRight: anchorRight,
        anchorBottom: anchorBottom,
      );
    }
    _setCropPixels(rect);
  }

  /// Adds the locked ratio to a rectangle made by dragging from [fromTopLeft].
  Rect _fitAspect(Rect rect, {required bool fromTopLeft, required bool fromTop}) {
    final double? aspect = _aspect;
    if (aspect == null) return rect;
    final double imageRatio = _imageRect.width / _imageRect.height;
    final double normalized = aspect / imageRatio;
    double width = math.max(rect.width, 12);
    double height = width / normalized;
    if (height < 12) {
      height = 12;
      width = height * normalized;
    }
    final double anchorX = fromTopLeft ? rect.right : rect.left;
    final double anchorY = fromTop ? rect.bottom : rect.top;
    final double left = fromTopLeft ? anchorX - width : anchorX;
    final double top = fromTop ? anchorY - height : anchorY;
    return Rect.fromLTWH(left, top, width, height);
  }

  Rect _withAspect(
    Rect rect, {
    required bool anchorRight,
    required bool anchorBottom,
  }) {
    final double? aspect = _aspect;
    if (aspect == null) return rect;
    final double imageRatio = _imageRect.width / _imageRect.height;
    final double normalized = aspect / imageRatio;
    double width = rect.width;
    double height = width / normalized;
    if (height > _imageRect.height) {
      height = _imageRect.height;
      width = height * normalized;
    }
    if (width > _imageRect.width) {
      width = _imageRect.width;
      height = width / normalized;
    }
    final double anchorX = anchorRight ? rect.right : rect.left;
    final double anchorY = anchorBottom ? rect.bottom : rect.top;
    final double left = anchorRight ? anchorX - width : anchorX;
    final double top = anchorBottom ? anchorY - height : anchorY;
    return Rect.fromLTWH(left, top, width, height);
  }

  void _save() {
    if (!_hasChanges) {
      Navigator.of(context).pop();
      return;
    }
    CropRegion? crop;
    final Rect normalized = _crop;
    if (normalized.left > 0.001 ||
        normalized.top > 0.001 ||
        normalized.right < 0.999 ||
        normalized.bottom < 0.999) {
      crop = CropRegion(
        left: normalized.left.clamp(0.0, 0.99),
        top: normalized.top.clamp(0.0, 0.99),
        width: normalized.width.clamp(0.01, 1.0),
        height: normalized.height.clamp(0.01, 1.0),
      );
    }
    Navigator.of(context).pop(
      ImageEditResult(
        quarterTurns: _quarterTurns,
        flipHorizontal: _flipH,
        flipVertical: _flipV,
        crop: crop,
        adjust: _adjust,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('ویرایش تصویر'),
        actions: <Widget>[
          IconButton(
            onPressed: _hasChanges ? _reset : null,
            icon: const Icon(Icons.restart_alt_rounded),
            tooltip: 'بازنشانی',
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.check_rounded),
              label: const Text('ذخیره'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Expanded(child: _buildStage(context)),
            _buildToolBar(context),
          ],
        ),
      ),
    );
  }

  Widget _buildStage(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final Size rotated = _rotatedSize;
        final double maxWidth = math.max(1, constraints.maxWidth - 24);
        final double maxHeight = math.max(1, constraints.maxHeight - 16);
        final double scale =
            math.min(maxWidth / rotated.width, maxHeight / rotated.height);
        final double width = rotated.width * scale;
        final double height = rotated.height * scale;
        _imageRect = Rect.fromLTWH(
          (constraints.maxWidth - width) / 2,
          (constraints.maxHeight - height) / 2,
          width,
          height,
        );

        final bool odd = _quarterTurns.isOdd;
        final Widget picture = SizedBox(
          width: width,
          height: height,
          child: ClipRect(
            child: ColorFiltered(
              colorFilter: ColorFilter.matrix(_adjust.matrix()),
              child: Transform.flip(
                flipX: _flipH,
                flipY: _flipV,
                child: RotatedBox(
                  quarterTurns: _quarterTurns % 4,
                  child: SizedBox(
                    width: odd ? height : width,
                    height: odd ? width : height,
                    child: Image.file(
                      File(widget.imagePath),
                      fit: BoxFit.fill,
                      cacheWidth: 1600,
                      filterQuality: FilterQuality.medium,
                      errorBuilder: (
                        BuildContext context,
                        Object error,
                        StackTrace? stack,
                      ) =>
                          const ColoredBox(
                        color: Color(0xFF1D1C28),
                        child: Center(
                          child: Text(
                            'این تصویر باز نمی‌شود',
                            style: TextStyle(color: Colors.white70),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        return GestureDetector(
          onPanStart: _onPanStart,
          onPanUpdate: _onPanUpdate,
          onPanEnd: (_) => _handle = _Handle.none,
          child: Stack(
            children: <Widget>[
              Positioned.fromRect(rect: _imageRect, child: picture),
              Positioned.fill(
                child: CustomPaint(
                  painter: _CropOverlayPainter(
                    imageRect: _imageRect,
                    crop: _crop,
                    active: _tool == _Tool.crop,
                  ),
                ),
              ),
              if (_tool == _Tool.crop)
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 8,
                  child: Text(
                    'کادر را بکشید یا گوشه‌ها را جابه‌جا کنید.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Colors.white70,
                        ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildToolBar(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      color: const Color(0xFF14131C),
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _buildToolPanel(context),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: <Widget>[
              _ToolTab(
                icon: Icons.rotate_90_degrees_ccw_rounded,
                label: 'چرخش',
                selected: _tool == _Tool.transform,
                onTap: () => setState(() => _tool = _Tool.transform),
              ),
              _ToolTab(
                icon: Icons.crop_rounded,
                label: 'برش',
                selected: _tool == _Tool.crop,
                onTap: () => setState(() => _tool = _Tool.crop),
              ),
              _ToolTab(
                icon: Icons.tune_rounded,
                label: 'رنگ و نور',
                selected: _tool == _Tool.color,
                onTap: () => setState(() => _tool = _Tool.color),
              ),
            ],
          ),
          if (_handle == _Handle.none && _tool != _Tool.crop)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'تغییرها با دکمه ذخیره روی فایل اصلی اعمال می‌شوند.',
                style: theme.textTheme.labelSmall?.copyWith(color: Colors.white38),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildToolPanel(BuildContext context) {
    switch (_tool) {
      case _Tool.transform:
        return _IconBar(
          children: <Widget>[
            _IconButton(
              icon: Icons.rotate_left_rounded,
              label: 'چرخش چپ',
              onTap: () => _rotate(3),
            ),
            _IconButton(
              icon: Icons.rotate_right_rounded,
              label: 'چرخش راست',
              onTap: () => _rotate(1),
            ),
            _IconButton(
              icon: Icons.flip_rounded,
              label: 'آینه افقی',
              active: _flipH,
              onTap: () => _flip(horizontal: true),
            ),
            _IconButton(
              icon: Icons.flip_rounded,
              label: 'آینه عمودی',
              rotated: true,
              active: _flipV,
              onTap: () => _flip(horizontal: false),
            ),
          ],
        );
      case _Tool.crop:
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: <Widget>[
              _RatioChip(
                label: 'آزاد',
                selected: _aspect == null,
                onTap: () => _setAspect(null),
              ),
              _RatioChip(
                label: '۱:۱',
                selected: _aspect == 1,
                onTap: () => _setAspect(1),
              ),
              _RatioChip(
                label: '۴:۳',
                selected: _aspect == 4 / 3,
                onTap: () => _setAspect(4 / 3),
              ),
              _RatioChip(
                label: '۳:۴',
                selected: _aspect == 3 / 4,
                onTap: () => _setAspect(3 / 4),
              ),
              _RatioChip(
                label: '۱۶:۹',
                selected: _aspect == 16 / 9,
                onTap: () => _setAspect(16 / 9),
              ),
              _RatioChip(
                label: 'کادر کامل',
                selected: false,
                onTap: () => setState(() {
                  _aspect = null;
                  _crop = const Rect.fromLTRB(0, 0, 1, 1);
                }),
              ),
            ],
          ),
        );
      case _Tool.color:
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _AdjustSlider(
                label: 'روشنایی',
                value: _adjust.brightness,
                onChanged: (double value) => setState(
                  () => _adjust = _adjust.copyWith(brightness: value),
                ),
              ),
              _AdjustSlider(
                label: 'کنتراست',
                value: _adjust.contrast,
                onChanged: (double value) => setState(
                  () => _adjust = _adjust.copyWith(contrast: value),
                ),
              ),
              _AdjustSlider(
                label: 'اشباع رنگ',
                value: _adjust.saturation,
                onChanged: (double value) => setState(
                  () => _adjust = _adjust.copyWith(saturation: value),
                ),
              ),
            ],
          ),
        );
    }
  }
}

class _CropOverlayPainter extends CustomPainter {
  _CropOverlayPainter({
    required this.imageRect,
    required this.crop,
    required this.active,
  });

  final Rect imageRect;
  final Rect crop;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect rect = Rect.fromLTRB(
      imageRect.left + crop.left * imageRect.width,
      imageRect.top + crop.top * imageRect.height,
      imageRect.left + crop.right * imageRect.width,
      imageRect.top + crop.bottom * imageRect.height,
    );
    final Paint scrim = Paint()..color = Colors.black.withOpacity(0.55);
    final Path outside = Path()
      ..addRect(imageRect)
      ..addRect(rect)
      ..fillType = PathFillType.evenOdd;
    canvas.save();
    canvas.clipRect(imageRect);
    canvas.drawPath(outside, scrim);
    canvas.restore();

    if (!active) return;

    final Paint border = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawRect(rect, border);

    final Paint grid = Paint()
      ..color = Colors.white.withOpacity(0.35)
      ..strokeWidth = 1;
    for (int i = 1; i < 3; i++) {
      final double dx = rect.left + rect.width * i / 3;
      final double dy = rect.top + rect.height * i / 3;
      canvas.drawLine(Offset(dx, rect.top), Offset(dx, rect.bottom), grid);
      canvas.drawLine(Offset(rect.left, dy), Offset(rect.right, dy), grid);
    }

    final Paint handle = Paint()..color = Colors.white;
    final List<Offset> corners = <Offset>[
      rect.topLeft,
      rect.topRight,
      rect.bottomLeft,
      rect.bottomRight,
      Offset(rect.center.dx, rect.top),
      Offset(rect.center.dx, rect.bottom),
      Offset(rect.left, rect.center.dy),
      Offset(rect.right, rect.center.dy),
    ];
    for (final Offset point in corners) {
      canvas.drawCircle(point, 5, Paint()..color = AppPalette.violet);
      canvas.drawCircle(
        point,
        5,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
      canvas.drawCircle(point, 1.5, handle);
    }
  }

  @override
  bool shouldRepaint(_CropOverlayPainter oldDelegate) =>
      oldDelegate.crop != crop ||
      oldDelegate.imageRect != imageRect ||
      oldDelegate.active != active;
}

class _ToolTab extends StatelessWidget {
  const _ToolTab({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color color = selected ? AppPalette.violet : Colors.white60;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, color: color, size: 24),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(color: color, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

class _IconBar extends StatelessWidget {
  const _IconBar({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(children: children),
    );
  }
}

class _IconButton extends StatelessWidget {
  const _IconButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.rotated = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool rotated;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              RotatedBox(
                quarterTurns: rotated ? 1 : 0,
                child: Icon(
                  icon,
                  size: 22,
                  color: active ? AppPalette.violet : Colors.white70,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  color: active ? AppPalette.violet : Colors.white70,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RatioChip extends StatelessWidget {
  const _RatioChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
        showCheckmark: false,
        selectedColor: AppPalette.violet,
        backgroundColor: const Color(0xFF262537),
        labelStyle: TextStyle(
          color: selected ? Colors.white : Colors.white70,
          fontSize: 12,
        ),
        side: BorderSide(
          color: selected ? AppPalette.violet : Colors.white24,
        ),
      ),
    );
  }
}

class _AdjustSlider extends StatelessWidget {
  const _AdjustSlider({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        SizedBox(
          width: 78,
          child: Text(
            label,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
              activeTrackColor: AppPalette.violet,
              inactiveTrackColor: Colors.white24,
              thumbColor: Colors.white,
            ),
            child: Slider(
              value: value,
              min: -1,
              max: 1,
              divisions: 40,
              onChanged: onChanged,
            ),
          ),
        ),
        SizedBox(
          width: 44,
          child: Text(
            '${(value * 100).round()}',
            textAlign: TextAlign.end,
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          ),
        ),
      ],
    );
  }
}
