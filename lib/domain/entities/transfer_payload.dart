/// Lifecycle state of a file or directory transfer.
enum TransferStatus {
  pending,
  awaitingApproval,
  transferring,
  completed,
  failed,
  cancelled,
}

/// Immutable representation of a single item included in a transfer payload.
class TransferItem {
  final String id;
  final String name;
  final String path;
  final int sizeBytes;
  final bool isDirectory;
  final String? mimeType;

  const TransferItem({
    required this.id,
    required this.name,
    required this.path,
    required this.sizeBytes,
    required this.isDirectory,
    this.mimeType,
  });

  TransferItem copyWith({
    String? id,
    String? name,
    String? path,
    int? sizeBytes,
    bool? isDirectory,
    String? mimeType,
  }) {
    return TransferItem(
      id: id ?? this.id,
      name: name ?? this.name,
      path: path ?? this.path,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      isDirectory: isDirectory ?? this.isDirectory,
      mimeType: mimeType ?? this.mimeType,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TransferItem &&
        other.id == id &&
        other.name == name &&
        other.path == path &&
        other.sizeBytes == sizeBytes &&
        other.isDirectory == isDirectory &&
        other.mimeType == mimeType;
  }

  @override
  int get hashCode =>
      Object.hash(id, name, path, sizeBytes, isDirectory, mimeType);

  @override
  String toString() {
    return 'TransferItem('
        'id: $id, '
        'name: $name, '
        'path: $path, '
        'sizeBytes: $sizeBytes, '
        'isDirectory: $isDirectory, '
        'mimeType: $mimeType'
        ')';
  }
}

