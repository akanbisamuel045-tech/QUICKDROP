import 'dart:io' show InternetAddress;

import 'package:quickdrop/domain/entities/discovered_device.dart';
import 'package:quickdrop/domain/entities/pairing_payload.dart';

/// Encodes and decodes [PairingPayload] instances to/from `quickdrop://connect` URIs.
abstract final class QuickDropUriCodec {
  static const String scheme = 'quickdrop';
  static const String host = 'connect';

  /// Encodes [payload] into a compact `quickdrop://connect?...` pairing URI.
  static String encode(PairingPayload payload) {
    final device = payload.device;
    final params = <String, String>{
      'id': device.id,
      'name': device.name,
      'ip': device.ipAddress,
      'port': device.port.toString(),
      'type': device.deviceType.name,
      'protocols': device.supportedProtocols.join(','),
    };

    final fp = device.certFingerprint?.trim().toLowerCase();
    if (fp != null && fp.isNotEmpty) {
      params['fp'] = fp;
    }

    final pin = payload.pin?.trim();
    if (pin != null && pin.isNotEmpty) {
      params['pin'] = pin;
    }

    final ssid = payload.hotspotSsid?.trim();
    if (ssid != null && ssid.isNotEmpty) {
      params['ssid'] = ssid;
    }

    return Uri(
      scheme: scheme,
      host: host,
      queryParameters: params,
    ).toString();
  }

  /// Safely decodes a `quickdrop://connect?...` URI, returning `null` if invalid.
  static PairingPayload? decode(String rawUri, {DateTime? seenAt}) {
    final trimmed = rawUri.trim();
    if (trimmed.isEmpty) return null;

    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.scheme != scheme || uri.host != host) return null;

    final params = uri.queryParameters;

    final id = params['id']?.trim();
    if (id == null || id.isEmpty) return null;

    final name = params['name']?.trim();
    if (name == null || name.isEmpty) return null;

    final ip = params['ip']?.trim();
    if (ip == null || ip.isEmpty || InternetAddress.tryParse(ip) == null) {
      return null;
    }

    final port = int.tryParse(params['port']?.trim() ?? '');
    if (port == null || port < 1 || port > 65535) return null;

    final rawPin = params['pin']?.trim();
    String? pin;
    if (rawPin != null && rawPin.isNotEmpty) {
      if (!RegExp(r'^\d{4}$').hasMatch(rawPin)) return null;
      pin = rawPin;
    }

    final rawFp = params['fp']?.trim().toLowerCase();
    final fp = (rawFp != null && rawFp.isNotEmpty) ? rawFp : null;

    final rawSsid = params['ssid']?.trim();
    final ssid = (rawSsid != null && rawSsid.isNotEmpty) ? rawSsid : null;

    final rawProtocols = params['protocols'] ?? '';
    final protocols =
        rawProtocols
            .split(',')
            .map((entry) => entry.trim())
            .where((entry) => entry.isNotEmpty)
            .toList();

    final deviceType = _parseDeviceType(params['type']?.trim().toLowerCase());

    return PairingPayload(
      device: DiscoveredDevice(
        id: id,
        name: name,
        ipAddress: ip,
        port: port,
        deviceType: deviceType,
        supportedProtocols: protocols.isEmpty ? const ['http'] : protocols,
        lastSeen: seenAt ?? DateTime.now(),
        certFingerprint: fp,
      ),
      pin: pin,
      hotspotSsid: ssid,
    );
  }

  static DeviceType _parseDeviceType(String? raw) {
    if (raw == null || raw.isEmpty) return DeviceType.unknown;
    for (final value in DeviceType.values) {
      if (value.name == raw) return value;
    }
    return DeviceType.unknown;
  }
}

