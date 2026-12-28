import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quickdrop/core/app_constants.dart';
import 'package:quickdrop/data/datasources/http_transfer_client.dart';
import 'package:quickdrop/data/datasources/local_http_server.dart';
import 'package:quickdrop/data/datasources/tls_certificate_manager.dart';
import 'package:quickdrop/domain/entities/discovered_device.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';
import 'package:quickdrop/domain/repositories/transfer_repository.dart';

void main() {
  late TlsIdentity identity;
  late Directory tempRoot;
  late Directory sourceDir;
  late Directory saveDir;
  late File sampleFile;
  late Uint8List sampleBytes;
  late LocalHttpServer server;
  late HttpTransferClient client;

  final senderDevice = DiscoveredDevice(
    id: 'sender-sec-test',
    name: 'Secure Sender',
    ipAddress: '127.0.0.1',
    port: AppConstants.defaultPort,
    deviceType: DeviceType.windows,
    supportedProtocols: const ['https', 'http'],
    lastSeen: DateTime.utc(2026, 12, 24),
  );

  setUpAll(() async {
    // Generate one RSA-2048 identity once for fast integration tests.
    final certManager = TlsCertificateManager();
    identity = await certManager.getOrCreateIdentity();
  });

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('quickdrop_stage6_');
    sourceDir = await Directory(p.join(tempRoot.path, 'src')).create();
    saveDir = await Directory(p.join(tempRoot.path, 'recv')).create();
    sampleBytes = Uint8List.fromList(
      List<int>.generate(64 * 1024, (i) => (i * 7) % 256),
    );
    sampleFile = File(p.join(sourceDir.path, 'secure.bin'));
    await sampleFile.writeAsBytes(sampleBytes);

    server = LocalHttpServer();
    client = HttpTransferClient();
  });

  tearDown(() async {
    await server.stop();
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  DiscoveredDevice httpsTarget(int port, {String? fingerprint}) {
    return DiscoveredDevice(
      id: 'receiver-sec-test',
      name: 'Secure Receiver',
      ipAddress: '127.0.0.1',
      port: port,
      deviceType: DeviceType.macos,
      supportedProtocols: const ['https', 'http'],
      lastSeen: DateTime.utc(2026, 12, 24),
      certFingerprint: fingerprint ?? identity.certFingerprint,
    );
  }

  List<TransferItem> sampleItems() {
    return [
      TransferItem(
        id: 'item-sec-1',
        name: 'secure.bin',
        path: sampleFile.path,
        sizeBytes: sampleBytes.length,
        isDirectory: false,
      ),
    ];
  }

  test(
    'HTTPS with valid PIN and pinned fingerprint transfers byte-for-byte',
    () async {
      var promptCalls = 0;
      final port = await server.start(
        port: 0,
        saveDirectory: saveDir.path,
        securityContext: identity.buildSecurityContext(),
        requirePin: true,
        requiredPin: '4829',
        onIncomingRequest: (_) async {
          promptCalls++;
          return true;
        },
      );

      await client.sendFiles(
        target: httpsTarget(port),
        sender: senderDevice,
        items: sampleItems(),
        pin: '4829',
      );

      final saved = File(p.join(saveDir.path, 'secure.bin'));
      expect(promptCalls, equals(1));
      expect(await saved.exists(), isTrue);
      expect(await saved.readAsBytes(), equals(sampleBytes));
    },
  );

  test(
    'missing or wrong PIN returns 401 without triggering onIncomingRequest',
    () async {
      var promptCalls = 0;
      final port = await server.start(
        port: 0,
        saveDirectory: saveDir.path,
        securityContext: identity.buildSecurityContext(),
        requirePin: true,
        requiredPin: '1234',
        onIncomingRequest: (_) async {
          promptCalls++;
          return true;
        },
      );

      await expectLater(
        client.sendFiles(
          target: httpsTarget(port),
          sender: senderDevice,
          items: sampleItems(),
        ),
        throwsA(isA<PinRequiredException>()),
      );

      await expectLater(
        client.sendFiles(
          target: httpsTarget(port),
          sender: senderDevice,
          items: sampleItems(),
          pin: '9999',
        ),
        throwsA(isA<InvalidPinException>()),
      );

      expect(promptCalls, equals(0));
      expect(await saveDir.list().toList(), isEmpty);
    },
  );

  test('6 consecutive wrong PINs trigger 429 RateLimitedException', () async {
    var promptCalls = 0;
    final port = await server.start(
      port: 0,
      saveDirectory: saveDir.path,
      securityContext: identity.buildSecurityContext(),
      requirePin: true,
      requiredPin: '5678',
      onIncomingRequest: (_) async {
        promptCalls++;
        return true;
      },
    );

    for (var i = 0; i < 5; i++) {
      await expectLater(
        client.sendFiles(
          target: httpsTarget(port),
          sender: senderDevice,
          items: sampleItems(),
          pin: '000$i',
        ),
        throwsA(isA<InvalidPinException>()),
      );
    }

    await expectLater(
      client.sendFiles(
        target: httpsTarget(port),
        sender: senderDevice,
        items: sampleItems(),
        pin: '0009',
      ),
      throwsA(isA<RateLimitedException>()),
    );

    expect(promptCalls, equals(0));
  });

  test(
    'certificate fingerprint mismatch aborts TLS handshake cleanly',
    () async {
      var promptCalls = 0;
      final port = await server.start(
        port: 0,
        saveDirectory: saveDir.path,
        securityContext: identity.buildSecurityContext(),
        requirePin: true,
        requiredPin: '1234',
        onIncomingRequest: (_) async {
          promptCalls++;
          return true;
        },
      );

      final mismatchedFp = List<String>.filled(64, 'a').join();

      await expectLater(
        client.sendFiles(
          target: httpsTarget(port, fingerprint: mismatchedFp),
          sender: senderDevice,
          items: sampleItems(),
          pin: '1234',
        ),
        throwsA(isA<CertificateMismatchException>()),
      );

      expect(promptCalls, equals(0));
      expect(await saveDir.list().toList(), isEmpty);
    },
  );
}

