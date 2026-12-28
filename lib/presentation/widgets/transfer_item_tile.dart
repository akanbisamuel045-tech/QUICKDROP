import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:quickdrop/core/app_theme.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';

/// List tile displaying a queued file or folder with size and remove action.
class TransferItemTile extends StatelessWidget {
  final TransferItem item;
  final VoidCallback onRemove;

  const TransferItemTile({
    super.key,
    required this.item,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final macOs = isMacOsStyle(context);
    final ios = isIosStyle(context);
    final apple = macOs || ios;
    final colorScheme = Theme.of(context).colorScheme;
    final macPalette = macOs ? MacOsPalette.of(context) : null;
    final iosPalette = ios ? IosPalette.of(context) : null;
    final subtitle =
        item.isDirectory && item.sizeBytes == 0
            ? 'Folder'
            : formatBytes(item.sizeBytes);

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: macOs ? 10 : 12,
        vertical: macOs ? 7 : 8,
      ),
      decoration: BoxDecoration(
        color: ios ? iosPalette!.subtleSurface : colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(
          macOs
              ? 8
              : ios
              ? 10
              : 12,
        ),
        border:
            ios
                ? null
                : Border.all(
                  color:
                      macOs ? macPalette!.hairline : colorScheme.outlineVariant,
                  width: macOs ? 0.8 : 1,
                ),
      ),
      child: Row(
        children: [
          Icon(
            item.isDirectory
                ? (apple ? CupertinoIcons.folder_fill : Icons.folder_outlined)
                : (apple
                    ? CupertinoIcons.doc
                    : Icons.insert_drive_file_outlined),
            size: macOs ? 18 : 22,
            color:
                item.isDirectory
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(
              apple ? CupertinoIcons.xmark_circle_fill : Icons.close,
              size: apple ? 18 : 20,
              color:
                  macOs
                      ? macPalette!.textSecondary
                      : ios
                      ? iosPalette!.textSecondary
                      : null,
            ),
            tooltip: 'Remove',
            onPressed: onRemove,
          ),
        ],
      ),
    );
  }
}
