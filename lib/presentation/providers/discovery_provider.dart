import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:quickdrop/data/datasources/ble_discovery_datasource.dart';
import 'package:quickdrop/domain/entities/discovered_device.dart';
import 'package:quickdrop/domain/repositories/discovery_repository.dart';

/// UI state manager for discovering nearby QuickDrop peers over mDNS and BLE.
class DiscoveryProvider extends ChangeNotifier {
  final DiscoveryRepository _repository;
  final BleDiscoveryDatasource? _bleDatasource;
  final String _localDeviceId;

  StreamSubscription<List<DiscoveredDevice>>? _devicesSubscription;
  StreamSubscription<List<BleNearbyPeer>>? _bleSubscription;
  List<DiscoveredDevice> _devices = const <DiscoveredDevice>[];
  List<BleNearbyPeer> _bleNearbyPeers = const <BleNearbyPeer>[];
  bool _isScanning = false;
  String? _errorMessage;
  bool _disposed = false;

  DiscoveryProvider({
    required DiscoveryRepository repository,
    required String localDeviceId,
    BleDiscoveryDatasource? bleDatasource,
  }) : _repository = repository,
       _localDeviceId = localDeviceId,
       _bleDatasource = bleDatasource;

  /// Current deduplicated list of discovered mDNS peers.
  List<DiscoveredDevice> get devices => _devices;

  /// Nearby QuickDrop peers detected via offline BLE advertisements.
  List<BleNearbyPeer> get bleNearbyPeers => _bleNearbyPeers;

  /// Hint banner message when BLE detects nearby devices not yet on LAN.
  String? get bleHintMessage {
    if (_bleNearbyPeers.isEmpty) return null;
    return '${_bleNearbyPeers.length} nearby device(s) detected via Bluetooth '
        '— make sure both devices are on the same Wi-Fi or hotspot';
  }

  /// Whether local network scanning is currently active.
  bool get isScanning => _isScanning;

  /// Last discovery error message, if any.
  String? get errorMessage => _errorMessage;

  /// Begins listening for discovered peers on mDNS and (if supported) BLE.
  Future<void> startScanning() async {
    if (_disposed || _isScanning) return;

    _errorMessage = null;
    _isScanning = true;
    _notifySafely();

    _devicesSubscription?.cancel();
    _devicesSubscription = _repository.discoveredDevices.listen(
      (peers) {
        if (_disposed) return;
        _devices = List<DiscoveredDevice>.unmodifiable(peers);
        _errorMessage = null;
        _notifySafely();
      },
      onError: (Object error) {
        if (_disposed) return;
        _errorMessage = 'Discovery error: $error';
        _isScanning = false;
        _notifySafely();
      },
    );

    final ble = _bleDatasource;
    if (ble != null && ble.isSupported) {
      await _bleSubscription?.cancel();
      _bleSubscription = ble.nearbyPeers.listen(
        (peers) {
          if (_disposed) return;
          _bleNearbyPeers = List<BleNearbyPeer>.unmodifiable(peers);
          _notifySafely();
        },
        onError: (_) {
          // BLE fallback failures must never interrupt LAN discovery.
        },
      );
      try {
        await ble.startScanning();
      } catch (_) {}
    }

    try {
      await _repository.startDiscovery(localDeviceId: _localDeviceId);
    } catch (error) {
      await _devicesSubscription?.cancel();
      _devicesSubscription = null;
      if (_disposed) return;
      _isScanning = false;
      _errorMessage = 'Could not start discovery: $error';
      _notifySafely();
    }
  }

  /// Stops scanning for peers and clears active subscriptions.
  Future<void> stopScanning() async {
    await _devicesSubscription?.cancel();
    _devicesSubscription = null;
    await _bleSubscription?.cancel();
    _bleSubscription = null;

    if (!_disposed) {
      _isScanning = false;
      _devices = const <DiscoveredDevice>[];
      _bleNearbyPeers = const <BleNearbyPeer>[];
      _notifySafely();
    }

    final ble = _bleDatasource;
    if (ble != null && ble.isSupported) {
      try {
        await ble.stopScanning();
      } catch (_) {}
    }

    try {
      await _repository.stopDiscovery();
    } catch (error) {
      if (_disposed) return;
      _errorMessage = 'Could not stop discovery: $error';
      _notifySafely();
    }
  }

  /// Restarts local network discovery.
  Future<void> refresh() async {
    await stopScanning();
    await startScanning();
  }

  void _notifySafely() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _devicesSubscription?.cancel();
    _devicesSubscription = null;
    _bleSubscription?.cancel();
    _bleSubscription = null;
    super.dispose();
  }
}
