import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:quickdrop/core/app_constants.dart';
import 'package:quickdrop/data/datasources/local_network_info_service.dart';
import 'package:quickdrop/data/datasources/mdns_discovery_datasource.dart';
import 'package:quickdrop/data/models/discovered_device_mapper.dart';

class _TrackedUdpPeer {
  final String serviceName;
  final Map<String, String> attributes;
  DateTime lastSeen;

  _TrackedUdpPeer({
    required this.serviceName,
    required this.attributes,
    required this.lastSeen,
  });
}

class _KnownPeerEndpoint {
  final InternetAddress address;
  int lastSourcePort;
  DateTime lastSeen;

  _KnownPeerEndpoint({
    required this.address,
    required this.lastSourcePort,
    required this.lastSeen,
  });
}

/// Pure-Dart UDP multicast + LAN broadcast + unicast keepalive discovery
/// datasource implementing [MdnsDiscoveryDatasource].
///
/// Opens per-interface outbound sockets bound to physical Wi-Fi/Ethernet IPv4
/// addresses so Windows machines with virtual adapters (Hyper-V `vEthernet`,
/// WSL, Docker, etc.) always transmit discovery packets on the real LAN.
class UdpLanDiscoveryDatasource implements MdnsDiscoveryDatasource {
  static const String sourceName = 'udp';
  static const MethodChannel _platformChannel = MethodChannel(
    'com.quickdrop.quickdrop/platform',
  );

  final int _port;
  final int? _probeTargetPortOverride;
  final String _multicastAddress;
  final Duration _announceInterval;
  final Duration _probeInterval;
  final Duration _peerTimeout;
  final bool _enableLoopbackForTests;
  final InternetAddress? _bindAddressOverride;

  final StreamController<MdnsServiceEvent> _eventController =
      StreamController<MdnsServiceEvent>.broadcast();
  final Map<String, _TrackedUdpPeer> _peersByKey = <String, _TrackedUdpPeer>{};
  final Map<String, _KnownPeerEndpoint> _knownPeerEndpoints =
      <String, _KnownPeerEndpoint>{};
  final Map<String, RawDatagramSocket> _interfaceSockets =
      <String, RawDatagramSocket>{};
  final Map<String, StreamSubscription<RawSocketEvent>> _interfaceSubscriptions =
      <String, StreamSubscription<RawSocketEvent>>{};

  RawDatagramSocket? _socket;
  StreamSubscription<RawSocketEvent>? _socketSubscription;
  Timer? _announceTimer;
  Timer? _probeTimer;
  Timer? _sweepTimer;

  bool _isBroadcasting = false;
  bool _isDiscovering = false;
  bool _multicastLockAcquired = false;
  bool _disposed = false;

  String? _broadcastServiceName;
  int? _broadcastPort;
  Map<String, String>? _broadcastAttributes;

  UdpLanDiscoveryDatasource({
    int port = AppConstants.lanDiscoveryPort,
    int? probeTargetPortOverride,
    String multicastAddress = AppConstants.lanMulticastAddress,
    Duration announceInterval = const Duration(seconds: 2),
    Duration probeInterval = const Duration(seconds: 4),
    Duration peerTimeout = const Duration(seconds: 15),
    bool enableLoopbackForTests = false,
    InternetAddress? bindAddressOverride,
  }) : _port = port,
       _probeTargetPortOverride = probeTargetPortOverride,
       _multicastAddress = multicastAddress,
       _announceInterval = announceInterval,
       _probeInterval = probeInterval,
       _peerTimeout = peerTimeout,
       _enableLoopbackForTests = enableLoopbackForTests,
       _bindAddressOverride = bindAddressOverride;

  /// Actual bound UDP port (useful in ephemeral-port loopback tests).
  int? get boundPort => _socket?.port;

  @override
  Stream<MdnsServiceEvent> get events => _eventController.stream;

  @override
  Future<void> startBroadcast({
    required String serviceName,
    required int port,
    required Map<String, String> attributes,
  }) async {
    if (_disposed) return;

    _broadcastServiceName = serviceName;
    _broadcastPort = port;
    _broadcastAttributes = Map<String, String>.unmodifiable(attributes);
    _isBroadcasting = true;

    await _ensureSocketOpen();
    if (_disposed || !_isBroadcasting) return;

    _announceTimer?.cancel();
    await _sendAnnounce();
    _announceTimer = Timer.periodic(_announceInterval, (_) {
      _sendAnnounce();
    });
  }

  @override
  Future<void> stopBroadcast() async {
    final wasBroadcasting = _isBroadcasting;
    final serviceName = _broadcastServiceName;
    final attributes = _broadcastAttributes;

    _isBroadcasting = false;
    _announceTimer?.cancel();
    _announceTimer = null;

    if (wasBroadcasting && serviceName != null && attributes != null) {
      await _sendGoodbye(serviceName: serviceName, attributes: attributes);
    }

    _broadcastServiceName = null;
    _broadcastPort = null;
    _broadcastAttributes = null;

    await _closeSocketIfIdle();
  }

  @override
  Future<void> startDiscovery() async {
    if (_disposed) return;

    _isDiscovering = true;
    await _ensureSocketOpen();
    if (_disposed || !_isDiscovering) return;

    _probeTimer?.cancel();
    await _sendProbe();
    _probeTimer = Timer.periodic(_probeInterval, (_) {
      _sendProbe();
    });

    _sweepTimer?.cancel();
    final sweepSeconds = (_peerTimeout.inSeconds ~/ 3).clamp(1, 5);
    _sweepTimer = Timer.periodic(Duration(seconds: sweepSeconds), (_) {
      _sweepExpiredPeers();
    });
  }

  @override
  Future<void> stopDiscovery() async {
    _isDiscovering = false;
    _probeTimer?.cancel();
    _probeTimer = null;
    _sweepTimer?.cancel();
    _sweepTimer = null;
    _peersByKey.clear();

    await _closeSocketIfIdle();
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await stopDiscovery();
    await stopBroadcast();
    await _forceCloseSocket();
    await _eventController.close();
  }

  Future<void> _ensureSocketOpen() async {
    if (_disposed) return;

    if (_socket == null) {
      await _acquireAndroidMulticastLock();

      final bindAddress = _bindAddressOverride ?? InternetAddress.anyIPv4;
      RawDatagramSocket socket;
      try {
        socket = await RawDatagramSocket.bind(
          bindAddress,
          _port,
          reuseAddress: true,
        );
      } on SocketException {
        // If another local instance already owns the discovery port, fall back
        // to an ephemeral port so probes and unicast replies still function.
        socket = await RawDatagramSocket.bind(
          bindAddress,
          0,
          reuseAddress: true,
        );
      }

      if (_disposed) {
        socket.close();
        return;
      }

      try {
        socket.broadcastEnabled = true;
      } catch (_) {}
      try {
        socket.multicastLoopback = _enableLoopbackForTests;
      } catch (_) {}

      if (!_enableLoopbackForTests) {
        await _joinMulticastGroups(socket);
      }

      _socket = socket;
      _socketSubscription = socket.listen(
        (event) => _onSocketEvent(socket, event),
        onError: (_) {},
        cancelOnError: false,
      );
    }

    if (!_enableLoopbackForTests) {
      await _syncInterfaceSockets();
    }
  }

  Future<void> _syncInterfaceSockets() async {
    if (_disposed || _enableLoopbackForTests) return;

    final activeIps = <String, InternetAddress>{};
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
        includeLinkLocal: false,
      );
      for (final interface in interfaces) {
        if (DartIoLocalNetworkInfoService.isVirtualOrNonLanInterface(
          interface.name,
        )) {
          continue;
        }
        for (final addr in interface.addresses) {
          if (!addr.isLoopback &&
              !addr.isLinkLocal &&
              addr.address != '0.0.0.0') {
            activeIps[addr.address] = addr;
          }
        }
      }
    } catch (_) {
      return;
    }

    // Close sockets for interfaces that went away.
    final staleKeys =
        _interfaceSockets.keys
            .where((ip) => !activeIps.containsKey(ip))
            .toList();
    for (final ip in staleKeys) {
      await _interfaceSubscriptions.remove(ip)?.cancel();
      _interfaceSockets.remove(ip)?.close();
    }

    // Open an interface-bound outbound socket for each active physical IPv4.
    for (final entry in activeIps.entries) {
      if (_interfaceSockets.containsKey(entry.key) || _disposed) continue;
      try {
        final ifaceSocket = await RawDatagramSocket.bind(
          entry.value,
          0,
          reuseAddress: true,
        );
        if (_disposed) {
          ifaceSocket.close();
          return;
        }
        try {
          ifaceSocket.broadcastEnabled = true;
        } catch (_) {}
        try {
          ifaceSocket.multicastHops = 1;
        } catch (_) {}
        try {
          ifaceSocket.multicastLoopback = false;
        } catch (_) {}

        _interfaceSockets[entry.key] = ifaceSocket;
        _interfaceSubscriptions[entry.key] = ifaceSocket.listen(
          (event) => _onSocketEvent(ifaceSocket, event),
          onError: (_) {},
          cancelOnError: false,
        );
      } catch (_) {}
    }
  }

  Future<void> _joinMulticastGroups(RawDatagramSocket socket) async {
    final group = InternetAddress.tryParse(_multicastAddress);
    if (group == null) return;

    var joinedAny = false;
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
        includeLinkLocal: false,
      );
      for (final interface in interfaces) {
        if (DartIoLocalNetworkInfoService.isVirtualOrNonLanInterface(
          interface.name,
        )) {
          continue;
        }
        try {
          socket.joinMulticast(group, interface);
          joinedAny = true;
        } catch (_) {}
      }
    } catch (_) {}

    if (!joinedAny) {
      try {
        socket.joinMulticast(group);
      } catch (_) {}
    }
  }

  Future<void> _closeSocketIfIdle() async {
    if (_isBroadcasting || _isDiscovering) return;
    await _forceCloseSocket();
  }

  Future<void> _forceCloseSocket() async {
    await _socketSubscription?.cancel();
    _socketSubscription = null;
    final socket = _socket;
    _socket = null;
    socket?.close();

    for (final sub in _interfaceSubscriptions.values) {
      await sub.cancel();
    }
    _interfaceSubscriptions.clear();
    for (final ifaceSocket in _interfaceSockets.values) {
      ifaceSocket.close();
    }
    _interfaceSockets.clear();
    _knownPeerEndpoints.clear();

    await _releaseAndroidMulticastLock();
  }

  Future<void> _acquireAndroidMulticastLock() async {
    if (_multicastLockAcquired ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    try {
      await _platformChannel.invokeMethod<bool>('acquireMulticastLock');
      _multicastLockAcquired = true;
    } catch (_) {}
  }

  Future<void> _releaseAndroidMulticastLock() async {
    if (!_multicastLockAcquired ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    _multicastLockAcquired = false;
    try {
      await _platformChannel.invokeMethod<bool>('releaseMulticastLock');
    } catch (_) {}
  }

  void _onSocketEvent(RawDatagramSocket socket, RawSocketEvent event) {
    if (event != RawSocketEvent.read || _disposed) return;

    Datagram? datagram;
    while ((datagram = socket.receive()) != null) {
      _handleDatagram(datagram!, replySocket: socket);
    }
  }

  void _handleDatagram(
    Datagram datagram, {
    required RawDatagramSocket replySocket,
  }) {
    if (_disposed) return;
    if (datagram.address.isLoopback && !_enableLoopbackForTests) return;

    // Ignore packets originating from our own local interfaces in production.
    if (!_enableLoopbackForTests &&
        _interfaceSockets.containsKey(datagram.address.address)) {
      return;
    }

    Map<String, dynamic> decoded;
    try {
      final raw = utf8.decode(datagram.data);
      final parsed = jsonDecode(raw);
      if (parsed is! Map<String, dynamic>) return;
      decoded = parsed;
    } catch (_) {
      return;
    }

    final kind = decoded['kind'] as String?;
    switch (kind) {
      case 'probe':
        _recordKnownPeerEndpoint(datagram.address, datagram.port);
        if (_isBroadcasting) {
          _sendAnnounceTo(replySocket, datagram.address, datagram.port);
          final targetPort = _probeTargetPortOverride ?? _port;
          if (targetPort != datagram.port && targetPort > 0) {
            _sendAnnounceTo(replySocket, datagram.address, targetPort);
          }
        }
        break;
      case 'announce':
        _recordKnownPeerEndpoint(datagram.address, datagram.port);
        if (!_isDiscovering) return;
        _handleAnnounce(datagram, decoded);
        break;
      case 'goodbye':
        if (!_isDiscovering) return;
        _handleGoodbye(decoded);
        break;
      default:
        break;
    }
  }

  void _recordKnownPeerEndpoint(InternetAddress address, int sourcePort) {
    final key = address.address;
    final existing = _knownPeerEndpoints[key];
    final now = DateTime.now();
    if (existing != null) {
      existing.lastSourcePort = sourcePort;
      existing.lastSeen = now;
    } else {
      _knownPeerEndpoints[key] = _KnownPeerEndpoint(
        address: address,
        lastSourcePort: sourcePort,
        lastSeen: now,
      );
    }
  }

  void _handleAnnounce(Datagram datagram, Map<String, dynamic> json) {
    final serviceName = (json['serviceName'] as String?)?.trim();
    final port = json['port'];
    final rawAttributes = json['attributes'];
    if (serviceName == null ||
        serviceName.isEmpty ||
        port is! int ||
        rawAttributes is! Map) {
      return;
    }

    final attributes = <String, String>{};
    for (final entry in rawAttributes.entries) {
      final k = entry.key?.toString();
      final v = entry.value?.toString();
      if (k != null && v != null) {
        attributes[k] = v;
      }
    }

    final peerKey =
        attributes[DiscoveredDeviceMapper.keyId]?.trim().isNotEmpty == true
            ? attributes[DiscoveredDeviceMapper.keyId]!.trim()
            : serviceName;

    _peersByKey[peerKey] = _TrackedUdpPeer(
      serviceName: serviceName,
      attributes: Map<String, String>.unmodifiable(attributes),
      lastSeen: DateTime.now(),
    );

    if (!_eventController.isClosed) {
      _eventController.add(
        MdnsServiceResolvedEvent(
          serviceName: serviceName,
          host: datagram.address.address,
          port: port,
          attributes: Map<String, String>.unmodifiable(attributes),
          source: sourceName,
        ),
      );
    }
  }

  void _handleGoodbye(Map<String, dynamic> json) {
    final serviceName = (json['serviceName'] as String?)?.trim() ?? '';
    final rawAttributes = json['attributes'];
    final attributes = <String, String>{'goodbye': '1'};
    if (rawAttributes is Map) {
      for (final entry in rawAttributes.entries) {
        final k = entry.key?.toString();
        final v = entry.value?.toString();
        if (k != null && v != null) {
          attributes[k] = v;
        }
      }
    }

    final peerKey =
        attributes[DiscoveredDeviceMapper.keyId]?.trim().isNotEmpty == true
            ? attributes[DiscoveredDeviceMapper.keyId]!.trim()
            : serviceName;

    _peersByKey.remove(peerKey);
    if (!_eventController.isClosed &&
        (serviceName.isNotEmpty || attributes.length > 1)) {
      _eventController.add(
        MdnsServiceLostEvent(
          serviceName: serviceName,
          attributes: Map<String, String>.unmodifiable(attributes),
          source: sourceName,
        ),
      );
    }
  }

  void _sweepExpiredPeers() {
    if (_disposed || !_isDiscovering) return;

    final now = DateTime.now();
    final endpointCutoff = now.subtract(_peerTimeout * 2);
    _knownPeerEndpoints.removeWhere(
      (_, endpoint) => endpoint.lastSeen.isBefore(endpointCutoff),
    );

    if (_peersByKey.isEmpty) return;

    final cutoff = now.subtract(_peerTimeout);
    final expiredKeys = <String>[];
    for (final entry in _peersByKey.entries) {
      if (entry.value.lastSeen.isBefore(cutoff)) {
        expiredKeys.add(entry.key);
      }
    }

    for (final key in expiredKeys) {
      final removed = _peersByKey.remove(key);
      if (removed != null && !_eventController.isClosed) {
        _eventController.add(
          MdnsServiceLostEvent(
            serviceName: removed.serviceName,
            attributes: removed.attributes,
            source: sourceName,
          ),
        );
      }
    }
  }

  Future<void> _sendProbe() async {
    final payload = utf8.encode(
      jsonEncode(const <String, dynamic>{
        'kind': 'probe',
        'v': AppConstants.protocolVersion,
      }),
    );
    await _sendToTargets(payload, includeKnownPeersUnicast: true);
  }

  Future<void> _sendAnnounce() async {
    final payload = _encodeAnnouncePayload();
    if (payload == null) return;
    await _sendToTargets(payload, includeKnownPeersUnicast: true);
  }

  void _sendAnnounceTo(
    RawDatagramSocket socket,
    InternetAddress address,
    int port,
  ) {
    final payload = _encodeAnnouncePayload();
    if (payload == null) return;
    try {
      socket.send(payload, address, port);
    } catch (_) {}
  }

  Future<void> _sendGoodbye({
    required String serviceName,
    required Map<String, String> attributes,
  }) async {
    final id = attributes[DiscoveredDeviceMapper.keyId];
    final payload = utf8.encode(
      jsonEncode(<String, dynamic>{
        'kind': 'goodbye',
        'serviceName': serviceName,
        'attributes': <String, String>{
          if (id != null && id.isNotEmpty) DiscoveredDeviceMapper.keyId: id,
        },
      }),
    );

    await _sendToTargets(payload, includeKnownPeersUnicast: true);
  }

  List<int>? _encodeAnnouncePayload() {
    final serviceName = _broadcastServiceName;
    final port = _broadcastPort;
    final attributes = _broadcastAttributes;
    if (serviceName == null || port == null || attributes == null) {
      return null;
    }
    return utf8.encode(
      jsonEncode(<String, dynamic>{
        'kind': 'announce',
        'v': AppConstants.protocolVersion,
        'serviceName': serviceName,
        'port': port,
        'attributes': attributes,
      }),
    );
  }

  Future<void> _sendToTargets(
    List<int> payload, {
    required bool includeKnownPeersUnicast,
  }) async {
    final primarySocket = _socket;
    if (primarySocket == null || _disposed) return;

    final targetPort = _probeTargetPortOverride ?? _port;
    if (_enableLoopbackForTests) {
      if (targetPort > 0) {
        try {
          primarySocket.send(payload, InternetAddress.loopbackIPv4, targetPort);
        } catch (_) {}
      }
      if (includeKnownPeersUnicast) {
        for (final endpoint in _knownPeerEndpoints.values) {
          try {
            primarySocket.send(
              payload,
              endpoint.address,
              endpoint.lastSourcePort,
            );
          } catch (_) {}
        }
      }
      return;
    }

    await _syncInterfaceSockets();

    final multicast = InternetAddress.tryParse(_multicastAddress);
    final limitedBroadcast = InternetAddress('255.255.255.255');

    if (_interfaceSockets.isNotEmpty) {
      for (final entry in _interfaceSockets.entries) {
        final localIp = entry.key;
        final ifaceSocket = entry.value;

        if (multicast != null) {
          try {
            ifaceSocket.send(payload, multicast, targetPort);
          } catch (_) {}
        }
        try {
          ifaceSocket.send(payload, limitedBroadcast, targetPort);
        } catch (_) {}

        final parts = localIp.split('.');
        if (parts.length == 4) {
          final subnetBroadcast = InternetAddress.tryParse(
            '${parts[0]}.${parts[1]}.${parts[2]}.255',
          );
          if (subnetBroadcast != null) {
            try {
              ifaceSocket.send(payload, subnetBroadcast, targetPort);
            } catch (_) {}
          }
        }
      }
    } else {
      // Fallback if no physical interface sockets could be bound.
      if (multicast != null) {
        try {
          primarySocket.send(payload, multicast, targetPort);
        } catch (_) {}
      }
      try {
        primarySocket.send(payload, limitedBroadcast, targetPort);
      } catch (_) {}
    }

    if (includeKnownPeersUnicast && _knownPeerEndpoints.isNotEmpty) {
      final senderSocket =
          _interfaceSockets.isNotEmpty
              ? _interfaceSockets.values.first
              : primarySocket;
      for (final endpoint in _knownPeerEndpoints.values) {
        try {
          senderSocket.send(payload, endpoint.address, targetPort);
        } catch (_) {}
        if (endpoint.lastSourcePort != targetPort &&
            endpoint.lastSourcePort > 0) {
          try {
            senderSocket.send(
              payload,
              endpoint.address,
              endpoint.lastSourcePort,
            );
          } catch (_) {}
        }
      }
    }
  }
}
