import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickdrop/core/app_constants.dart';
import 'package:quickdrop/data/datasources/local_network_info_service.dart';
import 'package:quickdrop/data/datasources/mdns_discovery_datasource.dart';
import 'package:quickdrop/data/datasources/udp_lan_discovery_datasource.dart';
import 'package:quickdrop/data/models/discovered_device_mapper.dart';
import 'package:quickdrop/data/repositories/discovery_repository_impl.dart';
import 'package:quickdrop/domain/entities/discovered_device.dart';

class _ThrowingDatasource implements MdnsDiscoveryDatasource {
  final StreamController<MdnsServiceEvent> _controller =
      StreamController<MdnsServiceEvent>.broadcast();

  @override
  Stream<MdnsServiceEvent> get events => _controller.stream;

  @override
  Future<void> startBroadcast({
    required String serviceName,
    required int port,
    required Map<String, String> attributes,
  }) async {
    throw StateError('Simulated bonsoir_windows broadcast failure');
  }

  @override
  Future<void> stopBroadcast() async {}

  @override
  Future<void> startDiscovery() async {
    throw StateError('Simulated bonsoir_windows discovery failure');
  }

  @override
  Future<void> stopDiscovery() async {}

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

class _InMemoryDatasource implements MdnsDiscoveryDatasource {
  final StreamController<MdnsServiceEvent> _controller =
      StreamController<MdnsServiceEvent>.broadcast();
  int startBroadcastCalls = 0;
  int startDiscoveryCalls = 0;

  void emit(MdnsServiceEvent event) => _controller.add(event);

  @override
  Stream<MdnsServiceEvent> get events => _controller.stream;

  @override
  Future<void> startBroadcast({
    required String serviceName,
    required int port,
    required Map<String, String> attributes,
  }) async {
    startBroadcastCalls++;
  }

  @override
  Future<void> stopBroadcast() async {}

  @override
  Future<void> startDiscovery() async {
    startDiscoveryCalls++;
  }

  @override
  Future<void> stopDiscovery() async {}

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

void main() {
  group('DartIoLocalNetworkInfoService Windows interface ranking', () {
    test(
      'prefers physical Wi-Fi 192.168.x.x over vEthernet 172.20.x.x and link-local',
      () async {
        const service = DartIoLocalNetworkInfoService(
          interfaceCandidatesProvider: _windowsCandidates,
        );
        expect(await service.getLocalIpv4Address(), equals('192.168.1.212'));
      },
    );
  });

  group('DiscoveredDeviceMapper IPv4 TXT fallback', () {
    test('serializes routable IPv4 and falls back to it when mDNS host is .local', () {
      final device = DiscoveredDevice(
        id: 'win-peer-1',
        name: 'Office PC',
        ipAddress: '192.168.1.212',
        port: AppConstants.defaultPort,
        deviceType: DeviceType.windows,
        supportedProtocols: const ['https', 'http'],
        lastSeen: DateTime.utc(2026, 12, 28),
        certFingerprint: 'a' * 64,
      );

      final attrs = DiscoveredDeviceMapper.toTxtAttributes(device);
      expect(attrs[DiscoveredDeviceMapper.keyIp], equals('192.168.1.212'));

      final parsed = DiscoveredDeviceMapper.fromTxtAttributes(
        attributes: attrs,
        ipAddress: 'DESKTOP-OFFICE.local',
        fallbackPort: AppConstants.defaultPort,
        seenAt: device.lastSeen,
      );
      expect(parsed, isNotNull);
      expect(parsed!.ipAddress, equals('192.168.1.212'));
    });
  });

  group('DiscoveryRepositoryImpl IPv4 preservation', () {
    test('preserves numeric IPv4 when a subsequent event carries a .local hostname', () async {
      final ds = _InMemoryDatasource();
      final repo = DiscoveryRepositoryImpl(datasource: ds);
      addTearDown(repo.dispose);

      final snapshots = <List<DiscoveredDevice>>[];
      final sub = repo.discoveredDevices.listen(snapshots.add);
      addTearDown(sub.cancel);

      await repo.startDiscovery(localDeviceId: 'local-self');

      final baseAttrs = <String, String>{
        DiscoveredDeviceMapper.keyId: 'android-peer-1',
        DiscoveredDeviceMapper.keyName: 'Pixel 9',
        DiscoveredDeviceMapper.keyType: 'android',
        DiscoveredDeviceMapper.keyPort: '53317',
        DiscoveredDeviceMapper.keyProtocols: 'https,http',
        DiscoveredDeviceMapper.keyVersion: '1.0',
      };

      // First seen via UDP with direct IPv4.
      ds.emit(
        MdnsServiceResolvedEvent(
          serviceName: 'Pixel 9',
          host: '192.168.1.44',
          port: 53317,
          attributes: baseAttrs,
        ),
      );
      await pumpEventQueue();

      // Later seen via bonsoir_windows with .local hostname and no ip TXT attr.
      ds.emit(
        MdnsServiceResolvedEvent(
          serviceName: 'Pixel 9',
          host: 'Pixel-9.local',
          port: 53317,
          attributes: {
            ...baseAttrs,
            DiscoveredDeviceMapper.keyName: 'Pixel 9 Updated',
          },
        ),
      );
      await pumpEventQueue();

      expect(snapshots, hasLength(2));
      expect(snapshots.last.single.ipAddress, equals('192.168.1.44'));
      expect(snapshots.last.single.name, equals('Pixel 9 Updated'));
    });

    test(
      'keeps peer visible if mDNS flakes while UDP still tracks it, and removes on explicit goodbye',
      () async {
        final ds = _InMemoryDatasource();
        final repo = DiscoveryRepositoryImpl(datasource: ds);
        addTearDown(repo.dispose);

        final snapshots = <List<DiscoveredDevice>>[];
        final sub = repo.discoveredDevices.listen(snapshots.add);
        addTearDown(sub.cancel);

        await repo.startDiscovery(localDeviceId: 'local-android');

        final attrs = <String, String>{
          DiscoveredDeviceMapper.keyId: 'win-laptop-1',
          DiscoveredDeviceMapper.keyName: 'My Windows Laptop',
          DiscoveredDeviceMapper.keyType: 'windows',
          DiscoveredDeviceMapper.keyPort: '53317',
          DiscoveredDeviceMapper.keyProtocols: 'https,http',
          DiscoveredDeviceMapper.keyVersion: '1.0',
        };

        // Seen on both mDNS and UDP.
        ds.emit(
          MdnsServiceResolvedEvent(
            serviceName: 'My Windows Laptop',
            host: '192.168.1.212',
            port: 53317,
            attributes: attrs,
            source: 'mdns',
          ),
        );
        ds.emit(
          MdnsServiceResolvedEvent(
            serviceName: 'My Windows Laptop',
            host: '192.168.1.212',
            port: 53317,
            attributes: attrs,
            source: 'udp',
          ),
        );
        await pumpEventQueue();
        expect(snapshots.last, hasLength(1));

        // Flaky mDNS lost event MUST NOT remove peer while UDP source is active.
        ds.emit(
          const MdnsServiceLostEvent(
            serviceName: 'My Windows Laptop',
            attributes: {'id': 'win-laptop-1'},
            source: 'mdns',
          ),
        );
        await pumpEventQueue();
        expect(snapshots.last, hasLength(1));
        expect(snapshots.last.single.id, equals('win-laptop-1'));

        // Explicit UDP goodbye removes peer immediately.
        ds.emit(
          const MdnsServiceLostEvent(
            serviceName: 'My Windows Laptop',
            attributes: {'id': 'win-laptop-1', 'goodbye': '1'},
            source: 'udp',
          ),
        );
        await pumpEventQueue();
        expect(snapshots.last, isEmpty);
      },
    );
  });

  group('UdpLanDiscoveryDatasource loopback integration', () {
    test(
      'discovers peer via probe/announce and emits lost event on goodbye',
      () async {
        final broadcaster = UdpLanDiscoveryDatasource(
          port: 0,
          enableLoopbackForTests: true,
          bindAddressOverride: InternetAddress.loopbackIPv4,
          announceInterval: const Duration(seconds: 30),
        );
        addTearDown(broadcaster.dispose);

        final attrs = <String, String>{
          DiscoveredDeviceMapper.keyId: 'peer-win-1',
          DiscoveredDeviceMapper.keyName: 'Windows Workstation',
          DiscoveredDeviceMapper.keyType: 'windows',
          DiscoveredDeviceMapper.keyPort: '53317',
          DiscoveredDeviceMapper.keyProtocols: 'https,http',
          DiscoveredDeviceMapper.keyVersion: '1.0',
          DiscoveredDeviceMapper.keyCertFingerprint: 'b' * 64,
        };

        await broadcaster.startBroadcast(
          serviceName: 'Windows Workstation',
          port: 53317,
          attributes: attrs,
        );
        final broadcasterPort = broadcaster.boundPort;
        expect(broadcasterPort, isNotNull);
        expect(broadcasterPort, greaterThan(0));

        final discoverer = UdpLanDiscoveryDatasource(
          port: 0,
          probeTargetPortOverride: broadcasterPort,
          enableLoopbackForTests: true,
          bindAddressOverride: InternetAddress.loopbackIPv4,
          probeInterval: const Duration(seconds: 30),
        );
        addTearDown(discoverer.dispose);

        final resolvedCompleter = Completer<MdnsServiceResolvedEvent>();
        final lostCompleter = Completer<MdnsServiceLostEvent>();
        final sub = discoverer.events.listen((event) {
          if (event is MdnsServiceResolvedEvent &&
              !resolvedCompleter.isCompleted) {
            resolvedCompleter.complete(event);
          } else if (event is MdnsServiceLostEvent &&
              !lostCompleter.isCompleted) {
            lostCompleter.complete(event);
          }
        });
        addTearDown(sub.cancel);

        await discoverer.startDiscovery();

        final resolved = await resolvedCompleter.future.timeout(
          const Duration(seconds: 5),
        );
        expect(resolved.serviceName, equals('Windows Workstation'));
        expect(resolved.host, equals('127.0.0.1'));
        expect(resolved.port, equals(53317));
        expect(
          resolved.attributes[DiscoveredDeviceMapper.keyId],
          equals('peer-win-1'),
        );
        expect(
          resolved.attributes[DiscoveredDeviceMapper.keyCertFingerprint],
          equals('b' * 64),
        );

        await broadcaster.stopBroadcast();

        final lost = await lostCompleter.future.timeout(
          const Duration(seconds: 5),
        );
        expect(lost.attributes[DiscoveredDeviceMapper.keyId], equals('peer-win-1'));
      },
    );
  });

  group('CompositeMdnsDiscoveryDatasource fault isolation', () {
    test('continues working when one backend throws', () async {
      final failing = _ThrowingDatasource();
      final healthy = _InMemoryDatasource();
      final composite = CompositeMdnsDiscoveryDatasource([failing, healthy]);
      addTearDown(composite.dispose);

      final received = <MdnsServiceEvent>[];
      final sub = composite.events.listen(received.add);
      addTearDown(sub.cancel);

      await composite.startBroadcast(
        serviceName: 'My PC',
        port: 53317,
        attributes: const {'id': 'pc-1'},
      );
      await composite.startDiscovery();

      expect(healthy.startBroadcastCalls, equals(1));
      expect(healthy.startDiscoveryCalls, equals(1));

      healthy.emit(
        const MdnsServiceResolvedEvent(
          serviceName: 'Android Phone',
          host: '192.168.1.99',
          port: 53317,
          attributes: {'id': 'phone-1'},
        ),
      );
      await pumpEventQueue();

      expect(received, hasLength(1));
      expect((received.single as MdnsServiceResolvedEvent).host, equals('192.168.1.99'));
    });
  });
}

Future<List<NetworkInterfaceCandidate>> _windowsCandidates() async {
  return const <NetworkInterfaceCandidate>[
    (name: 'Local Area Connection* 2', address: '169.254.59.6'),
    (name: 'vEthernet (Default Switch)', address: '172.20.128.1'),
    (name: 'Bluetooth Network Connection', address: '169.254.58.89'),
    (name: 'Wi-Fi', address: '192.168.1.212'),
  ];
}

