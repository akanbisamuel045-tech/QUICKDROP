import 'package:quickdrop/core/app_constants.dart';

/// Documents Windows Defender Firewall rules required for QuickDrop on LANs.
abstract final class PlatformFirewallNotes {
  /// TCP port used for encrypted HTTPS file transfers on Private networks.
  static const int transferTcpPort = AppConstants.defaultPort;

  /// UDP port used by QuickDrop LAN multicast/broadcast peer discovery.
  static const int lanDiscoveryUdpPort = AppConstants.lanDiscoveryPort;

  /// UDP multicast port used by mDNS/Bonjour peer discovery.
  static const int mdnsUdpPort = 5353;

  /// Human-readable guidance shown to Windows users if peers are unreachable.
  static const String windowsFirewallGuidance =
      'On Windows, allow QuickDrop through Windows Defender Firewall on '
      'Private networks for inbound/outbound TCP port $transferTcpPort '
      '(HTTPS transfers), UDP port $lanDiscoveryUdpPort (QuickDrop LAN '
      'discovery), and UDP port $mdnsUdpPort (mDNS/Bonjour discovery).';
}
