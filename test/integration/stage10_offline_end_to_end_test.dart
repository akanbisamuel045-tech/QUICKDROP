import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quickdrop/core/app_constants.dart';
import 'package:quickdrop/data/datasources/ble_discovery_datasource.dart';
import 'package:quickdrop/data/datasources/folder_archive_service.dart';
import 'package:quickdrop/data/datasources/http_transfer_client.dart';
import 'package:quickdrop/data/datasources/local_http_server.dart';
import 'package:quickdrop/data/datasources/local_network_info_service.dart';
import 'package:quickdrop/data/datasources/tls_certificate_manager.dart';
import 'package:quickdrop/data/models/quickdrop_uri_codec.dart';
import 'package:quickdrop/domain/entities/discovered_device.dart';
import 'package:quickdrop/domain/entities/pairing_payload.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';
import 'package:quickdrop/domain/repositories/discovery_repository.dart';
import 'package:quickdrop/presentation/providers/discovery_provider.dart';
import 'package:quickdrop/presentation/widgets/direct_connect_dialog.dart';

class _FakeDiscoveryRepository implements DiscoveryRepository {
  final StreamController<List<DiscoveredDevice>> _controller =
      StreamController<List<DiscoveredDevice>>.broadcast();

  @override
  Stream<List<DiscoveredDevice>> get discoveredDevices => _controller.stream;

  @override
  Future<void> startAdvertising({required DiscoveredDevice localDevice}) async {}

  @override
  Future<void> stopAdvertising() async {}

  @override
  Future<void> startDiscovery({required String localDeviceId}) async {}

  @override
  Future<void> stopDiscovery() async {}

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

class _FakeBleDiscoveryDatasource implements BleDiscoveryDatasource {
  final StreamController<List<BleNearbyPeer>> _controller =
      StreamController<List<BleNearbyPeer>>.broadcast();

  @override
  final bool isSupported;
  final bool throwOnStart;

  _FakeBleDiscoveryDatasource({
    this.isSupported = true,
    this.throwOnStart = false,
  });

  @override
  Stream<List<BleNearbyPeer>> get nearbyPeers => _controller.stream;

  void emitPeers(List<BleNearbyPeer> peers) {
    _controller.add(List<BleNearbyPeer>.unmodifiable(peers));
  }

  @override
  Future<void> startScanning() async {
    if (throwOnStart) {
      throw StateError('Bluetooth adapter unavailable');
    }
  }

  @override
  Future<void> stopScanning() async {}

  @override
  Future<void> startAdvertising({required String deviceName}) async {}

  @override
  Future<void> stopAdvertising() async {}

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

void main() {
  group('QuickDropUriCodec', () {
    test('round-trips a full PairingPayload including fp, pin, and ssid', () {
      final seenAt = DateTime.utc(2026, 12, 28, 10, 0, 0);
      final original = PairingPayload(
        device: DiscoveredDevice(
          id: 'recv-001',
          name: 'Pixel 9 Pro',
          ipAddress: '192.168.43.1',
          port: AppConstants.defaultPort,
          deviceType: DeviceType.android,
          supportedProtocols: const ['https', 'http'],
          lastSeen: seenAt,
          certFingerprint:
              '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
        ),
        pin: '4829',
        hotspotSsid: 'QuickDrop-Hotspot',
      );

      final encoded = QuickDropUriCodec.encode(original);
      expect(encoded, startsWith('quickdrop://connect?'));

      final decoded = QuickDropUriCodec.decode(encoded, seenAt: seenAt);
      expect(decoded, equals(original));
    });

    test('returns null on malformed URIs', () {
      expect(QuickDropUriCodec.decode(''), isNull);
      expect(QuickDropUriCodec.decode('https://example.com?id=1'), isNull);
      expect(QuickDropUriCodec.decode('quickdrop://wrong?id=1'), isNull);
      expect(
        QuickDropUriCodec.decode(
          'quickdrop://connect?id=1&name=A&ip=not-an-ip&port=53317',
        ),
        isNull,
      );
      expect(
        QuickDropUriCodec.decode(
          'quickdrop://connect?id=1&name=A&ip=192.168.1.2&port=99999',
        ),
        isNull,
      );
      expect(
        QuickDropUriCodec.decode(
          'quickdrop://connect?id=1&name=A&ip=192.168.1.2&port=53317&pin=12ab',
        ),
        isNull,
      );
    });
  });

  group('DartIoLocalNetworkInfoService', () {
    test('prefers private LAN / hotspot IPv4 addresses', () async {
      const service = DartIoLocalNetworkInfoService(
        candidatesProvider: _sampleCandidates,
      );
      expect(await service.getLocalIpv4Address(), equals('192.168.43.1'));
    });
  });

  group('Full offline QR pairing HTTPS loopback flow', () {
    late TlsIdentity identity;
    late Directory tempRoot;
    late Directory srcDir;
    late Directory saveDir;
    late Directory senderTmp;
    late Directory receiverTmp;
    late LocalHttpServer server;
    late HttpTransferClient client;

    setUpAll(() async {
      identity = await TlsCertificateManager().getOrCreateIdentity();
    });

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('quickdrop_stage10_');
      srcDir = await Directory(p.join(tempRoot.path, 'src')).create();
      saveDir = await Directory(p.join(tempRoot.path, 'recv')).create();
      senderTmp = await Directory(p.join(tempRoot.path, 's_tmp')).create();
      receiverTmp = await Directory(p.join(tempRoot.path, 'r_tmp')).create();

      final archiveService = ArchiveFolderService();
      server = LocalHttpServer(
        folderArchiveService: archiveService,
        tempDirectoryResolver: () async => receiverTmp,
      );
      client = HttpTransferClient(
        folderArchiveService: archiveService,
        tempDirectoryResolver: () async => senderTmp,
      );
    });

    tearDown(() async {
      await server.stop();
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test(
      'encodes QR URI, decodes on sender, and transfers file + nested folder over HTTPS without PIN',
      () async {
        final port = await server.start(
          port: 0,
          saveDirectory: saveDir.path,
          securityContext: identity.buildSecurityContext(),
          requirePin: false,
          onIncomingRequest: (_) async => true,
        );

        final receiverPayload = PairingPayload(
          device: DiscoveredDevice(
            id: 'offline-recv',
            name: 'Hotspot Phone',
            ipAddress: '127.0.0.1',
            port: port,
            deviceType: DeviceType.android,
            supportedProtocols: const ['https', 'http'],
            lastSeen: DateTime.utc(2026, 12, 28),
            certFingerprint: identity.certFingerprint,
          ),
          hotspotSsid: 'Phone-Hotspot',
        );

        final qrUri = QuickDropUriCodec.encode(receiverPayload);
        final decodedPayload = QuickDropUriCodec.decode(qrUri);
        expect(decodedPayload, isNotNull);

        // Prepare regular file + nested folder.
        final docFile = File(p.join(srcDir.path, 'summary.txt'));
        const docContent = 'offline hotspot transfer complete';
        await docFile.writeAsString(docContent);

        final folder = await Directory(p.join(srcDir.path, 'Trip')).create();
        final nested =
            await Directory(p.join(folder.path, 'day1')).create(recursive: true);
        final binBytes = Uint8List.fromList(
          List<int>.generate(8 * 1024, (i) => (i * 11) % 256),
        );
        await File(p.join(nested.path, 'photo.bin')).writeAsBytes(binBytes);

        final senderDevice = DiscoveredDevice(
          id: 'offline-sender',
          name: 'Travel Laptop',
          ipAddress: '127.0.0.1',
          port: AppConstants.defaultPort,
          deviceType: DeviceType.windows,
          supportedProtocols: const ['https', 'http'],
          lastSeen: DateTime.utc(2026, 12, 28),
        );

        final previousOverrides = HttpOverrides.current;
        HttpOverrides.global = null;
        try {
          await client.sendFiles(
            target: decodedPayload!.device,
            sender: senderDevice,
            pin: decodedPayload.pin,
            items: [
              TransferItem(
                id: 'file-1',
                name: 'summary.txt',
                path: docFile.path,
                sizeBytes: docContent.length,
                isDirectory: false,
              ),
              TransferItem(
                id: 'dir-1',
                name: 'Trip',
                path: folder.path,
                sizeBytes: 0,
                isDirectory: true,
              ),
            ],
          );
        } finally {
          HttpOverrides.global = previousOverrides;
        }

        expect(
          await File(p.join(saveDir.path, 'summary.txt')).readAsString(),
          equals(docContent),
        );
        expect(
          await File(p.join(saveDir.path, 'Trip', 'day1', 'photo.bin'))
              .readAsBytes(),
          equals(binBytes),
        );
        expect(await senderTmp.list().toList(), isEmpty);
        expect(await receiverTmp.list().toList(), isEmpty);
      },
    );
  });

  group('DiscoveryProvider BLE fallback', () {
    test('surfaces bleHintMessage when BLE peers are detected', () async {
      final repo = _FakeDiscoveryRepository();
      final ble = _FakeBleDiscoveryDatasource(isSupported: true);
      final provider = DiscoveryProvider(
        repository: repo,
        bleDatasource: ble,
        localDeviceId: 'local-1',
      );
      addTearDown(() async {
        provider.dispose();
        await ble.dispose();
        await repo.dispose();
      });

      await provider.startScanning();
      expect(provider.bleHintMessage, isNull);

      ble.emitPeers([
        BleNearbyPeer(
          id: 'ble-1',
          name: 'Nearby iPhone',
          rssi: -52,
          lastSeen: DateTime.utc(2026, 12, 28),
        ),
      ]);
      await pumpEventQueue();

      expect(provider.bleNearbyPeers, hasLength(1));
      expect(
        provider.bleHintMessage,
        equals(
          '1 nearby device(s) detected via Bluetooth — make sure both devices are on the same Wi-Fi or hotspot',
        ),
      );
    });

    test('handles unsupported or throwing BLE datasource cleanly', () async {
      final repo = _FakeDiscoveryRepository();
      final ble = _FakeBleDiscoveryDatasource(
        isSupported: true,
        throwOnStart: true,
      );
      final provider = DiscoveryProvider(
        repository: repo,
        bleDatasource: ble,
        localDeviceId: 'local-1',
      );
      addTearDown(() async {
        provider.dispose();
        await ble.dispose();
        await repo.dispose();
      });

      await provider.startScanning();
      expect(provider.isScanning, isTrue);
      expect(provider.errorMessage, isNull);
    });
  });

  group('Connect by IP widget', () {
    testWidgets(
      'DirectConnectDialog accepts manual IP/Port with no QR or PIN fields',
      (tester) async {
        PairingPayload? result;
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder:
                  (context) => Scaffold(
                    body: ElevatedButton(
                      onPressed: () async {
                        result = await showDialog<PairingPayload>(
                          context: context,
                          builder: (_) => const DirectConnectDialog(),
                        );
                      },
                      child: const Text('Open'),
                    ),
                  ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.text('Connect by IP'), findsOneWidget);
        expect(find.byType(TextField), findsNWidgets(2));
        expect(find.textContaining('QR'), findsNothing);
        expect(find.textContaining('PIN'), findsNothing);

        await tester.enterText(find.byType(TextField).first, '192.168.1.77');
        await tester.tap(find.text('Connect'));
        await tester.pumpAndSettle();

        expect(result, isNotNull);
        expect(result!.device.ipAddress, equals('192.168.1.77'));
        expect(result!.device.port, equals(53317));
        expect(result!.pin, isNull);
      },
    );
  });
}

Future<List<String>> _sampleCandidates() async {
  return const <String>['203.0.113.10', '192.168.43.1', '10.0.0.5'];
}

