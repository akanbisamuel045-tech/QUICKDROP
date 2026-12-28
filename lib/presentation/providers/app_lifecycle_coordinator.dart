import 'package:flutter/widgets.dart';
import 'package:quickdrop/data/datasources/platform_permission_service.dart';
import 'package:quickdrop/data/datasources/transfer_wakelock_service.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';
import 'package:quickdrop/presentation/providers/discovery_provider.dart';
import 'package:quickdrop/presentation/providers/receiver_provider.dart';
import 'package:quickdrop/presentation/providers/sender_provider.dart';
import 'package:quickdrop/presentation/providers/settings_provider.dart';

/// Coordinates runtime network permissions, transfer wakelocks, and
/// foreground/background lifecycle recovery across discovery and transfers.
class AppLifecycleCoordinator extends ChangeNotifier
    with WidgetsBindingObserver {
  final DiscoveryProvider _discoveryProvider;
  final SenderProvider _senderProvider;
  final ReceiverProvider _receiverProvider;
  final PlatformPermissionService _permissionService;
  final TransferWakelockService _wakelockService;
  final bool Function()? _keepScreenAwakeGetter;

  PermissionCheckResult? _permissionStatus;
  bool _isWakelockHeld = false;
  bool _pausedIdleDiscovery = false;
  bool _disposed = false;
  SettingsProvider? _boundSettings;

  AppLifecycleCoordinator({
    required DiscoveryProvider discoveryProvider,
    required SenderProvider senderProvider,
    required ReceiverProvider receiverProvider,
    required PlatformPermissionService permissionService,
    required TransferWakelockService wakelockService,
    bool Function()? keepScreenAwakeGetter,
  }) : _discoveryProvider = discoveryProvider,
       _senderProvider = senderProvider,
       _receiverProvider = receiverProvider,
       _permissionService = permissionService,
       _wakelockService = wakelockService,
       _keepScreenAwakeGetter = keepScreenAwakeGetter {
    _senderProvider.addListener(_syncWakelock);
    _receiverProvider.addListener(_syncWakelock);
    _syncWakelock();
  }

  /// Most recent network permission check outcome, if performed.
  PermissionCheckResult? get permissionStatus => _permissionStatus;

  /// Whether the coordinator currently holds the device wakelock.
  bool get isWakelockHeld => _isWakelockHeld;

  bool get _hasActiveTransfer =>
      _senderProvider.isPreparingFolders ||
      _senderProvider.transferStatus == TransferStatus.transferring ||
      _receiverProvider.hasActiveTransfer;

  /// Requests required local-network permissions and updates [permissionStatus].
  Future<void> requestPermissions() async {
    if (_disposed) return;
    final result = await _permissionService.ensureNetworkPermissions();
    if (_disposed) return;

    _permissionStatus = result;
    _notifySafely();
  }

  /// Opens OS app settings for manually granting permanently denied permissions.
  Future<bool> openSettings() {
    return _permissionService.openSystemSettings();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) return;

    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        if (!_hasActiveTransfer && _discoveryProvider.isScanning) {
          _pausedIdleDiscovery = true;
          _discoveryProvider.stopScanning();
        }
        break;
      case AppLifecycleState.resumed:
        if (_pausedIdleDiscovery) {
          _pausedIdleDiscovery = false;
          _discoveryProvider.startScanning();
        }
        if (_receiverProvider.isReceiving) {
          _receiverProvider.ensureReceivingAfterResume();
        }
        break;
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  /// Binds to [settings] so toggling Keep Screen Awake immediately updates wakelock.
  void bindSettings(SettingsProvider settings) {
    if (identical(_boundSettings, settings)) return;
    _boundSettings?.removeListener(_syncWakelock);
    _boundSettings = settings;
    settings.addListener(_syncWakelock);
    _syncWakelock();
  }

  /// Re-evaluates whether the device wakelock should be held.
  void refreshWakelock() {
    _syncWakelock();
  }

  void _syncWakelock() {
    if (_disposed) return;
    final allowWakelock =
        _keepScreenAwakeGetter?.call() ??
        _boundSettings?.keepScreenAwake ??
        true;
    final shouldHold = _hasActiveTransfer && allowWakelock;
    if (shouldHold && !_isWakelockHeld) {
      _isWakelockHeld = true;
      _wakelockService.acquire();
      _notifySafely();
    } else if (!shouldHold && _isWakelockHeld) {
      _isWakelockHeld = false;
      _wakelockService.release();
      _notifySafely();
    }
  }

  void _notifySafely() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _boundSettings?.removeListener(_syncWakelock);
    _boundSettings = null;
    _senderProvider.removeListener(_syncWakelock);
    _receiverProvider.removeListener(_syncWakelock);
    if (_isWakelockHeld) {
      _isWakelockHeld = false;
      _wakelockService.release();
    }
    super.dispose();
  }
}

