import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:quickdrop/core/app_theme.dart';
import 'package:quickdrop/domain/entities/incoming_transfer_request.dart';

/// Platform-adaptive post-receive popup asking whether to open the received
/// file/folder, with a live countdown on the Close button that auto-dismisses.
class FileReceivedDialog extends StatefulWidget {
  final IncomingTransferRequest request;
  final VoidCallback onOpen;
  final int autoCloseSeconds;

  const FileReceivedDialog({
    super.key,
    required this.request,
    required this.onOpen,
    this.autoCloseSeconds = 5,
  });

  @override
  State<FileReceivedDialog> createState() => _FileReceivedDialogState();
}

class _FileReceivedDialogState extends State<FileReceivedDialog> {
  Timer? _countdownTimer;
  late int _secondsRemaining;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _secondsRemaining =
        widget.autoCloseSeconds > 0 ? widget.autoCloseSeconds : 1;
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || _closed) {
        timer.cancel();
        return;
      }
      if (_secondsRemaining <= 1) {
        timer.cancel();
        _closeDialog(open: false);
      } else {
        setState(() {
          _secondsRemaining--;
        });
      }
    });
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    super.dispose();
  }

  void _closeDialog({required bool open}) {
    if (_closed) return;
    _closed = true;
    _countdownTimer?.cancel();
    if (mounted) {
      Navigator.of(context).pop(open);
    }
    if (open) {
      widget.onOpen();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ios = isIosStyle(context);
    final macOs = isMacOsStyle(context);
    final apple = ios || macOs;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final iosPalette = ios ? IosPalette.of(context) : null;
    final macPalette = macOs ? MacOsPalette.of(context) : null;

    final items = widget.request.items;
    final isSingleFile = items.length == 1 && !items.first.isDirectory;
    final isSingleFolder = items.length == 1 && items.first.isDirectory;

    final title =
        isSingleFile
            ? 'File Received'
            : isSingleFolder
            ? 'Folder Received'
            : 'Files Received';
    final itemSummary =
        items.length == 1 ? items.first.name : '${items.length} items';
    final sizeSummary =
        widget.request.totalSizeBytes > 0
            ? ' • ${formatBytes(widget.request.totalSizeBytes)}'
            : '';
    final promptText =
        isSingleFile
            ? 'Would you like to open this file?'
            : 'Would you like to open this folder?';
    final openLabel = isSingleFile ? 'Open File' : 'Open Folder';
    final closeLabel = 'Close (${_secondsRemaining}s)';

    final successColor =
        ios
            ? iosPalette!.activeGreen
            : macOs
            ? macPalette!.activeGreen
            : const Color(0xFF2E7D32);

    if (ios) {
      return CupertinoAlertDialog(
        title: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              CupertinoIcons.check_mark_circled_solid,
              color: successColor,
              size: 32,
            ),
            const SizedBox(height: 6),
            Text(title),
          ],
        ),
        content: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'From ${widget.request.sender.name}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: iosPalette!.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '$itemSummary$sizeSummary',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: iosPalette.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                promptText,
                style: TextStyle(
                  fontSize: 13,
                  color: iosPalette.textSecondary,
                ),
              ),
            ],
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => _closeDialog(open: false),
            child: Text(closeLabel),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => _closeDialog(open: true),
            child: Text(openLabel),
          ),
        ],
      );
    }

    return AlertDialog(
      title: Row(
        children: [
          Icon(
            apple
                ? CupertinoIcons.check_mark_circled_solid
                : Icons.check_circle_rounded,
            color: successColor,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(title)),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'From ${widget.request.sender.name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '$itemSummary$sizeSummary',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              promptText,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => _closeDialog(open: false),
          child: Text(closeLabel),
        ),
        FilledButton(
          onPressed: () => _closeDialog(open: true),
          child: Text(openLabel),
        ),
      ],
    );
  }
}

