import 'dart:async';
import 'dart:io' show SecurityContext;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:quickdrop/core/app_constants.dart';
import 'package:quickdrop/core/app_theme.dart';
import 'package:quickdrop/data/datasources/file_opener_service.dart';
import 'package:quickdrop/data/datasources/file_picker_datasource.dart';
import 'package:quickdrop/domain/entities/discovered_device.dart';
import 'package:quickdrop/domain/entities/incoming_transfer_request.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';
import 'package:quickdrop/domain/repositories/discovery_repository.dart';
import 'package:quickdrop/domain/repositories/transfer_repository.dart';
import 'package:quickdrop/main.dart';
import 'package:quickdrop/presentation/providers/receiver_provider.dart';
import 'package:quickdrop/presentation/screens/receiver_screen.dart';
import 'package:quickdrop/presentation/widgets/file_received_dialog.dart';
import 'package:quickdrop/presentation/widgets/incoming_request_dialog.dart';
import 'package:quickdrop/presentation/widgets/incoming_transfer_progress_dialog.dart';
import 'package:quickdrop/presentation/widgets/incoming_transfer_tile.dart';

class _FakeDiscoveryRepository implements DiscoveryRepository {
  final StreamController<List<DiscoveredDevice>> _controller =
      StreamController<List<DiscoveredDevice>>.broadcast();

  final List<DiscoveredDevice> advertisedDevices = <DiscoveredDevice>[];
  int stopAdvertisingCalls = 0;

  @override
  Stream<List<DiscoveredDevice>> get discoveredDevices => _controller.stream;

  @override
  Future<void> startAdvertising({required DiscoveredDevice localDevice}) async {
    advertisedDevices.add(localDevice);
  }

  @override
  Future<void> stopAdvertising() async {
    stopAdvertisingCalls++;
  }

  @override
  Future<void> startDiscovery({required String localDeviceId}) async {}

  @override
  Future<void> stopDiscovery() async {}

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

class _StubFilePickerDatasource implements FilePickerDatasource {
  @override
  Future<List<TransferItem>> pickFiles() async => const <TransferItem>[];

  @override
  Future<TransferItem?> pickDirectory() async => null;

  @override
  Future<List<TransferItem>> itemsFromPaths(List<String> paths) async =>
      const <TransferItem>[];
}

class _StubTransferServer implements TransferServerRepository {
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

class _FakeFileOpenerService implements FileOpenerService {
  final List<({String path, bool isDirectory})> openedItems =
      <({String path, bool isDirectory})>[];

  @override
  Future<String?> openFile(String path, {bool isDirectory = false}) async {
    openedItems.add((path: path, isDirectory: isDirectory));
    return null;
  }
}

class _StubTransferClient implements TransferClientRepository {
  @override
  Future<void> sendFiles({
    required DiscoveredDevice target,
    required DiscoveredDevice sender,
    required List<TransferItem> items,
    String? pin,
    void Function(TransferProgress progress)? onProgress,
    void Function(TransferStatus status)? onStatusChanged,
  }) async {}
}

DiscoveredDevice _localDevice() {
  return DiscoveredDevice(
    id: 'local-receiver-1',
    name: 'My Desktop',
    ipAddress: '192.168.1.10',
    port: AppConstants.defaultPort,
    deviceType: DeviceType.windows,
    supportedProtocols: const ['http'],
    lastSeen: DateTime.utc(2026, 12, 24, 15, 0, 0),
  );
}

IncomingTransferRequest _sampleRequest({
  String id = 'req-1',
  String senderName = 'Alice Phone',
}) {
  return IncomingTransferRequest(
    id: id,
    sender: DiscoveredDevice(
      id: 'sender-$id',
      name: senderName,
      ipAddress: '192.168.1.55',
      port: AppConstants.defaultPort,
      deviceType: DeviceType.ios,
      supportedProtocols: const ['http'],
      lastSeen: DateTime.utc(2026, 12, 24, 15, 0, 0),
    ),
    items: const [
      TransferItem(
        id: 'item-1',
        name: 'vacation.jpg',
        path: '/photos/vacation.jpg',
        sizeBytes: 2516582,
        isDirectory: false,
        mimeType: 'image/jpeg',
      ),
    ],
    status: TransferStatus.awaitingApproval,
    receivedAt: DateTime.utc(2026, 12, 24, 15, 0, 0),
  );
}

void main() {
  group('ReceiverScreen', () {
    late _FakeDiscoveryRepository repo;
    late DiscoveredDevice local;
    late ReceiverProvider receiverProvider;

    setUp(() {
      repo = _FakeDiscoveryRepository();
      local = _localDevice();
      receiverProvider = ReceiverProvider(
        repository: repo,
        localDevice: local,
      );
    });

    tearDown(() async {
      receiverProvider.dispose();
      await repo.dispose();
    });

    Future<void> pumpReceiver(WidgetTester tester) async {
      await tester.pumpWidget(
        ChangeNotifierProvider<ReceiverProvider>.value(
          value: receiverProvider,
          child: const MaterialApp(home: ReceiverScreen()),
        ),
      );
      await tester.pump();
    }

    testWidgets(
      'toggling Ready to Receive calls startAdvertising and stopAdvertising',
      (tester) async {
        await pumpReceiver(tester);

        expect(find.text('My Desktop'), findsOneWidget);
        expect(find.text('Hidden'), findsOneWidget);
        expect(find.text('Require 4-digit PIN'), findsNothing);
        expect(find.text('Show Pairing QR'), findsNothing);
        expect(find.byType(Switch), findsOneWidget);
        expect(
          find.text(
            "No incoming transfers yet. Turn on 'Ready to Receive' so nearby devices can find you.",
          ),
          findsOneWidget,
        );

        await tester.tap(find.byType(Switch).first);
        await tester.pump();

        expect(repo.advertisedDevices, equals([local]));
        expect(find.text('Visible'), findsOneWidget);

        await tester.tap(find.byType(Switch).first);
        await tester.pump();

        expect(repo.stopAdvertisingCalls, equals(1));
        expect(find.text('Hidden'), findsOneWidget);
      },
    );

    testWidgets(
      'enqueueRequest opens approval dialog and Accept moves item to transferring',
      (tester) async {
        await pumpReceiver(tester);

        receiverProvider.enqueueRequest(_sampleRequest());
        await tester.pump();
        await tester.pump();

        expect(find.byType(IncomingRequestDialog), findsOneWidget);
        expect(find.text('Incoming Transfer'), findsOneWidget);
        expect(find.text('Alice Phone'), findsWidgets);
        expect(find.text('vacation.jpg'), findsOneWidget);
        expect(find.text('2.4 MB'), findsOneWidget);

        await tester.tap(
          find.descendant(
            of: find.byType(IncomingRequestDialog),
            matching: find.text('Accept'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(IncomingRequestDialog), findsNothing);
        expect(find.text('Transferring'), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
      },
    );

    testWidgets('Decline marks request cancelled and Clear Finished removes it', (
      tester,
    ) async {
      await pumpReceiver(tester);

      receiverProvider.enqueueRequest(_sampleRequest(id: 'req-2'));
      await tester.pump();
      await tester.pump();

      await tester.tap(
        find.descendant(
          of: find.byType(IncomingRequestDialog),
          matching: find.text('Decline'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Cancelled'), findsOneWidget);

      await tester.tap(find.text('Clear Finished'));
      await tester.pump();

      expect(find.text('Cancelled'), findsNothing);
      expect(
        find.text(
          "No incoming transfers yet. Turn on 'Ready to Receive' so nearby devices can find you.",
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      'shows circular percentage popup during incoming transfer, then FileReceivedDialog with 5s auto-close countdown',
      (tester) async {
        await pumpReceiver(tester);

        receiverProvider.enqueueRequest(_sampleRequest(id: 'req-prog'));
        await tester.pump();
        await tester.pump();

        await tester.tap(
          find.descendant(
            of: find.byType(IncomingRequestDialog),
            matching: find.text('Accept'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(IncomingTransferProgressDialog), findsOneWidget);
        expect(find.text('Receiving File'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(IncomingTransferProgressDialog),
            matching: find.byType(CircularProgressIndicator),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(IncomingTransferProgressDialog),
            matching: find.text('0%'),
          ),
          findsOneWidget,
        );

        receiverProvider.updateProgress('req-prog', 0.35);
        await tester.pump();

        final indicator35 = tester.widget<CircularProgressIndicator>(
          find.descendant(
            of: find.byType(IncomingTransferProgressDialog),
            matching: find.byType(CircularProgressIndicator),
          ),
        );
        expect(indicator35.value, closeTo(0.35, 0.001));
        expect(
          find.descendant(
            of: find.byType(IncomingTransferProgressDialog),
            matching: find.text('35%'),
          ),
          findsOneWidget,
        );

        receiverProvider.updateProgress('req-prog', 0.78);
        await tester.pump();
        expect(
          find.descendant(
            of: find.byType(IncomingTransferProgressDialog),
            matching: find.text('78%'),
          ),
          findsOneWidget,
        );

        receiverProvider.updateStatus(
          'req-prog',
          TransferStatus.completed,
          savedPath: '/tmp/QuickDrop/vacation.jpg',
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        // Progress popup auto-closed and FileReceivedDialog opened immediately.
        expect(find.byType(IncomingTransferProgressDialog), findsNothing);
        expect(find.byType(FileReceivedDialog), findsOneWidget);
        expect(find.text('File Received'), findsOneWidget);
        expect(find.text('Open File'), findsOneWidget);
        expect(find.text('Close (5s)'), findsOneWidget);

        // Verify live countdown ticks down and auto-closes after 5 seconds.
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Close (4s)'), findsOneWidget);
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Close (3s)'), findsOneWidget);
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Close (2s)'), findsOneWidget);
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Close (1s)'), findsOneWidget);
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byType(FileReceivedDialog), findsNothing);
      },
    );

    testWidgets(
      'Open File button in FileReceivedDialog calls FileOpenerService and closes dialog',
      (tester) async {
        final fakeOpener = _FakeFileOpenerService();
        await tester.pumpWidget(
          ChangeNotifierProvider<ReceiverProvider>.value(
            value: receiverProvider,
            child: MaterialApp(
              home: ReceiverScreen(fileOpenerService: fakeOpener),
            ),
          ),
        );
        await tester.pump();

        receiverProvider.enqueueRequest(_sampleRequest(id: 'req-open'));
        receiverProvider.updateStatus(
          'req-open',
          TransferStatus.completed,
          savedPath: '/downloads/QuickDrop/vacation.jpg',
        );
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byType(FileReceivedDialog), findsOneWidget);
        expect(find.text('Close (5s)'), findsOneWidget);

        await tester.tap(find.text('Open File'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byType(FileReceivedDialog), findsNothing);
        expect(fakeOpener.openedItems, hasLength(1));
        expect(
          fakeOpener.openedItems.first.path,
          equals('/downloads/QuickDrop/vacation.jpg'),
        );
        expect(fakeOpener.openedItems.first.isDirectory, isFalse);
      },
    );

    testWidgets(
      'FileReceivedDialog renders CupertinoAlertDialog on iOS and AlertDialog on macOS/Material',
      (tester) async {
        final completedRequest = _sampleRequest(id: 'req-style').copyWith(
          status: TransferStatus.completed,
          progress: 1.0,
          savedPath: '/tmp/vacation.jpg',
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.iosLightTheme,
            home: Scaffold(
              body: FileReceivedDialog(
                request: completedRequest,
                onOpen: () {},
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byType(CupertinoAlertDialog), findsOneWidget);
        expect(find.text('Close (5s)'), findsOneWidget);

        await tester.pumpWidget(
          MaterialApp(
            key: const ValueKey('macos-dialog-test'),
            theme: AppTheme.macOsLightTheme,
            home: Scaffold(
              body: FileReceivedDialog(
                request: completedRequest,
                onOpen: () {},
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(find.text('Close (5s)'), findsOneWidget);
      },
    );

    testWidgets(
      'Hide dismisses circular progress popup without cancelling and tapping tile re-opens it',
      (tester) async {
        await tester.pumpWidget(
          ChangeNotifierProvider<ReceiverProvider>.value(
            value: receiverProvider,
            child: MaterialApp(
              theme: AppTheme.iosLightTheme,
              home: const ReceiverScreen(),
            ),
          ),
        );
        await tester.pump();

        receiverProvider.enqueueRequest(_sampleRequest(id: 'req-hide'));
        await tester.pump();
        await tester.pump();

        await tester.tap(
          find.descendant(
            of: find.byType(IncomingRequestDialog),
            matching: find.text('Accept'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(IncomingTransferProgressDialog), findsOneWidget);

        await tester.tap(find.text('Hide'));
        await tester.pumpAndSettle();
        expect(find.byType(IncomingTransferProgressDialog), findsNothing);

        // Further progress updates should not force the hidden popup back open.
        receiverProvider.updateProgress('req-hide', 0.50);
        await tester.pump();
        expect(find.byType(IncomingTransferProgressDialog), findsNothing);

        // Tapping the transferring tile re-opens the popup at the live percentage.
        await tester.tap(find.byType(IncomingTransferTile));
        await tester.pumpAndSettle();
        expect(find.byType(IncomingTransferProgressDialog), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(IncomingTransferProgressDialog),
            matching: find.text('50%'),
          ),
          findsOneWidget,
        );
      },
    );
  });

  testWidgets('HomeShell switches tabs and shows pending badge count', (
    tester,
  ) async {
    final repo = _FakeDiscoveryRepository();
    addTearDown(repo.dispose);

    await tester.pumpWidget(
      QuickDropApp(
        discoveryRepository: repo,
        filePickerDatasource: _StubFilePickerDatasource(),
        transferServer: _StubTransferServer(),
        transferClient: _StubTransferClient(),
        localDevice: _localDevice(),
      ),
    );
    await tester.pump();

    expect(find.text('Files to Send'), findsOneWidget);

    final receiverElement = tester.element(
      find.byType(ReceiverScreen, skipOffstage: false),
    );
    final receiverProvider = Provider.of<ReceiverProvider>(
      receiverElement,
      listen: false,
    );
    receiverProvider.enqueueRequest(_sampleRequest(id: 'badge-1'));
    await tester.pump();

    expect(find.byType(Badge), findsOneWidget);
    expect(find.text('1'), findsWidgets);

    await tester.tap(find.text('Receive'));
    await tester.pump();
    await tester.pump();

    expect(find.text('Ready to Receive'), findsOneWidget);
    expect(find.byType(IncomingRequestDialog), findsOneWidget);
  });
}
