import 'dart:io';

/// Interface name and IPv4 address pair returned during local network inspection.
typedef NetworkInterfaceCandidate = ({String name, String address});

/// Abstraction for resolving the device's best local IPv4 address (LAN or hotspot).
abstract class LocalNetworkInfoService {
  /// Returns the preferred non-loopback, non-link-local IPv4 address, or `null`.
  Future<String?> getLocalIpv4Address();
}

/// Default [LocalNetworkInfoService] backed by `dart:io` [NetworkInterface].
///
/// Ranks physical LAN/Wi-Fi adapters ahead of virtual/VPN adapters (such as
/// Hyper-V `vEthernet`, WSL, Docker, VMware, or Bluetooth PAN) so Windows PCs
/// advertise their reachable Wi-Fi/Ethernet IPv4 address.
class DartIoLocalNetworkInfoService implements LocalNetworkInfoService {
  final Future<List<String>> Function()? _candidatesProvider;
  final Future<List<NetworkInterfaceCandidate>> Function()?
  _interfaceCandidatesProvider;

  const DartIoLocalNetworkInfoService({
    Future<List<String>> Function()? candidatesProvider,
    Future<List<NetworkInterfaceCandidate>> Function()?
    interfaceCandidatesProvider,
  }) : _candidatesProvider = candidatesProvider,
       _interfaceCandidatesProvider = interfaceCandidatesProvider;

  @override
  Future<String?> getLocalIpv4Address() async {
    try {
      final List<NetworkInterfaceCandidate> candidates;
      if (_interfaceCandidatesProvider != null) {
        candidates = await _interfaceCandidatesProvider();
      } else if (_candidatesProvider != null) {
        final rawIps = await _candidatesProvider();
        candidates = [
          for (final ip in rawIps) (name: '', address: ip),
        ];
      } else {
        candidates = await _discoverInterfaceCandidates();
      }

      return selectBestIpv4(candidates);
    } catch (_) {
      return null;
    }
  }

  /// Picks the highest-priority reachable IPv4 address from [candidates].
  static String? selectBestIpv4(List<NetworkInterfaceCandidate> candidates) {
    String? bestIp;
    int? bestScore;

    for (final candidate in candidates) {
      final ip = candidate.address.trim();
      final parsed = InternetAddress.tryParse(ip);
      if (parsed == null ||
          parsed.type != InternetAddressType.IPv4 ||
          parsed.isLoopback ||
          parsed.isLinkLocal ||
          ip == '0.0.0.0') {
        continue;
      }

      final score = _scoreCandidate(candidate.name, ip);
      if (bestScore == null || score < bestScore) {
        bestScore = score;
        bestIp = ip;
      }
    }

    return bestIp;
  }

  /// Returns `true` if [interfaceName] looks like a virtual, VPN, or non-LAN adapter.
  static bool isVirtualOrNonLanInterface(String interfaceName) {
    final lower = interfaceName.toLowerCase();
    const virtualKeywords = <String>[
      'vethernet',
      'hyper-v',
      'wsl',
      'docker',
      'vmware',
      'virtualbox',
      'vbox',
      'bluetooth',
      'loopback',
      'tailscale',
      'zerotier',
      'wireguard',
      'openvpn',
      'utun',
      'tun',
      'tap',
      'npcap',
      'bridge',
      'virbr',
      'awdl',
      'llw',
      'anpi',
      'feth',
      'pktap',
      'gif',
      'stf',
      'vmenet',
      'ap1',
      'pdp_ip',
      'ipsec',
    ];
    for (final keyword in virtualKeywords) {
      if (lower.contains(keyword)) return true;
    }
    return false;
  }

  static final RegExp _macOsEthernetRegex = RegExp(r'^en\d+$');

  static bool _isPreferredPhysicalInterface(String interfaceName) {
    final lower = interfaceName.toLowerCase();
    if (_macOsEthernetRegex.hasMatch(lower)) return true;
    const physicalKeywords = <String>[
      'wi-fi',
      'wifi',
      'wlan',
      'ethernet',
      'en0',
      'eth',
      'swlan',
      'ap0',
    ];
    for (final keyword in physicalKeywords) {
      if (lower.contains(keyword)) return true;
    }
    return false;
  }

  static int _scoreCandidate(String interfaceName, String ip) {
    // Lower score = higher priority.
    final isVirtual = isVirtualOrNonLanInterface(interfaceName);
    final isPhysical = !isVirtual && _isPreferredPhysicalInterface(interfaceName);

    final interfaceTier =
        isVirtual
            ? 200
            : isPhysical
            ? 0
            : 50;

    final subnetTier =
        ip.startsWith('192.168.')
            ? 0
            : ip.startsWith('10.')
            ? 10
            : _is172Private(ip)
            ? 20
            : 40;

    return interfaceTier + subnetTier;
  }

  static Future<List<NetworkInterfaceCandidate>>
  _discoverInterfaceCandidates() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
      includeLinkLocal: false,
    );
    final results = <NetworkInterfaceCandidate>[];
    for (final interface in interfaces) {
      for (final address in interface.addresses) {
        final raw = address.address.trim();
        if (raw.isNotEmpty && !address.isLoopback && !address.isLinkLocal) {
          results.add((name: interface.name, address: raw));
        }
      }
    }
    return results;
  }

  static bool _is172Private(String ip) {
    final parts = ip.split('.');
    if (parts.length == 4 && parts[0] == '172') {
      final second = int.tryParse(parts[1]);
      if (second != null && second >= 16 && second <= 31) return true;
    }
    return false;
  }
}
