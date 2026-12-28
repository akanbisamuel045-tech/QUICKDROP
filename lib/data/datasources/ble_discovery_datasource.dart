import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_ble_peripheral/flutter_ble_peripheral.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:quickdrop/core/app_constants.dart';

/// Immutable summary of a nearby QuickDrop device detected via BLE.
class BleNearbyPeer {
  final String id;
  final String name;
  final int rssi;
  final DateTime lastSeen;

  const BleNearbyPeer({
    required this.id,
    required this.name,
    required this.rssi,
    required this.lastSeen,
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BleNearbyPeer &&
        other.id == id &&
        other.name == name &&
        other.rssi == rssi &&
        other.lastSeen == lastSeen;
  }

  @override
  int get hashCode => Object.hash(id, name, rssi, lastSeen);

  @override
  String toString() =>
      'BleNearbyPeer(id: $id, name: $name, rssi: $rssi, lastSeen: $lastSeen)';
}

/// Abstraction for offline BLE nearby peer scanning and advertising.
abstract class BleDiscoveryDatasource {
  /// Whether BLE scanning/advertising is supported on the current platform.
  bool get isSupported;

  /// Stream of deduplicated nearby BLE peers advertising QuickDrop's UUID.
  Stream<List<BleNearbyPeer>> get nearbyPeers;

  /// Starts BLE scanning for QuickDrop peers (no-op when unsupported or off).
  Future<void> startScanning();

  /// Stops active BLE scanning.
  Future<void> stopScanning();

  /// Starts advertising this device's QuickDrop BLE service UUID.
  Future<void> startAdvertising({required String deviceName});

  /// Stops active BLE advertising.
  Future<void> stopAdvertising();

  /// Releases all BLE stream and scanner/advertiser resources.
  Future<void> dispose();
}

/// Platform-guarded [BleDiscoveryDatasource] using `flutter_blue_plus` and
/// `flutter_ble_peripheral`. Safely no-ops on Windows/Linux/Web or when
/// Bluetooth is unavailable or turned off.
class PlatformBleDiscoveryDatasource implements BleDiscoveryDatasource {
  final StreamController<List<BleNearbyPeer>> _peersController =
      StreamController<List<BleNearbyPeer>>.broadcast();
  final Map<String, BleNearbyPeer> _peersById = <String, BleNearbyPeer>{};

  StreamSubscription<List<ScanResult>>? _scanSubscription;
  bool _isAdvertising = false;
  bool _disposed = false;

  @override
  bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  @override
  Stream<List<BleNearbyPeer>> get nearbyPeers => _peersController.stream;

  @override
  Future<void> startScanning() async {
    if (_disposed || !isSupported) return;

    try {
      final supported = await FlutterBluePlus.isSupported;
      if (!supported) return;

      await _scanSubscription?.cancel();
      _scanSubscription = FlutterBluePlus.scanResults.listen((results) {
        if (_disposed || _peersController.isClosed) return;
        final now = DateTime.now();
        var changed = false;
        for (final result in results) {
          final id = result.device.remoteId.str;
          final rawName = result.advertisementData.advName.trim();
          final fallbackName = result.device.platformName.trim();
          final name =
              rawName.isNotEmpty
                  ? rawName
                  : (fallbackName.isNotEmpty ? fallbackName : 'QuickDrop Peer');
          _peersById[id] = BleNearbyPeer(
            id: id,
            name: name,
            rssi: result.rssi,
            lastSeen: now,
          );
          changed = true;
        }
        if (changed) {
          _peersController.add(
            List<BleNearbyPeer>.unmodifiable(_peersById.values),
          );
        }
      });

      await FlutterBluePlus.startScan(
        withServices: <Guid>[Guid(AppConstants.bleServiceUuid)],
        continuousUpdates: true,
      );
    } catch (_) {
      // Safely ignore when Bluetooth is turned off or permissions are missing.
    }
  }

  @override
  Future<void> stopScanning() async {
    await _scanSubscription?.cancel();
    _scanSubscription = null;
    if (!isSupported) return;

    try {
      await FlutterBluePlus.stopScan();
    } catch (_) {}

    if (!_disposed && !_peersController.isClosed && _peersById.isNotEmpty) {
      _peersById.clear();
      _peersController.add(const <BleNearbyPeer>[]);
    }
  }

  @override
  Future<void> startAdvertising({required String deviceName}) async {
    if (_disposed || !isSupported) return;

    try {
      final peripheral = FlutterBlePeripheral();
      final truncatedName =
          deviceName.length > 10 ? deviceName.substring(0, 10) : deviceName;
      await peripheral.start(
        advertiseData: AdvertiseDataCore(
          serviceUuid: AppConstants.bleServiceUuid,
          localName: truncatedName,
        ),
      );
      _isAdvertising = true;
    } catch (_) {
      _isAdvertising = false;
    }
  }

  @override
  Future<void> stopAdvertising() async {
    if (!isSupported || !_isAdvertising) return;
    _isAdvertising = false;
    try {
      await FlutterBlePeripheral().stop();
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await stopScanning();
    await stopAdvertising();
    await _peersController.close();
  }
}

