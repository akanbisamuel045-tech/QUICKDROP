import 'dart:async';
import 'dart:io' show SecurityContext;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickdrop/core/app_constants.dart';
import 'package:quickdrop/data/datasources/file_picker_datasource.dart';
import 'package:quickdrop/data/datasources/platform_permission_service.dart';
import 'package:quickdrop/data/datasources/transfer_wakelock_service.dart';
import 'package:quickdrop/domain/entities/discovered_device.dart';
import 'package:quickdrop/domain/entities/incoming_transfer_request.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';
import 'package:quickdrop/domain/repositories/discovery_repository.dart';
import 'package:quickdrop/domain/repositories/transfer_repository.dart';
import 'package:quickdrop/main.dart';
import 'package:quickdrop/presentation/providers/app_lifecycle_coordinator.dart';
import 'package:quickdrop/presentation/providers/discovery_provider.dart';
import 'package:quickdrop/presentation/providers/receiver_provider.dart';
import 'package:quickdrop/presentation/providers/sender_provider.dart';

class _FakeDiscoveryRepository implements DiscoveryRepository {
  final StreamController<List<DiscoveredDevice>> _controller =
      StreamController<List<DiscoveredDevice>>.broadcast();

  int startAdvertisingCalls = 0;
  int stopAdvertisingCalls = 0;
  int startDiscoveryCalls = 0;
  int stopDiscoveryCalls = 0;

  @override
  Stream<List<DiscoveredDevice>> get discoveredDevices => _controller.stream;

  @override
  Future<void> startAdvertising({required DiscoveredDevice localDevice}) async {
    startAdvertisingCalls++;
  }

  @override
  Future<void> stopAdvertising() async {
    stopAdvertisingCalls++;
  }

  @override
  Future<void> startDiscovery({required String localDeviceId}) async {
    startDiscoveryCalls++;
  }

  @override
  Future<void> stopDiscovery() async {
    stopDiscoveryCalls++;
  }

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

class _FakeFilePickerDatasource implements FilePickerDatasource {
  List<TransferItem> nextFiles = const <TransferItem>[];

  @override
  Future<List<TransferItem>> pickFiles() async => nextFiles;

  @override
  Future<TransferItem?> pickDirectory() async => null;

  @override
  Future<List<TransferItem>> itemsFromPaths(List<String> paths) async =>
      const <TransferItem>[];
}

class _FakeTransferServer implements TransferServerRepository {
  bool running = false;
  int startCalls = 0;

  @override
  int? get boundPort => running ? AppConstants.defaultPort : null;

  @override
  bool get isRunning => running;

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
  }) async {
    startCalls++;
    running = true;
    return port;
  }

  @override
  Future<void> stop() async {
    running = false;
  }
}

class _FakeTransferClient implements TransferClientRepository {
  Completer<void>? gate;

  @override
  Future<void> sendFiles({
    required DiscoveredDevice target,
    required DiscoveredDevice sender,
    required List<TransferItem> items,
    String? pin,
    void Function(TransferProgress progress)? onProgress,
    void Function(TransferStatus status)? onStatusChanged,
  }) async {
    onStatusChanged?.call(TransferStatus.transferring);
    if (gate != null) {
      await gate!.future;
    }
    onStatusChanged?.call(TransferStatus.completed);
  }
}

class _FakePermissionService implements PlatformPermissionService {
  PermissionCheckResult nextResult = const PermissionCheckResult(
    status: PermissionAccessStatus.granted,
  );
  int ensureCalls = 0;
  int openSettingsCalls = 0;

  @override
  Future<PermissionCheckResult> ensureNetworkPermissions() async {
    ensureCalls++;
    return nextResult;
  }

  @override
  Future<bool> openSystemSettings() async {
    openSettingsCalls++;
    return true;
  }
}

class _FakeWakelockService implements TransferWakelockService {
  int acquireCalls = 0;
  int releaseCalls = 0;

  @override
  Future<void> acquire() async {
    acquireCalls++;
  }

  @override
  Future<void> release() async {
    releaseCalls++;
  }
}

DiscoveredDevice _device(String id, String name) {
  return DiscoveredDevice(
    id: id,
    name: name,
    ipAddress: '192.168.1.10',
    port: AppConstants.defaultPort,
    deviceType: DeviceType.android,
    supportedProtocols: const ['https', 'http'],
    lastSeen: DateTime.utc(2026, 12, 24),
  );
}

void main() {
  group('AppLifecycleCoordinator', () {
    late _FakeDiscoveryRepository discoveryRepo;
    late _FakeFilePickerDatasource filePicker;
    late _FakeTransferServer server;
    late _FakeTransferClient client;
    late _FakePermissionService permissionService;
    late _FakeWakelockService wakelockService;
    late DiscoveryProvider discoveryProvider;
    late SenderProvider senderProvider;
    late ReceiverProvider receiverProvider;
    late AppLifecycleCoordinator coordinator;

    setUp(() {
      discoveryRepo = _FakeDiscoveryRepository();
      filePicker = _FakeFilePickerDatasource();
      server = _FakeTransferServer();
      client = _FakeTransferClient();
      permissionService = _FakePermissionService();
      wakelockService = _FakeWakelockService();

      discoveryProvider = DiscoveryProvider(
        repository: discoveryRepo,
        localDeviceId: 'local-id',
      );
      senderProvider = SenderProvider(
        filePickerDatasource: filePicker,
        transferClient: client,
      );
      receiverProvider = ReceiverProvider(
        repository: discoveryRepo,
        localDevice: _device('local-id', 'Local Device'),
        transferServer: server,
        saveDirectoryResolver: () async => '.',
      );
      coordinator = AppLifecycleCoordinator(
        discoveryProvider: discoveryProvider,
        senderProvider: senderProvider,
        receiverProvider: receiverProvider,
        permissionService: permissionService,
        wakelockService: wakelockService,
      );
    });

    tearDown(() async {
      coordinator.dispose();
      receiverProvider.dispose();
      senderProvider.dispose();
      discoveryProvider.dispose();
      await discoveryRepo.dispose();
    });

    test('acquires wakelock during send transfer and releases on completion', () async {
      filePicker.nextFiles = const [
        TransferItem(
          id: 'item-1',
          name: 'video.mp4',
          path: '/tmp/video.mp4',
          sizeBytes: 1024,
          isDirectory: false,
        ),
      ];
      await senderProvider.addFiles();
      senderProvider.selectTarget(_device('peer-1', 'Target'));

      client.gate = Completer<void>();
      final sendFuture = senderProvider.sendSelectedItems(
        _device('local-id', 'Local Device'),
      );

      expect(coordinator.isWakelockHeld, isTrue);
      expect(wakelockService.acquireCalls, equals(1));

      client.gate!.complete();
      await sendFuture;

      expect(coordinator.isWakelockHeld, isFalse);
      expect(wakelockService.releaseCalls, equals(1));
    });

    test('acquires and releases wakelock for incoming transfers', () {
      receiverProvider.enqueueRequest(
        IncomingTransferRequest(
          id: 'req-1',
          sender: _device('peer-1', 'Sender'),
          items: const [
            TransferItem(
              id: 'item-1',
              name: 'doc.pdf',
              path: '',
              sizeBytes: 512,
              isDirectory: false,
            ),
          ],
          status: TransferStatus.awaitingApproval,
          receivedAt: DateTime.utc(2026, 12, 24),
        ),
      );

      expect(coordinator.isWakelockHeld, isFalse);

      receiverProvider.acceptRequest('req-1');
      expect(coordinator.isWakelockHeld, isTrue);
      expect(wakelockService.acquireCalls, equals(1));

      receiverProvider.updateStatus('req-1', TransferStatus.completed);
      expect(coordinator.isWakelockHeld, isFalse);
      expect(wakelockService.releaseCalls, equals(1));
    });

    test(
      'pauses idle discovery on background and refreshes receiving on resume',
      () async {
        await discoveryProvider.startScanning();
        await receiverProvider.startReceiving();

        expect(discoveryProvider.isScanning, isTrue);
        expect(receiverProvider.isReceiving, isTrue);
        expect(discoveryRepo.startAdvertisingCalls, equals(1));

        // Simulate server unexpectedly dropped while paused.
        coordinator.didChangeAppLifecycleState(AppLifecycleState.paused);
        await Future<void>.delayed(Duration.zero);

        expect(discoveryProvider.isScanning, isFalse);
        expect(discoveryRepo.stopDiscoveryCalls, equals(1));
        expect(receiverProvider.isReceiving, isTrue);

        // Simulate resume -> restarts discovery and refreshes advertising.
        coordinator.didChangeAppLifecycleState(AppLifecycleState.resumed);
        await Future<void>.delayed(Duration.zero);

        expect(discoveryProvider.isScanning, isTrue);
        expect(discoveryRepo.startDiscoveryCalls, equals(2));
        expect(discoveryRepo.startAdvertisingCalls, equals(2));
      },
    );
  });

  group('HomeShell permission banner', () {
    testWidgets(
      'shows Grant Permission when denied and dismisses after retry grants',
      (tester) async {
        final repo = _FakeDiscoveryRepository();
        final permissions = _FakePermissionService()
          ..nextResult = const PermissionCheckResult(
            status: PermissionAccessStatus.denied,
            message: 'Nearby Wi-Fi permission required.',
          );
        final wakelock = _FakeWakelockService();
        addTearDown(repo.dispose);

        await tester.pumpWidget(
          QuickDropApp(
            discoveryRepository: repo,
            filePickerDatasource: _FakeFilePickerDatasource(),
            transferServer: _FakeTransferServer(),
            transferClient: _FakeTransferClient(),
            permissionService: permissions,
            wakelockService: wakelock,
            localDevice: _device('local-id', 'Local Device'),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.text('Nearby Wi-Fi permission required.'), findsOneWidget);
        expect(find.text('Grant Permission'), findsOneWidget);

        permissions.nextResult = const PermissionCheckResult(
          status: PermissionAccessStatus.granted,
        );
        await tester.tap(find.text('Grant Permission'));
        await tester.pump();

        expect(find.text('Grant Permission'), findsNothing);
      },
    );

    testWidgets(
      'shows Open Settings when permanently denied and wires openSystemSettings',
      (tester) async {
        final repo = _FakeDiscoveryRepository();
        final permissions = _FakePermissionService()
          ..nextResult = const PermissionCheckResult(
            status: PermissionAccessStatus.permanentlyDenied,
            message: 'Enable Nearby Wi-Fi in Settings.',
          );
        final wakelock = _FakeWakelockService();
        addTearDown(repo.dispose);

        await tester.pumpWidget(
          QuickDropApp(
            discoveryRepository: repo,
            filePickerDatasource: _FakeFilePickerDatasource(),
            transferServer: _FakeTransferServer(),
            transferClient: _FakeTransferClient(),
            permissionService: permissions,
            wakelockService: wakelock,
            localDevice: _device('local-id', 'Local Device'),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.text('Enable Nearby Wi-Fi in Settings.'), findsOneWidget);
        expect(find.text('Open Settings'), findsOneWidget);

        await tester.tap(find.text('Open Settings'));
        await tester.pump();

        expect(permissions.openSettingsCalls, equals(1));
      },
    );
  });
}

