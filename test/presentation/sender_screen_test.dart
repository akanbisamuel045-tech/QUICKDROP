import 'dart:async';
import 'dart:io' show SecurityContext;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickdrop/core/app_theme.dart';
import 'package:quickdrop/data/datasources/file_picker_datasource.dart';
import 'package:quickdrop/domain/entities/discovered_device.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';
import 'package:quickdrop/domain/repositories/discovery_repository.dart';
import 'package:quickdrop/domain/repositories/transfer_repository.dart';
import 'package:quickdrop/main.dart';

class _FakeDiscoveryRepository implements DiscoveryRepository {
  final StreamController<List<DiscoveredDevice>> _controller =
      StreamController<List<DiscoveredDevice>>.broadcast();

  void emitPeers(List<DiscoveredDevice> peers) {
    _controller.add(List<DiscoveredDevice>.unmodifiable(peers));
  }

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

class _FakeFilePickerDatasource implements FilePickerDatasource {
  List<TransferItem> nextFiles = const <TransferItem>[];
  TransferItem? nextDirectory;

  @override
  Future<List<TransferItem>> pickFiles() async => nextFiles;

  @override
  Future<TransferItem?> pickDirectory() async => nextDirectory;

  @override
  Future<List<TransferItem>> itemsFromPaths(List<String> paths) async =>
      const <TransferItem>[];
}

class _FakeTransferServer implements TransferServerRepository {
  @override
  int? get boundPort => null;

  @override
  bool get isRunning => false;

  @override
  Future<int> start({
    required int port,
    required String saveDirectory,
    required IncomingTransferHandler onIncomingRequest,
    SecurityContext? securityContext,
    String? requiredPin,
    bool requirePin = false,
    void Function(TransferProgress progress)? onProgress,
    void Function(
      String requestId,
      TransferStatus status, {
      String? savedPath,
      String? error,
    })?
    onStatusChanged,
    Future<String> Function(String savedPath, {required bool isDirectory})?
    onItemSaved,
  }) async => port;

  @override
  Future<void> stop() async {}
}

class _FakeTransferClient implements TransferClientRepository {
  int sendCalls = 0;

  @override
  Future<void> sendFiles({
    required DiscoveredDevice target,
    required DiscoveredDevice sender,
    required List<TransferItem> items,
    String? pin,
    void Function(TransferProgress progress)? onProgress,
    void Function(TransferStatus status)? onStatusChanged,
  }) async {
    sendCalls++;
    onStatusChanged?.call(TransferStatus.transferring);
    onProgress?.call(
      const TransferProgress(
        requestId: 'fake-req',
        bytesTransferred: 1024,
        totalBytes: 1024,
      ),
    );
    onStatusChanged?.call(TransferStatus.completed);
  }
}

DiscoveredDevice _peer({
  required String id,
  required String name,
  String ip = '192.168.1.42',
  int port = 53317,
  DeviceType type = DeviceType.macos,
}) {
  return DiscoveredDevice(
    id: id,
    name: name,
    ipAddress: ip,
    port: port,
    deviceType: type,
    supportedProtocols: const ['http', 'https'],
    lastSeen: DateTime.utc(2026, 12, 24, 15, 0, 0),
  );
}

void main() {
  test('formatBytes formats byte counts cleanly', () {
    expect(formatBytes(0), equals('0 B'));
    expect(formatBytes(512), equals('512 B'));
    expect(formatBytes(1536), equals('1.5 KB'));
    expect(formatBytes(2516582), equals('2.4 MB'));
    expect(formatBytes(1073741824), equals('1.0 GB'));
  });

  group('SenderScreen', () {
    late _FakeDiscoveryRepository discoveryRepo;
    late _FakeFilePickerDatasource filePicker;
    late _FakeTransferServer transferServer;
    late _FakeTransferClient transferClient;

    setUp(() {
      discoveryRepo = _FakeDiscoveryRepository();
      filePicker = _FakeFilePickerDatasource();
      transferServer = _FakeTransferServer();
      transferClient = _FakeTransferClient();
    });

    tearDown(() async {
      await discoveryRepo.dispose();
    });

    Future<void> pumpApp(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1024, 768));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        QuickDropApp(
          discoveryRepository: discoveryRepo,
          filePickerDatasource: filePicker,
          transferServer: transferServer,
          transferClient: transferClient,
          localDeviceId: 'local-test-id',
        ),
      );
      await tester.pump();
    }

    Finder findSendButtonFinder() {
      return find.ancestor(
        of: find.text('Send'),
        matching: find.bySubtype<FilledButton>(),
      );
    }

    FilledButton findSendButton(WidgetTester tester) {
      return tester.widget<FilledButton>(findSendButtonFinder());
    }

    testWidgets('renders empty states before files or devices are added', (
      tester,
    ) async {
      await pumpApp(tester);

      expect(find.text('No files selected'), findsOneWidget);
      expect(find.text('Connect by IP'), findsOneWidget);
      expect(find.text('Direct / QR Connect'), findsNothing);
      expect(
        find.text('Searching for nearby devices on this Wi-Fi...'),
        findsOneWidget,
      );
      expect(findSendButton(tester).onPressed, isNull);
    });

    testWidgets('adds files/folder, removes item, and clears queue', (
      tester,
    ) async {
      filePicker.nextFiles = const [
        TransferItem(
          id: 'f-1',
          name: 'photo.jpg',
          path: '/tmp/photo.jpg',
          sizeBytes: 2516582,
          isDirectory: false,
          mimeType: 'image/jpeg',
        ),
      ];
      filePicker.nextDirectory = const TransferItem(
        id: 'd-1',
        name: 'Documents',
        path: '/tmp/Documents',
        sizeBytes: 0,
        isDirectory: true,
      );

      await pumpApp(tester);

      await tester.tap(find.text('Add Files'));
      await tester.pump();
      expect(find.text('photo.jpg'), findsOneWidget);
      expect(find.text('2.4 MB'), findsOneWidget);

      await tester.tap(find.text('Add Folder'));
      await tester.pump();
      expect(find.text('Documents'), findsOneWidget);
      expect(find.text('Folder'), findsOneWidget);

      await tester.tap(find.byTooltip('Remove').first);
      await tester.pump();
      expect(find.text('photo.jpg'), findsNothing);
      expect(find.text('Documents'), findsOneWidget);

      await tester.tap(find.text('Clear'));
      await tester.pump();
      expect(find.text('No files selected'), findsOneWidget);
    });

    testWidgets(
      'displays discovered peers, enables Send when ready, and clears lost target',
      (tester) async {
        filePicker.nextFiles = const [
          TransferItem(
            id: 'f-1',
            name: 'notes.txt',
            path: '/tmp/notes.txt',
            sizeBytes: 1024,
            isDirectory: false,
            mimeType: 'text/plain',
          ),
        ];

        await pumpApp(tester);

        final macPeer = _peer(
          id: 'peer-mac',
          name: 'Studio Mac',
          ip: '192.168.1.42',
          port: 53317,
          type: DeviceType.macos,
        );
        discoveryRepo.emitPeers([macPeer]);
        await tester.pump();

        expect(find.text('Studio Mac'), findsOneWidget);
        expect(find.text('192.168.1.42:53317'), findsOneWidget);

        // Selecting only a peer keeps Send disabled.
        await tester.tap(find.text('Studio Mac'));
        await tester.pump();
        expect(findSendButton(tester).onPressed, isNull);

        // Adding a file enables Send.
        await tester.tap(find.text('Add Files'));
        await tester.pump();
        expect(findSendButton(tester).onPressed, isNotNull);

        // Tapping Send invokes transfer client and shows completion SnackBar.
        await tester.tap(findSendButtonFinder());
        await tester.pump();
        expect(transferClient.sendCalls, equals(1));
        expect(find.text('Sent 1 item(s) to Studio Mac'), findsOneWidget);

        // If selected peer disappears, Send becomes disabled automatically.
        discoveryRepo.emitPeers(const <DiscoveredDevice>[]);
        await tester.pump();
        expect(
          find.text('Searching for nearby devices on this Wi-Fi...'),
          findsOneWidget,
        );
        expect(findSendButton(tester).onPressed, isNull);
      },
    );
  });
}

