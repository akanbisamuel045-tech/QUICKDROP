import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:quickdrop/core/app_constants.dart';
import 'package:quickdrop/core/app_theme.dart';
import 'package:quickdrop/data/datasources/ble_discovery_datasource.dart';
import 'package:quickdrop/data/datasources/desktop_window_service.dart';
import 'package:quickdrop/data/datasources/device_info_service.dart';
import 'package:quickdrop/data/datasources/download_directory_service.dart';
import 'package:quickdrop/data/datasources/file_opener_service.dart';
import 'package:quickdrop/data/datasources/file_picker_datasource.dart';
import 'package:quickdrop/data/datasources/http_transfer_client.dart';
import 'package:quickdrop/data/datasources/local_http_server.dart';
import 'package:quickdrop/data/datasources/local_network_info_service.dart';
import 'package:quickdrop/data/datasources/mdns_discovery_datasource.dart';
import 'package:quickdrop/data/datasources/platform_permission_service.dart';
import 'package:quickdrop/data/datasources/settings_storage_service.dart';
import 'package:quickdrop/data/datasources/tls_certificate_manager.dart';
import 'package:quickdrop/data/datasources/transfer_wakelock_service.dart';
import 'package:quickdrop/data/datasources/udp_lan_discovery_datasource.dart';
import 'package:quickdrop/data/repositories/discovery_repository_impl.dart';
import 'package:quickdrop/domain/entities/discovered_device.dart';
import 'package:quickdrop/domain/repositories/discovery_repository.dart';
import 'package:quickdrop/domain/repositories/transfer_repository.dart';
import 'package:quickdrop/presentation/providers/app_lifecycle_coordinator.dart';
import 'package:quickdrop/presentation/providers/discovery_provider.dart';
import 'package:quickdrop/presentation/providers/receiver_provider.dart';
import 'package:quickdrop/presentation/providers/sender_provider.dart';
import 'package:quickdrop/presentation/providers/settings_provider.dart';
import 'package:quickdrop/presentation/screens/home_shell.dart';
import 'package:uuid/uuid.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await const WindowManagerDesktopService().configureWindow();
  runApp(const QuickDropApp());
}

/// Root widget wiring QuickDrop dependencies via [MultiProvider].
class QuickDropApp extends StatelessWidget {
  final DiscoveryRepository? discoveryRepository;
  final FilePickerDatasource? filePickerDatasource;
  final TransferServerRepository? transferServer;
  final TransferClientRepository? transferClient;
  final TlsCertificateManager? certificateManager;
  final PlatformPermissionService? permissionService;
  final TransferWakelockService? wakelockService;
  final LocalNetworkInfoService? localNetworkInfoService;
  final BleDiscoveryDatasource? bleDiscoveryDatasource;
  final DeviceInfoService? deviceInfoService;
  final DownloadDirectoryService? downloadDirectoryService;
  final FileOpenerService? fileOpenerService;
  final SettingsStorageService? settingsStorageService;
  final String? localDeviceId;
  final DiscoveredDevice? localDevice;
  final bool? forceMacOsUiForTests;
  final bool? forceIosUiForTests;

  const QuickDropApp({
    super.key,
    this.discoveryRepository,
    this.filePickerDatasource,
    this.transferServer,
    this.transferClient,
    this.certificateManager,
    this.permissionService,
    this.wakelockService,
    this.localNetworkInfoService,
    this.bleDiscoveryDatasource,
    this.deviceInfoService,
    this.downloadDirectoryService,
    this.fileOpenerService,
    this.settingsStorageService,
    this.localDeviceId,
    this.localDevice,
    this.forceMacOsUiForTests,
    this.forceIosUiForTests,
  });

  static DeviceType _currentDeviceType() {
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => DeviceType.android,
      TargetPlatform.iOS => DeviceType.ios,
      TargetPlatform.macOS => DeviceType.macos,
      TargetPlatform.windows => DeviceType.windows,
      TargetPlatform.linux || TargetPlatform.fuchsia => DeviceType.unknown,
    };
  }

  static String _defaultDeviceName(DeviceType type) {
    return switch (type) {
      DeviceType.android => 'QuickDrop Android',
      DeviceType.ios => 'QuickDrop iOS',
      DeviceType.macos => 'QuickDrop macOS',
      DeviceType.windows => 'QuickDrop Windows',
      DeviceType.unknown => 'QuickDrop Device',
    };
  }

  @override
  Widget build(BuildContext context) {
    final deviceType = _currentDeviceType();
    final resolvedLocalDevice =
        localDevice ??
        DiscoveredDevice(
          id: localDeviceId ?? const Uuid().v4(),
          name: _defaultDeviceName(deviceType),
          ipAddress: '0.0.0.0',
          port: AppConstants.defaultPort,
          deviceType: deviceType,
          supportedProtocols: const ['https', 'http'],
          lastSeen: DateTime.now(),
        );

    return MultiProvider(
      providers: [
        Provider<DiscoveryRepository>(
          create: (_) {
            if (discoveryRepository != null) return discoveryRepository!;
            final isWindows =
                !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
            return DiscoveryRepositoryImpl(
              datasource:
                  isWindows
                      ? UdpLanDiscoveryDatasource()
                      : CompositeMdnsDiscoveryDatasource([
                        BonsoirMdnsDiscoveryDatasource(),
                        UdpLanDiscoveryDatasource(),
                      ]),
            );
          },
          dispose: (_, repository) {
            if (discoveryRepository == null) {
              repository.dispose();
            }
          },
        ),
        Provider<BleDiscoveryDatasource>(
          create:
              (_) => bleDiscoveryDatasource ?? PlatformBleDiscoveryDatasource(),
          dispose: (_, ble) {
            if (bleDiscoveryDatasource == null) {
              ble.dispose();
            }
          },
        ),
        Provider<LocalNetworkInfoService>(
          create:
              (_) =>
                  localNetworkInfoService ??
                  const DartIoLocalNetworkInfoService(),
        ),
        Provider<FilePickerDatasource>(
          create: (_) => filePickerDatasource ?? PluginFilePickerDatasource(),
        ),
        Provider<TlsCertificateManager>(
          create: (_) => certificateManager ?? TlsCertificateManager(),
        ),
        Provider<PlatformPermissionService>(
          create:
              (_) =>
                  permissionService ?? const DefaultPlatformPermissionService(),
        ),
        Provider<TransferWakelockService>(
          create: (_) => wakelockService ?? WakelockPlusService(),
        ),
        Provider<DeviceInfoService>(
          create: (_) => deviceInfoService ?? const PlatformDeviceInfoService(),
        ),
        Provider<DownloadDirectoryService>(
          create:
              (_) =>
                  downloadDirectoryService ??
                  const PlatformDownloadDirectoryService(),
        ),
        Provider<FileOpenerService>(
          create: (_) => fileOpenerService ?? const PlatformFileOpenerService(),
        ),
        Provider<SettingsStorageService>(
          create:
              (_) =>
                  settingsStorageService ??
                  const JsonFileSettingsStorageService(),
        ),
        Provider<TransferServerRepository>(
          create: (_) => transferServer ?? LocalHttpServer(),
          dispose: (_, server) {
            if (transferServer == null) {
              server.stop();
            }
          },
        ),
        Provider<TransferClientRepository>(
          create: (_) => transferClient ?? HttpTransferClient(),
        ),
        ChangeNotifierProvider<SettingsProvider>(
          create:
              (context) => SettingsProvider(
                storageService: context.read<SettingsStorageService>(),
                deviceInfoService: context.read<DeviceInfoService>(),
                downloadDirectoryService:
                    context.read<DownloadDirectoryService>(),
                filePickerDatasource: context.read<FilePickerDatasource>(),
                initialDeviceId: resolvedLocalDevice.id,
                initialDeviceName: resolvedLocalDevice.name,
              ),
        ),
        ChangeNotifierProvider<DiscoveryProvider>(
          create:
              (context) => DiscoveryProvider(
                repository: context.read<DiscoveryRepository>(),
                bleDatasource: context.read<BleDiscoveryDatasource>(),
                localDeviceId: resolvedLocalDevice.id,
              ),
        ),
        ChangeNotifierProxyProvider<DiscoveryProvider, SenderProvider>(
          create:
              (context) => SenderProvider(
                filePickerDatasource: context.read<FilePickerDatasource>(),
                transferClient: context.read<TransferClientRepository>(),
              ),
          update: (_, discovery, sender) {
            final provider =
                sender ??
                SenderProvider(
                  filePickerDatasource: context.read<FilePickerDatasource>(),
                  transferClient: context.read<TransferClientRepository>(),
                );
            provider.bindDiscovery(discovery);
            return provider;
          },
        ),
        ChangeNotifierProxyProvider<SettingsProvider, ReceiverProvider>(
          create:
              (context) => ReceiverProvider(
                repository: context.read<DiscoveryRepository>(),
                localDevice: resolvedLocalDevice,
                transferServer: context.read<TransferServerRepository>(),
                certificateManager: context.read<TlsCertificateManager>(),
                networkInfoService: context.read<LocalNetworkInfoService>(),
                bleDatasource: context.read<BleDiscoveryDatasource>(),
                downloadDirectoryService:
                    context.read<DownloadDirectoryService>(),
              )..bindSettings(context.read<SettingsProvider>()),
          update: (_, settings, receiver) {
            final provider = receiver!;
            provider.bindSettings(settings);
            return provider;
          },
        ),
        ChangeNotifierProxyProvider<SettingsProvider, AppLifecycleCoordinator>(
          create:
              (context) => AppLifecycleCoordinator(
                discoveryProvider: context.read<DiscoveryProvider>(),
                senderProvider: context.read<SenderProvider>(),
                receiverProvider: context.read<ReceiverProvider>(),
                permissionService: context.read<PlatformPermissionService>(),
                wakelockService: context.read<TransferWakelockService>(),
                keepScreenAwakeGetter:
                    () => context.read<SettingsProvider>().keepScreenAwake,
              )..bindSettings(context.read<SettingsProvider>()),
          update: (_, settings, coordinator) {
            final instance = coordinator!;
            instance.bindSettings(settings);
            return instance;
          },
        ),
      ],
      child: Consumer<SettingsProvider>(
        builder: (context, settings, _) {
          final useIosUi =
              forceIosUiForTests ??
              (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS);
          final useMacOsUi =
              !useIosUi &&
              (forceMacOsUiForTests ??
                  (!kIsWeb && defaultTargetPlatform == TargetPlatform.macOS));
          return MaterialApp(
            title: 'QuickDrop',
            debugShowCheckedModeBanner: !(useMacOsUi || useIosUi),
            theme: AppTheme.themeFor(
              Brightness.light,
              macOs: useMacOsUi,
              ios: useIosUi,
            ),
            darkTheme: AppTheme.themeFor(
              Brightness.dark,
              macOs: useMacOsUi,
              ios: useIosUi,
            ),
            themeMode: settings.themeMode,
            home: const HomeShell(),
          );
        },
      ),
    );
  }
}
