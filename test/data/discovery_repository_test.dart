import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickdrop/core/app_constants.dart';
import 'package:quickdrop/data/datasources/mdns_discovery_datasource.dart';
import 'package:quickdrop/data/models/discovered_device_mapper.dart';
import 'package:quickdrop/data/repositories/discovery_repository_impl.dart';
import 'package:quickdrop/domain/entities/discovered_device.dart';

class _FakeMdnsDiscoveryDatasource implements MdnsDiscoveryDatasource {
  final StreamController<MdnsServiceEvent> _controller =
      StreamController<MdnsServiceEvent>.broadcast();

  String? lastBroadcastName;
  int? lastBroadcastPort;
  Map<String, String>? lastBroadcastAttributes;
  bool broadcastStopped = false;
  bool discoveryStarted = false;
  bool discoveryStopped = false;
  bool disposed = false;

  @override
  Stream<MdnsServiceEvent> get events => _controller.stream;

  void emit(MdnsServiceEvent event) {
    _controller.add(event);
  }

  @override
  Future<void> startBroadcast({
    required String serviceName,
    required int port,
    required Map<String, String> attributes,
  }) async {
    lastBroadcastName = serviceName;
    lastBroadcastPort = port;
    lastBroadcastAttributes = Map<String, String>.from(attributes);
    broadcastStopped = false;
  }

  @override
  Future<void> stopBroadcast() async {
    broadcastStopped = true;
  }

  @override
  Future<void> startDiscovery() async {
    discoveryStarted = true;
    discoveryStopped = false;
  }

  @override
  Future<void> stopDiscovery() async {
    discoveryStopped = true;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    await _controller.close();
  }
}

void main() {
  group('DiscoveredDeviceMapper', () {
    test('round-trips a DiscoveredDevice through TXT attributes', () {
      final seenAt = DateTime.utc(2026, 12, 24, 15, 0, 0);
      final original = DiscoveredDevice(
        id: 'peer-123',
        name: 'Office MacBook',
        ipAddress: '192.168.1.50',
        port: AppConstants.defaultPort,
        deviceType: DeviceType.macos,
        supportedProtocols: ['http', 'https'],
        lastSeen: seenAt,
        certFingerprint: '0123456789abcdef',
      );

      final attributes = DiscoveredDeviceMapper.toTxtAttributes(original);
      expect(attributes, equals(<String, String>{
        'id': 'peer-123',
        'name': 'Office MacBook',
        'type': 'macos',
        'port': '${AppConstants.defaultPort}',
        'protocols': 'http,https',
        'v': AppConstants.protocolVersion,
        'fp': '0123456789abcdef',
        'ip': '192.168.1.50',
      }));

      final decoded = DiscoveredDeviceMapper.fromTxtAttributes(
        attributes: attributes,
        ipAddress: original.ipAddress,
        seenAt: seenAt,
      );

      expect(decoded, equals(original));

      final withoutFp = original.copyWith(certFingerprint: '');
      final attrsWithoutFp = DiscoveredDeviceMapper.toTxtAttributes(withoutFp);
      expect(attrsWithoutFp.containsKey('fp'), isFalse);
    });

    test('returns null for missing or malformed required fields', () {
      const valid = <String, String>{
        'id': 'peer-1',
        'name': 'Phone',
        'type': 'android',
        'port': '53317',
        'protocols': 'http',
        'v': '1.0',
      };

      expect(
        DiscoveredDeviceMapper.fromTxtAttributes(
          attributes: Map<String, String>.from(valid)..remove('id'),
          ipAddress: '192.168.1.10',
        ),
        isNull,
      );
      expect(
        DiscoveredDeviceMapper.fromTxtAttributes(
          attributes: Map<String, String>.from(valid)..['name'] = '   ',
          ipAddress: '192.168.1.10',
        ),
        isNull,
      );
      expect(
        DiscoveredDeviceMapper.fromTxtAttributes(
          attributes: valid,
          ipAddress: '',
        ),
        isNull,
      );
      expect(
        DiscoveredDeviceMapper.fromTxtAttributes(
          attributes: Map<String, String>.from(valid)..remove('v'),
          ipAddress: '192.168.1.10',
        ),
        isNull,
      );
      expect(
        DiscoveredDeviceMapper.fromTxtAttributes(
          attributes: Map<String, String>.from(valid)..['port'] = 'not-a-port',
          ipAddress: '192.168.1.10',
        ),
        isNull,
      );
      expect(
        DiscoveredDeviceMapper.fromTxtAttributes(
          attributes: Map<String, String>.from(valid)..['port'] = '70000',
          ipAddress: '192.168.1.10',
        ),
        isNull,
      );
    });

    test('defaults unknown device types and trims protocol entries', () {
      final decoded = DiscoveredDeviceMapper.fromTxtAttributes(
        attributes: const <String, String>{
          'id': 'peer-2',
          'name': 'Mystery Box',
          'type': 'toaster',
          'protocols': ' http , , https , ',
          'v': '1.0',
        },
        ipAddress: '192.168.1.99',
        fallbackPort: 53317,
        seenAt: DateTime.utc(2026, 12, 24),
      );

      expect(decoded, isNotNull);
      expect(decoded!.deviceType, equals(DeviceType.unknown));
      expect(decoded.port, equals(53317));
      expect(decoded.supportedProtocols, equals(['http', 'https']));
    });
  });

  group('DiscoveryRepositoryImpl', () {
    late _FakeMdnsDiscoveryDatasource datasource;
    late DateTime currentTime;
    late DiscoveryRepositoryImpl repository;

    setUp(() {
      datasource = _FakeMdnsDiscoveryDatasource();
      currentTime = DateTime.utc(2026, 12, 24, 15, 0, 0);
      repository = DiscoveryRepositoryImpl(
        datasource: datasource,
        clock: () => currentTime,
      );
    });

    tearDown(() async {
      await repository.dispose();
    });

    test('filters out broadcasts matching localDeviceId', () async {
      final snapshots = <List<DiscoveredDevice>>[];
      final sub = repository.discoveredDevices.listen(snapshots.add);

      await repository.startDiscovery(localDeviceId: 'self-id');

      datasource.emit(
        const MdnsServiceResolvedEvent(
          serviceName: 'My Device',
          host: '192.168.1.5',
          port: AppConstants.defaultPort,
          attributes: <String, String>{
            'id': 'self-id',
            'name': 'My Device',
            'type': 'windows',
            'port': '53317',
            'protocols': 'http,https',
            'v': '1.0',
          },
        ),
      );
      datasource.emit(
        const MdnsServiceResolvedEvent(
          serviceName: 'Peer Device',
          host: '192.168.1.6',
          port: AppConstants.defaultPort,
          attributes: <String, String>{
            'id': 'peer-id',
            'name': 'Peer Device',
            'type': 'android',
            'port': '53317',
            'protocols': 'http',
            'v': '1.0',
          },
        ),
      );

      await pumpEventQueue();
      expect(snapshots, hasLength(1));
      expect(snapshots.single.map((d) => d.id), equals(['peer-id']));

      await sub.cancel();
    });

    test('adds, deduplicates, updates lastSeen, and removes peers', () async {
      final snapshots = <List<DiscoveredDevice>>[];
      final sub = repository.discoveredDevices.listen(snapshots.add);

      await repository.startDiscovery(localDeviceId: 'self-id');

      // Malformed event is ignored.
      datasource.emit(
        const MdnsServiceResolvedEvent(
          serviceName: 'Broken Peer',
          host: '192.168.1.20',
          port: 53317,
          attributes: <String, String>{'name': 'Missing ID'},
        ),
      );

      // Initial discovery of peer-1.
      datasource.emit(
        const MdnsServiceResolvedEvent(
          serviceName: 'Alice iPhone',
          host: '192.168.1.11',
          port: 53317,
          attributes: <String, String>{
            'id': 'peer-1',
            'name': 'Alice iPhone',
            'type': 'ios',
            'port': '53317',
            'protocols': 'http,https',
            'v': '1.0',
          },
        ),
      );
      await pumpEventQueue();

      expect(snapshots, hasLength(1));
      expect(snapshots.last, hasLength(1));
      expect(snapshots.last.first.lastSeen, equals(currentTime));
      expect(() => snapshots.last.clear(), throwsUnsupportedError);

      // Re-discovery updates lastSeen and name without duplicating.
      final updatedTime = currentTime.add(const Duration(minutes: 2));
      currentTime = updatedTime;
      datasource.emit(
        const MdnsServiceResolvedEvent(
          serviceName: 'Alice iPhone',
          host: '192.168.1.11',
          port: 53317,
          attributes: <String, String>{
            'id': 'peer-1',
            'name': 'Alice iPhone 16',
            'type': 'ios',
            'port': '53317',
            'protocols': 'https',
            'v': '1.0',
          },
        ),
      );
      await pumpEventQueue();

      expect(snapshots, hasLength(2));
      expect(snapshots.last, hasLength(1));
      expect(snapshots.last.first.name, equals('Alice iPhone 16'));
      expect(snapshots.last.first.lastSeen, equals(updatedTime));

      // Service lost with empty TXT attributes still removes peer by name.
      datasource.emit(
        const MdnsServiceLostEvent(serviceName: 'Alice iPhone'),
      );
      await pumpEventQueue();

      expect(snapshots, hasLength(3));
      expect(snapshots.last, isEmpty);

      await sub.cancel();
    });

    test('removes peer when id is present in lost event attributes', () async {
      final snapshots = <List<DiscoveredDevice>>[];
      final sub = repository.discoveredDevices.listen(snapshots.add);

      await repository.startDiscovery(localDeviceId: 'self-id');

      datasource.emit(
        const MdnsServiceResolvedEvent(
          serviceName: 'Bob Mac',
          host: '192.168.1.33',
          port: 53317,
          attributes: <String, String>{
            'id': 'bob-1',
            'name': 'Bob Mac',
            'type': 'macos',
            'port': '53317',
            'protocols': 'http',
            'v': '1.0',
          },
        ),
      );
      datasource.emit(
        const MdnsServiceLostEvent(
          serviceName: 'Renamed Bob Mac',
          attributes: <String, String>{'id': 'bob-1'},
        ),
      );

      await pumpEventQueue();
      expect(snapshots, hasLength(2));
      expect(snapshots.first.single.id, equals('bob-1'));
      expect(snapshots.last, isEmpty);

      await sub.cancel();
    });

    test('forwards serialized TXT attributes on startAdvertising', () async {
      final local = DiscoveredDevice(
        id: 'local-1',
        name: 'My Windows PC',
        ipAddress: '192.168.1.2',
        port: AppConstants.defaultPort,
        deviceType: DeviceType.windows,
        supportedProtocols: ['http', 'https'],
        lastSeen: currentTime,
      );

      await repository.startAdvertising(localDevice: local);
      expect(datasource.lastBroadcastName, equals('My Windows PC'));
      expect(datasource.lastBroadcastPort, equals(AppConstants.defaultPort));
      expect(
        datasource.lastBroadcastAttributes,
        equals(DiscoveredDeviceMapper.toTxtAttributes(local)),
      );

      await repository.stopAdvertising();
      expect(datasource.broadcastStopped, isTrue);
    });
  });
}

