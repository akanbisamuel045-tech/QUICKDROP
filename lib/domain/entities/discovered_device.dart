/// Supported platform types for discovered local-network devices.
enum DeviceType { android, ios, macos, windows, unknown }

/// Immutable representation of a peer device discovered on the local network.
class DiscoveredDevice {
  final String id;
  final String name;
  final String ipAddress;
  final int port;
  final DeviceType deviceType;
  final List<String> supportedProtocols;
  final DateTime lastSeen;
  final String? certFingerprint;

  DiscoveredDevice({
    required this.id,
    required this.name,
    required this.ipAddress,
    required this.port,
    required this.deviceType,
    required List<String> supportedProtocols,
    required this.lastSeen,
    this.certFingerprint,
  }) : supportedProtocols = List<String>.unmodifiable(supportedProtocols);

  DiscoveredDevice copyWith({
    String? id,
    String? name,
    String? ipAddress,
    int? port,
    DeviceType? deviceType,
    List<String>? supportedProtocols,
    DateTime? lastSeen,
    String? certFingerprint,
  }) {
    return DiscoveredDevice(
      id: id ?? this.id,
      name: name ?? this.name,
      ipAddress: ipAddress ?? this.ipAddress,
      port: port ?? this.port,
      deviceType: deviceType ?? this.deviceType,
      supportedProtocols: supportedProtocols ?? this.supportedProtocols,
      lastSeen: lastSeen ?? this.lastSeen,
      certFingerprint: certFingerprint ?? this.certFingerprint,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DiscoveredDevice &&
        other.id == id &&
        other.name == name &&
        other.ipAddress == ipAddress &&
        other.port == port &&
        other.deviceType == deviceType &&
        _listEquals(other.supportedProtocols, supportedProtocols) &&
        other.lastSeen == lastSeen &&
        other.certFingerprint == certFingerprint;
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    ipAddress,
    port,
    deviceType,
    Object.hashAll(supportedProtocols),
    lastSeen,
    certFingerprint,
  );

  @override
  String toString() {
    return 'DiscoveredDevice('
        'id: $id, '
        'name: $name, '
        'ipAddress: $ipAddress, '
        'port: $port, '
        'deviceType: $deviceType, '
        'supportedProtocols: $supportedProtocols, '
        'lastSeen: $lastSeen, '
        'certFingerprint: $certFingerprint'
        ')';
  }
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
