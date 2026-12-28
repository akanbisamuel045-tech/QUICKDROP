import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:quickdrop/core/app_constants.dart';
import 'package:quickdrop/core/platform_firewall_notes.dart';
import 'package:quickdrop/data/datasources/file_picker_datasource.dart';
import 'package:quickdrop/data/datasources/platform_permission_service.dart';
import 'package:quickdrop/data/datasources/transfer_wakelock_service.dart';
import 'package:quickdrop/domain/entities/discovered_device.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';
import 'package:quickdrop/domain/repositories/discovery_repository.dart';
import 'package:quickdrop/domain/repositories/transfer_repository.dart';
import 'package:quickdrop/main.dart';
import 'package:quickdrop/presentation/providers/receiver_provider.dart';
import 'package:quickdrop/presentation/providers/sender_provider.dart';
import 'package:quickdrop/presentation/screens/receiver_screen.dart';
import 'package:quickdrop/presentation/widgets/desktop_drop_zone.dart';

class _FakeDiscoveryRepository implements DiscoveryRepository {
  final StreamController<List<DiscoveredDevice>> _controller =
      StreamController<List<DiscoveredDevice>>.broadcast();

  int startDiscoveryCalls = 0;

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
  Future<void> startDiscovery({required String localDeviceId}) async {
    startDiscoveryCalls++;
  }

  @override
  Future<void> stopDiscovery() async {}

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

class _FakeFilePickerDatasource implements FilePickerDatasource {
  int pickFilesCalls = 0;
  int pickDirectoryCalls = 0;
  List<TransferItem> nextFiles = const <TransferItem>[];

  @override
  Future<List<TransferItem>> pickFiles() async {
    pickFilesCalls++;
    return nextFiles;
  }

  @override
  Future<TransferItem?> pickDirectory() async {
    pickDirectoryCalls++;
    return null;
  }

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
    onStatusChanged?.call(TransferStatus.completed);
  }
}

class _GrantedPermissionService implements PlatformPermissionService {
  @override
  Future<PermissionCheckResult> ensureNetworkPermissions() async =>
      const PermissionCheckResult(status: PermissionAccessStatus.granted);

  @override
  Future<bool> openSystemSettings() async => true;
}

class _NoopWakelockService implements TransferWakelockService {
  @override
  Future<void> acquire() async {}

  @override
  Future<void> release() async {}
}

DiscoveredDevice _device(String id, String name) {
  return DiscoveredDevice(
    id: id,
    name: name,
    ipAddress: '192.168.1.40',
    port: AppConstants.defaultPort,
    deviceType: DeviceType.windows,
    supportedProtocols: const ['https', 'http'],
    lastSeen: DateTime.utc(2026, 12, 28),
  );
}

void main() {
  group('SenderProvider.addDroppedPaths', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('quickdrop_stage9_drop_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'handles real files & nested folders, skips missing paths, and deduplicates',
      () async {
        final file = File(p.join(tempDir.path, 'report.pdf'));
        await file.writeAsBytes(List<int>.filled(1200, 1));

        final folder = await Directory(p.join(tempDir.path, 'Photos')).create();
        final sub = await Directory(p.join(folder.path, 'nested')).create();
        await File(p.join(folder.path, 'a.bin'))
            .writeAsBytes(List<int>.filled(300, 2));
        await File(p.join(sub.path, 'b.bin'))
            .writeAsBytes(List<int>.filled(700, 3));

        final missingPath = p.join(tempDir.path, 'does_not_exist.txt');

        final sender = SenderProvider(
          filePickerDatasource: PluginFilePickerDatasource(),
        );
        addTearDown(sender.dispose);

        final firstAdded = await sender.addDroppedPaths([
          file.path,
          folder.path,
          missingPath,
        ]);
        expect(firstAdded, equals(2));
        expect(sender.selectedItems, hasLength(2));

        final fileItem = sender.selectedItems.firstWhere((i) => !i.isDirectory);
        final dirItem = sender.selectedItems.firstWhere((i) => i.isDirectory);

        expect(fileItem.name, equals('report.pdf'));
        expect(fileItem.sizeBytes, equals(1200));
        expect(fileItem.mimeType, equals('application/pdf'));
        expect(dirItem.name, equals('Photos'));
        expect(dirItem.sizeBytes, equals(1000));

        // Dropping same paths again adds 0 (deduplicated).
        final duplicateAdded = await sender.addDroppedPaths([
          file.path,
          folder.path,
        ]);
        expect(duplicateAdded, equals(0));
        expect(sender.selectedItems, hasLength(2));
      },
    );
  });

  group('DesktopDropZone', () {
    testWidgets('shows overlay on drag and forwards dropped paths on desktop', (
      tester,
    ) async {
      List<String>? receivedPaths;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DesktopDropZone(
              isDesktopOverride: true,
              onPathsDropped: (paths) => receivedPaths = paths,
              child: const Center(child: Text('Drop Area Child')),
            ),
          ),
        ),
      );

      expect(find.text('Drop Area Child'), findsOneWidget);
      final dropTarget = tester.widget<DropTarget>(find.byType(DropTarget));

      dropTarget.onDragEntered?.call(
        DropEventDetails(
          localPosition: Offset.zero,
          globalPosition: Offset.zero,
        ),
      );
      await tester.pump();
      expect(find.text('Drop files or folders to send'), findsOneWidget);

      dropTarget.onDragDone?.call(
        DropDoneDetails(
          files: [DropItemFile('/tmp/sample.txt')],
          localPosition: Offset.zero,
          globalPosition: Offset.zero,
        ),
      );
      await tester.pump();
      expect(find.text('Drop files or folders to send'), findsNothing);
      expect(receivedPaths, equals(['/tmp/sample.txt']));
    });

    testWidgets('does not mount DropTarget when not desktop', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DesktopDropZone(
              isDesktopOverride: false,
              onPathsDropped: (_) {},
              child: const Text('Mobile Child'),
            ),
          ),
        ),
      );

      expect(find.text('Mobile Child'), findsOneWidget);
      expect(find.byType(DropTarget), findsNothing);
    });
  });

  group('HomeShell keyboard shortcuts', () {
    testWidgets('handles Ctrl+1/2, Ctrl+R, Ctrl+O, Ctrl+Shift+O, Ctrl+Enter', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1024, 768));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = _FakeDiscoveryRepository();
      final picker = _FakeFilePickerDatasource()
        ..nextFiles = const [
          TransferItem(
            id: 'f-1',
            name: 'shortcut.txt',
            path: '/tmp/shortcut.txt',
            sizeBytes: 64,
            isDirectory: false,
          ),
        ];
      final client = _FakeTransferClient();
      addTearDown(repo.dispose);

      await tester.pumpWidget(
        QuickDropApp(
          discoveryRepository: repo,
          filePickerDatasource: picker,
          transferServer: _FakeTransferServer(),
          transferClient: client,
          permissionService: _GrantedPermissionService(),
          wakelockService: _NoopWakelockService(),
          localDevice: _device('local-id', 'Desktop Host'),
        ),
      );
      await tester.pump();
      await tester.pump();

      // Ctrl+R refreshes discovery (before selecting a peer, since refresh clears stale peers).
      final callsBeforeRefresh = repo.startDiscoveryCalls;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      expect(
        repo.startDiscoveryCalls,
        greaterThan(callsBeforeRefresh),
        reason: 'Ctrl+R should invoke discovery.refresh()',
      );

      // Emit a peer and select it.
      repo.emitPeers([_device('peer-1', 'Office Mac')]);
      await tester.pump();
      await tester.tap(find.text('Office Mac'));
      await tester.pump();

      // Ctrl+2 switches to Receive tab; Ctrl+1 switches back to Send tab.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(find.text('Ready to Receive'), findsOneWidget);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(find.text('Files to Send'), findsOneWidget);

      // Ctrl+O opens Add Files picker and adds item.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(picker.pickFilesCalls, equals(1));
      expect(find.text('shortcut.txt'), findsOneWidget);

      // Ctrl+Shift+O opens Add Folder picker.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(picker.pickDirectoryCalls, equals(1));

      // Ctrl+Enter triggers Send when file + target selected.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      expect(client.sendCalls, equals(1));
    });
  });

  group('ReceiverScreen Windows Firewall Info', () {
    testWidgets('shows Firewall Info dialog only when on Windows', (
      tester,
    ) async {
      final repo = _FakeDiscoveryRepository();
      final receiver = ReceiverProvider(
        repository: repo,
        localDevice: _device('local-id', 'Windows PC'),
      );
      addTearDown(() async {
        receiver.dispose();
        await repo.dispose();
      });

      await tester.pumpWidget(
        ChangeNotifierProvider<ReceiverProvider>.value(
          value: receiver,
          child: const MaterialApp(
            home: ReceiverScreen(isWindowsOverride: false),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Firewall Info'), findsNothing);

      await tester.pumpWidget(
        ChangeNotifierProvider<ReceiverProvider>.value(
          value: receiver,
          child: const MaterialApp(
            home: ReceiverScreen(isWindowsOverride: true),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Firewall Info'), findsOneWidget);

      await tester.tap(find.text('Firewall Info'));
      await tester.pumpAndSettle();

      expect(find.text('Windows Firewall'), findsOneWidget);
      expect(
        find.text(PlatformFirewallNotes.windowsFirewallGuidance),
        findsOneWidget,
      );
      expect(find.textContaining('53317'), findsWidgets);
      expect(find.textContaining('5353'), findsWidgets);
    });
  });
}

