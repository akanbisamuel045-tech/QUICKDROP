import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:quickdrop/core/app_constants.dart';
import 'package:quickdrop/data/datasources/device_info_service.dart';
import 'package:quickdrop/data/datasources/download_directory_service.dart';
import 'package:quickdrop/data/datasources/file_picker_datasource.dart';
import 'package:quickdrop/data/datasources/http_transfer_client.dart';
import 'package:quickdrop/data/datasources/local_http_server.dart';
import 'package:quickdrop/data/datasources/settings_storage_service.dart';
import 'package:quickdrop/domain/entities/app_settings.dart';
import 'package:quickdrop/domain/entities/discovered_device.dart';
import 'package:quickdrop/domain/entities/incoming_transfer_request.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';
import 'package:quickdrop/domain/repositories/discovery_repository.dart';
import 'package:quickdrop/domain/repositories/transfer_repository.dart';
import 'package:quickdrop/main.dart';
import 'package:quickdrop/presentation/providers/receiver_provider.dart';
import 'package:quickdrop/presentation/providers/settings_provider.dart';
import 'package:quickdrop/presentation/screens/receiver_screen.dart';
import 'package:quickdrop/presentation/screens/settings_screen.dart';
import 'package:quickdrop/presentation/widgets/incoming_request_dialog.dart';

class _FakeDiscoveryRepository implements DiscoveryRepository {
  final StreamController<List<DiscoveredDevice>> _controller =
      StreamController<List<DiscoveredDevice>>.broadcast();
  final List<DiscoveredDevice> advertised = <DiscoveredDevice>[];

  @override
  Stream<List<DiscoveredDevice>> get discoveredDevices => _controller.stream;

  @override
  Future<void> startAdvertising({required DiscoveredDevice localDevice}) async {
    advertised.add(localDevice);
  }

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

class _FakeDeviceInfoService implements DeviceInfoService {
  final String name;
  _FakeDeviceInfoService(this.name);

  @override
  Future<String> getDefaultDeviceName() async => name;
}

class _FakeDownloadDirectoryService implements DownloadDirectoryService {
  final String defaultPath;
  String? validationError;

  _FakeDownloadDirectoryService({
    required this.defaultPath,
  });

  @override
  Future<String> getDefaultQuickDropDirectory() async => defaultPath;

  @override
  Future<SaveDirectoryTarget> prepareTransferDestination(
    String preferredDirectory,
  ) async {
    return SaveDirectoryTarget(
      displayPath: preferredDirectory,
      serverWritePath: preferredDirectory,
      useAndroidMediaStore: false,
    );
  }

  @override
  Future<String> finalizeSavedItem({
    required String savedPath,
    required bool isDirectory,
    required SaveDirectoryTarget target,
  }) async => savedPath;

  @override
  Future<String?> validateCustomDirectory(String path) async => validationError;
}

class _FakeFilePickerDatasource implements FilePickerDatasource {
  TransferItem? nextDirectory;

  @override
  Future<List<TransferItem>> pickFiles() async => const <TransferItem>[];

  @override
  Future<TransferItem?> pickDirectory() async => nextDirectory;

  @override
  Future<List<TransferItem>> itemsFromPaths(List<String> paths) async =>
      const <TransferItem>[];
}

class _CapturingTransferServer implements TransferServerRepository {
  IncomingTransferHandler? lastHandler;
  bool running = false;
  int? bound;

  @override
  int? get boundPort => bound;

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
    lastHandler = onIncomingRequest;
    running = true;
    bound = port;
    return port;
  }

  @override
  Future<void> stop() async {
    running = false;
  }
}

class _NoopTransferClient implements TransferClientRepository {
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

void main() {
  group('AppSettings', () {
    test('supports equality, copyWith, and clearing nullable fields', () {
      const base = AppSettings(
        customDeviceName: 'Studio Phone',
        customSavePath: '/custom/path',
        themePreference: AppThemePreference.dark,
        autoAcceptTransfers: true,
        keepScreenAwake: false,
        autoStartReceiving: true,
        serverPort: 54000,
        persistedDeviceId: 'dev-123',
      );

      expect(base, equals(base.copyWith()));
      expect(base.hashCode, equals(base.copyWith().hashCode));

      final cleared = base.copyWith(
        clearCustomDeviceName: true,
        clearCustomSavePath: true,
      );
      expect(cleared.customDeviceName, isNull);
      expect(cleared.customSavePath, isNull);
      expect(cleared.themePreference, equals(AppThemePreference.dark));
      expect(cleared.persistedDeviceId, equals('dev-123'));
    });
  });

  group('JsonFileSettingsStorageService', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('quickdrop_settings_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('round-trips settings and recovers safely from corrupt JSON', () async {
      final storage = JsonFileSettingsStorageService(
        directoryResolver: () async => tempDir,
      );

      expect(await storage.load(), equals(const AppSettings()));

      const expected = AppSettings(
        customDeviceName: 'Work Laptop',
        customSavePath: '/tmp/drop',
        themePreference: AppThemePreference.light,
        autoAcceptTransfers: true,
        keepScreenAwake: false,
        autoStartReceiving: true,
        serverPort: 55000,
        persistedDeviceId: 'id-abc',
      );
      await storage.save(expected);
      expect(await storage.load(), equals(expected));

      final file = File(p.join(tempDir.path, JsonFileSettingsStorageService.fileName));
      await file.writeAsString('{broken json');
      expect(await storage.load(), equals(const AppSettings()));
    });
  });

  group('PlatformDownloadDirectoryService', () {
    test('extractAndroidMediaStoreRelativePath parses valid shared paths only', () {
      expect(
        PlatformDownloadDirectoryService.extractAndroidMediaStoreRelativePath(
          '/storage/emulated/0/Download/QuickDrop',
        ),
        equals('Download/QuickDrop'),
      );
      expect(
        PlatformDownloadDirectoryService.extractAndroidMediaStoreRelativePath(
          '/storage/emulated/0/Download/Custom/',
        ),
        equals('Download/Custom'),
      );
      expect(
        PlatformDownloadDirectoryService.extractAndroidMediaStoreRelativePath(
          '/sdcard/Download',
        ),
        equals('Download'),
      );
      expect(
        PlatformDownloadDirectoryService.extractAndroidMediaStoreRelativePath(
          '/storage/emulated/0/Documents/Sub/Nested',
        ),
        equals('Documents/Sub/Nested'),
      );
      expect(
        PlatformDownloadDirectoryService.extractAndroidMediaStoreRelativePath(
          '/storage/emulated/0/Android/obb/com.example',
        ),
        isNull,
      );
    });

    test('LocalHttpServer invokes onItemSaved for uploaded file and directory', () async {
      final tempRoot = await Directory.systemTemp.createTemp('qd_saved_hook_');
      final srcDir = await Directory(p.join(tempRoot.path, 'src')).create();
      final saveDir = await Directory(p.join(tempRoot.path, 'save')).create();
      final subFolder = await Directory(p.join(srcDir.path, 'MyDir')).create();
      final srcFile = File(p.join(srcDir.path, 'hello.txt'));
      await srcFile.writeAsString('hello world');
      await File(p.join(subFolder.path, 'nested.txt')).writeAsString('nested');

      final callbacks = <(String, bool)>[];
      final server = LocalHttpServer();
      final client = HttpTransferClient();

      try {
        final port = await server.start(
          port: 0,
          saveDirectory: saveDir.path,
          onIncomingRequest: (_) async => true,
          onItemSaved: (savedPath, {required bool isDirectory}) async {
            callbacks.add((savedPath, isDirectory));
            return savedPath;
          },
        );

        final target = DiscoveredDevice(
          id: 'recv-hook',
          name: 'Hook Receiver',
          ipAddress: '127.0.0.1',
          port: port,
          deviceType: DeviceType.windows,
          supportedProtocols: const ['http'],
          lastSeen: DateTime.utc(2026, 12, 28),
        );
        final sender = target.copyWith(id: 'sender-hook', name: 'Hook Sender');

        final previousOverrides = HttpOverrides.current;
        HttpOverrides.global = null;
        try {
          await client.sendFiles(
            target: target,
            sender: sender,
            items: [
              TransferItem(
                id: 'f-1',
                name: 'hello.txt',
                path: srcFile.path,
                sizeBytes: 11,
                isDirectory: false,
              ),
              TransferItem(
                id: 'd-1',
                name: 'MyDir',
                path: subFolder.path,
                sizeBytes: 0,
                isDirectory: true,
              ),
            ],
          );
        } finally {
          HttpOverrides.global = previousOverrides;
        }

        expect(callbacks, hasLength(2));
        expect(callbacks[0].$2, isFalse);
        expect(p.basename(callbacks[0].$1), equals('hello.txt'));
        expect(callbacks[1].$2, isTrue);
        expect(p.basename(callbacks[1].$1), equals('MyDir'));
      } finally {
        await server.stop();
        await tempRoot.delete(recursive: true);
      }
    });
  });

  group('SettingsProvider', () {
    late InMemorySettingsStorageService storage;
    late _FakeDeviceInfoService deviceInfo;
    late _FakeDownloadDirectoryService dirService;
    late _FakeFilePickerDatasource picker;
    late SettingsProvider settings;

    setUp(() async {
      storage = InMemorySettingsStorageService();
      deviceInfo = _FakeDeviceInfoService('Galaxy S25');
      dirService = _FakeDownloadDirectoryService(
        defaultPath: '/storage/emulated/0/Download/QuickDrop',
      );
      picker = _FakeFilePickerDatasource();
      settings = SettingsProvider(
        storageService: storage,
        deviceInfoService: deviceInfo,
        downloadDirectoryService: dirService,
        filePickerDatasource: picker,
      );
      await settings.initialize();
    });

    tearDown(() => settings.dispose());

    test('loads OS device name and Downloads/QuickDrop defaults', () {
      expect(settings.defaultDeviceName, equals('Galaxy S25'));
      expect(settings.effectiveDeviceName, equals('Galaxy S25'));
      expect(settings.hasCustomDeviceName, isFalse);
      expect(settings.effectiveSavePath, endsWith('QuickDrop'));
      expect(settings.hasCustomSavePath, isFalse);
    });

    test('updates and resets custom device name, folder, preferences, and port', () async {
      await settings.setDeviceName('Pixel Office');
      expect(settings.effectiveDeviceName, equals('Pixel Office'));
      expect(settings.hasCustomDeviceName, isTrue);
      await settings.resetDeviceName();
      expect(settings.effectiveDeviceName, equals('Galaxy S25'));

      // Invalid folder keeps previous value and sets errorMessage.
      dirService.validationError = 'Cannot write to folder';
      picker.nextDirectory = const TransferItem(
        id: 'dir-bad',
        name: 'Locked',
        path: '/locked',
        sizeBytes: 0,
        isDirectory: true,
      );
      expect(await settings.pickSaveDirectory(), isFalse);
      expect(settings.errorMessage, equals('Cannot write to folder'));
      expect(settings.hasCustomSavePath, isFalse);

      // Valid folder updates and resets.
      dirService.validationError = null;
      picker.nextDirectory = const TransferItem(
        id: 'dir-ok',
        name: 'Shared',
        path: '/storage/emulated/0/Download/Shared',
        sizeBytes: 0,
        isDirectory: true,
      );
      expect(await settings.pickSaveDirectory(), isTrue);
      expect(
        settings.effectiveSavePath,
        equals('/storage/emulated/0/Download/Shared'),
      );
      await settings.resetSavePath();
      expect(
        settings.effectiveSavePath,
        equals('/storage/emulated/0/Download/QuickDrop'),
      );

      // Port bounds validation.
      expect(await settings.setServerPort(80), isFalse);
      expect(settings.serverPort, equals(AppConstants.defaultPort));
      expect(await settings.setServerPort(54321), isTrue);
      expect(settings.serverPort, equals(54321));

      await settings.setThemePreference(AppThemePreference.dark);
      await settings.setAutoAcceptTransfers(true);
      await settings.setAutoStartReceiving(true);
      await settings.setKeepScreenAwake(false);

      final persisted = await storage.load();
      expect(persisted.themePreference, equals(AppThemePreference.dark));
      expect(persisted.autoAcceptTransfers, isTrue);
      expect(persisted.autoStartReceiving, isTrue);
      expect(persisted.keepScreenAwake, isFalse);
      expect(persisted.serverPort, equals(54321));

      await settings.resetAllSettings();
      expect(settings.serverPort, equals(AppConstants.defaultPort));
      expect(settings.autoAcceptTransfers, isFalse);
      expect(settings.keepScreenAwake, isTrue);
      expect(settings.themePreference, equals(AppThemePreference.system));
    });
  });

  group('SettingsScreen & auto-accept widget tests', () {
    testWidgets('HomeShell exposes Settings tab via tap and Ctrl+3', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1024, 768));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = _FakeDiscoveryRepository();
      final storage = InMemorySettingsStorageService();
      final deviceInfo = _FakeDeviceInfoService('Galaxy S25');
      final dirService = _FakeDownloadDirectoryService(
        defaultPath: '/storage/emulated/0/Download/QuickDrop',
      );
      addTearDown(repo.dispose);

      await tester.pumpWidget(
        QuickDropApp(
          discoveryRepository: repo,
          filePickerDatasource: _FakeFilePickerDatasource(),
          transferServer: _CapturingTransferServer(),
          transferClient: _NoopTransferClient(),
          deviceInfoService: deviceInfo,
          downloadDirectoryService: dirService,
          settingsStorageService: storage,
        ),
      );
      await tester.pump();
      await tester.pump();

      // Switch to Settings via Ctrl+3
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();

      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.textContaining('Galaxy S25'), findsWidgets);
      expect(
        find.text('/storage/emulated/0/Download/QuickDrop'),
        findsOneWidget,
      );

      // Edit device name.
      await tester.tap(find.text('Device Name'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(find.byType(TextField), 'My Custom Phone');
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.textContaining('My Custom Phone'), findsOneWidget);
    });

    testWidgets(
      'ReceiverScreen hides PIN controls, shows save path, and auto-accepts when enabled',
      (tester) async {
        final repo = _FakeDiscoveryRepository();
        final server = _CapturingTransferServer();
        final storage = InMemorySettingsStorageService(
          const AppSettings(autoAcceptTransfers: true),
        );
        final settings = SettingsProvider(
          storageService: storage,
          deviceInfoService: _FakeDeviceInfoService('Galaxy S25'),
          downloadDirectoryService: _FakeDownloadDirectoryService(
            defaultPath: '/storage/emulated/0/Download/QuickDrop',
          ),
          filePickerDatasource: _FakeFilePickerDatasource(),
        );
        await settings.initialize();

        final receiver = ReceiverProvider(
          repository: repo,
          localDevice: DiscoveredDevice(
            id: 'recv-auto',
            name: 'Initial Name',
            ipAddress: '192.168.1.20',
            port: AppConstants.defaultPort,
            deviceType: DeviceType.android,
            supportedProtocols: const ['https', 'http'],
            lastSeen: DateTime.utc(2026, 12, 28),
          ),
          transferServer: server,
          downloadDirectoryService: _FakeDownloadDirectoryService(
            defaultPath: '/storage/emulated/0/Download/QuickDrop',
          ),
        )..bindSettings(settings);

        addTearDown(() async {
          receiver.dispose();
          settings.dispose();
          await repo.dispose();
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<SettingsProvider>.value(value: settings),
              ChangeNotifierProvider<ReceiverProvider>.value(value: receiver),
            ],
            child: const MaterialApp(home: ReceiverScreen()),
          ),
        );
        await tester.pump();

        expect(find.text('Galaxy S25'), findsOneWidget);
        expect(find.text('Require 4-digit PIN'), findsNothing);
        expect(find.text('Regenerate PIN'), findsNothing);
        expect(
          find.textContaining('/storage/emulated/0/Download/QuickDrop'),
          findsOneWidget,
        );

        await receiver.startReceiving();
        await tester.pump();

        final accepted = await server.lastHandler!(
          IncomingTransferRequest(
            id: 'auto-1',
            sender: DiscoveredDevice(
              id: 'peer-1',
              name: 'Friend PC',
              ipAddress: '192.168.1.50',
              port: AppConstants.defaultPort,
              deviceType: DeviceType.windows,
              supportedProtocols: const ['https', 'http'],
              lastSeen: DateTime.utc(2026, 12, 28),
            ),
            items: const [
              TransferItem(
                id: 'i-1',
                name: 'pic.jpg',
                path: '',
                sizeBytes: 1024,
                isDirectory: false,
              ),
            ],
            status: TransferStatus.awaitingApproval,
            receivedAt: DateTime.utc(2026, 12, 28),
          ),
        );
        await tester.pump();

        expect(accepted, isTrue);
        expect(find.byType(IncomingRequestDialog), findsNothing);
        expect(find.text('Transferring'), findsOneWidget);
      },
    );
  });
}

