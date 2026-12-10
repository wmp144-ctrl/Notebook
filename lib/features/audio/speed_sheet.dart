import 'package:flutter/material.dart';

import '../../core/utils/formatting.dart';
import 'audio_hub.dart';

/// Opens the playback speed control. The change applies at once and the sheet
/// stays open, so the user can hear the result while moving the slider.
Future<void> showPlaybackSpeedSheet(BuildContext context, AudioHub hub) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (BuildContext context) => _PlaybackSpeedSheet(hub: hub),
  );
}

/// A small button that shows the current speed and opens the sheet.
class PlaybackSpeedButton extends StatelessWidget {
  const PlaybackSpeedButton({super.key, required this.hub});

  final AudioHub hub;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AnimatedBuilder(
      animation: hub,
      builder: (BuildContext context, Widget? child) {
        return Tooltip(
          message: 'سرعت پخش',
          child: TextButton.icon(
            onPressed: () => showPlaybackSpeedSheet(context, hub),
            icon: const Icon(Icons.speed_rounded, size: 18),
            label: Text(
              formatPlaybackSpeed(hub.speed),
              style: theme.textTheme.labelLarge,
            ),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
          ),
        );
      },
    );
  }
}

class _PlaybackSpeedSheet extends StatefulWidget {
  const _PlaybackSpeedSheet({required this.hub});

  final AudioHub hub;

  @override
  State<_PlaybackSpeedSheet> createState() => _PlaybackSpeedSheetState();
}

class _PlaybackSpeedSheetState extends State<_PlaybackSpeedSheet> {
  static const List<double> _presets = <double>[0.5, 1.0, 1.5, 2.0, 2.5, 3.0];

  late double _value = snapPlaybackSpeed(widget.hub.speed);

  void _apply(double value) {
    final double next = snapPlaybackSpeed(value);
    setState(() => _value = next);
    widget.hub.setSpeed(next);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.speed_rounded, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text('سرعت پخش', style: theme.textTheme.titleMedium),
                const Spacer(),
                Text(
                  formatPlaybackSpeed(_value),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Slider(
              value: _value,
              min: minPlaybackSpeed,
              max: maxPlaybackSpeed,
              divisions:
                  ((maxPlaybackSpeed - minPlaybackSpeed) / playbackSpeedStep).round(),
              label: formatPlaybackSpeed(_value),
              onChanged: _apply,
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text(formatPlaybackSpeed(minPlaybackSpeed),
                    style: theme.textTheme.labelSmall),
                Text(formatPlaybackSpeed(maxPlaybackSpeed),
                    style: theme.textTheme.labelSmall),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final double preset in _presets)
                  ChoiceChip(
                    label: Text(formatPlaybackSpeed(preset)),
                    selected: _value == preset,
                    onSelected: (_) => _apply(preset),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'سرعت از ۰٫۵ تا ۳ برابر تغییر می‌کند، با گام ۰٫۱.',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
