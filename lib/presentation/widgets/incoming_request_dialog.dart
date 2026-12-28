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
    final ios = isIosStyle(context);
    final apple = macOs || ios;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final palette = macOs ? MacOsPalette.of(context) : null;
    final iosPalette = ios ? IosPalette.of(context) : null;

    if (ios) {
      return CupertinoAlertDialog(
        title: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              DeviceTile.cupertinoIconForDeviceType(request.sender.deviceType),
              color: iosPalette!.accent,
              size: 28,
            ),
            const SizedBox(height: 6),
            const Text('Incoming Transfer'),
          ],
        ),
        content: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                request.sender.name,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: iosPalette.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${request.sender.ipAddress} • '
                '${request.items.length} item(s) • '
                '${formatBytes(request.totalSizeBytes)}',
                style: TextStyle(
                  fontSize: 12,
                  color: iosPalette.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 160),
                child: Material(
                  color: iosPalette.subtleSurface,
                  borderRadius: BorderRadius.circular(10),
                  clipBehavior: Clip.antiAlias,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var index = 0; index < request.items.length; index++) ...[
                          if (index > 0)
                            Divider(
                              height: 10,
                              thickness: 0.5,
                              color: iosPalette.hairline,
                            ),
                          () {
                            final item = request.items[index];
                            final sizeText =
                                item.isDirectory && item.sizeBytes == 0
                                    ? 'Folder'
                                    : formatBytes(item.sizeBytes);
                            return Row(
                              children: [
                                Icon(
                                  item.isDirectory
                                      ? CupertinoIcons.folder_fill
                                      : CupertinoIcons.doc,
                                  size: 15,
                                  color: iosPalette.textSecondary,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    item.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.left,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: iosPalette.textPrimary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  sizeText,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: iosPalette.textSecondary,
                                  ),
                                ),
                              ],
                            );
                          }(),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: onDecline ?? () => Navigator.of(context).pop(false),
            child: const Text('Decline'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: onAccept ?? () => Navigator.of(context).pop(true),
            child: const Text('Accept'),
          ),
        ],
      );
    }

    return AlertDialog(
      title: Row(
        children: [
          Icon(
            apple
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
