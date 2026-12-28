import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:quickdrop/core/app_theme.dart';
import 'package:quickdrop/domain/entities/incoming_transfer_request.dart';
import 'package:quickdrop/presentation/widgets/device_tile.dart';

/// Platform-adaptive approval dialog shown when an incoming transfer arrives.
class IncomingRequestDialog extends StatelessWidget {
  final IncomingTransferRequest request;
  final VoidCallback? onAccept;
  final VoidCallback? onDecline;

  const IncomingRequestDialog({
    super.key,
    required this.request,
    this.onAccept,
    this.onDecline,
  });

  @override
  Widget build(BuildContext context) {
    final macOs = isMacOsStyle(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final palette = macOs ? MacOsPalette.of(context) : null;

    return AlertDialog(
      title: Row(
        children: [
          Icon(
            macOs
                ? DeviceTile.cupertinoIconForDeviceType(
                  request.sender.deviceType,
                )
                : DeviceTile.iconForDeviceType(request.sender.deviceType),
            color: colorScheme.primary,
          ),
          const SizedBox(width: 10),
          const Expanded(child: Text('Incoming Transfer')),
        ],
      ),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              request.sender.name,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '${request.sender.ipAddress} • '
              '${request.items.length} item(s) • '
              '${formatBytes(request.totalSizeBytes)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 200),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(macOs ? 8 : 12),
                  border: Border.all(
                    color:
                        macOs ? palette!.hairline : colorScheme.outlineVariant,
                    width: macOs ? 0.8 : 1,
                  ),
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  itemCount: request.items.length,
                  separatorBuilder: (_, __) => const Divider(height: 12),
                  itemBuilder: (context, index) {
                    final item = request.items[index];
                    final sizeText =
                        item.isDirectory && item.sizeBytes == 0
                            ? 'Folder'
                            : formatBytes(item.sizeBytes);
                    return Row(
                      children: [
                        Icon(
                          item.isDirectory
                              ? (macOs
                                  ? CupertinoIcons.folder_fill
                                  : Icons.folder_outlined)
                              : (macOs
                                  ? CupertinoIcons.doc
                                  : Icons.insert_drive_file_outlined),
                          size: macOs ? 16 : 18,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          sizeText,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: onDecline ?? () => Navigator.of(context).pop(false),
          child: const Text('Decline'),
        ),
        FilledButton(
          onPressed: onAccept ?? () => Navigator.of(context).pop(true),
          child: const Text('Accept'),
        ),
      ],
    );
  }
}
