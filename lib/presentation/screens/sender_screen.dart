import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:quickdrop/core/app_theme.dart';
import 'package:quickdrop/domain/entities/discovered_device.dart';
import 'package:quickdrop/domain/entities/pairing_payload.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';
import 'package:quickdrop/domain/repositories/transfer_repository.dart';
import 'package:quickdrop/presentation/providers/discovery_provider.dart';
import 'package:quickdrop/presentation/providers/receiver_provider.dart';
import 'package:quickdrop/presentation/providers/sender_provider.dart';
import 'package:quickdrop/presentation/widgets/desktop_drop_zone.dart';
import 'package:quickdrop/presentation/widgets/device_tile.dart';
import 'package:quickdrop/presentation/widgets/direct_connect_dialog.dart';
import 'package:quickdrop/presentation/widgets/ios_navigation_bar.dart';
import 'package:quickdrop/presentation/widgets/macos_toolbar.dart';
import 'package:quickdrop/presentation/widgets/transfer_item_tile.dart';

/// Main Sender screen for choosing files/folders and selecting a nearby peer.
class SenderScreen extends StatefulWidget {
  const SenderScreen({super.key});

  @override
  State<SenderScreen> createState() => SenderScreenState();
}

/// Public state allowing [HomeShell] keyboard shortcuts to trigger sending.
class SenderScreenState extends State<SenderScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<DiscoveryProvider>().startScanning();
    });
  }

  /// Initiates transfer for the currently queued items and target peer.
  Future<void> triggerSend() async {
    if (!mounted) return;
    final sender = context.read<SenderProvider>();
    if (!sender.canSend) return;
    await _onSendPressed(context, sender);
  }

  Future<void> _onPathsDropped(
    BuildContext context,
    SenderProvider sender,
    List<String> paths,
  ) async {
    final added = await sender.addDroppedPaths(paths);
    if (!mounted || added <= 0) return;

    ScaffoldMessenger.of(this.context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Added $added item(s)')));
  }

  void _showShortcutsDialog(BuildContext context, {required bool isMacOS}) {
    final mod = isMacOS ? 'Cmd' : 'Ctrl';
    final shortcuts = <(String, String)>[
      ('$mod + O', 'Add files'),
      ('$mod + Shift + O', 'Add folder'),
      ('$mod + R / F5', 'Refresh nearby devices'),
      ('$mod + 1 / 2 / 3', 'Switch between Send, Receive, and Settings'),
      ('$mod + Enter', 'Send queued items'),
    ];

    showDialog<void>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: const Text('Keyboard Shortcuts'),
            content: SizedBox(
              width: 340,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final entry in shortcuts)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  Theme.of(
                                    dialogContext,
                                  ).colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              entry.$1,
                              style: Theme.of(
                                dialogContext,
                              ).textTheme.labelMedium?.copyWith(
                                fontFamily: 'monospace',
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(child: Text(entry.$2)),
                        ],
                      ),
                    ),
                ],
              ),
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

  Future<void> _onSendPressed(
    BuildContext context,
    SenderProvider sender,
  ) async {
    final target = sender.selectedTarget;
    if (target == null || sender.selectedItems.isEmpty) return;

    final itemCount = sender.selectedItems.length;
    final localDevice = context.read<ReceiverProvider>().localDevice;
    final messenger = ScaffoldMessenger.of(context);

    await sender.sendSelectedItems(localDevice);
    if (!mounted) return;

    final message = switch (sender.transferStatus) {
      TransferStatus.completed =>
        'Sent $itemCount item(s) to ${target.name}',
      TransferStatus.cancelled => 'Transfer declined by ${target.name}',
      TransferStatus.failed => switch (sender.lastSecurityException) {
        RateLimitedException e => e.message,
        CertificateMismatchException e => e.message,
        _ => 'Transfer failed: ${sender.transferError ?? 'Unknown error'}',
      },
      _ => null,
    };

    if (message != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final discovery = context.watch<DiscoveryProvider>();
    final sender = context.watch<SenderProvider>();
    final macOs = isMacOsStyle(context);
    final ios = isIosStyle(context);
    final apple = macOs || ios;
    final isMacOS =
        macOs || (!kIsWeb && defaultTargetPlatform == TargetPlatform.macOS);
    final isDesktop =
        macOs ||
        (!ios &&
            !kIsWeb &&
            (defaultTargetPlatform == TargetPlatform.windows ||
                defaultTargetPlatform == TargetPlatform.macOS ||
                defaultTargetPlatform == TargetPlatform.linux));
    final mod = isMacOS ? 'Cmd' : 'Ctrl';
    final macPalette = macOs ? MacOsPalette.of(context) : null;
    final iosPalette = ios ? IosPalette.of(context) : null;

    final PreferredSizeWidget appBar =
        ios
            ? IosNavigationBar(
              title: 'QuickDrop',
              trailing: [
                if (discovery.isScanning)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6),
                    child: CupertinoActivityIndicator(radius: 8),
                  ),
                IosNavIconButton(
                  icon: CupertinoIcons.refresh,
                  tooltip: 'Refresh devices',
                  onPressed: discovery.refresh,
                ),
              ],
            )
            : macOs
            ? MacOsToolbar(
              title: 'Send',
              actions: [
                if (discovery.isScanning)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: CupertinoActivityIndicator(radius: 7),
                  ),
                MacOsToolbarIconButton(
                  icon: CupertinoIcons.keyboard,
                  tooltip: 'Keyboard shortcuts',
                  onPressed:
                      () => _showShortcutsDialog(context, isMacOS: isMacOS),
                ),
                const SizedBox(width: 2),
                MacOsToolbarIconButton(
                  icon: CupertinoIcons.refresh,
                  tooltip: 'Refresh devices ($mod+R / F5)',
                  onPressed: discovery.refresh,
                ),
              ],
            )
            : AppBar(
              title: const Text('QuickDrop'),
              actions: [
                if (discovery.isScanning)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    child: Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  ),
                if (isDesktop)
                  IconButton(
                    icon: const Icon(Icons.keyboard_outlined),
                    tooltip: 'Keyboard shortcuts',
                    onPressed:
                        () => _showShortcutsDialog(context, isMacOS: isMacOS),
                  ),
                IconButton(
                  icon: const Icon(Icons.refresh),
                  tooltip:
                      isDesktop
                          ? 'Refresh devices ($mod+R / F5)'
                          : 'Refresh devices',
                  onPressed: discovery.refresh,
                ),
              ],
            );

    return Scaffold(
      appBar: appBar,
      body: DesktopDropZone(
        enable: !sender.isTransferring,
        onPathsDropped: (paths) => _onPathsDropped(context, sender, paths),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 760;
            final filesCard = _FilesSectionCard(
              sender: sender,
              shortcutMod: isDesktop ? mod : null,
            );
            final devicesCard = _DevicesSectionCard(
              discovery: discovery,
              sender: sender,
            );

            return Padding(
              padding: const EdgeInsets.all(16),
              child:
                  isWide
                      ? Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: filesCard),
                          const SizedBox(width: 16),
                          Expanded(child: devicesCard),
                        ],
                      )
                      : Column(
                        children: [
                          Expanded(child: filesCard),
                          const SizedBox(height: 16),
                          Expanded(child: devicesCard),
                        ],
                      ),
            );
          },
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding:
              ios
                  ? const EdgeInsets.symmetric(horizontal: 16, vertical: 10)
                  : macOs
                  ? const EdgeInsets.symmetric(horizontal: 16, vertical: 12)
                  : const EdgeInsets.fromLTRB(16, 0, 16, 16),
          decoration:
              ios
                  ? BoxDecoration(
                    color: iosPalette!.barBackground,
                    border: Border(
                      top: BorderSide(color: iosPalette.hairline, width: 0.5),
                    ),
                  )
                  : macOs
                  ? BoxDecoration(
                    color: macPalette!.canvas,
                    border: Border(
                      top: BorderSide(color: macPalette.hairline, width: 0.75),
                    ),
                  )
                  : null,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment:
                macOs ? CrossAxisAlignment.end : CrossAxisAlignment.stretch,
            children: [
              if (sender.isTransferring) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    sender.isPreparingFolders
                        ? 'Preparing folders...'
                        : sender.transferStatus ==
                                TransferStatus.awaitingApproval
                            ? 'Waiting for ${sender.selectedTarget?.name ?? 'peer'} to accept...'
                            : 'Sending... ${(sender.transferProgress * 100).round()}%',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(apple ? 4 : 0),
                  child: LinearProgressIndicator(
                    minHeight: 4,
                    value:
                        sender.isPreparingFolders ||
                                sender.transferStatus ==
                                    TransferStatus.awaitingApproval
                            ? null
                            : sender.transferProgress,
                  ),
                ),
                const SizedBox(height: 10),
              ],
              SizedBox(
                width: macOs ? null : double.infinity,
                child: Tooltip(
                  message: isDesktop ? 'Send ($mod+Enter)' : 'Send',
                  child: FilledButton.icon(
                    onPressed:
                        sender.canSend
                            ? () => _onSendPressed(context, sender)
                            : null,
                    icon: Icon(
                      apple ? CupertinoIcons.paperplane_fill : Icons.send,
                      size: apple ? 16 : 18,
                    ),
                    label: const Text('Send'),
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

class _FilesSectionCard extends StatelessWidget {
  final SenderProvider sender;
  final String? shortcutMod;

  const _FilesSectionCard({
    required this.sender,
    this.shortcutMod,
  });

  @override
  Widget build(BuildContext context) {
    final items = sender.selectedItems;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final mod = shortcutMod;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Files to Send',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${items.length} item(s) • '
                        '${formatBytes(sender.totalSizeBytes)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: items.isNotEmpty ? sender.clearItems : null,
                  child: const Text('Clear'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Tooltip(
                  message: mod != null ? 'Add Files ($mod+O)' : 'Add Files',
                  child: OutlinedButton.icon(
                    onPressed: sender.isPicking ? null : sender.addFiles,
                    icon: Icon(
                      isAppleStyle(context)
                          ? CupertinoIcons.doc
                          : Icons.attach_file,
                      size: isAppleStyle(context) ? 16 : 18,
                    ),
                    label: const Text('Add Files'),
                  ),
                ),
                Tooltip(
                  message:
                      mod != null
                          ? 'Add Folder ($mod+Shift+O)'
                          : 'Add Folder',
                  child: OutlinedButton.icon(
                    onPressed: sender.isPicking ? null : sender.addFolder,
                    icon: Icon(
                      isAppleStyle(context)
                          ? CupertinoIcons.folder_badge_plus
                          : Icons.create_new_folder_outlined,
                      size: isAppleStyle(context) ? 17 : 18,
                    ),
                    label: const Text('Add Folder'),
                  ),
                ),
              ],
            ),
            if (sender.errorMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                sender.errorMessage!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Expanded(
              child:
                  items.isEmpty
                      ? Center(
                        child: Text(
                          'No files selected',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      )
                      : ListView.separated(
                        itemCount: items.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final item = items[index];
                          return TransferItemTile(
                            item: item,
                            onRemove: () => sender.removeItem(item.id),
                          );
                        },
                      ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DevicesSectionCard extends StatelessWidget {
  final DiscoveryProvider discovery;
  final SenderProvider sender;

  const _DevicesSectionCard({
    required this.discovery,
    required this.sender,
  });

  @override
  Widget build(BuildContext context) {
    final mDnsDevices = discovery.devices;
    final devices = <DiscoveredDevice>[
      ...mDnsDevices,
      if (sender.isManualTarget &&
          sender.selectedTarget != null &&
          !mDnsDevices.any((d) => d.id == sender.selectedTarget!.id))
        sender.selectedTarget!,
    ];
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final ios = isIosStyle(context);
    final apple = isAppleStyle(context);
    final iosPalette = ios ? IosPalette.of(context) : null;

    return Card(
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
                          'Nearby Devices',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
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
                          '${devices.length}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color:
                                ios
                                    ? iosPalette!.textSecondary
                                    : colorScheme.onSecondaryContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      final payload = await showDialog<PairingPayload>(
                        context: context,
                        builder: (_) => const DirectConnectDialog(),
                      );
                      if (payload != null) {
                        sender.connectFromPairingPayload(payload);
                      }
                    },
                    icon: Icon(
                      apple ? CupertinoIcons.globe : Icons.lan_outlined,
                      size: apple ? 16 : 18,
                    ),
                    label: const Text('Connect by IP'),
                  ),
                ],
              ),
            ),
            if (discovery.bleHintMessage != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.tertiaryContainer.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.bluetooth_searching,
                      size: 16,
                      color: colorScheme.onTertiaryContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        discovery.bleHintMessage!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onTertiaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (discovery.errorMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                discovery.errorMessage!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Expanded(
              child:
                  devices.isEmpty
                      ? Center(
                        child: Text(
                          'Searching for nearby devices on this Wi-Fi...',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      )
                      : ListView.separated(
                        itemCount: devices.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final device = devices[index];
                          return DeviceTile(
                            device: device,
                            isSelected: sender.selectedTarget?.id == device.id,
                            onTap: () => sender.toggleTarget(device),
                          );
                        },
                      ),
            ),
          ],
        ),
      ),
    );
  }
}
