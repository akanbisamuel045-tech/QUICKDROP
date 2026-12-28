import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quickdrop/core/app_constants.dart';
import 'package:quickdrop/data/datasources/http_transfer_client.dart';
import 'package:quickdrop/data/datasources/local_http_server.dart';
import 'package:quickdrop/data/models/transfer_dto.dart';
import 'package:quickdrop/domain/entities/discovered_device.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';
import 'package:quickdrop/domain/repositories/transfer_repository.dart';

void main() {
  late Directory tempRoot;
  late Directory sourceDir;
  late Directory saveDir;
  late LocalHttpServer server;
  late HttpTransferClient client;

  final senderDevice = DiscoveredDevice(
    id: 'sender-test',
    name: 'Test Sender',
    ipAddress: '127.0.0.1',
    port: AppConstants.defaultPort,
    deviceType: DeviceType.windows,
    supportedProtocols: const ['http'],
    lastSeen: DateTime.utc(2026, 12, 24),
  );

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('quickdrop_stage5_');
    sourceDir = await Directory(p.join(tempRoot.path, 'src')).create();
    saveDir = await Directory(p.join(tempRoot.path, 'recv')).create();
    server = LocalHttpServer();
    client = HttpTransferClient();
  });

  tearDown(() async {
    await server.stop();
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  DiscoveredDevice targetForPort(int port) {
    return DiscoveredDevice(
      id: 'receiver-test',
      name: 'Test Receiver',
      ipAddress: '127.0.0.1',
      port: port,
      deviceType: DeviceType.macos,
      supportedProtocols: const ['http'],
      lastSeen: DateTime.utc(2026, 12, 24),
    );
  }

  test('GET /api/v1/health returns ok status and protocol version', () async {
    final port = await server.start(
      port: 0,
      saveDirectory: saveDir.path,
      onIncomingRequest: (_) async => true,
    );

    final httpClient = HttpClient();
    try {
      final request = await httpClient.getUrl(
        Uri.http('127.0.0.1:$port', '/api/v1/health'),
      );
      final response = await request.close();
      final body = await utf8.decoder.bind(response).join();
      final decoded = jsonDecode(body) as Map<String, dynamic>;

      expect(response.statusCode, equals(HttpStatus.ok));
      expect(decoded['status'], equals('ok'));
      expect(decoded['v'], equals(AppConstants.protocolVersion));
    } finally {
      httpClient.close(force: true);
    }
  });

  test(
    'happy path streams multiple files byte-for-byte with collision handling',
    () async {
      // Pre-create a colliding file in saveDirectory.
      await File(p.join(saveDir.path, 'photo.txt')).writeAsString('existing');

      final binaryBytes = Uint8List.fromList(
        List<int>.generate(256 * 1024, (i) => i % 251),
      );
      final binaryFile = File(p.join(sourceDir.path, 'large.bin'));
      await binaryFile.writeAsBytes(binaryBytes);

      final photoFile = File(p.join(sourceDir.path, 'photo.txt'));
      const photoContent = 'new incoming photo content';
      await photoFile.writeAsString(photoContent);

      final serverProgress = <TransferProgress>[];
      final serverStatuses = <TransferStatus>[];
      final clientProgress = <TransferProgress>[];
      final clientStatuses = <TransferStatus>[];

      final port = await server.start(
        port: 0,
        saveDirectory: saveDir.path,
        onIncomingRequest: (_) async => true,
        onProgress: serverProgress.add,
        onStatusChanged: (_, status, {savedPath, error}) {
          serverStatuses.add(status);
        },
      );

      await client.sendFiles(
        target: targetForPort(port),
        sender: senderDevice,
        items: [
          TransferItem(
            id: 'item-bin',
            name: 'large.bin',
            path: binaryFile.path,
            sizeBytes: binaryBytes.length,
            isDirectory: false,
            mimeType: 'application/octet-stream',
          ),
          TransferItem(
            id: 'item-photo',
            name: 'photo.txt',
            path: photoFile.path,
            sizeBytes: photoContent.length,
            isDirectory: false,
            mimeType: 'text/plain',
          ),
        ],
        onProgress: clientProgress.add,
        onStatusChanged: clientStatuses.add,
      );

      final savedBin = File(p.join(saveDir.path, 'large.bin'));
      final savedOriginalPhoto = File(p.join(saveDir.path, 'photo.txt'));
      final savedCollidedPhoto = File(p.join(saveDir.path, 'photo (1).txt'));

      expect(await savedBin.exists(), isTrue);
      expect(await savedBin.readAsBytes(), equals(binaryBytes));
      expect(await savedOriginalPhoto.readAsString(), equals('existing'));
      expect(await savedCollidedPhoto.exists(), isTrue);
      expect(await savedCollidedPhoto.readAsString(), equals(photoContent));

      expect(clientProgress, isNotEmpty);
      expect(clientProgress.last.fraction, equals(1.0));
      expect(serverProgress, isNotEmpty);
      expect(serverProgress.last.fraction, equals(1.0));
      expect(
        clientStatuses,
        equals([
          TransferStatus.awaitingApproval,
          TransferStatus.transferring,
          TransferStatus.completed,
        ]),
      );
      expect(serverStatuses, contains(TransferStatus.completed));
    },
  );

  test(
    'decline path returns cancelled status and writes zero files',
    () async {
      final srcFile = File(p.join(sourceDir.path, 'secret.txt'));
      await srcFile.writeAsString('do not save');

      final clientStatuses = <TransferStatus>[];
      final serverStatuses = <TransferStatus>[];

      final port = await server.start(
        port: 0,
        saveDirectory: saveDir.path,
        onIncomingRequest: (_) async => false,
        onStatusChanged: (_, status, {savedPath, error}) {
          serverStatuses.add(status);
        },
      );

      await client.sendFiles(
        target: targetForPort(port),
        sender: senderDevice,
        items: [
          TransferItem(
            id: 'item-1',
            name: 'secret.txt',
            path: srcFile.path,
            sizeBytes: 11,
            isDirectory: false,
          ),
        ],
        onStatusChanged: clientStatuses.add,
      );

      expect(await saveDir.list().toList(), isEmpty);
      expect(
        clientStatuses,
        equals([TransferStatus.awaitingApproval, TransferStatus.cancelled]),
      );
      expect(serverStatuses, contains(TransferStatus.cancelled));
    },
  );

  test(
    'rejects invalid token with 401 and sanitizes path traversal filenames',
    () async {
      final port = await server.start(
        port: 0,
        saveDirectory: saveDir.path,
        onIncomingRequest: (_) async => true,
      );

      final httpClient = HttpClient();
      try {
        // 1. Missing/invalid token must be rejected with 401.
        final unauthorizedReq = await httpClient.postUrl(
          Uri.http(
            '127.0.0.1:$port',
            '/api/v1/transfer/upload',
            <String, String>{
              'requestId': 'req-sec',
              'itemId': 'item-sec',
              'token': 'wrong-token',
            },
          ),
        );
        unauthorizedReq.add(utf8.encode('blocked'));
        final unauthorizedResp = await unauthorizedReq.close();
        await unauthorizedResp.drain<void>();
        expect(unauthorizedResp.statusCode, equals(HttpStatus.unauthorized));

        // 2. Malicious ../../evil.txt must stay contained inside saveDir.
        final prepareBody = jsonEncode(
          PrepareTransferRequestDto(
            requestId: 'req-sec',
            sender: senderDevice,
            items: const [
              TransferItem(
                id: 'item-sec',
                name: '../../evil.txt',
                path: '',
                sizeBytes: 4,
                isDirectory: false,
              ),
            ],
          ).toJson(),
        );
        final prepReq = await httpClient.postUrl(
          Uri.http('127.0.0.1:$port', '/api/v1/transfer/prepare'),
        );
        prepReq.headers.contentType = ContentType.json;
        prepReq.add(utf8.encode(prepareBody));
        final prepResp = await prepReq.close();
        final prepJson =
            jsonDecode(await utf8.decoder.bind(prepResp).join())
                as Map<String, dynamic>;
        final token =
            PrepareTransferResponseDto.fromJson(prepJson).sessionToken!;

        final uploadReq = await httpClient.postUrl(
          Uri.http(
            '127.0.0.1:$port',
            '/api/v1/transfer/upload',
            <String, String>{
              'requestId': 'req-sec',
              'itemId': 'item-sec',
              'token': token,
            },
          ),
        );
        uploadReq.add(utf8.encode('evil'));
        final uploadResp = await uploadReq.close();
        await uploadResp.drain<void>();
        expect(uploadResp.statusCode, equals(HttpStatus.ok));

        final escapedFile = File(p.join(tempRoot.path, 'evil.txt'));
        final containedFile = File(p.join(saveDir.path, 'evil.txt'));
        expect(await escapedFile.exists(), isFalse);
        expect(await containedFile.exists(), isTrue);
        expect(await containedFile.readAsString(), equals('evil'));
      } finally {
        httpClient.close(force: true);
      }
    },
  );
}

