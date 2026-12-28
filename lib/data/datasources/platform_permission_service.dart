import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

/// Normalized permission status for QuickDrop local network access.
enum PermissionAccessStatus { granted, denied, permanentlyDenied }

/// Outcome of checking or requesting required network permissions.
class PermissionCheckResult {
  final PermissionAccessStatus status;
  final String? message;

  const PermissionCheckResult({
    required this.status,
    this.message,
  });

  bool get isGranted => status == PermissionAccessStatus.granted;

  bool get isPermanentlyDenied =>
      status == PermissionAccessStatus.permanentlyDenied;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PermissionCheckResult &&
        other.status == status &&
        other.message == message;
  }

  @override
  int get hashCode => Object.hash(status, message);

  @override
  String toString() =>
      'PermissionCheckResult(status: $status, message: $message)';
}

/// Abstraction for runtime local-network permission checks and settings links.
abstract class PlatformPermissionService {
  /// Ensures the app has required local-network discovery permissions.
  Future<PermissionCheckResult> ensureNetworkPermissions();

  /// Opens the operating system's app settings page.
  Future<bool> openSystemSettings();
}

/// Default [PlatformPermissionService] backed by `permission_handler`.
class DefaultPlatformPermissionService implements PlatformPermissionService {
  const DefaultPlatformPermissionService();

  @override
  Future<PermissionCheckResult> ensureNetworkPermissions() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const PermissionCheckResult(
        status: PermissionAccessStatus.granted,
      );
    }

    try {
      final status = await Permission.nearbyWifiDevices.request();
      if (status.isGranted || status.isLimited || status.isProvisional) {
        return const PermissionCheckResult(
          status: PermissionAccessStatus.granted,
        );
      }
      if (status.isPermanentlyDenied || status.isRestricted) {
        return const PermissionCheckResult(
          status: PermissionAccessStatus.permanentlyDenied,
          message:
              'Nearby Wi-Fi Devices permission is disabled. Open Settings to discover peers.',
        );
      }
      return const PermissionCheckResult(
        status: PermissionAccessStatus.denied,
        message:
            'QuickDrop needs Nearby Wi-Fi Devices permission to discover nearby peers.',
      );
    } catch (_) {
      // Gracefully allow on older Android versions or unsupported test hosts.
      return const PermissionCheckResult(
        status: PermissionAccessStatus.granted,
      );
    }
  }

  @override
  Future<bool> openSystemSettings() async {
    try {
      return await openAppSettings();
    } catch (_) {
      return false;
    }
  }
}

