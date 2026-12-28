import 'package:quickdrop/domain/entities/discovered_device.dart';

/// Contract for advertising the local device and discovering peers on the LAN.
abstract class DiscoveryRepository {
  /// Broadcast stream of deduplicated, immutable snapshots of discovered peers.
  Stream<List<DiscoveredDevice>> get discoveredDevices;

  /// Starts advertising [localDevice] over local-network discovery.
  Future<void> startAdvertising({required DiscoveredDevice localDevice});

  /// Stops advertising the local device.
  Future<void> stopAdvertising();

  /// Starts discovering peers, filtering out broadcasts from [localDeviceId].
  Future<void> startDiscovery({required String localDeviceId});

  /// Stops discovering peers.
  Future<void> stopDiscovery();

  /// Releases all discovery and broadcast resources.
  Future<void> dispose();
}

