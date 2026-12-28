import 'dart:async';
import 'dart:io' show InternetAddress, InternetAddressType;

import 'package:quickdrop/data/datasources/mdns_discovery_datasource.dart';
import 'package:quickdrop/data/models/discovered_device_mapper.dart';
import 'package:quickdrop/domain/entities/discovered_device.dart';
import 'package:quickdrop/domain/repositories/discovery_repository.dart';

/// [DiscoveryRepository] implementation managing peer deduplication,
/// self-filtering, and immutable snapshot streaming over mDNS.
class DiscoveryRepositoryImpl implements DiscoveryRepository {
  final MdnsDiscoveryDatasource _datasource;
  final DateTime Function() _clock;
  final Map<String, DiscoveredDevice> _peersById = <String, DiscoveredDevice>{};
  final Map<String, String> _serviceNameToPeerId = <String, String>{};
  final Map<String, Set<String>> _peerSourcesById = <String, Set<String>>{};
  final StreamController<List<DiscoveredDevice>> _devicesController =
      StreamController<List<DiscoveredDevice>>.broadcast();

  StreamSubscription<MdnsServiceEvent>? _eventsSubscription;
  String? _localDeviceId;
  bool _disposed = false;

  DiscoveryRepositoryImpl({
    required MdnsDiscoveryDatasource datasource,
    DateTime Function()? clock,
  }) : _datasource = datasource,
       _clock = clock ?? DateTime.now;

  @override
  Stream<List<DiscoveredDevice>> get discoveredDevices =>
      _devicesController.stream;

  @override
  Future<void> startAdvertising({required DiscoveredDevice localDevice}) async {
    if (_disposed) return;

    final attributes = DiscoveredDeviceMapper.toTxtAttributes(localDevice);
    await _datasource.startBroadcast(
      serviceName: localDevice.name,
      port: localDevice.port,
      attributes: attributes,
    );
  }

  @override
  Future<void> stopAdvertising() async {
    if (_disposed) return;
    await _datasource.stopBroadcast();
  }

  @override
  Future<void> startDiscovery({required String localDeviceId}) async {
    if (_disposed) return;

    await stopDiscovery();
    if (_disposed) return;

    _localDeviceId = localDeviceId;
    _eventsSubscription = _datasource.events.listen(_handleServiceEvent);
    await _datasource.startDiscovery();
  }

  @override
  Future<void> stopDiscovery() async {
    await _eventsSubscription?.cancel();
    _eventsSubscription = null;
    _localDeviceId = null;

    await _datasource.stopDiscovery();

    if (_peersById.isNotEmpty || _peerSourcesById.isNotEmpty) {
      _peersById.clear();
      _serviceNameToPeerId.clear();
      _peerSourcesById.clear();
      _emitSnapshot();
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;

    await _eventsSubscription?.cancel();
    _eventsSubscription = null;
    _localDeviceId = null;

    _peersById.clear();
    _serviceNameToPeerId.clear();
    _peerSourcesById.clear();

    await _datasource.dispose();
    await _devicesController.close();
  }

  void _handleServiceEvent(MdnsServiceEvent event) {
    if (_disposed) return;

    switch (event) {
      case MdnsServiceResolvedEvent():
        _handleServiceResolved(event);
        break;
      case MdnsServiceLostEvent():
        _handleServiceLost(event);
        break;
    }
  }

  void _handleServiceResolved(MdnsServiceResolvedEvent event) {
    final parsed = DiscoveredDeviceMapper.fromTxtAttributes(
      attributes: event.attributes,
      ipAddress: event.host,
      fallbackPort: event.port,
      seenAt: _clock(),
    );
    if (parsed == null) return;
    if (parsed.id == _localDeviceId) return;

    final existing = _peersById[parsed.id];
    final device =
        (existing != null &&
                _isNumericIpv4(existing.ipAddress) &&
                !_isNumericIpv4(parsed.ipAddress))
            ? parsed.copyWith(ipAddress: existing.ipAddress)
            : parsed;

    _peersById[device.id] = device;
    _serviceNameToPeerId[event.serviceName] = device.id;
    _peerSourcesById.putIfAbsent(device.id, () => <String>{}).add(event.source);
    _emitSnapshot();
  }

  static bool _isNumericIpv4(String value) {
    final addr = InternetAddress.tryParse(value.trim());
    return addr != null && addr.type == InternetAddressType.IPv4;
  }

  void _handleServiceLost(MdnsServiceLostEvent event) {
    final attributeId = event.attributes[DiscoveredDeviceMapper.keyId]?.trim();
    final peerId =
        (attributeId != null && attributeId.isNotEmpty)
            ? attributeId
            : _serviceNameToPeerId[event.serviceName];

    if (peerId == null) return;

    final isExplicitGoodbye = event.attributes['goodbye'] == '1';
    final sources = _peerSourcesById[peerId];
    if (isExplicitGoodbye) {
      _peerSourcesById.remove(peerId);
    } else if (sources != null) {
      sources.remove(event.source);
      if (sources.isNotEmpty) {
        // Another discovery backend still sees this peer alive; keep it listed.
        return;
      }
      _peerSourcesById.remove(peerId);
    }

    _serviceNameToPeerId.remove(event.serviceName);
    final removed = _peersById.remove(peerId);
    if (removed != null) {
      _emitSnapshot();
    }
  }

  void _emitSnapshot() {
    if (_devicesController.isClosed) return;
    _devicesController.add(List<DiscoveredDevice>.unmodifiable(_peersById.values));
  }
}

