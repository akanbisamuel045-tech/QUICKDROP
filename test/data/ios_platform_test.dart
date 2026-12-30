import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quickdrop/data/datasources/device_info_service.dart';
import 'package:quickdrop/data/datasources/download_directory_service.dart';
import 'package:quickdrop/data/datasources/local_network_info_service.dart';

void main() {
  group('DartIoLocalNetworkInfoService iOS interface ranking', () {
    test('classifies iPhone cellular and VPN interfaces as non-LAN', () {
      for (final nonLanIf in const [
        'pdp_ip0',
        'pdp_ip1',
        'ipsec0',
        'ipsec1',
        'awdl0',
        'llw0',
        'utun2',
      ]) {
        expect(
          DartIoLocalNetworkInfoService.isVirtualOrNonLanInterface(nonLanIf),
          isTrue,
          reason: '$nonLanIf should be treated as virtual/non-LAN',
        );
      }

      expect(
        DartIoLocalNetworkInfoService.isVirtualOrNonLanInterface('en0'),
        isFalse,
      );
    });

    test('prefers iPhone Wi-Fi en0 over pdp_ip0, ipsec0, and awdl0', () async {
      const service = DartIoLocalNetworkInfoService(
        interfaceCandidatesProvider: _iosWifiCandidates,
      );
      expect(await service.getLocalIpv4Address(), equals('192.168.1.48'));
    });
  });

  group('PlatformDeviceInfoService iOS naming', () {
    test('uses native UIDevice name when available', () async {
      final service = PlatformDeviceInfoService(
        useNativeChannelOverride: true,
        nativeNameLoader: () async => "Sam's iPhone",
        hostnameLoader: () => 'iPhone.local',
      );
      expect(await service.getDefaultDeviceName(), equals("Sam's iPhone"));
    });
  });

  group('PlatformDownloadDirectoryService iOS default directory', () {
    test('resolves and creates Documents/QuickDrop on iOS', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'quickdrop_ios_docs_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final service = PlatformDownloadDirectoryService(
        isAndroidOverride: false,
        isIosOverride: true,
        documentsDirResolver: () async => tempDir,
      );

      final resolved = await service.getDefaultQuickDropDirectory();
      expect(resolved, equals(p.join(tempDir.path, 'QuickDrop')));
      expect(await Directory(resolved).exists(), isTrue);
    });
  });

  group('iOS native project configuration sanity checks', () {
    test(
      'Podfile, Xcode, AppFrameworkInfo, Info.plist, AppDelegate, script, and workflow are consistent',
      () {
        final podfile = File('ios/Podfile').readAsStringSync();
        expect(podfile, notContains('\r\n'));
        expect(podfile, contains("platform :ios, '14.0'"));
        expect(
          podfile,
          contains(
            "config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '14.0'",
          ),
        );

        final pbxproj =
            File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
        expect(pbxproj, isNot(contains('IPHONEOS_DEPLOYMENT_TARGET = 12.0;')));
        expect(pbxproj, contains('IPHONEOS_DEPLOYMENT_TARGET = 14.0;'));

        final appFrameworkInfo =
            File('ios/Flutter/AppFrameworkInfo.plist').readAsStringSync();
        expect(
          appFrameworkInfo.replaceAll('\r\n', '\n'),
          contains('<key>MinimumOSVersion</key>\n  <string>14.0</string>'),
        );

        final infoPlist =
            File('ios/Runner/Info.plist').readAsStringSync().replaceAll('\r\n', '\n');
        expect(
          infoPlist,
          contains('<key>CFBundleDisplayName</key>\n\t<string>QuickDrop</string>'),
        );
        expect(
          infoPlist,
          contains('<key>CFBundleName</key>\n\t<string>QuickDrop</string>'),
        );
        expect(infoPlist, contains('<key>NSLocalNetworkUsageDescription</key>'));
        expect(infoPlist, contains('<string>_quickdrop._tcp</string>'));
        expect(infoPlist, contains('<key>NSPhotoLibraryUsageDescription</key>'));
        expect(infoPlist, contains('<key>NSBluetoothAlwaysUsageDescription</key>'));
        expect(
          infoPlist,
          contains('<key>NSBluetoothPeripheralUsageDescription</key>'),
        );
        expect(infoPlist, contains('<key>UIFileSharingEnabled</key>'));
        expect(
          infoPlist,
          contains('<key>LSSupportsOpeningDocumentsInPlace</key>'),
        );
        expect(infoPlist, isNot(contains('NSCameraUsageDescription')));

        final appDelegate = File('ios/Runner/AppDelegate.swift').readAsStringSync();
        expect(appDelegate, contains('com.quickdrop.quickdrop/platform'));
        expect(appDelegate, contains('getDeviceName'));
        expect(appDelegate, contains('UIDevice.current.name'));
        expect(appDelegate, contains('openFile'));
        expect(appDelegate, contains('UIDocumentInteractionController'));

        final buildScript = File('scripts/build_ios.sh').readAsStringSync();
        expect(
          buildScript,
          isNot(contains('\r\n')),
          reason: 'Shell script must use LF line endings',
        );
        expect(buildScript, contains('flutter build ios --release --no-codesign'));
        expect(buildScript, contains('QuickDrop-iOS-unsigned.ipa'));
        expect(buildScript, contains('zip -qry'));

        final workflow = File('.github/workflows/build_ios.yml').readAsStringSync();
        expect(
          workflow,
          isNot(contains('\r\n')),
          reason: 'Workflow YAML must use LF line endings',
        );
        expect(workflow, contains('macos-latest'));
        expect(workflow, contains("flutter-version: '3.29.3'"));
        expect(workflow, contains('scripts/build_ios.sh'));
        expect(workflow, contains('QuickDrop-iOS-unsigned.ipa'));
      },
    );
  });
}

Future<List<NetworkInterfaceCandidate>> _iosWifiCandidates() async {
  return const <NetworkInterfaceCandidate>[
    (name: 'pdp_ip0', address: '10.123.45.67'),
    (name: 'ipsec0', address: '172.20.1.9'),
    (name: 'awdl0', address: '172.16.42.1'),
    (name: 'utun2', address: '10.8.0.4'),
    (name: 'en0', address: '192.168.1.48'),
  ];
}

Matcher notContains(Pattern pattern) => isNot(contains(pattern));

