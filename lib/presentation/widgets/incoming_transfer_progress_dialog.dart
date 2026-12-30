import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:quickdrop/core/app_theme.dart';
import 'package:quickdrop/domain/entities/incoming_transfer_request.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';
import 'package:quickdrop/presentation/providers/receiver_provider.dart';

/// Live modal popup displaying a circular progress ring and percentage
/// while an incoming file transfer is being received.
class IncomingTransferProgressDialog extends StatefulWidget {
  final String requestId;
  final bool autoCloseOnComplete;

  const IncomingTransferProgressDialog({
    super.key,
    required this.requestId,
    this.autoCloseOnComplete = true,
  });

  @override
  State<IncomingTransferProgressDialog> createState() =>
      _IncomingTransferProgressDialogState();
}

class _IncomingTransferProgressDialogState
    extends State<IncomingTransferProgressDialog> {
  bool _autoPopped = false;

  @override
  Widget build(BuildContext context) {
    final request = context.select<ReceiverProvider, IncomingTransferRequest?>(
      (provider) => provider.findRequestById(widget.requestId),
    );

    if (request == null) {
      return const SizedBox.shrink();
    }

    if (widget.autoCloseOnComplete &&
        request.status == TransferStatus.completed &&
        !_autoPopped) {
      _autoPopped = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      });
    }

    final ios = isIosStyle(context);
    final macOs = isMacOsStyle(context);
    final apple = ios || macOs;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final iosPalette = ios ? IosPalette.of(context) : null;
    final macPalette = macOs ? MacOsPalette.of(context) : null;

    final status = request.status;
    final isTransferring = status == TransferStatus.transferring;
    final isCompleted = status == TransferStatus.completed;
    final isFailed = status == TransferStatus.failed;
    final isCancelled = status == TransferStatus.cancelled;

    final progressValue =
        isCompleted ? 1.0 : request.progress.clamp(0.0, 1.0).toDouble();
    final percentage = (progressValue * 100).round().clamp(0, 100);
    final transferredBytes =
        isCompleted
            ? request.totalSizeBytes
            : (progressValue * request.totalSizeBytes).round();

    final title =
        isCompleted
            ? 'Transfer Complete'
            : isFailed
            ? 'Transfer Failed'
            : isCancelled
            ? 'Transfer Cancelled'
            : request.items.length == 1
            ? 'Receiving File'
            : 'Receiving Files';

    final itemSummary =
        request.items.length == 1
            ? request.items.first.name
            : '${request.items.length} items';

    final activeColor =
        isCompleted
            ? (ios
                ? iosPalette!.activeGreen
                : macOs
                ? macPalette!.activeGreen
                : const Color(0xFF2E7D32))
            : isFailed
            ? colorScheme.error
            : isCancelled
            ? colorScheme.onSurfaceVariant
            : colorScheme.primary;

    final trackColor =
        ios
            ? iosPalette!.subtleSurface
            : macOs
            ? macPalette!.subtleSurface
            : colorScheme.surfaceContainerHighest;

    final sizeDetail =
        request.totalSizeBytes > 0
            ? '${formatBytes(transferredBytes)} of ${formatBytes(request.totalSizeBytes)}'
            : (isCompleted ? 'Saved to QuickDrop' : 'Receiving data...');

    final progressCircle = SizedBox(
      width: 124,
      height: 124,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: 124,
            height: 124,
            child: CircularProgressIndicator(
              value: progressValue,
              strokeWidth: 9,
              strokeCap: StrokeCap.round,
              backgroundColor: trackColor,
              valueColor: AlwaysStoppedAnimation<Color>(activeColor),
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isCompleted) ...[
                Icon(
                  apple ? CupertinoIcons.check_mark : Icons.check_rounded,
                  size: 28,
                  color: activeColor,
                ),
                const SizedBox(height: 2),
                Text(
                  '100%',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: activeColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ] else if (isFailed || isCancelled) ...[
                Icon(
                  isFailed
                      ? (apple
                          ? CupertinoIcons.exclamationmark_circle
                          : Icons.error_outline)
                      : (apple
                          ? CupertinoIcons.xmark_circle
                          : Icons.cancel_outlined),
                  size: 28,
                  color: activeColor,
                ),
                const SizedBox(height: 2),
                Text(
                  '$percentage%',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: activeColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ] else ...[
                Text(
                  '$percentage%',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    color:
                        ios ? iosPalette!.textPrimary : colorScheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );

    final bodyContent = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'From ${request.sender.name}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 20),
        progressCircle,
        const SizedBox(height: 18),
        Text(
          itemSummary,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          sizeDetail,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );

    if (ios) {
      return Dialog(
        backgroundColor: iosPalette!.surface,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 300),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
                child: bodyContent,
              ),
              Divider(height: 1, thickness: 0.5, color: iosPalette.hairline),
              SizedBox(
                width: double.infinity,
                child: CupertinoButton(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(
                    isTransferring
                        ? 'Hide'
                        : isCompleted
                        ? 'Done'
                        : 'Close',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight:
                          isCompleted ? FontWeight.w600 : FontWeight.w500,
                      color: iosPalette.accent,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(macOs ? 12 : 20),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              bodyContent,
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child:
                    isCompleted
                        ? FilledButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: const Text('Done'),
                        )
                        : TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: Text(isTransferring ? 'Hide' : 'Close'),
                        ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

