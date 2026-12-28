import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quickdrop/core/app_constants.dart';
import 'package:quickdrop/data/datasources/folder_archive_service.dart';
import 'package:quickdrop/data/datasources/http_transfer_client.dart';
import 'package:quickdrop/data/datasources/local_http_server.dart';
import 'package:quickdrop/data/datasources/tls_certificate_manager.dart';
import 'package:quickdrop/domain/entities/discovered_device.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';
import 'package:quickdrop/domain/repositories/transfer_repository.dart';

void main() {
  late TlsIdentity identity;
  late Directory tempRoot;
  late ArchiveFolderService archiveService;

  final senderDevice = DiscoveredDevice(
    id: 'sender-folder-test',
    name: 'Folder Sender',
    ipAddress: '127.0.0.1',
    port: AppConstants.defaultPort,
    deviceType: DeviceType.windows,
    supportedProtocols: const ['https', 'http'],
    lastSeen: DateTime.utc(2026, 12, 24),
  );

  setUpAll(() async {
    identity = await TlsCertificateManager().getOrCreateIdentity();
  });

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('quickdrop_stage7_');
    archiveService = ArchiveFolderService();
  });

  tearDown(() async {
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  group('ArchiveFolderService', () {
    test('round-trips nested directories, empty dirs, and binary files', () async {
      final srcDir = await Directory(p.join(tempRoot.path, 'Docs')).create();
      final nestedDir =
          await Directory(p.join(srcDir.path, 'sub', 'deep')).create(recursive: true);
      final emptyDir =
          await Directory(p.join(srcDir.path, 'empty_sub')).create(recursive: true);

      final textFile = File(p.join(srcDir.path, 'readme.txt'));
      await textFile.writeAsString('hello nested world');

      final binaryBytes = Uint8List.fromList(
        List<int>.generate(16 * 1024, (i) => (i * 13) % 256),
      );
      final binFile = File(p.join(nestedDir.path, 'data.bin'));
      await binFile.writeAsBytes(binaryBytes);

      final zipTempDir =
          await Directory(p.join(tempRoot.path, 'zip_temp')).create();
      final destParent =
          await Directory(p.join(tempRoot.path, 'dest')).create();

      final zipFile = await archiveService.zipDirectory(
        sourceDir: srcDir,
        tempDir: zipTempDir,
      );
      expect(await zipFile.exists(), isTrue);

      final extracted = await archiveService.extractZipSafely(
        zipFile: zipFile,
        destinationParentDir: destParent,
        folderName: 'Docs',
      );

      expect(p.basename(extracted.path), equals('Docs'));
      expect(
        await File(p.join(extracted.path, 'readme.txt')).readAsString(),
        equals('hello nested world'),
      );
      expect(
        await File(p.join(extracted.path, 'sub', 'deep', 'data.bin'))
            .readAsBytes(),
        equals(binaryBytes),
      );
      expect(
        await Directory(p.join(extracted.path, p.basename(emptyDir.path)))
            .exists(),
        isTrue,
      );

      // Collision handling creates "Docs (1)".
      final collided = await archiveService.extractZipSafely(
        zipFile: zipFile,
        destinationParentDir: destParent,
        folderName: 'Docs',
      );
      expect(p.basename(collided.path), equals('Docs (1)'));
    });

    test('rejects Zip Slip traversal and absolute path entries', () async {
      final destParent =
          await Directory(p.join(tempRoot.path, 'safe_dest')).create();

      // 1. Relative traversal ../../escape.txt
      final traversalArchive = Archive()
        ..addFile(ArchiveFile.bytes('../../escape.txt', utf8.encode('pwned')));
      final traversalZip = File(p.join(tempRoot.path, 'traversal.zip'));
      await traversalZip.writeAsBytes(ZipEncoder().encode(traversalArchive));

      await expectLater(
        archiveService.extractZipSafely(
          zipFile: traversalZip,
          destinationParentDir: destParent,
          folderName: 'EvilFolder',
        ),
        throwsA(isA<FormatException>()),
      );
      expect(
        await File(p.join(tempRoot.path, 'escape.txt')).exists(),
        isFalse,
      );
      expect(
        await Directory(p.join(destParent.path, 'EvilFolder')).exists(),
        isFalse,
      );

      // 2. Absolute entry path /abs_escape.txt
      final absoluteArchive = Archive()
        ..addFile(ArchiveFile.bytes('/abs_escape.txt', utf8.encode('pwned')));
      final absoluteZip = File(p.join(tempRoot.path, 'absolute.zip'));
      await absoluteZip.writeAsBytes(ZipEncoder().encode(absoluteArchive));

      await expectLater(
        archiveService.extractZipSafely(
          zipFile: absoluteZip,
          destinationParentDir: destParent,
          folderName: 'AbsEvil',
        ),
        throwsA(isA<FormatException>()),
      );
      expect(
        await Directory(p.join(destParent.path, 'AbsEvil')).exists(),
        isFalse,
      );
    });
  });

  group('HTTPS + PIN mixed-batch folder transfer', () {
    late Directory sourceRoot;
    late Directory saveDir;
    late Directory senderTempDir;
    late Directory receiverTempDir;
    late LocalHttpServer server;
    late HttpTransferClient client;

    setUp(() async {
      sourceRoot = await Directory(p.join(tempRoot.path, 'src')).create();
      saveDir = await Directory(p.join(tempRoot.path, 'recv')).create();
      senderTempDir =
          await Directory(p.join(tempRoot.path, 'sender_tmp')).create();
      receiverTempDir =
          await Directory(p.join(tempRoot.path, 'receiver_tmp')).create();

      server = LocalHttpServer(
        folderArchiveService: archiveService,
        tempDirectoryResolver: () async => receiverTempDir,
      );
      client = HttpTransferClient(
        folderArchiveService: archiveService,
        tempDirectoryResolver: () async => senderTempDir,
      );
    });

    tearDown(() async {
      await server.stop();
    });

    DiscoveredDevice httpsTarget(int port) {
      return DiscoveredDevice(
        id: 'receiver-folder-test',
        name: 'Folder Receiver',
        ipAddress: '127.0.0.1',
        port: port,
        deviceType: DeviceType.macos,
        supportedProtocols: const ['https', 'http'],
        lastSeen: DateTime.utc(2026, 12, 24),
        certFingerprint: identity.certFingerprint,
      );
    }

    test(
      'transfers file, nested folder, and normal zip without extracting user zip',
      () async {
        // (a) Regular file
        final regularFile = File(p.join(sourceRoot.path, 'notes.txt'));
        const notesContent = 'plain text note';
        await regularFile.writeAsString(notesContent);

        // (b) Nested folder
        final folderDir =
            await Directory(p.join(sourceRoot.path, 'Project')).create();
        final subDir =
            await Directory(p.join(folderDir.path, 'assets', 'img'))
                .create(recursive: true);
        final emptySubDir =
            await Directory(p.join(folderDir.path, 'empty')).create();
        final folderText = File(p.join(folderDir.path, 'index.md'));
        await folderText.writeAsString('# Project');
        final folderBinaryBytes = Uint8List.fromList(
          List<int>.generate(12 * 1024, (i) => (i * 5) % 251),
        );
        await File(p.join(subDir.path, 'logo.bin'))
            .writeAsBytes(folderBinaryBytes);

        // (c) Regular user-selected .zip file (isDirectory: false)
        final userZipArchive = Archive()
          ..addFile(ArchiveFile.bytes('inside.txt', utf8.encode('keep zipped')));
        final userZipBytes = ZipEncoder().encode(userZipArchive);
        final userZipFile = File(p.join(sourceRoot.path, 'bundle.zip'));
        await userZipFile.writeAsBytes(userZipBytes);

        final clientProgress = <TransferProgress>[];
        final clientStatuses = <TransferStatus>[];
        final serverStatuses = <TransferStatus>[];

        final port = await server.start(
          port: 0,
          saveDirectory: saveDir.path,
          securityContext: identity.buildSecurityContext(),
          requirePin: true,
          requiredPin: '2468',
          onIncomingRequest: (_) async => true,
          onStatusChanged: (_, status, {savedPath, error}) {
            serverStatuses.add(status);
          },
        );

        await client.sendFiles(
          target: httpsTarget(port),
          sender: senderDevice,
          pin: '2468',
          items: [
            TransferItem(
              id: 'item-file',
              name: 'notes.txt',
              path: regularFile.path,
              sizeBytes: notesContent.length,
              isDirectory: false,
              mimeType: 'text/plain',
            ),
            TransferItem(
              id: 'item-dir',
              name: 'Project',
              path: folderDir.path,
              sizeBytes: 0,
              isDirectory: true,
            ),
            TransferItem(
              id: 'item-zip',
              name: 'bundle.zip',
              path: userZipFile.path,
              sizeBytes: userZipBytes.length,
              isDirectory: false,
              mimeType: 'application/zip',
            ),
          ],
          onProgress: clientProgress.add,
          onStatusChanged: clientStatuses.add,
        );

        // Regular file saved verbatim.
        expect(
          await File(p.join(saveDir.path, 'notes.txt')).readAsString(),
          equals(notesContent),
        );

        // Nested folder extracted byte-for-byte including empty directory.
        expect(
          await File(p.join(saveDir.path, 'Project', 'index.md'))
              .readAsString(),
          equals('# Project'),
        );
        expect(
          await File(p.join(saveDir.path, 'Project', 'assets', 'img', 'logo.bin'))
              .readAsBytes(),
          equals(folderBinaryBytes),
        );
        expect(
          await Directory(p.join(saveDir.path, 'Project', p.basename(emptySubDir.path)))
              .exists(),
          isTrue,
        );

        // User-selected .zip file remains intact and NOT auto-extracted.
        final receivedUserZip = File(p.join(saveDir.path, 'bundle.zip'));
        expect(await receivedUserZip.exists(), isTrue);
        expect(await receivedUserZip.readAsBytes(), equals(userZipBytes));
        expect(
          await Directory(p.join(saveDir.path, 'bundle')).exists(),
          isFalse,
        );

        expect(clientProgress, isNotEmpty);
        expect(clientProgress.last.fraction, equals(1.0));
        expect(clientStatuses.last, equals(TransferStatus.completed));
        expect(serverStatuses, contains(TransferStatus.completed));

        // Zero leftover temporary zip files on either side.
        expect(await senderTempDir.list().toList(), isEmpty);
        expect(await receiverTempDir.list().toList(), isEmpty);
      },
    );

    test('cleans up temporary sender zip when folder transfer is declined', () async {
      final folderDir =
          await Directory(p.join(sourceRoot.path, 'DeclinedDir')).create();
      await File(p.join(folderDir.path, 'file.txt')).writeAsString('nope');

      final port = await server.start(
        port: 0,
        saveDirectory: saveDir.path,
        securityContext: identity.buildSecurityContext(),
        requirePin: true,
        requiredPin: '1357',
        onIncomingRequest: (_) async => false,
      );

      final statuses = <TransferStatus>[];
      await client.sendFiles(
        target: httpsTarget(port),
        sender: senderDevice,
        pin: '1357',
        items: [
          TransferItem(
            id: 'dir-declined',
            name: 'DeclinedDir',
            path: folderDir.path,
            sizeBytes: 0,
            isDirectory: true,
          ),
        ],
        onStatusChanged: statuses.add,
      );

      expect(statuses.last, equals(TransferStatus.cancelled));
      expect(await saveDir.list().toList(), isEmpty);
      expect(await senderTempDir.list().toList(), isEmpty);
      expect(await receiverTempDir.list().toList(), isEmpty);
    });
  });
}

