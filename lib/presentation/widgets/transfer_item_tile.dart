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
    final colorScheme = Theme.of(context).colorScheme;
    final palette = macOs ? MacOsPalette.of(context) : null;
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
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(macOs ? 8 : 12),
        border: Border.all(
          color: macOs ? palette!.hairline : colorScheme.outlineVariant,
          width: macOs ? 0.8 : 1,
        ),
      ),
      child: Row(
        children: [
          Icon(
            item.isDirectory
                ? (macOs ? CupertinoIcons.folder_fill : Icons.folder_outlined)
                : (macOs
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
              macOs ? CupertinoIcons.xmark_circle_fill : Icons.close,
              size: macOs ? 17 : 20,
              color: macOs ? palette!.textSecondary : null,
            ),
            tooltip: 'Remove',
            onPressed: onRemove,
          ),
        ],
      ),
    );
  }
}
