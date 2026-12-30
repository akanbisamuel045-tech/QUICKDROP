import 'dart:async';
import 'dart:io' show Directory, SecurityContext;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:quickdrop/data/datasources/ble_discovery_datasource.dart';
import 'package:quickdrop/data/datasources/download_directory_service.dart';
import 'package:quickdrop/data/datasources/local_network_info_service.dart';
import 'package:quickdrop/data/datasources/tls_certificate_manager.dart';
import 'package:quickdrop/domain/entities/discovered_device.dart';
import 'package:quickdrop/domain/entities/incoming_transfer_request.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';
import 'package:quickdrop/domain/repositories/discovery_repository.dart';
import 'package:quickdrop/domain/repositories/transfer_repository.dart';
import 'package:quickdrop/presentation/providers/settings_provider.dart';

/// UI state manager for receiving files, TLS encryption, QR pairing, and approvals.
class ReceiverProvider extends ChangeNotifier {
  final DiscoveryRepository _repository;
  final TransferServerRepository? _transferServer;
  final TlsCertificateManager? _certificateManager;
  final LocalNetworkInfoService? _networkInfoService;
  final BleDiscoveryDatasource? _bleDatasource;
  final DownloadDirectoryService? _downloadDirectoryService;
  final Future<String> Function()? _saveDirectoryResolver;
  final List<IncomingTransferRequest> _queue = <IncomingTransferRequest>[];
  final Set<String> _promptedRequestIds = <String>{};
  final Map<String, Completer<bool>> _pendingDecisions =
      <String, Completer<bool>>{};

  DiscoveredDevice _localDevice;
  String? _preferredSaveDirectory;
  String? _activeSaveDirectory;
  bool _autoAcceptTransfers = false;
  bool _isReceiving = false;
  String? _certFingerprint;
  String? _localIpAddress;
  String? _errorMessage;
  bool _disposed = false;

  SettingsProvider? _boundSettings;
  VoidCallback? _settingsListener;

  ReceiverProvider({
    required DiscoveryRepository repository,
    required DiscoveredDevice localDevice,
    TransferServerRepository? transferServer,
    TlsCertificateManager? certificateManager,
    LocalNetworkInfoService? networkInfoService,
    BleDiscoveryDatasource? bleDatasource,
    DownloadDirectoryService? downloadDirectoryService,
    Future<String> Function()? saveDirectoryResolver,
  }) : _repository = repository,
       _localDevice = localDevice,
       _transferServer = transferServer,
       _certificateManager = certificateManager,
       _networkInfoService = networkInfoService,
       _bleDatasource = bleDatasource,
       _downloadDirectoryService = downloadDirectoryService,
       _saveDirectoryResolver = saveDirectoryResolver;

  /// Current local device descriptor advertised to nearby peers.
  DiscoveredDevice get localDevice => _localDevice;

  /// Active HTTP/HTTPS server port when running, otherwise the configured port.
  int get activePort => _transferServer?.boundPort ?? _localDevice.port;

  /// Effective destination directory shown to the user.
  String? get activeSaveDirectory =>
      _activeSaveDirectory ?? _preferredSaveDirectory;

  /// Whether incoming transfers are accepted automatically without prompting.
  bool get autoAcceptTransfers => _autoAcceptTransfers;

  /// Best resolved local IPv4 address (LAN or hotspot).
  String? get localIpAddress => _localIpAddress;

  /// Whether this device is currently advertising itself to accept transfers.
  bool get isReceiving => _isReceiving;

  /// Whether at least one incoming transfer is actively streaming.
  bool get hasActiveTransfer =>
      _queue.any((request) => request.status == TransferStatus.transferring);

  /// First incoming transfer request currently in [TransferStatus.transferring].
  IncomingTransferRequest? get activeTransfer {
    for (final request in _queue) {
      if (request.status == TransferStatus.transferring) {
        return request;
      }
    }
    return null;
  }

  /// Looks up the latest snapshot of an incoming request by [requestId].
  IncomingTransferRequest? findRequestById(String requestId) {
    for (final request in _queue) {
      if (request.id == requestId) {
        return request;
      }
    }
    return null;
  }

  /// SHA-256 fingerprint of the active self-signed TLS certificate, if any.
  String? get certFingerprint => _certFingerprint;

  /// Whether the receiver is actively serving over TLS.
  bool get isTlsActive => _isReceiving && _certFingerprint != null;

  /// Unmodifiable list of incoming transfer requests in queue order.
  List<IncomingTransferRequest> get queue =>
      List<IncomingTransferRequest>.unmodifiable(_queue);

  /// First awaiting-approval request that has not yet been prompted/resolved.
  IncomingTransferRequest? get activePrompt {
    for (final request in _queue) {
      if (request.status == TransferStatus.awaitingApproval &&
          !_promptedRequestIds.contains(request.id)) {
        return request;
      }
    }
    return null;
  }

  /// Number of requests currently awaiting user approval.
  int get pendingCount => _queue
      .where((request) => request.status == TransferStatus.awaitingApproval)
      .length;

  /// Whether there are finished requests eligible for clearing.
  bool get hasFinishedItems => _queue.any(_isFinished);

  /// Last advertising or receiver error message, if any.
  String? get errorMessage => _errorMessage;

  /// Binds to [settings] so device name, port, save folder, and auto-accept stay synced.
  void bindSettings(SettingsProvider settings) {
    if (identical(_boundSettings, settings)) return;

    _detachSettings();
    _boundSettings = settings;
    _settingsListener = () {
      Future<void>.microtask(() {
        if (_disposed || !identical(_boundSettings, settings)) return;
        applySettings(
          deviceName: settings.effectiveDeviceName,
          port: settings.serverPort,
          saveDirectory:
              settings.effectiveSavePath.isNotEmpty
                  ? settings.effectiveSavePath
                  : null,
          autoAcceptTransfers: settings.autoAcceptTransfers,
        );
      });
    };
    settings.addListener(_settingsListener!);

    if (settings.isInitialized) {
      _localDevice = _localDevice.copyWith(
        name: settings.effectiveDeviceName,
        port: settings.serverPort,
      );
      _preferredSaveDirectory =
          settings.effectiveSavePath.isNotEmpty
              ? settings.effectiveSavePath
              : null;
      _autoAcceptTransfers = settings.autoAcceptTransfers;
    }
  }

  /// Applies updated device identity, port, save directory, and approval preferences.
  Future<void> applySettings({
    String? deviceName,
    int? port,
    String? saveDirectory,
    bool? autoAcceptTransfers,
  }) async {
    if (_disposed) return;

    final prevName = _localDevice.name;
    final prevPort = _localDevice.port;
    final prevSaveDir = _preferredSaveDirectory;
    final prevAutoAccept = _autoAcceptTransfers;

    var changed = false;
    var nameChanged = false;
    var serverRestartNeeded = false;

    if (deviceName != null &&
        deviceName.trim().isNotEmpty &&
        deviceName.trim() != prevName) {
      _localDevice = _localDevice.copyWith(name: deviceName.trim());
      nameChanged = true;
      changed = true;
    }

    if (port != null && port != prevPort) {
      _localDevice = _localDevice.copyWith(port: port);
      serverRestartNeeded = true;
      changed = true;
    }

    if (saveDirectory != null &&
        saveDirectory.trim().isNotEmpty &&
        saveDirectory.trim() != prevSaveDir) {
      _preferredSaveDirectory = saveDirectory.trim();
      if (!_isReceiving) {
        _activeSaveDirectory = _preferredSaveDirectory;
      }
      serverRestartNeeded = true;
      changed = true;
    }

    if (autoAcceptTransfers != null && autoAcceptTransfers != prevAutoAccept) {
      _autoAcceptTransfers = autoAcceptTransfers;
      changed = true;
    }

    if (!changed) return;

    if (_isReceiving && serverRestartNeeded && _transferServer != null) {
      await stopReceiving();
      await startReceiving();
      return;
    }

    if (_isReceiving && nameChanged) {
      try {
        final advertisedProtocols =
            _certFingerprint != null
                ? const <String>['https', 'http']
                : _localDevice.supportedProtocols;
        await _repository.startAdvertising(
          localDevice: _localDevice.copyWith(
            ipAddress: _localIpAddress ?? _localDevice.ipAddress,
            port: activePort,
            supportedProtocols: advertisedProtocols,
            certFingerprint: _certFingerprint,
          ),
        );
        final ble = _bleDatasource;
        if (ble != null && ble.isSupported) {
          try {
            await ble.startAdvertising(deviceName: _localDevice.name);
          } catch (_) {}
        }
      } catch (error) {
        if (_disposed) return;
        _errorMessage = 'Could not refresh device name: $error';
      }
    }

    _notifySafely();
  }

  /// Starts the local HTTPS/HTTP server (if wired) and advertises via mDNS/BLE.
  Future<void> startReceiving() async {
    if (_disposed || _isReceiving) return;

    _isReceiving = true;
    _errorMessage = null;
    _notifySafely();

    var boundPort = _localDevice.port;
    final server = _transferServer;
    SecurityContext? securityContext;
    List<String> advertisedProtocols = _localDevice.supportedProtocols;

    try {
      final resolvedIp = await _networkInfoService?.getLocalIpv4Address();
      if (resolvedIp != null && resolvedIp.trim().isNotEmpty) {
        _localIpAddress = resolvedIp.trim();
      } else if (_localDevice.ipAddress != '0.0.0.0') {
        _localIpAddress = _localDevice.ipAddress;
      }

      if (server != null) {
        final certManager = _certificateManager;
        if (certManager != null) {
          final identity = await certManager.getOrCreateIdentity();
          securityContext = identity.buildSecurityContext();
          _certFingerprint = identity.certFingerprint;
          advertisedProtocols = const <String>['https', 'http'];
        } else {
          _certFingerprint = null;
        }

        final destination = await _prepareSaveDestination();
        _activeSaveDirectory = destination.displayPath;

        boundPort = await server.start(
          port: _localDevice.port,
          saveDirectory: destination.serverWritePath,
          securityContext: securityContext,
          requirePin: false,
          requiredPin: null,
          onIncomingRequest: _handleIncomingRequest,
          onProgress: (progress) {
            updateProgress(progress.requestId, progress.fraction);
          },
          onStatusChanged: (
            requestId,
            status, {
            String? savedPath,
            String? error,
          }) {
            updateStatus(requestId, status, savedPath: savedPath);
          },
          onItemSaved:
              destination.target != null && _downloadDirectoryService != null
                  ? (savedPath, {required bool isDirectory}) =>
                      _downloadDirectoryService.finalizeSavedItem(
                        savedPath: savedPath,
                        isDirectory: isDirectory,
                        target: destination.target!,
                      )
                  : null,
        );
      }

      await _repository.startAdvertising(
        localDevice: _localDevice.copyWith(
          ipAddress: _localIpAddress ?? _localDevice.ipAddress,
          port: boundPort,
          supportedProtocols: advertisedProtocols,
          certFingerprint: _certFingerprint,
        ),
      );

      final ble = _bleDatasource;
      if (ble != null && ble.isSupported) {
        try {
          await ble.startAdvertising(deviceName: _localDevice.name);
        } catch (_) {}
      }

      _notifySafely();
    } catch (error) {
      if (server != null && server.isRunning) {
        try {
          await server.stop();
        } catch (_) {}
      }
      if (_disposed) return;
      _isReceiving = false;
      _errorMessage = 'Could not start receiving: $error';
      _notifySafely();
    }
  }

  /// Ensures the HTTP/HTTPS server and mDNS broadcast stay healthy after resume.
  Future<void> ensureReceivingAfterResume() async {
    if (_disposed || !_isReceiving) return;

    final server = _transferServer;
    if (server != null && !server.isRunning) {
      _isReceiving = false;
      await startReceiving();
      return;
    }

    try {
      final advertisedProtocols =
          _certFingerprint != null
              ? const <String>['https', 'http']
              : _localDevice.supportedProtocols;
      await _repository.startAdvertising(
        localDevice: _localDevice.copyWith(
          port: activePort,
          supportedProtocols: advertisedProtocols,
          certFingerprint: _certFingerprint,
        ),
      );
    } catch (error) {
      if (_disposed) return;
      _errorMessage = 'Could not refresh visibility: $error';
      _notifySafely();
    }
  }

  /// Stops advertising and shuts down the local transfer server (if wired).
  Future<void> stopReceiving() async {
    if (_disposed) return;

    _isReceiving = false;
    _errorMessage = null;
    _cancelPendingDecisions();
    _notifySafely();

    final ble = _bleDatasource;
    if (ble != null && ble.isSupported) {
      try {
        await ble.stopAdvertising();
      } catch (_) {}
    }

    try {
      await _repository.stopAdvertising();
    } catch (error) {
      if (_disposed) return;
      _errorMessage = 'Could not stop receiving: $error';
      _notifySafely();
    }

    final server = _transferServer;
    if (server != null) {
      try {
        await server.stop();
      } catch (error) {
        if (_disposed) return;
        _errorMessage = 'Could not stop transfer server: $error';
        _notifySafely();
      }
    }
  }

  Future<bool> _handleIncomingRequest(IncomingTransferRequest request) {
    if (_autoAcceptTransfers) {
      final autoAccepted = request.copyWith(
        status: TransferStatus.transferring,
      );
      final existingIndex = _queue.indexWhere((item) => item.id == request.id);
      if (existingIndex >= 0) {
        _queue[existingIndex] = autoAccepted;
      } else {
        _queue.add(autoAccepted);
      }
      _promptedRequestIds.add(request.id);
      _notifySafely();
      return Future<bool>.value(true);
    }

    final completer = Completer<bool>();
    _pendingDecisions[request.id] = completer;
    enqueueRequest(request);
    return completer.future.whenComplete(() {
      _pendingDecisions.remove(request.id);
    });
  }

  Future<({
    String displayPath,
    String serverWritePath,
    SaveDirectoryTarget? target,
  })>
  _prepareSaveDestination() async {
    final resolver = _saveDirectoryResolver;
    if (resolver != null) {
      final path = await resolver();
      return (displayPath: path, serverWritePath: path, target: null);
    }

    final dirService = _downloadDirectoryService;
    if (dirService != null) {
      final preferred =
          _preferredSaveDirectory?.trim().isNotEmpty == true
              ? _preferredSaveDirectory!.trim()
              : await dirService.getDefaultQuickDropDirectory();
      final target = await dirService.prepareTransferDestination(preferred);
      return (
        displayPath: target.displayPath,
        serverWritePath: target.serverWritePath,
        target: target,
      );
    }

    final baseDir =
        await getDownloadsDirectory() ??
        await getApplicationDocumentsDirectory();
    final fallbackPath = p.join(baseDir.path, 'QuickDrop');
    await Directory(fallbackPath).create(recursive: true);
    return (
      displayPath: fallbackPath,
      serverWritePath: fallbackPath,
      target: null,
    );
  }

  /// Enqueues an incoming request awaiting approval.
  void enqueueRequest(IncomingTransferRequest request) {
    if (_disposed) return;

    final pendingRequest = request.copyWith(
      status: TransferStatus.awaitingApproval,
    );
    final existingIndex = _queue.indexWhere((item) => item.id == request.id);
    if (existingIndex >= 0) {
      _queue[existingIndex] = pendingRequest;
    } else {
      _queue.add(pendingRequest);
    }
    _promptedRequestIds.remove(request.id);
    _notifySafely();
  }

  /// Accepts a pending transfer request and transitions it to transferring.
  void acceptRequest(String requestId) {
    if (_disposed) return;

    final index = _queue.indexWhere((item) => item.id == requestId);
    if (index < 0) return;

    _promptedRequestIds.add(requestId);
    _queue[index] = _queue[index].copyWith(
      status: TransferStatus.transferring,
    );
    final completer = _pendingDecisions.remove(requestId);
    if (completer != null && !completer.isCompleted) {
      completer.complete(true);
    }
    _notifySafely();
  }

  /// Declines a pending transfer request and marks it as cancelled.
  void declineRequest(String requestId) {
    if (_disposed) return;

    final index = _queue.indexWhere((item) => item.id == requestId);
    if (index < 0) return;

    _promptedRequestIds.add(requestId);
    _queue[index] = _queue[index].copyWith(status: TransferStatus.cancelled);
    final completer = _pendingDecisions.remove(requestId);
    if (completer != null && !completer.isCompleted) {
      completer.complete(false);
    }
    _notifySafely();
  }

  /// Marks a request dialog as dismissed without changing its approval status.
  void dismissPrompt(String requestId) {
    if (_disposed) return;
    if (_promptedRequestIds.add(requestId)) {
      _notifySafely();
    }
  }

  /// Updates the transfer progress (`0.0` to `1.0`) for [requestId].
  void updateProgress(String requestId, double progress) {
    if (_disposed) return;

    final index = _queue.indexWhere((item) => item.id == requestId);
    if (index < 0) return;

    final previous = _queue[index].progress;
    final clamped = progress.clamp(0.0, 1.0).toDouble();
    if (previous == clamped) return;

    final percentChanged =
        (clamped * 100).round() != (previous * 100).round();
    final isBoundary = clamped == 0.0 || clamped == 1.0;
    if (!isBoundary && !percentChanged && (clamped - previous).abs() < 0.005) {
      return;
    }

    _queue[index] = _queue[index].copyWith(progress: clamped);
    _notifySafely();
  }

  /// Updates the lifecycle [status] and optional [savedPath] for [requestId].
  void updateStatus(
    String requestId,
    TransferStatus status, {
    String? savedPath,
  }) {
    if (_disposed) return;

    final index = _queue.indexWhere((item) => item.id == requestId);
    if (index < 0) return;

    if (status != TransferStatus.awaitingApproval) {
      _promptedRequestIds.add(requestId);
    }

    final resolvedSavedPath =
        savedPath?.trim().isNotEmpty == true
            ? savedPath!.trim()
            : (status == TransferStatus.completed
                ? (_queue[index].savedPath ?? activeSaveDirectory)
                : _queue[index].savedPath);

    _queue[index] = _queue[index].copyWith(
      status: status,
      progress: status == TransferStatus.completed ? 1.0 : null,
      savedPath: resolvedSavedPath,
    );
    _notifySafely();
  }

  /// Removes all completed, cancelled, and failed requests from the queue.
  void clearFinished() {
    if (_disposed) return;

    final before = _queue.length;
    _queue.removeWhere(_isFinished);
    if (_queue.length != before) {
      final remainingIds = _queue.map((item) => item.id).toSet();
      _promptedRequestIds.retainAll(remainingIds);
      _notifySafely();
    }
  }

  void _cancelPendingDecisions() {
    final pending = _pendingDecisions.values.toList();
    _pendingDecisions.clear();
    for (final completer in pending) {
      if (!completer.isCompleted) {
        completer.complete(false);
      }
    }
  }

  void _detachSettings() {
    final settings = _boundSettings;
    final listener = _settingsListener;
    if (settings != null && listener != null) {
      settings.removeListener(listener);
    }
    _boundSettings = null;
    _settingsListener = null;
  }

  static bool _isFinished(IncomingTransferRequest request) =>
      _isFinishedStatus(request.status);

  static bool _isFinishedStatus(TransferStatus status) {
    return status == TransferStatus.completed ||
        status == TransferStatus.cancelled ||
        status == TransferStatus.failed;
  }

  void _notifySafely() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _detachSettings();
    _cancelPendingDecisions();
    final server = _transferServer;
    if (server != null && server.isRunning) {
      server.stop();
    }
    super.dispose();
  }
}
