import 'package:quickdrop/domain/entities/discovered_device.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';

/// Immutable representation of an incoming transfer request from a peer.
class IncomingTransferRequest {
  final String id;
  final DiscoveredDevice sender;
  final List<TransferItem> items;
  final TransferStatus status;
  final DateTime receivedAt;
  final double progress;
  final String? savedPath;

  IncomingTransferRequest({
    required this.id,
    required this.sender,
    required List<TransferItem> items,
    required this.status,
    required this.receivedAt,
    double progress = 0.0,
    this.savedPath,
  }) : items = List<TransferItem>.unmodifiable(items),
       progress = progress.clamp(0.0, 1.0).toDouble();

  /// Total combined size of all requested items in bytes.
  int get totalSizeBytes =>
      items.fold<int>(0, (sum, item) => sum + item.sizeBytes);

  IncomingTransferRequest copyWith({
    String? id,
    DiscoveredDevice? sender,
    List<TransferItem>? items,
    TransferStatus? status,
    DateTime? receivedAt,
    double? progress,
    String? savedPath,
  }) {
    return IncomingTransferRequest(
      id: id ?? this.id,
      sender: sender ?? this.sender,
      items: items ?? this.items,
      status: status ?? this.status,
      receivedAt: receivedAt ?? this.receivedAt,
      progress: progress ?? this.progress,
      savedPath: savedPath ?? this.savedPath,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is IncomingTransferRequest &&
        other.id == id &&
        other.sender == sender &&
        _listEquals(other.items, items) &&
        other.status == status &&
        other.receivedAt == receivedAt &&
        other.progress == progress &&
        other.savedPath == savedPath;
  }

  @override
  int get hashCode => Object.hash(
    id,
    sender,
    Object.hashAll(items),
    status,
    receivedAt,
    progress,
    savedPath,
  );

  @override
  String toString() {
    return 'IncomingTransferRequest('
        'id: $id, '
        'sender: $sender, '
        'items: $items, '
        'status: $status, '
        'receivedAt: $receivedAt, '
        'progress: $progress, '
        'savedPath: $savedPath'
        ')';
  }
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

