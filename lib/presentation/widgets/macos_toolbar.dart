import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:quickdrop/core/app_theme.dart';
import 'package:window_manager/window_manager.dart';

/// Unified macOS-style window toolbar with hairline divider and window dragging.
class MacOsToolbar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final bool enableWindowDrag;

  const MacOsToolbar({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const <Widget>[],
    this.enableWindowDrag = true,
  });

  @override
  Size get preferredSize => const Size.fromHeight(52);

  @override
  Widget build(BuildContext context) {
    final palette = MacOsPalette.of(context);
    final canDragWindow = enableWindowDrag && !kIsWeb && Platform.isMacOS;

    final titleArea = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.2,
            color: palette.textPrimary,
          ),
        ),
        if (subtitle != null && subtitle!.isNotEmpty)
          Text(
            subtitle!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: palette.textSecondary),
          ),
      ],
    );

    final draggableTitle =
        canDragWindow ? DragToMoveArea(child: titleArea) : titleArea;

    return Container(
      height: preferredSize.height,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        color: palette.canvas,
        border: Border(
          bottom: BorderSide(color: palette.hairline, width: 0.75),
        ),
      ),
      child: Row(
        children: [
          Expanded(child: draggableTitle),
          if (actions.isNotEmpty) ...[
            const SizedBox(width: 8),
            Row(mainAxisSize: MainAxisSize.min, children: actions),
          ],
        ],
      ),
    );
  }
}

/// Compact hoverable icon button matching macOS unified toolbar proportions.
class MacOsToolbarIconButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  const MacOsToolbarIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  State<MacOsToolbarIconButton> createState() => _MacOsToolbarIconButtonState();
}

class _MacOsToolbarIconButtonState extends State<MacOsToolbarIconButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = MacOsPalette.of(context);
    final enabled = widget.onPressed != null;

    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onPressed,
          behavior: HitTestBehavior.opaque,
          child: Container(
            width: 30,
            height: 28,
            decoration: BoxDecoration(
              color:
                  _hovered && enabled
                      ? palette.textPrimary.withValues(alpha: 0.08)
                      : Colors.transparent,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Icon(
              widget.icon,
              size: 16,
              color:
                  enabled
                      ? palette.textPrimary
                      : palette.textSecondary.withValues(alpha: 0.5),
            ),
          ),
        ),
      ),
    );
  }
}

