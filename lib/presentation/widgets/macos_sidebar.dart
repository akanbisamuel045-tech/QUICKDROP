import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:quickdrop/core/app_theme.dart';
import 'package:window_manager/window_manager.dart';

/// Finder / System Settings-inspired translucent sidebar for macOS QuickDrop.
class MacOsSidebar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final int pendingCount;
  final bool isReceiving;
  final String deviceName;
  final String? localIpAddress;
  final bool enableWindowDrag;

  const MacOsSidebar({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.pendingCount,
    required this.isReceiving,
    required this.deviceName,
    this.localIpAddress,
    this.enableWindowDrag = true,
  });

  @override
  Widget build(BuildContext context) {
    final palette = MacOsPalette.of(context);
    final canDragWindow = enableWindowDrag && !kIsWeb && Platform.isMacOS;
    final trafficLightSpace = const SizedBox(height: 42, width: double.infinity);

    return Container(
      width: 220,
      color: palette.sidebar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          canDragWindow
              ? DragToMoveArea(child: trafficLightSpace)
              : trafficLightSpace,
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 14, 16),
            child: Row(
              children: [
                Icon(
                  CupertinoIcons.bolt_horizontal_circle_fill,
                  size: 22,
                  color: palette.accent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'QuickDrop',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                      color: palette.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const _SidebarSectionLabel(label: 'TRANSFER'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Column(
              children: [
                _MacOsSidebarItem(
                  label: 'Send',
                  icon: CupertinoIcons.paperplane,
                  selectedIcon: CupertinoIcons.paperplane_fill,
                  selected: selectedIndex == 0,
                  onTap: () => onDestinationSelected(0),
                ),
                const SizedBox(height: 2),
                _MacOsSidebarItem(
                  label: 'Receive',
                  icon: CupertinoIcons.arrow_down_circle,
                  selectedIcon: CupertinoIcons.arrow_down_circle_fill,
                  selected: selectedIndex == 1,
                  badgeCount: pendingCount,
                  onTap: () => onDestinationSelected(1),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const _SidebarSectionLabel(label: 'PREFERENCES'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: _MacOsSidebarItem(
              label: 'Settings',
              icon: CupertinoIcons.gear,
              selectedIcon: CupertinoIcons.gear_solid,
              selected: selectedIndex == 2,
              onTap: () => onDestinationSelected(2),
            ),
          ),
          const Spacer(),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: palette.hairline, width: 0.75),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color:
                        isReceiving
                            ? palette.activeGreen
                            : palette.textSecondary.withValues(alpha: 0.55),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        deviceName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: palette.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        isReceiving
                            ? (localIpAddress != null &&
                                    localIpAddress!.isNotEmpty
                                ? 'Visible • $localIpAddress'
                                : 'Visible')
                            : 'Hidden',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: palette.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SidebarSectionLabel extends StatelessWidget {
  final String label;

  const _SidebarSectionLabel({required this.label});

  @override
  Widget build(BuildContext context) {
    final palette = MacOsPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 14, 6),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.4,
          color: palette.textSecondary.withValues(alpha: 0.85),
        ),
      ),
    );
  }
}

class _MacOsSidebarItem extends StatefulWidget {
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final int badgeCount;
  final VoidCallback onTap;

  const _MacOsSidebarItem({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  @override
  State<_MacOsSidebarItem> createState() => _MacOsSidebarItemState();
}

class _MacOsSidebarItemState extends State<_MacOsSidebarItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = MacOsPalette.of(context);
    final background =
        widget.selected
            ? palette.selectedPill
            : _hovered
            ? palette.textPrimary.withValues(alpha: 0.05)
            : Colors.transparent;
    final iconColor = widget.selected ? palette.accent : palette.textSecondary;
    final labelColor = widget.selected ? palette.accent : palette.textPrimary;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(
                widget.selected ? widget.selectedIcon : widget.icon,
                size: 16,
                color: iconColor,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight:
                        widget.selected ? FontWeight.w600 : FontWeight.w500,
                    color: labelColor,
                  ),
                ),
              ),
              if (widget.badgeCount > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: palette.accent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${widget.badgeCount}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

