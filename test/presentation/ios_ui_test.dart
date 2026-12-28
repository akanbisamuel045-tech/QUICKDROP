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
import 'package:quickdrop/presentation/providers/sender_provider.dart';
import 'package:quickdrop/presentation/providers/settings_provider.dart';
import 'package:quickdrop/presentation/screens/receiver_screen.dart';
import 'package:quickdrop/presentation/screens/settings_screen.dart';
import 'package:quickdrop/presentation/widgets/incoming_request_dialog.dart';
import 'package:quickdrop/presentation/widgets/ios_navigation_bar.dart';
import 'package:quickdrop/presentation/widgets/macos_sidebar.dart';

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
  Future<String> getDefaultDeviceName() async => "Sam's iPhone";
}

class _FakeDownloadDirectoryService implements DownloadDirectoryService {
  @override
  Future<String> getDefaultQuickDropDirectory() async =>
      '/var/mobile/Containers/Data/Documents/QuickDrop';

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
  group('AppTheme iOS Cupertino HIG tokens', () {
    test('iOS light/dark themes use Apple blue, grouped backgrounds, NoSplash, and TargetPlatform.iOS', () {
      final iosLight = AppTheme.iosLightTheme;
      final iosDark = AppTheme.iosDarkTheme;
      final materialLight = AppTheme.lightTheme;

      expect(iosLight.platform, equals(TargetPlatform.iOS));
      expect(iosLight.colorScheme.primary, equals(const Color(0xFF007AFF)));
      expect(iosLight.scaffoldBackgroundColor, equals(const Color(0xFFF2F2F7)));
      expect(iosLight.splashFactory, equals(NoSplash.splashFactory));
      expect(iosLight.extension<IosPalette>(), isNotNull);

      expect(iosDark.platform, equals(TargetPlatform.iOS));
      expect(iosDark.colorScheme.primary, equals(const Color(0xFF0A84FF)));
      expect(iosDark.scaffoldBackgroundColor, equals(const Color(0xFF000000)));
      expect(iosDark.splashFactory, equals(NoSplash.splashFactory));
      expect(iosDark.brightness, equals(Brightness.dark));
      expect(iosDark.extension<IosPalette>(), isNotNull);

      expect(materialLight.extension<IosPalette>(), isNull);
    });
  });

  group('iOS UI shell and adaptive Cupertino controls', () {
    testWidgets(
      'renders CupertinoTabBar, IosNavigationBar, CupertinoAlertDialog, and CupertinoSlidingSegmentedControl on iPhone size',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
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
            forceIosUiForTests: true,
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.byType(CupertinoTabBar), findsOneWidget);
        expect(find.byType(IosNavigationBar), findsWidgets);
        expect(find.byType(NavigationBar), findsNothing);
        expect(find.byType(NavigationRail), findsNothing);
        expect(find.byType(MacOsSidebar), findsNothing);
        expect(tester.takeException(), isNull);

        // Open DirectConnectDialog on iOS and confirm CupertinoAlertDialog + IP connect.
        await tester.tap(find.text('Connect by IP'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.byType(CupertinoAlertDialog), findsOneWidget);
        expect(find.byType(CupertinoTextField), findsNWidgets(2));
        await tester.enterText(
          find.byType(CupertinoTextField).first,
          '192.168.1.77',
        );
        await tester.tap(find.text('Connect'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        final receiverElement = tester.element(
          find.byType(ReceiverScreen, skipOffstage: false),
        );
        final sender = Provider.of<SenderProvider>(
          receiverElement,
          listen: false,
        );
        expect(sender.selectedTarget?.ipAddress, equals('192.168.1.77'));

        // Enqueue a pending request and verify the red badge appears on Receive tab.
        final receiver = Provider.of<ReceiverProvider>(
          receiverElement,
          listen: false,
        );
        receiver.enqueueRequest(
          IncomingTransferRequest(
            id: 'ios-req-1',
            sender: DiscoveredDevice(
              id: 'mac-1',
              name: "Alex's MacBook Pro",
              ipAddress: '192.168.1.25',
              port: AppConstants.defaultPort,
              deviceType: DeviceType.macos,
              supportedProtocols: const ['https', 'http'],
              lastSeen: DateTime.utc(2026, 12, 28),
            ),
            items: const [
              TransferItem(
                id: 'f-1',
                name: 'photo.heic',
                path: '',
                sizeBytes: 4096,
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
            of: find.byType(CupertinoTabBar),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );

        // Switch to Receive tab.
        await tester.tap(
          find.descendant(
            of: find.byType(CupertinoTabBar),
            matching: find.text('Receive'),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.byType(IncomingRequestDialog), findsOneWidget);
        expect(find.byType(CupertinoAlertDialog), findsOneWidget);

        await tester.tap(
          find.descendant(
            of: find.byType(IncomingRequestDialog),
            matching: find.text('Decline'),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byType(IncomingRequestDialog), findsNothing);
        expect(find.text('Ready to Receive'), findsOneWidget);
        expect(find.byType(Switch), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Switch to Settings tab.
        await tester.tap(
          find.descendant(
            of: find.byType(CupertinoTabBar),
            matching: find.text('Settings'),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.text('DEVICE'), findsOneWidget);
        expect(find.text('STORAGE'), findsOneWidget);
        expect(find.text('Default: On My iPhone › QuickDrop'), findsOneWidget);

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
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'keeps Material 3 NavigationBar on narrow viewport when forceIosUiForTests is false',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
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
            forceIosUiForTests: false,
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.byType(CupertinoTabBar), findsNothing);
        expect(find.byType(NavigationBar), findsOneWidget);
      },
    );
  });
}

