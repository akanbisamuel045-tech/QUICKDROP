import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickdrop/data/datasources/device_info_service.dart';
import 'package:quickdrop/data/datasources/local_network_info_service.dart';

void main() {
  group('DartIoLocalNetworkInfoService macOS interface ranking', () {
    test('classifies macOS virtual/internal interfaces properly', () {
      for (final virtualIf in const [
        'awdl0',
        'llw0',
        'anpi0',
        'bridge100',
        'utun4',
        'feth1234',
        'pktap0',
        'gif0',
        'stf0',
        'vmenet0',
        'ap1',
      ]) {
        expect(
          DartIoLocalNetworkInfoService.isVirtualOrNonLanInterface(virtualIf),
          isTrue,
          reason: '$virtualIf should be treated as virtual/non-LAN',
        );
      }

      for (final physicalIf in const ['en0', 'en1', 'en5', 'en12']) {
        expect(
          DartIoLocalNetworkInfoService.isVirtualOrNonLanInterface(physicalIf),
          isFalse,
          reason: '$physicalIf should be treated as a physical LAN interface',
        );
      }
    });

    test('prefers macOS en0 / en5 over awdl0, bridge100, and utun4', () async {
      const wifiService = DartIoLocalNetworkInfoService(
        interfaceCandidatesProvider: _macOsWifiCandidates,
      );
      expect(await wifiService.getLocalIpv4Address(), equals('192.168.1.55'));

      const ethernetService = DartIoLocalNetworkInfoService(
        interfaceCandidatesProvider: _macOsEthernetCandidates,
      );
      expect(await ethernetService.getLocalIpv4Address(), equals('10.0.0.15'));
    });
  });

  group('PlatformDeviceInfoService macOS naming', () {
    test('uses native localized name when available', () async {
      final service = PlatformDeviceInfoService(
        useNativeChannelOverride: true,
        nativeNameLoader: () async => "Alex's MacBook Pro",
        hostnameLoader: () => 'MacBook-Pro.local',
      );
      expect(await service.getDefaultDeviceName(), equals("Alex's MacBook Pro"));
    });

    test('falls back to hostname stripped of .local when native name is null', () async {
      final service = PlatformDeviceInfoService(
        useNativeChannelOverride: true,
        nativeNameLoader: () async => '   ',
        hostnameLoader: () => 'MacBook-Pro.local',
      );
      expect(await service.getDefaultDeviceName(), equals('MacBook-Pro'));
    });
  });

  group('macOS native project configuration sanity checks', () {
    test('Podfile, Xcode, Info.plist, entitlements, and Swift runner are consistent', () {
      final podfile = File('macos/Podfile').readAsStringSync();
      expect(podfile, contains("platform :osx, '11.0'"));
      expect(podfile, contains("config.build_settings['MACOSX_DEPLOYMENT_TARGET'] = '11.0'"));

      final pbxproj = File('macos/Runner.xcodeproj/project.pbxproj').readAsStringSync();
      expect(pbxproj, isNot(contains('MACOSX_DEPLOYMENT_TARGET = 10.14;')));
      expect(pbxproj, contains('MACOSX_DEPLOYMENT_TARGET = 11.0;'));
      expect(pbxproj, isNot(contains('quickdrop.app')));
      expect(pbxproj, contains('QuickDrop.app'));

      final scheme = File(
        'macos/Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme',
      ).readAsStringSync();
      expect(scheme, isNot(contains('BuildableName = "quickdrop.app"')));
      expect(scheme, contains('BuildableName = "QuickDrop.app"'));

      final appInfo = File('macos/Runner/Configs/AppInfo.xcconfig').readAsStringSync();
      expect(appInfo, contains('PRODUCT_NAME = QuickDrop'));

      final infoPlist = File('macos/Runner/Info.plist').readAsStringSync();
      expect(infoPlist, contains('<key>CFBundleDisplayName</key>'));
      expect(infoPlist, contains('<string>QuickDrop</string>'));
      expect(infoPlist, contains('<string>_quickdrop._tcp</string>'));
      expect(infoPlist, contains('<key>NSLocalNetworkUsageDescription</key>'));
      expect(infoPlist, isNot(contains('NSCameraUsageDescription')));

      final mainMenu = File('macos/Runner/Base.lproj/MainMenu.xib').readAsStringSync();
      expect(mainMenu, isNot(contains('APP_NAME')));
      expect(mainMenu, contains('title="QuickDrop"'));

      for (final path in const [
        'macos/Runner/DebugProfile.entitlements',
        'macos/Runner/Release.entitlements',
      ]) {
        final ent = File(path).readAsStringSync().replaceAll('\r\n', '\n');
        expect(
          ent,
          contains('<key>com.apple.security.app-sandbox</key>\n\t<false/>'),
          reason: '$path should disable App Sandbox for direct DMG distribution',
        );
        expect(ent, contains('<key>com.apple.security.network.client</key>'));
        expect(ent, contains('<key>com.apple.security.network.server</key>'));
        expect(ent, contains('<key>com.apple.security.files.downloads.read-write</key>'));
        expect(ent, contains('<key>com.apple.security.files.user-selected.read-write</key>'));
        expect(ent, isNot(contains('com.apple.security.device.camera')));
      }

      final mainWindow = File('macos/Runner/MainFlutterWindow.swift').readAsStringSync();
      expect(mainWindow, contains('import window_manager'));
      expect(mainWindow, contains('hiddenWindowAtLaunch()'));
      expect(mainWindow, contains('com.quickdrop.quickdrop/platform'));
      expect(mainWindow, contains('getDeviceName'));
      expect(mainWindow, contains('Host.current().localizedName'));
      expect(mainWindow, contains('self.title = "QuickDrop"'));
      expect(mainWindow, contains('self.titlebarAppearsTransparent = true'));
      expect(mainWindow, contains('self.styleMask.insert(.fullSizeContentView)'));

      final buildScript = File('scripts/build_macos.sh').readAsStringSync();
      expect(buildScript, isNot(contains('\r\n')), reason: 'Shell script must use LF line endings');
      expect(buildScript, contains('hdiutil create'));
      expect(buildScript, contains('QuickDrop-macOS.dmg'));

      final workflow = File('.github/workflows/build_macos.yml').readAsStringSync();
      expect(workflow, contains('macos-latest'));
      expect(workflow, contains("flutter-version: '3.29.3'"));
      expect(workflow, contains('scripts/build_macos.sh'));
    });
  });
}

Future<List<NetworkInterfaceCandidate>> _macOsWifiCandidates() async {
  return const <NetworkInterfaceCandidate>[
    (name: 'awdl0', address: '172.16.42.1'),
    (name: 'llw0', address: '172.16.42.2'),
    (name: 'anpi0', address: '192.168.100.1'),
    (name: 'bridge100', address: '192.168.64.1'),
    (name: 'utun4', address: '10.8.0.6'),
    (name: 'en0', address: '192.168.1.55'),
  ];
}

Future<List<NetworkInterfaceCandidate>> _macOsEthernetCandidates() async {
  return const <NetworkInterfaceCandidate>[
    (name: 'bridge100', address: '192.168.64.1'),
    (name: 'utun3', address: '192.168.250.2'),
    (name: 'en5', address: '10.0.0.15'),
  ];
}

