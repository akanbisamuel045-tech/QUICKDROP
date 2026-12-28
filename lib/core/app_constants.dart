/// Application-wide constants for QuickDrop local discovery and networking.
abstract final class AppConstants {
  /// mDNS/Bonjour service type used for advertising and discovering peers.
  static const String serviceType = '_quickdrop._tcp';

  /// Default TCP port advertised for peer connections.
  static const int defaultPort = 53317;

  /// UDP port used for QuickDrop LAN multicast/broadcast peer discovery.
  static const int lanDiscoveryPort = 53318;

  /// Multicast IPv4 group used for QuickDrop LAN peer discovery.
  static const String lanMulticastAddress = '224.0.0.167';

  /// QuickDrop discovery protocol version advertised in TXT records.
  static const String protocolVersion = '1.0';

  /// Dedicated BLE GATT service UUID for offline nearby peer detection.
  static const String bleServiceUuid = '7d2e4c10-9a3b-4f8e-b62c-51a0f8c3d901';
}
