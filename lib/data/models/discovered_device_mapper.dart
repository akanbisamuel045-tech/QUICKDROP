import 'dart:io' show InternetAddress, InternetAddressType;

import 'package:quickdrop/core/app_constants.dart';
import 'package:quickdrop/domain/entities/discovered_device.dart';

/// Serializes and deserializes [DiscoveredDevice] instances to and from
/// mDNS TXT record attributes.
abstract final class DiscoveredDeviceMapper {
  static const String keyId = 'id';
  static const String keyName = 'name';
  static const String keyType = 'type';
  static const String keyPort = 'port';
  static const String keyProtocols = 'protocols';
  static const String keyVersion = 'v';
  static const String keyCertFingerprint = 'fp';
  static const String keyIp = 'ip';

  /// Converts a [DiscoveredDevice] into mDNS TXT attributes.
  static Map<String, String> toTxtAttributes(
    DiscoveredDevice device, {
    String protocolVersion = AppConstants.protocolVersion,
  }) {
    final attributes = <String, String>{
      keyId: device.id,
      keyName: device.name,
      keyType: device.deviceType.name,
      keyPort: device.port.toString(),
      keyProtocols: device.supportedProtocols.join(','),
      keyVersion: protocolVersion,
    };

    final fp = device.certFingerprint?.trim().toLowerCase();
    if (fp != null && fp.isNotEmpty) {
      attributes[keyCertFingerprint] = fp;
    }

    final ip = device.ipAddress.trim();
    if (_isValidRoutableIpv4(ip)) {
      attributes[keyIp] = ip;
    }

    return attributes;
  }

  /// Attempts to parse a [DiscoveredDevice] from mDNS TXT [attributes].
  ///
  /// Returns `null` if required fields are missing or malformed rather than
  /// throwing an exception.
  static DiscoveredDevice? fromTxtAttributes({
    required Map<String, String> attributes,
    required String? ipAddress,
    int? fallbackPort,
    DateTime? seenAt,
  }) {
    final id = attributes[keyId]?.trim();
    if (id == null || id.isEmpty) return null;

    final name = attributes[keyName]?.trim();
    if (name == null || name.isEmpty) return null;

    final rawHost = ipAddress?.trim();
    final attrIp = attributes[keyIp]?.trim();
    final host =
        (rawHost != null && _isValidIpv4(rawHost))
            ? rawHost
            : (attrIp != null && _isValidRoutableIpv4(attrIp))
            ? attrIp
            : rawHost;
    if (host == null || host.isEmpty) return null;

    final version = attributes[keyVersion]?.trim();
    if (version == null || version.isEmpty) return null;

    final port =
        attributes.containsKey(keyPort)
            ? int.tryParse(attributes[keyPort]!.trim())
            : fallbackPort;
    if (port == null || port < 1 || port > 65535) return null;

    final rawType = attributes[keyType]?.trim().toLowerCase();
    final deviceType = _parseDeviceType(rawType);

    final rawProtocols = attributes[keyProtocols] ?? '';
    final supportedProtocols =
        rawProtocols
            .split(',')
            .map((entry) => entry.trim())
            .where((entry) => entry.isNotEmpty)
            .toList();

    final rawFp = attributes[keyCertFingerprint]?.trim().toLowerCase();
    final certFingerprint =
        (rawFp != null && rawFp.isNotEmpty) ? rawFp : null;

    return DiscoveredDevice(
      id: id,
      name: name,
      ipAddress: host,
      port: port,
      deviceType: deviceType,
      supportedProtocols: supportedProtocols,
      lastSeen: seenAt ?? DateTime.now(),
      certFingerprint: certFingerprint,
    );
  }

  static bool _isValidIpv4(String value) {
    final parsed = InternetAddress.tryParse(value);
    return parsed != null &&
        parsed.type == InternetAddressType.IPv4 &&
        value != '0.0.0.0';
  }

  static bool _isValidRoutableIpv4(String value) {
    final parsed = InternetAddress.tryParse(value);
    return parsed != null &&
        parsed.type == InternetAddressType.IPv4 &&
        !parsed.isLoopback &&
        value != '0.0.0.0';
  }

  static DeviceType _parseDeviceType(String? rawType) {
    if (rawType == null || rawType.isEmpty) return DeviceType.unknown;
    for (final value in DeviceType.values) {
      if (value.name == rawType) return value;
    }
    return DeviceType.unknown;
  }
}
