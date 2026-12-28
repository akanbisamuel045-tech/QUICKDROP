import 'package:flutter_test/flutter_test.dart';
import 'package:quickdrop/domain/entities/discovered_device.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';

void main() {
  group('DiscoveredDevice', () {
    final timestamp = DateTime.utc(2026, 12, 24, 14, 0, 0);

    DiscoveredDevice createDevice({
      String id = 'dev-001',
      String name = 'MacBook Pro',
      String ipAddress = '192.168.1.42',
      int port = 8443,
      DeviceType deviceType = DeviceType.macos,
      List<String>? supportedProtocols,
      DateTime? lastSeen,
    }) {
      return DiscoveredDevice(
        id: id,
        name: name,
        ipAddress: ipAddress,
        port: port,
        deviceType: deviceType,
        supportedProtocols: supportedProtocols ?? ['http', 'https'],
        lastSeen: lastSeen ?? timestamp,
      );
    }

    test('supports value equality and matching hashCode', () {
      final first = createDevice(supportedProtocols: ['http', 'https']);
      final second = createDevice(supportedProtocols: ['http', 'https']);

      expect(first, equals(second));
      expect(first.hashCode, equals(second.hashCode));
    });

    test('is not equal when a field or protocol list differs', () {
      final base = createDevice();
      final differentPort = base.copyWith(port: 9000);
      final differentProtocols = base.copyWith(supportedProtocols: ['https']);

      expect(base, isNot(equals(differentPort)));
      expect(base, isNot(equals(differentProtocols)));
    });

    test('copyWith updates specified fields and preserves others', () {
      final original = createDevice();
      final newTime = DateTime.utc(2026, 12, 24, 15, 30, 0);

      final updated = original.copyWith(
        name: 'Work Laptop',
        deviceType: DeviceType.windows,
        lastSeen: newTime,
      );

      expect(updated.id, equals(original.id));
      expect(updated.name, equals('Work Laptop'));
      expect(updated.ipAddress, equals(original.ipAddress));
      expect(updated.port, equals(original.port));
      expect(updated.deviceType, equals(DeviceType.windows));
      expect(updated.supportedProtocols, equals(original.supportedProtocols));
      expect(updated.lastSeen, equals(newTime));

      // Original remains unchanged.
      expect(original.name, equals('MacBook Pro'));
      expect(original.deviceType, equals(DeviceType.macos));
      expect(original.lastSeen, equals(timestamp));

      final withFingerprint = original.copyWith(certFingerprint: 'abcd1234');
      expect(withFingerprint.certFingerprint, equals('abcd1234'));
      expect(withFingerprint, isNot(equals(original)));
    });

    test('supportedProtocols list is immutable', () {
      final sourceProtocols = <String>['http', 'https'];
      final device = createDevice(supportedProtocols: sourceProtocols);

      sourceProtocols.add('quic');

      expect(device.supportedProtocols, equals(['http', 'https']));
      expect(
        () => device.supportedProtocols.add('ftp'),
        throwsUnsupportedError,
      );
    });
  });

  group('TransferItem and TransferStatus', () {
    test('supports value equality and copyWith', () {
      const item = TransferItem(
        id: 'item-1',
        name: 'report.pdf',
        path: '/docs/report.pdf',
        sizeBytes: 2048,
        isDirectory: false,
        mimeType: 'application/pdf',
      );
      const identicalItem = TransferItem(
        id: 'item-1',
        name: 'report.pdf',
        path: '/docs/report.pdf',
        sizeBytes: 2048,
        isDirectory: false,
        mimeType: 'application/pdf',
      );

      expect(item, equals(identicalItem));
      expect(item.hashCode, equals(identicalItem.hashCode));

      final updated = item.copyWith(sizeBytes: 4096);
      expect(updated.sizeBytes, equals(4096));
      expect(updated.name, equals(item.name));
      expect(updated, isNot(equals(item)));
    });

    test('TransferStatus exposes all expected states', () {
      expect(
        TransferStatus.values,
        equals([
          TransferStatus.pending,
          TransferStatus.awaitingApproval,
          TransferStatus.transferring,
          TransferStatus.completed,
          TransferStatus.failed,
          TransferStatus.cancelled,
        ]),
      );
    });
  });
}

