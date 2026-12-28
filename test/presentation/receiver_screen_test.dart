import 'dart:async';
import 'dart:io' show SecurityContext;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:quickdrop/core/app_constants.dart';
import 'package:quickdrop/data/datasources/file_picker_datasource.dart';
import 'package:quickdrop/domain/entities/discovered_device.dart';
import 'package:quickdrop/domain/entities/incoming_transfer_request.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';
import 'package:quickdrop/domain/repositories/discovery_repository.dart';
import 'package:quickdrop/domain/repositories/transfer_repository.dart';
import 'package:quickdrop/main.dart';
import 'package:quickdrop/presentation/providers/receiver_provider.dart';
import 'package:quickdrop/presentation/screens/receiver_screen.dart';
import 'package:quickdrop/presentation/widgets/incoming_request_dialog.dart';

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
