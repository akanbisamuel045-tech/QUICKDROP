import 'dart:async';
import 'dart:io' show SecurityContext;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:quickdrop/core/app_constants.dart';
import 'package:quickdrop/core/app_theme.dart';
import 'package:quickdrop/data/datasources/device_info_service.dart';
import 'package:quickdrop/data/datasources/download_directory_service.dart';
import 'package:quickdrop/data/datasources/file_picker_datasource.dart';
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
import 'package:quickdrop/presentation/widgets/macos_sidebar.dart';
import 'package:quickdrop/presentation/widgets/macos_toolbar.dart';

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

class _FakeDeviceInfoService implements DeviceInfoService {
  @override
  Future<String> getDefaultDeviceName() async => "Alex's MacBook Pro";
}

class _FakeDownloadDirectoryService implements DownloadDirectoryService {
  @override
  Future<String> getDefaultQuickDropDirectory() async =>
      '/Users/alex/Downloads/QuickDrop';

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
  Future<String?> validateCustomDirectory(String path) async => null;
}

void main() {
  group('AppTheme macOS HIG tokens', () {
    test('macOS light/dark themes use Apple blue, NoSplash, and TargetPlatform.macOS', () {
      final macLight = AppTheme.macOsLightTheme;
      final macDark = AppTheme.macOsDarkTheme;
      final materialLight = AppTheme.lightTheme;

      expect(macLight.platform, equals(TargetPlatform.macOS));
      expect(macLight.colorScheme.primary, equals(const Color(0xFF007AFF)));
      expect(macLight.splashFactory, equals(NoSplash.splashFactory));
      expect(macLight.extension<MacOsPalette>(), isNotNull);

      expect(macDark.platform, equals(TargetPlatform.macOS));
      expect(macDark.colorScheme.primary, equals(const Color(0xFF0A84FF)));
      expect(macDark.splashFactory, equals(NoSplash.splashFactory));
      expect(macDark.brightness, equals(Brightness.dark));

      expect(materialLight.extension<MacOsPalette>(), isNull);
    });
  });

  group('macOS UI shell and adaptive controls', () {
    testWidgets(
      'renders MacOsSidebar, MacOsToolbar, Switch.adaptive, and CupertinoSlidingSegmentedControl',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1024, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _FakeDiscoveryRepository();
        final storage = InMemorySettingsStorageService();
        addTearDown(repo.dispose);

        await tester.pumpWidget(
          QuickDropApp(
            discoveryRepository: repo,
            filePickerDatasource: _StubFilePickerDatasource(),
            transferServer: _StubTransferServer(),
            transferClient: _StubTransferClient(),
            deviceInfoService: _FakeDeviceInfoService(),
            downloadDirectoryService: _FakeDownloadDirectoryService(),
            settingsStorageService: storage,
            forceMacOsUiForTests: true,
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.byType(MacOsSidebar), findsOneWidget);
        expect(find.byType(MacOsToolbar), findsWidgets);
        expect(find.byType(NavigationRail), findsNothing);
        expect(find.byType(NavigationBar), findsNothing);
        expect(find.text("Alex's MacBook Pro"), findsOneWidget);

        // Enqueue a pending request to confirm sidebar badge updates.
        final receiverElement = tester.element(
          find.byType(ReceiverScreen, skipOffstage: false),
        );
        final receiver = Provider.of<ReceiverProvider>(
          receiverElement,
          listen: false,
        );
        receiver.enqueueRequest(
          IncomingTransferRequest(
            id: 'mac-req-1',
            sender: DiscoveredDevice(
              id: 'win-1',
              name: 'Studio PC',
              ipAddress: '192.168.1.20',
              port: AppConstants.defaultPort,
              deviceType: DeviceType.windows,
              supportedProtocols: const ['https', 'http'],
              lastSeen: DateTime.utc(2026, 12, 28),
            ),
            items: const [
              TransferItem(
                id: 'f-1',
                name: 'notes.pdf',
                path: '',
                sizeBytes: 2048,
                isDirectory: false,
              ),
            ],
            status: TransferStatus.awaitingApproval,
            receivedAt: DateTime.utc(2026, 12, 28),
          ),
        );
        await tester.pump();

        expect(
          find.descendant(
            of: find.byType(MacOsSidebar),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );

        // Switch to Receive tab via MacOsSidebar.
        await tester.tap(
          find.descendant(
            of: find.byType(MacOsSidebar),
            matching: find.text('Receive'),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.text('Ready to Receive'), findsOneWidget);
        expect(find.byType(Switch), findsOneWidget);

        // Dismiss incoming dialog so we can interact with Settings.
        expect(find.byType(IncomingRequestDialog), findsOneWidget);
        await tester.tap(
          find.descendant(
            of: find.byType(IncomingRequestDialog),
            matching: find.text('Decline'),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(IncomingRequestDialog), findsNothing);

        // Switch to Settings tab via MacOsSidebar.
        await tester.tap(
          find.descendant(
            of: find.byType(MacOsSidebar),
            matching: find.text('Settings'),
          ),
        );
        await tester.pump();
        await tester.pump();

        final slidingControl = find.byType(
          CupertinoSlidingSegmentedControl<AppThemePreference>,
        );
        await tester.scrollUntilVisible(
          slidingControl,
          250,
          scrollable: find.descendant(
            of: find.byType(SettingsScreen),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.pump();
        expect(slidingControl, findsOneWidget);

        await tester.tap(
          find.descendant(of: slidingControl, matching: find.text('Dark')),
        );
        await tester.pump();
        await tester.pump();

        final settings = Provider.of<SettingsProvider>(
          receiverElement,
          listen: false,
        );
        expect(settings.themePreference, equals(AppThemePreference.dark));
      },
    );

    testWidgets(
      'keeps Material 3 NavigationRail/NavigationBar when forceMacOsUiForTests is false',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1024, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _FakeDiscoveryRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(
          QuickDropApp(
            discoveryRepository: repo,
            filePickerDatasource: _StubFilePickerDatasource(),
            transferServer: _StubTransferServer(),
            transferClient: _StubTransferClient(),
            deviceInfoService: _FakeDeviceInfoService(),
            downloadDirectoryService: _FakeDownloadDirectoryService(),
            settingsStorageService: InMemorySettingsStorageService(),
            forceMacOsUiForTests: false,
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.byType(MacOsSidebar), findsNothing);
        expect(find.byType(NavigationRail), findsOneWidget);
      },
    );
  });
}

