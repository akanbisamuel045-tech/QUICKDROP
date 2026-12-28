import 'package:flutter_test/flutter_test.dart';
import 'package:quickdrop/domain/entities/discovered_device.dart';
import 'package:quickdrop/domain/entities/incoming_transfer_request.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';

void main() {
  group('IncomingTransferRequest', () {
    final timestamp = DateTime.utc(2026, 12, 24, 15, 0, 0);
    final sender = DiscoveredDevice(
      id: 'sender-1',
      name: 'Alice MacBook',
      ipAddress: '192.168.1.25',
      port: 53317,
      deviceType: DeviceType.macos,
      supportedProtocols: const ['http'],
      lastSeen: timestamp,
    );

    const itemA = TransferItem(
      id: 'a',
      name: 'notes.txt',
      path: '/tmp/notes.txt',
      sizeBytes: 1000,
      isDirectory: false,
      mimeType: 'text/plain',
    );
    const itemB = TransferItem(
      id: 'b',
      name: 'archive.zip',
      path: '/tmp/archive.zip',
      sizeBytes: 2500,
      isDirectory: false,
      mimeType: 'application/zip',
    );

    test('supports value equality and matching hashCode', () {
      final first = IncomingTransferRequest(
        id: 'req-1',
        sender: sender,
        items: [itemA, itemB],
        status: TransferStatus.awaitingApproval,
        receivedAt: timestamp,
        progress: 0.25,
      );
      final second = IncomingTransferRequest(
        id: 'req-1',
        sender: sender,
        items: [itemA, itemB],
        status: TransferStatus.awaitingApproval,
        receivedAt: timestamp,
        progress: 0.25,
      );

      expect(first, equals(second));
      expect(first.hashCode, equals(second.hashCode));
    });

    test('is not equal when fields or items differ', () {
      final base = IncomingTransferRequest(
        id: 'req-1',
        sender: sender,
        items: [itemA],
        status: TransferStatus.awaitingApproval,
        receivedAt: timestamp,
      );

      expect(base, isNot(equals(base.copyWith(status: TransferStatus.failed))));
      expect(base, isNot(equals(base.copyWith(items: [itemA, itemB]))));
      expect(base, isNot(equals(base.copyWith(progress: 0.5))));
    });

    test('copyWith updates specified fields without mutating original', () {
      final original = IncomingTransferRequest(
        id: 'req-1',
        sender: sender,
        items: [itemA],
        status: TransferStatus.awaitingApproval,
        receivedAt: timestamp,
      );

      final updated = original.copyWith(
        status: TransferStatus.transferring,
        progress: 0.6,
      );

      expect(updated.id, equals(original.id));
      expect(updated.sender, equals(original.sender));
      expect(updated.items, equals(original.items));
      expect(updated.status, equals(TransferStatus.transferring));
      expect(updated.progress, equals(0.6));
      expect(original.status, equals(TransferStatus.awaitingApproval));
      expect(original.progress, equals(0.0));
    });

    test('items list is unmodifiable', () {
      final mutableItems = <TransferItem>[itemA];
      final request = IncomingTransferRequest(
        id: 'req-1',
        sender: sender,
        items: mutableItems,
        status: TransferStatus.awaitingApproval,
        receivedAt: timestamp,
      );

      mutableItems.add(itemB);

      expect(request.items, equals([itemA]));
      expect(() => request.items.add(itemB), throwsUnsupportedError);
    });

    test('computes totalSizeBytes and clamps progress to 0.0..1.0', () {
      final request = IncomingTransferRequest(
        id: 'req-1',
        sender: sender,
        items: [itemA, itemB],
        status: TransferStatus.transferring,
        receivedAt: timestamp,
        progress: 1.5,
      );
      final emptyRequest = IncomingTransferRequest(
        id: 'req-2',
        sender: sender,
        items: const [],
        status: TransferStatus.pending,
        receivedAt: timestamp,
        progress: -0.2,
      );

      expect(request.totalSizeBytes, equals(3500));
      expect(request.progress, equals(1.0));
      expect(emptyRequest.totalSizeBytes, equals(0));
      expect(emptyRequest.progress, equals(0.0));
    });
  });
}

