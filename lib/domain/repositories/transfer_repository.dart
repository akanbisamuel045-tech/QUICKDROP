import 'dart:io' show SecurityContext;

import 'package:quickdrop/domain/entities/discovered_device.dart';
import 'package:quickdrop/domain/entities/incoming_transfer_request.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';

/// Base class for security and handshake errors during peer transfers.
sealed class TransferSecurityException implements Exception {
  final String message;

  const TransferSecurityException(this.message);

  @override
  String toString() => message;
}

/// Thrown when the receiver requires a 4-digit PIN and none was supplied.
final class PinRequiredException extends TransferSecurityException {
  const PinRequiredException([
    super.message = 'This device requires a 4-digit PIN to accept transfers.',
  ]);
}

/// Thrown when the supplied 4-digit PIN does not match the receiver's PIN.
final class InvalidPinException extends TransferSecurityException {
  const InvalidPinException([
    super.message = 'Incorrect PIN. Please check the receiver and try again.',
  ]);
}

/// Thrown when the receiver rate-limits further PIN attempts from this sender.
final class RateLimitedException extends TransferSecurityException {
  const RateLimitedException([
    super.message =
        'Too many incorrect PIN attempts. Please wait a minute and try again.',
  ]);
}

/// Thrown when a receiver's TLS certificate fingerprint does not match the
/// pinned fingerprint advertised during discovery.
final class CertificateMismatchException extends TransferSecurityException {
  const CertificateMismatchException([
    super.message =
        'Certificate fingerprint mismatch. Connection aborted for security.',
  ]);
}

/// Immutable snapshot of byte-level transfer progress for a request.
class TransferProgress {
  final String requestId;
  final int bytesTransferred;
  final int totalBytes;

  const TransferProgress({
    required this.requestId,
    required this.bytesTransferred,
    required this.totalBytes,
  });

  /// Normalized completion ratio in `[0.0, 1.0]`.
  double get fraction =>
      totalBytes <= 0
          ? (bytesTransferred > 0 ? 1.0 : 0.0)
          : (bytesTransferred / totalBytes).clamp(0.0, 1.0).toDouble();

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TransferProgress &&
        other.requestId == requestId &&
        other.bytesTransferred == bytesTransferred &&
        other.totalBytes == totalBytes;
  }

  @override
  int get hashCode => Object.hash(requestId, bytesTransferred, totalBytes);

  @override
  String toString() {
    return 'TransferProgress('
        'requestId: $requestId, '
        'bytesTransferred: $bytesTransferred, '
        'totalBytes: $totalBytes'
        ')';
  }
}

/// Callback invoked when a peer requests to send files; resolves `true` if accepted.
typedef IncomingTransferHandler =
    Future<bool> Function(IncomingTransferRequest request);

/// Contract for the receiver's embedded local HTTP/HTTPS transfer server.
abstract class TransferServerRepository {
  /// TCP port the server is currently bound to, or `null` if stopped.
  int? get boundPort;

  /// Whether the server is actively listening for incoming transfer requests.
  bool get isRunning;

  /// Starts the server on [port] (supports `0` for an ephemeral port) saving files
  /// into [saveDirectory], and returns the actual bound port.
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
  });

  /// Stops the server and clears all active transfer sessions.
  Future<void> stop();
}

/// Contract for the sender's local HTTP/HTTPS file transfer client.
abstract class TransferClientRepository {
  /// Prepares and streams [items] to [target] on behalf of [sender].
  Future<void> sendFiles({
    required DiscoveredDevice target,
    required DiscoveredDevice sender,
    required List<TransferItem> items,
    String? pin,
    void Function(TransferProgress progress)? onProgress,
    void Function(TransferStatus status)? onStatusChanged,
  });
}
