import 'dart:io' show InternetAddress;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:quickdrop/core/app_constants.dart';
import 'package:quickdrop/core/app_theme.dart';
import 'package:quickdrop/domain/entities/discovered_device.dart';
import 'package:quickdrop/domain/entities/pairing_payload.dart';

/// Platform-adaptive dialog for connecting directly to a receiver by IP address and port.
class DirectConnectDialog extends StatefulWidget {
  const DirectConnectDialog({super.key});

  @override
  State<DirectConnectDialog> createState() => _DirectConnectDialogState();
}

class _DirectConnectDialogState extends State<DirectConnectDialog> {
  final TextEditingController _ipController = TextEditingController();
  final TextEditingController _portController = TextEditingController(
    text: AppConstants.defaultPort.toString(),
  );

  String? _errorMessage;

  @override
  void dispose() {
    _ipController.dispose();
    _portController.dispose();
    super.dispose();
  }

  void _submit() {
    final ip = _ipController.text.trim();
    if (ip.isEmpty || InternetAddress.tryParse(ip) == null) {
      setState(() {
        _errorMessage = 'Enter a valid IPv4 or IPv6 address.';
      });
      return;
    }

    final port = int.tryParse(_portController.text.trim());
    if (port == null || port < 1 || port > 65535) {
      setState(() {
        _errorMessage = 'Port must be between 1 and 65535.';
      });
      return;
    }

    final payload = PairingPayload(
      device: DiscoveredDevice(
        id: 'manual-$ip:$port',
        name: 'Direct ($ip)',
        ipAddress: ip,
        port: port,
        deviceType: DeviceType.unknown,
        supportedProtocols: const ['https', 'http'],
        lastSeen: DateTime.now(),
      ),
    );
    Navigator.of(context).pop(payload);
  }

  @override
  Widget build(BuildContext context) {
    final macOs = isMacOsStyle(context);
    final ios = isIosStyle(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    if (ios) {
      final iosPalette = IosPalette.of(context);
      return CupertinoAlertDialog(
        title: const Text('Connect by IP'),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Enter the IP address shown on the receiving device.',
                style: TextStyle(
                  fontSize: 13,
                  color: iosPalette.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CupertinoTextField(
                    controller: _ipController,
                    autofocus: true,
                    placeholder: '192.168.1.42',
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 9,
                    ),
                    onChanged: (_) {
                      if (_errorMessage != null) {
                        setState(() => _errorMessage = null);
                      }
                    },
                    onSubmitted: (_) => _submit(),
                  ),
                  const SizedBox(height: 8),
                  CupertinoTextField(
                    controller: _portController,
                    placeholder: 'Port',
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 9,
                    ),
                    onSubmitted: (_) => _submit(),
                  ),
                ],
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 8),
                Text(
                  _errorMessage!,
                  style: TextStyle(
                    fontSize: 12,
                    color: iosPalette.destructiveRed,
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: _submit,
            child: const Text('Connect'),
          ),
        ],
      );
    }

    return AlertDialog(
      title: const Text('Connect by IP'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Enter the IP address shown on the receiving device.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _ipController,
                    autofocus: true,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'IP Address',
                      hintText: '192.168.1.42',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(macOs ? 8 : 4),
                      ),
                    ),
                    onChanged: (_) {
                      if (_errorMessage != null) {
                        setState(() => _errorMessage = null);
                      }
                    },
                    onSubmitted: (_) => _submit(),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _portController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      labelText: 'Port',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(macOs ? 8 : 4),
                      ),
                    ),
                    onSubmitted: (_) => _submit(),
                  ),
                ),
              ],
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                _errorMessage!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Connect'),
        ),
      ],
    );
  }
}
