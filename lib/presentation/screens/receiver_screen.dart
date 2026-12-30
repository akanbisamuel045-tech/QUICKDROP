import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:quickdrop/core/app_theme.dart';
import 'package:quickdrop/core/platform_firewall_notes.dart';
import 'package:quickdrop/data/datasources/file_opener_service.dart';
import 'package:quickdrop/domain/entities/incoming_transfer_request.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';
import 'package:quickdrop/presentation/providers/receiver_provider.dart';
import 'package:quickdrop/presentation/providers/settings_provider.dart';
import 'package:quickdrop/presentation/widgets/device_tile.dart';
import 'package:quickdrop/presentation/widgets/file_received_dialog.dart';
import 'package:quickdrop/presentation/widgets/incoming_request_dialog.dart';
import 'package:quickdrop/presentation/widgets/incoming_transfer_progress_dialog.dart';
import 'package:quickdrop/presentation/widgets/incoming_transfer_tile.dart';
import 'package:quickdrop/presentation/widgets/ios_navigation_bar.dart';
import 'package:quickdrop/presentation/widgets/macos_toolbar.dart';

/// Main Receive screen managing local visibility and incoming transfer queue.
class ReceiverScreen extends StatefulWidget {
  final bool? isWindowsOverride;
  final FileOpenerService? fileOpenerService;

  const ReceiverScreen({
    super.key,
    this.isWindowsOverride,
    this.fileOpenerService,
  });

  @override
  State<ReceiverScreen> createState() => _ReceiverScreenState();
}

class _ReceiverScreenState extends State<ReceiverScreen> {
  ReceiverProvider? _receiverProvider;
  String? _shownDialogRequestId;
  String? _shownProgressRequestId;
  String? _shownCompletedRequestId;
  final Set<String> _handledProgressRequestIds = <String>{};
  final Set<String> _handledCompletedRequestIds = <String>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final provider = context.read<ReceiverProvider>();
    if (!identical(_receiverProvider, provider)) {
      _receiverProvider?.removeListener(_onReceiverChanged);
      _receiverProvider = provider;
      provider.addListener(_onReceiverChanged);
      _schedulePromptIfNeeded();
      _scheduleProgressDialogIfNeeded();
      _scheduleCompletedDialogIfNeeded();
    }
  }

  @override
  void dispose() {
    _receiverProvider?.removeListener(_onReceiverChanged);
    _receiverProvider = null;
    super.dispose();
  }

  void _onReceiverChanged() {
    _schedulePromptIfNeeded();
    _scheduleProgressDialogIfNeeded();
    _scheduleCompletedDialogIfNeeded();
  }

  bool get _hasAnyDialogOpen =>
      _shownDialogRequestId != null ||
      _shownProgressRequestId != null ||
      _shownCompletedRequestId != null;

  void _schedulePromptIfNeeded() {
    final provider = _receiverProvider;
    if (provider == null) return;

    final prompt = provider.activePrompt;
    if (prompt == null || _hasAnyDialogOpen) {
      return;
    }

    _shownDialogRequestId = prompt.id;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final active = provider.activePrompt;
      if (active == null || active.id != prompt.id) {
        _shownDialogRequestId = null;
        _scheduleProgressDialogIfNeeded();
        _scheduleCompletedDialogIfNeeded();
        return;
      }

      final accepted = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => IncomingRequestDialog(request: active),
      );

      _shownDialogRequestId = null;
      if (!mounted) return;

      if (accepted == true) {
        provider.acceptRequest(active.id);
      } else if (accepted == false) {
        provider.declineRequest(active.id);
      } else {
        provider.dismissPrompt(active.id);
      }

      _scheduleProgressDialogIfNeeded();
      _scheduleCompletedDialogIfNeeded();
      _schedulePromptIfNeeded();
    });
  }

  void _scheduleProgressDialogIfNeeded() {
    final provider = _receiverProvider;
    if (provider == null || _hasAnyDialogOpen) return;

    final active = provider.activeTransfer;
    if (active == null || _handledProgressRequestIds.contains(active.id)) {
      return;
    }

    _openProgressDialogFor(active.id);
  }

  void _openProgressDialogFor(String requestId, {bool immediate = false}) {
    final provider = _receiverProvider;
    if (provider == null || _hasAnyDialogOpen) return;

    _shownProgressRequestId = requestId;
    _handledProgressRequestIds.add(requestId);

    Future<void> launchDialog() async {
      if (!mounted) {
        _shownProgressRequestId = null;
        return;
      }
      final current = provider.findRequestById(requestId);
      if (current == null || current.status == TransferStatus.awaitingApproval) {
        _shownProgressRequestId = null;
        return;
      }

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => IncomingTransferProgressDialog(requestId: requestId),
      );

      _shownProgressRequestId = null;
      if (!mounted) return;

      _scheduleCompletedDialogIfNeeded();
      _schedulePromptIfNeeded();
      _scheduleProgressDialogIfNeeded();
    }

    if (immediate) {
      launchDialog();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        launchDialog();
      });
    }
  }

  void _scheduleCompletedDialogIfNeeded() {
    final provider = _receiverProvider;
    if (provider == null || _hasAnyDialogOpen) return;

    IncomingTransferRequest? completed;
    for (final request in provider.queue) {
      if (request.status == TransferStatus.completed &&
          !_handledCompletedRequestIds.contains(request.id)) {
        completed = request;
        break;
      }
    }
    if (completed == null) return;

    final request = completed;
    _shownCompletedRequestId = request.id;
    _handledCompletedRequestIds.add(request.id);

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        _shownCompletedRequestId = null;
        return;
      }

      await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder:
            (_) => FileReceivedDialog(
              request: request,
              onOpen: () => _openReceivedItem(request),
            ),
      );

      _shownCompletedRequestId = null;
      if (!mounted) return;

      _scheduleCompletedDialogIfNeeded();
      _schedulePromptIfNeeded();
      _scheduleProgressDialogIfNeeded();
    });
  }

  FileOpenerService _resolveFileOpener() {
    if (widget.fileOpenerService != null) {
      return widget.fileOpenerService!;
    }
    try {
      return context.read<FileOpenerService>();
    } on ProviderNotFoundException {
      return const PlatformFileOpenerService();
    }
  }

  Future<void> _openReceivedItem(IncomingTransferRequest request) async {
    final opener = _resolveFileOpener();
    final isMultiItem = request.items.length > 1;
    final rawSavedPath =
        request.savedPath?.trim().isNotEmpty == true
            ? request.savedPath!.trim()
            : (_receiverProvider?.activeSaveDirectory?.trim() ?? '');

    final String targetPath;
    final bool isDirectory;
    if (isMultiItem) {
      targetPath =
          _receiverProvider?.activeSaveDirectory?.trim().isNotEmpty == true
              ? _receiverProvider!.activeSaveDirectory!.trim()
              : (rawSavedPath.isNotEmpty ? p.dirname(rawSavedPath) : '');
      isDirectory = true;
    } else {
      targetPath = rawSavedPath;
      isDirectory = request.items.isNotEmpty && request.items.first.isDirectory;
    }

    final errorMessage = await opener.openFile(
      targetPath,
      isDirectory: isDirectory,
    );
    if (!mounted || errorMessage == null) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(errorMessage)));
  }

  void _showWindowsFirewallDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.shield_outlined),
                SizedBox(width: 8),
                Text('Windows Firewall'),
              ],
            ),
            content: const Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(PlatformFirewallNotes.windowsFirewallGuidance),
                SizedBox(height: 12),
                Text(
                  '• TCP ${PlatformFirewallNotes.transferTcpPort} (HTTPS transfers)',
                ),
                SizedBox(height: 4),
                Text(
                  '• UDP ${PlatformFirewallNotes.lanDiscoveryUdpPort} (QuickDrop LAN discovery)',
                ),
                SizedBox(height: 4),
                Text(
                  '• UDP ${PlatformFirewallNotes.mdnsUdpPort} (mDNS discovery)',
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Close'),
              ),
            ],
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final receiver = context.watch<ReceiverProvider>();
    SettingsProvider? settings;
    try {
      settings = context.watch<SettingsProvider>();
    } on ProviderNotFoundException {
      settings = null;
    }

    final macOs = isMacOsStyle(context);
    final ios = isIosStyle(context);
    final apple = macOs || ios;
    final macPalette = macOs ? MacOsPalette.of(context) : null;
    final iosPalette = ios ? IosPalette.of(context) : null;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final localDevice = receiver.localDevice;
    final queue = receiver.queue;
    final showWindowsFirewall =
        widget.isWindowsOverride ??
        (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows);
    final savePathDisplay =
        receiver.activeSaveDirectory?.trim().isNotEmpty == true
            ? receiver.activeSaveDirectory!.trim()
            : settings?.effectiveSavePath.trim();

    Widget buildAppleStatusPill({
      required Color background,
      required Color borderColor,
      required Color activeColor,
      required Color inactiveColor,
      required Color textColor,
    }) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor, width: 0.5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: receiver.isReceiving ? activeColor : inactiveColor,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              receiver.isReceiving ? 'Visible' : 'Hidden',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: textColor,
              ),
            ),
          ],
        ),
      );
    }

    final PreferredSizeWidget appBar =
        ios
            ? IosNavigationBar(
              title: 'Receive',
              trailing: [
                buildAppleStatusPill(
                  background: iosPalette!.subtleSurface,
                  borderColor: iosPalette.hairline,
                  activeColor: iosPalette.activeGreen,
                  inactiveColor: iosPalette.textSecondary.withValues(
                    alpha: 0.55,
                  ),
                  textColor: iosPalette.textPrimary,
                ),
              ],
            )
            : macOs
            ? MacOsToolbar(
              title: 'Receive',
              actions: [
                buildAppleStatusPill(
                  background: macPalette!.subtleSurface,
                  borderColor: macPalette.hairline,
                  activeColor: macPalette.activeGreen,
                  inactiveColor: macPalette.textSecondary.withValues(
                    alpha: 0.55,
                  ),
                  textColor: macPalette.textPrimary,
                ),
              ],
            )
            : AppBar(
              title: const Text('Receive'),
              actions: [
                Padding(
                  padding: const EdgeInsets.only(right: 16),
                  child: Chip(
                    label: Text(receiver.isReceiving ? 'Visible' : 'Hidden'),
                    avatar: Icon(
                      receiver.isReceiving
                          ? Icons.wifi_tethering
                          : Icons.wifi_tethering_off,
                      size: 16,
                    ),
                  ),
                ),
              ],
            );

    final deviceIdentity = Row(
      children: [
        CircleAvatar(
          backgroundColor:
              receiver.isReceiving
                  ? colorScheme.primaryContainer
                  : colorScheme.surfaceContainerHighest,
          foregroundColor:
              receiver.isReceiving
                  ? colorScheme.onPrimaryContainer
                  : colorScheme.onSurfaceVariant,
          child: Icon(
            apple
                ? DeviceTile.cupertinoIconForDeviceType(localDevice.deviceType)
                : DeviceTile.iconForDeviceType(localDevice.deviceType),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                localDevice.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 2,
                children: [
                  Text(
                    receiver.isReceiving &&
                            receiver.localIpAddress != null &&
                            receiver.localIpAddress!.isNotEmpty
                        ? '${receiver.localIpAddress} • Port ${receiver.activePort}'
                        : 'Port ${receiver.activePort}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (receiver.isTlsActive)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          apple ? CupertinoIcons.lock_fill : Icons.lock_outline,
                          size: 13,
                          color: colorScheme.primary,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          'TLS Encrypted',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ],
          ),
        ),
        if (!ios) ...[
          const SizedBox(width: 12),
          Text(
            'Ready to Receive',
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(width: 8),
          Switch.adaptive(
            value: receiver.isReceiving,
            onChanged: (enabled) {
              if (enabled) {
                receiver.startReceiving();
              } else {
                receiver.stopReceiving();
              }
            },
          ),
        ],
      ],
    );

    return Scaffold(
      appBar: appBar,
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    deviceIdentity,
                    if (ios) ...[
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Divider(height: 1),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Ready to Receive',
                              style: theme.textTheme.bodyLarge?.copyWith(
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          Switch.adaptive(
                            value: receiver.isReceiving,
                            onChanged: (enabled) {
                              if (enabled) {
                                receiver.startReceiving();
                              } else {
                                receiver.stopReceiving();
                              }
                            },
                          ),
                        ],
                      ),
                    ],
                    if (savePathDisplay != null &&
                        savePathDisplay.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(10),
                          border:
                              ios
                                  ? null
                                  : Border.all(
                                    color: colorScheme.outlineVariant,
                                  ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              apple
                                  ? CupertinoIcons.folder
                                  : Icons.folder_outlined,
                              size: 16,
                              color: colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Saving to: $savePathDisplay',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (showWindowsFirewall) ...[
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: () => _showWindowsFirewallDialog(context),
                        icon: const Icon(Icons.shield_outlined, size: 18),
                        label: const Text('Firewall Info'),
                      ),
                    ],
                    if (receiver.errorMessage != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        receiver.errorMessage!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    'Incoming Transfers',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color:
                                        ios
                                            ? iosPalette!.subtleSurface
                                            : colorScheme.secondaryContainer,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    '${queue.length}',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color:
                                          ios
                                              ? iosPalette!.textSecondary
                                              : colorScheme
                                                  .onSecondaryContainer,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            TextButton(
                              onPressed:
                                  receiver.hasFinishedItems
                                      ? receiver.clearFinished
                                      : null,
                              child: const Text('Clear Finished'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Expanded(
                        child:
                            queue.isEmpty
                                ? Center(
                                  child: Text(
                                    "No incoming transfers yet. Turn on 'Ready to Receive' so nearby devices can find you.",
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                )
                                : ListView.separated(
                                  itemCount: queue.length,
                                  separatorBuilder:
                                      (_, __) => const SizedBox(height: 8),
                                  itemBuilder: (context, index) {
                                    final request = queue[index];
                                    return IncomingTransferTile(
                                      request: request,
                                      onTap:
                                          request.status ==
                                                  TransferStatus.transferring
                                              ? () => _openProgressDialogFor(
                                                request.id,
                                                immediate: true,
                                              )
                                              : null,
                                      onAccept:
                                          () =>
                                              receiver.acceptRequest(request.id),
                                      onDecline:
                                          () => receiver.declineRequest(
                                            request.id,
                                          ),
                                    );
                                  },
                                ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
