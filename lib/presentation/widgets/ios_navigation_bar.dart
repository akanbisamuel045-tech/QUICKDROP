import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:quickdrop/core/app_theme.dart';

/// Translucent iOS HIG navigation bar with centered title and hairline border.
class IosNavigationBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final Widget? leading;
  final List<Widget> trailing;

  const IosNavigationBar({
    super.key,
    required this.title,
    this.leading,
    this.trailing = const <Widget>[],
  });

  @override
  Size get preferredSize => const Size.fromHeight(44);

  @override
  Widget build(BuildContext context) {
    final palette = IosPalette.of(context);
    final topPadding = MediaQuery.paddingOf(context).top;

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          height: preferredSize.height + topPadding,
          padding: EdgeInsets.only(top: topPadding, left: 12, right: 12),
          decoration: BoxDecoration(
            color: palette.barBackground,
            border: Border(
              bottom: BorderSide(color: palette.hairline, width: 0.5),
            ),
          ),
          child: NavigationToolbar(
            leading: leading,
            middle: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.4,
                color: palette.textPrimary,
              ),
            ),
            trailing:
                trailing.isEmpty
                    ? null
                    : Row(mainAxisSize: MainAxisSize.min, children: trailing),
            centerMiddle: true,
            middleSpacing: 12,
          ),
        ),
      ),
    );
  }
}

/// Compact Apple-blue icon button sized for [IosNavigationBar].
class IosNavIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  const IosNavIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final palette = IosPalette.of(context);
    return Tooltip(
      message: tooltip,
      child: CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        minSize: 32,
        onPressed: onPressed,
        child: Icon(
          icon,
          size: 21,
          color:
              onPressed != null
                  ? palette.accent
                  : palette.textSecondary.withValues(alpha: 0.5),
        ),
      ),
    );
  }
}

