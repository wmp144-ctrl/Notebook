import 'package:flutter/material.dart';

import 'app_theme.dart';

/// A soft, quiet surface used for cards, panels and empty states.
///
/// The shadow stays very light, the border is a hairline and the radius comes
/// from the design tokens, so every card in the app looks like the same family.
class SoftSurface extends StatefulWidget {
  const SoftSurface({
    super.key,
    required this.child,
    this.color,
    this.padding = const EdgeInsets.all(AppTheme.space16),
    this.radius = AppTheme.radiusCard,
    this.onTap,
    this.selected = false,
    this.hoverable = false,
    this.borderColor,
    this.clip = false,
  });

  final Widget child;
  final Color? color;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;
  final bool selected;
  final bool hoverable;
  final Color? borderColor;
  final bool clip;

  @override
  State<SoftSurface> createState() => _SoftSurfaceState();
}

class _SoftSurfaceState extends State<SoftSurface> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final BorderRadius radius = BorderRadius.circular(widget.radius);
    final Color border = widget.selected
        ? theme.colorScheme.primary
        : widget.hoverable && _hovered
            ? theme.colorScheme.outline
            : widget.borderColor ?? theme.colorScheme.outlineVariant;

    final Widget body = Padding(padding: widget.padding, child: widget.child);

    return MouseRegion(
      onEnter: widget.hoverable
          ? (_) => setState(() => _hovered = true)
          : null,
      onExit:
          widget.hoverable ? (_) => setState(() => _hovered = false) : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: widget.color ?? theme.colorScheme.surface,
          borderRadius: radius,
          border: Border.all(
            color: border,
            width: widget.selected ? 1.8 : 1,
          ),
          boxShadow: widget.selected
              ? null
              : widget.hoverable && _hovered
                  ? AppTheme.hoverShadow(theme.brightness)
                  : AppTheme.softShadow(theme.brightness),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: radius,
          clipBehavior: widget.clip ? Clip.antiAlias : Clip.none,
          child: widget.onTap == null
              ? body
              : InkWell(
                  borderRadius: radius,
                  onTap: widget.onTap,
                  child: body,
                ),
        ),
      ),
    );
  }
}

/// Small rounded label used for media markers, counts and other side info.
class AppBadge extends StatelessWidget {
  const AppBadge({
    super.key,
    required this.icon,
    this.label,
    this.color,
    this.background,
    this.compact = false,
  });

  final IconData icon;
  final String? label;
  final Color? color;
  final Color? background;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color foreground = color ?? theme.colorScheme.onSurfaceVariant;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 5 : 7,
        vertical: compact ? 2 : 3,
      ),
      decoration: BoxDecoration(
        color: background ?? theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppTheme.radiusPill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: compact ? 12 : 14, color: foreground),
          if (label != null) ...<Widget>[
            const SizedBox(width: 4),
            Text(
              label!,
              style: theme.textTheme.labelSmall?.copyWith(color: foreground),
            ),
          ],
        ],
      ),
    );
  }
}

/// Rounded pastel square with an icon. Used for empty states and headers.
class AppIconChip extends StatelessWidget {
  const AppIconChip({
    super.key,
    required this.icon,
    this.size = 44,
    this.tint,
    this.foreground,
  });

  final IconData icon;
  final double size;
  final Color? tint;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tint ?? theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(size * 0.34),
      ),
      child: Icon(
        icon,
        size: size * 0.48,
        color: foreground ?? theme.colorScheme.onPrimaryContainer,
      ),
    );
  }
}

/// Uppercase-style section label with an optional trailing action.
class AppSectionLabel extends StatelessWidget {
  const AppSectionLabel({
    super.key,
    required this.label,
    this.trailing,
    this.actionTooltip,
    this.onAction,
  });

  final String label;
  final Widget? trailing;
  final String? actionTooltip;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(10, 8, 4, 6),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.2,
              ),
            ),
          ),
          if (trailing != null) trailing!,
          if (onAction != null)
            IconButton(
              onPressed: onAction,
              tooltip: actionTooltip,
              iconSize: 16,
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.add_rounded),
            ),
        ],
      ),
    );
  }
}
