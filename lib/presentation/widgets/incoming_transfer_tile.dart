import 'package:flutter/material.dart';
import 'package:quickdrop/core/app_theme.dart';
import 'package:quickdrop/domain/entities/incoming_transfer_request.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';
import 'package:quickdrop/presentation/widgets/device_tile.dart';

/// Queue tile displaying an [IncomingTransferRequest] with status and actions.
class IncomingTransferTile extends StatelessWidget {
  final IncomingTransferRequest request;
  final VoidCallback? onTap;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  const IncomingTransferTile({
    super.key,
    required this.request,
    this.onTap,
    required this.onAccept,
    required this.onDecline,
  });

  @override
  Widget build(BuildContext context) {
    final macOs = isMacOsStyle(context);
    final ios = isIosStyle(context);
    final apple = macOs || ios;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final macPalette = macOs ? MacOsPalette.of(context) : null;
    final iosPalette = ios ? IosPalette.of(context) : null;
    final badgeStyle = _badgeStyleForStatus(request.status, colorScheme);
    final percentage = (request.progress * 100).round();

    final tile = Container(
      padding: const EdgeInsets.all(12),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: macOs ? 16 : 18,
                backgroundColor: colorScheme.surfaceContainerHighest,
                foregroundColor: colorScheme.onSurfaceVariant,
                child: Icon(
                  apple
                      ? DeviceTile.cupertinoIconForDeviceType(
                        request.sender.deviceType,
                      )
                      : DeviceTile.iconForDeviceType(request.sender.deviceType),
                  size: macOs ? 16 : 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      request.sender.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${request.items.length} item(s) • '
                      '${formatBytes(request.totalSizeBytes)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: badgeStyle.background,
                  borderRadius: BorderRadius.circular(macOs ? 6 : 12),
                ),
                child: Text(
                  badgeStyle.label,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: badgeStyle.foreground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (request.status == TransferStatus.transferring) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(apple ? 4 : 0),
              child: LinearProgressIndicator(
                value: request.progress,
                minHeight: apple ? 5 : 4,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '$percentage%',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (request.status == TransferStatus.awaitingApproval) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: onDecline,
                  child: const Text('Decline'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: onAccept,
                  child: const Text('Accept'),
                ),
              ],
            ),
          ],
        ],
      ),
    );

    if (onTap == null) return tile;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: tile,
    );
  }

  static _StatusBadgeStyle _badgeStyleForStatus(
    TransferStatus status,
    ColorScheme colorScheme,
  ) {
    return switch (status) {
      TransferStatus.pending => _StatusBadgeStyle(
        label: 'Pending',
        background: colorScheme.surfaceContainerHighest,
        foreground: colorScheme.onSurfaceVariant,
      ),
      TransferStatus.awaitingApproval => _StatusBadgeStyle(
        label: 'Awaiting Approval',
        background: colorScheme.tertiaryContainer,
        foreground: colorScheme.onTertiaryContainer,
      ),
      TransferStatus.transferring => _StatusBadgeStyle(
        label: 'Transferring',
        background: colorScheme.primaryContainer,
        foreground: colorScheme.onPrimaryContainer,
      ),
      TransferStatus.completed => _StatusBadgeStyle(
        label: 'Completed',
        background: colorScheme.secondaryContainer,
        foreground: colorScheme.onSecondaryContainer,
      ),
      TransferStatus.failed => _StatusBadgeStyle(
        label: 'Failed',
        background: colorScheme.errorContainer,
        foreground: colorScheme.onErrorContainer,
      ),
      TransferStatus.cancelled => _StatusBadgeStyle(
        label: 'Cancelled',
        background: colorScheme.surfaceContainerHighest,
        foreground: colorScheme.onSurfaceVariant,
      ),
    };
  }
}

class _StatusBadgeStyle {
  final String label;
  final Color background;
  final Color foreground;

  const _StatusBadgeStyle({
    required this.label,
    required this.background,
    required this.foreground,
  });
}
