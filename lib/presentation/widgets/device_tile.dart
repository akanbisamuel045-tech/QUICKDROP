import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:quickdrop/core/app_theme.dart';
import 'package:quickdrop/domain/entities/discovered_device.dart';

/// List tile displaying a discovered peer with platform icon and selection state.
class DeviceTile extends StatelessWidget {
  final DiscoveredDevice device;
  final bool isSelected;
  final VoidCallback onTap;

  const DeviceTile({
    super.key,
    required this.device,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final macOs = isMacOsStyle(context);
    final ios = isIosStyle(context);
    final apple = macOs || ios;
    final colorScheme = Theme.of(context).colorScheme;
    final macPalette = macOs ? MacOsPalette.of(context) : null;
    final iosPalette = ios ? IosPalette.of(context) : null;
    final radius =
        macOs
            ? 8.0
            : ios
            ? 10.0
            : 12.0;

    final borderColor =
        isSelected
            ? colorScheme.primary
            : (macOs
                ? macPalette!.hairline
                : ios
                ? iosPalette!.hairline
                : colorScheme.outlineVariant);
    final backgroundColor =
        isSelected
            ? (macOs
                ? macPalette!.selectedPill
                : ios
                ? iosPalette!.selectedFill
                : colorScheme.primaryContainer.withValues(alpha: 0.45))
            : colorScheme.surface;

    final content = Container(
      padding: EdgeInsets.symmetric(
        horizontal: macOs ? 10 : 12,
        vertical: macOs ? 8 : 10,
      ),
      decoration: BoxDecoration(
        color: apple ? backgroundColor : null,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: borderColor,
          width:
              isSelected
                  ? (macOs ? 1.2 : 1.4)
                  : (macOs
                      ? 0.8
                      : ios
                      ? 0.5
                      : 1),
        ),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: macOs ? 16 : 20,
            backgroundColor:
                isSelected
                    ? colorScheme.primary
                    : colorScheme.surfaceContainerHighest,
            foregroundColor:
                isSelected
                    ? colorScheme.onPrimary
                    : colorScheme.onSurfaceVariant,
            child: Icon(
              apple
                  ? cupertinoIconForDeviceType(device.deviceType)
                  : iconForDeviceType(device.deviceType),
              size: macOs ? 16 : 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  device.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${device.ipAddress}:${device.port}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (isSelected)
            Icon(
              apple ? CupertinoIcons.check_mark_circled_solid : Icons.check_circle,
              color: colorScheme.primary,
              size: macOs ? 18 : 22,
            ),
        ],
      ),
    );

    if (macOs) {
      return MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: content,
        ),
      );
    }

    if (ios) {
      return GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: content,
      );
    }

    return Material(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: content,
      ),
    );
  }

  /// Returns the Material icon matching a discovered device's platform type.
  static IconData iconForDeviceType(DeviceType type) {
    return switch (type) {
      DeviceType.android => Icons.android,
      DeviceType.ios => Icons.phone_iphone,
      DeviceType.macos => Icons.laptop_mac,
      DeviceType.windows => Icons.desktop_windows,
      DeviceType.unknown => Icons.devices_other,
    };
  }

  /// Returns the Apple-style Cupertino icon matching a device's platform type.
  static IconData cupertinoIconForDeviceType(DeviceType type) {
    return switch (type) {
      DeviceType.android => CupertinoIcons.device_phone_portrait,
      DeviceType.ios => CupertinoIcons.device_phone_portrait,
      DeviceType.macos => CupertinoIcons.device_laptop,
      DeviceType.windows => CupertinoIcons.desktopcomputer,
      DeviceType.unknown => CupertinoIcons.device_desktop,
    };
  }
}
