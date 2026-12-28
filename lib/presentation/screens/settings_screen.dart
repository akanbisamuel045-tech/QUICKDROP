import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:quickdrop/core/app_constants.dart';
import 'package:quickdrop/core/app_theme.dart';
import 'package:quickdrop/core/platform_firewall_notes.dart';
import 'package:quickdrop/domain/entities/app_settings.dart';
import 'package:quickdrop/presentation/providers/settings_provider.dart';
import 'package:quickdrop/presentation/widgets/ios_navigation_bar.dart';
import 'package:quickdrop/presentation/widgets/macos_toolbar.dart';

/// Settings screen for customizing device name, save folder, transfer behavior, and theme.
class SettingsScreen extends StatelessWidget {
  final bool? isWindowsOverride;

  const SettingsScreen({super.key, this.isWindowsOverride});

  Future<void> _showEditDeviceNameDialog(
    BuildContext context,
    SettingsProvider settings,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _EditDeviceNameDialog(settings: settings),
    );
  }

  Future<void> _showEditPortDialog(
    BuildContext context,
    SettingsProvider settings,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _EditPortDialog(settings: settings),
    );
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

  Future<void> _confirmResetAll(
    BuildContext context,
    SettingsProvider settings,
  ) async {
    final ios = isIosStyle(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) =>
              ios
                  ? CupertinoAlertDialog(
                    title: const Text('Reset All Settings?'),
                    content: const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text(
                        'This restores your default device name, QuickDrop save folder, theme, and transfer preferences.',
                      ),
                    ),
                    actions: [
                      CupertinoDialogAction(
                        onPressed: () => Navigator.of(dialogContext).pop(false),
                        child: const Text('Cancel'),
                      ),
                      CupertinoDialogAction(
                        isDestructiveAction: true,
                        onPressed: () => Navigator.of(dialogContext).pop(true),
                        child: const Text('Reset'),
                      ),
                    ],
                  )
                  : AlertDialog(
                    title: const Text('Reset All Settings?'),
                    content: const Text(
                      'This restores your default device name, Downloads/QuickDrop save folder, theme, and transfer preferences.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(dialogContext).pop(false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.of(dialogContext).pop(true),
                        child: const Text('Reset'),
                      ),
                    ],
                  ),
    );

    if (confirmed == true) {
      await settings.resetAllSettings();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Settings reset to defaults')),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final macOs = isMacOsStyle(context);
    final ios = isIosStyle(context);
    final apple = macOs || ios;
    final settings = context.watch<SettingsProvider>();
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final showWindowsFirewall =
        isWindowsOverride ??
        (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows);
    final defaultFolderLabel =
        ios ? 'Default: On My iPhone › QuickDrop' : 'Default: Downloads/QuickDrop';

    final settingsList = ListView(
      padding: EdgeInsets.all(macOs ? 20 : 16),
      children: [
          _SectionHeader(title: 'Device'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: Icon(
                    ios ? CupertinoIcons.device_phone_portrait : Icons.devices_outlined,
                  ),
                  title: const Text('Device Name'),
                  subtitle: Text(
                    settings.hasCustomDeviceName
                        ? '${settings.effectiveDeviceName} (default: ${settings.defaultDeviceName})'
                        : '${settings.effectiveDeviceName} • Using device default',
                  ),
                  trailing: Icon(
                    ios ? CupertinoIcons.chevron_right : Icons.edit_outlined,
                    size: ios ? 18 : 22,
                    color: ios ? IosPalette.of(context).textSecondary : null,
                  ),
                  onTap: () => _showEditDeviceNameDialog(context, settings),
                ),
                Divider(height: 1, indent: ios ? 54 : 0),
                ListTile(
                  leading: Icon(
                    ios ? CupertinoIcons.number : Icons.fingerprint,
                  ),
                  title: const Text('Device ID'),
                  subtitle: Text(
                    settings.deviceId,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _SectionHeader(title: 'Storage'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(
                          ios ? CupertinoIcons.folder : Icons.folder_outlined,
                          color: ios ? IosPalette.of(context).accent : null,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Save Folder',
                              style: theme.textTheme.bodyLarge?.copyWith(
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              settings.effectiveSavePath.isNotEmpty
                                  ? settings.effectiveSavePath
                                  : (ios
                                      ? 'On My iPhone › QuickDrop'
                                      : 'Downloads/QuickDrop'),
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontFamily: 'monospace',
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              settings.hasCustomSavePath
                                  ? 'Custom folder'
                                  : defaultFolderLabel,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (settings.errorMessage != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      settings.errorMessage!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: settings.pickSaveDirectory,
                        icon: Icon(
                          ios
                              ? CupertinoIcons.folder_open
                              : Icons.folder_open_outlined,
                          size: 18,
                        ),
                        label: const Text('Change Folder'),
                      ),
                      TextButton(
                        onPressed:
                            settings.hasCustomSavePath
                                ? settings.resetSavePath
                                : null,
                        child: const Text('Reset to Default'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          _SectionHeader(title: 'Transfers'),
          Card(
            child: Column(
              children: [
                SwitchListTile.adaptive(
                  secondary: Icon(
                    ios
                        ? CupertinoIcons.check_mark_circled
                        : Icons.check_circle_outline,
                  ),
                  title: const Text('Auto-Accept Transfers'),
                  subtitle: const Text(
                    'Accept incoming files automatically without asking',
                  ),
                  value: settings.autoAcceptTransfers,
                  onChanged: settings.setAutoAcceptTransfers,
                ),
                Divider(height: 1, indent: ios ? 54 : 0),
                SwitchListTile.adaptive(
                  secondary: Icon(
                    ios ? CupertinoIcons.antenna_radiowaves_left_right : Icons.wifi_tethering,
                  ),
                  title: const Text('Auto-Start Receiving'),
                  subtitle: const Text(
                    'Turn on Ready to Receive automatically when QuickDrop opens',
                  ),
                  value: settings.autoStartReceiving,
                  onChanged: settings.setAutoStartReceiving,
                ),
                Divider(height: 1, indent: ios ? 54 : 0),
                SwitchListTile.adaptive(
                  secondary: Icon(
                    ios ? CupertinoIcons.sun_max : Icons.screen_lock_portrait_outlined,
                  ),
                  title: const Text('Keep Screen Awake'),
                  subtitle: const Text(
                    'Prevent the device from sleeping during active transfers',
                  ),
                  value: settings.keepScreenAwake,
                  onChanged: settings.setKeepScreenAwake,
                ),
                Divider(height: 1, indent: ios ? 54 : 0),
                ListTile(
                  leading: Icon(
                    ios ? CupertinoIcons.slider_horizontal_3 : Icons.settings_ethernet,
                  ),
                  title: const Text('Transfer Port'),
                  subtitle: Text('${settings.serverPort}'),
                  trailing: Icon(
                    ios ? CupertinoIcons.chevron_right : Icons.edit_outlined,
                    size: ios ? 18 : 22,
                    color: ios ? IosPalette.of(context).textSecondary : null,
                  ),
                  onTap: () => _showEditPortDialog(context, settings),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _SectionHeader(title: 'Appearance'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child:
                    apple
                        ? CupertinoSlidingSegmentedControl<AppThemePreference>(
                          groupValue: settings.themePreference,
                          children: const <AppThemePreference, Widget>{
                            AppThemePreference.system: Padding(
                              padding: EdgeInsets.symmetric(vertical: 4),
                              child: Text('System'),
                            ),
                            AppThemePreference.light: Padding(
                              padding: EdgeInsets.symmetric(vertical: 4),
                              child: Text('Light'),
                            ),
                            AppThemePreference.dark: Padding(
                              padding: EdgeInsets.symmetric(vertical: 4),
                              child: Text('Dark'),
                            ),
                          },
                          onValueChanged: (value) {
                            if (value != null) {
                              settings.setThemePreference(value);
                            }
                          },
                        )
                        : SegmentedButton<AppThemePreference>(
                          segments: const [
                            ButtonSegment<AppThemePreference>(
                              value: AppThemePreference.system,
                              icon: Icon(Icons.brightness_auto_outlined),
                              label: Text('System'),
                            ),
                            ButtonSegment<AppThemePreference>(
                              value: AppThemePreference.light,
                              icon: Icon(Icons.light_mode_outlined),
                              label: Text('Light'),
                            ),
                            ButtonSegment<AppThemePreference>(
                              value: AppThemePreference.dark,
                              icon: Icon(Icons.dark_mode_outlined),
                              label: Text('Dark'),
                            ),
                          ],
                          selected: <AppThemePreference>{
                            settings.themePreference,
                          },
                          onSelectionChanged: (selection) {
                            settings.setThemePreference(selection.first);
                          },
                        ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          _SectionHeader(title: 'System & About'),
          Card(
            child: Column(
              children: [
                if (showWindowsFirewall) ...[
                  ListTile(
                    leading: const Icon(Icons.shield_outlined),
                    title: const Text('Windows Firewall Info'),
                    subtitle: const Text('TCP 53317, UDP 53318 & UDP 5353 guidance'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _showWindowsFirewallDialog(context),
                  ),
                  const Divider(height: 1),
                ],
                ListTile(
                  leading: Icon(
                    ios ? CupertinoIcons.arrow_counterclockwise : Icons.restore_outlined,
                    color: ios ? IosPalette.of(context).destructiveRed : null,
                  ),
                  title: Text(
                    'Reset All Settings',
                    style:
                        ios
                            ? TextStyle(
                              color: IosPalette.of(context).destructiveRed,
                            )
                            : null,
                  ),
                  subtitle: const Text('Restore defaults for name, folder, and preferences'),
                  onTap: () => _confirmResetAll(context, settings),
                ),
                Divider(height: 1, indent: ios ? 54 : 0),
                ListTile(
                  leading: Icon(
                    ios ? CupertinoIcons.info_circle : Icons.info_outline,
                  ),
                  title: const Text('About QuickDrop'),
                  subtitle: const Text('Version 1.0.0 • TLS encrypted local transfers'),
                ),
              ],
            ),
          ),
        ],
    );

    return Scaffold(
      appBar:
          ios
              ? const IosNavigationBar(title: 'Settings')
              : macOs
              ? const MacOsToolbar(title: 'Settings')
              : AppBar(title: const Text('Settings')),
      body:
          macOs
              ? Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: settingsList,
                ),
              )
              : settingsList,
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;

  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    final ios = isIosStyle(context);
    if (ios) {
      final palette = IosPalette.of(context);
      return Padding(
        padding: const EdgeInsets.only(left: 16, bottom: 6),
        child: Text(
          title.toUpperCase(),
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            letterSpacing: -0.08,
            color: palette.textSecondary,
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          color: Theme.of(context).colorScheme.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _EditDeviceNameDialog extends StatefulWidget {
  final SettingsProvider settings;

  const _EditDeviceNameDialog({required this.settings});

  @override
  State<_EditDeviceNameDialog> createState() => _EditDeviceNameDialogState();
}

class _EditDeviceNameDialogState extends State<_EditDeviceNameDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.settings.effectiveDeviceName,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Device Name'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            maxLength: 64,
            decoration: InputDecoration(
              labelText: 'Visible name',
              hintText: widget.settings.defaultDeviceName,
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (value) async {
              await widget.settings.setDeviceName(value);
              if (context.mounted) {
                Navigator.of(context).pop();
              }
            },
          ),
          Text(
            'Device default: ${widget.settings.defaultDeviceName}',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () async {
            await widget.settings.resetDeviceName();
            if (context.mounted) {
              Navigator.of(context).pop();
            }
          },
          child: const Text('Reset to Default'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () async {
            await widget.settings.setDeviceName(_controller.text);
            if (context.mounted) {
              Navigator.of(context).pop();
            }
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _EditPortDialog extends StatefulWidget {
  final SettingsProvider settings;

  const _EditPortDialog({required this.settings});

  @override
  State<_EditPortDialog> createState() => _EditPortDialogState();
}

class _EditPortDialogState extends State<_EditPortDialog> {
  late final TextEditingController _controller;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.settings.serverPort.toString(),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Transfer Port'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          labelText: 'TCP port (1024–65535)',
          hintText: AppConstants.defaultPort.toString(),
          errorText: _errorText,
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            await widget.settings.setServerPort(AppConstants.defaultPort);
            if (context.mounted) {
              Navigator.of(context).pop();
            }
          },
          child: const Text('Reset to ${AppConstants.defaultPort}'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () async {
            final parsed = int.tryParse(_controller.text.trim());
            if (parsed == null || parsed < 1024 || parsed > 65535) {
              setState(() {
                _errorText = 'Enter a port between 1024 and 65535.';
              });
              return;
            }
            await widget.settings.setServerPort(parsed);
            if (context.mounted) {
              Navigator.of(context).pop();
            }
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

