import 'package:flutter/foundation.dart';
import 'package:quickdrop/data/datasources/file_picker_datasource.dart';
import 'package:quickdrop/domain/entities/discovered_device.dart';
import 'package:quickdrop/domain/entities/pairing_payload.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';
import 'package:quickdrop/domain/repositories/transfer_repository.dart';
import 'package:quickdrop/presentation/providers/discovery_provider.dart';

/// UI state manager for selecting files/folders, picking a peer, and sending.
class SenderProvider extends ChangeNotifier {
  final FilePickerDatasource _filePickerDatasource;
  final TransferClientRepository? _transferClient;
  final List<TransferItem> _selectedItems = <TransferItem>[];

  DiscoveredDevice? _selectedTarget;
  bool _isManualTarget = false;
  bool _isPicking = false;
  bool _isPreparingFolders = false;
  String? _errorMessage;
  TransferStatus _transferStatus = TransferStatus.pending;
  double _transferProgress = 0.0;
  String? _transferError;
  TransferSecurityException? _lastSecurityException;
  bool _disposed = false;

  DiscoveryProvider? _boundDiscovery;
  VoidCallback? _discoveryListener;

  SenderProvider({
    required FilePickerDatasource filePickerDatasource,
    TransferClientRepository? transferClient,
  }) : _filePickerDatasource = filePickerDatasource,
       _transferClient = transferClient;

  /// Currently queued files and folders to send.
  List<TransferItem> get selectedItems =>
      List<TransferItem>.unmodifiable(_selectedItems);

  /// Currently selected recipient peer, if any.
  DiscoveredDevice? get selectedTarget => _selectedTarget;

  /// Whether [selectedTarget] was paired manually/via QR (not via mDNS).
  bool get isManualTarget => _isManualTarget;

  /// Combined byte size of all selected items.
  int get totalSizeBytes =>
      _selectedItems.fold<int>(0, (sum, item) => sum + item.sizeBytes);

  /// Current lifecycle state of the active or most recent send operation.
  TransferStatus get transferStatus => _transferStatus;

  /// Current upload progress in `[0.0, 1.0]`.
  double get transferProgress => _transferProgress;

  /// Error message from the most recent failed transfer, if any.
  String? get transferError => _transferError;

  /// Typed security error from the most recent attempt, if any.
  TransferSecurityException? get lastSecurityException =>
      _lastSecurityException;

  /// Whether folders are currently being compressed before transfer begins.
  bool get isPreparingFolders => _isPreparingFolders;

  /// Whether a transfer is preparing folders, waiting for approval, or uploading.
  bool get isTransferring =>
      _isPreparingFolders ||
      _transferStatus == TransferStatus.awaitingApproval ||
      _transferStatus == TransferStatus.transferring;

  /// Whether a send action can currently be initiated.
  bool get canSend =>
      _selectedItems.isNotEmpty && _selectedTarget != null && !isTransferring;

  /// Whether a file or directory picker dialog is currently active.
  bool get isPicking => _isPicking;

  /// Last file selection error message, if any.
  String? get errorMessage => _errorMessage;

  /// Binds to [discovery] so [selectedTarget] stays synced outside build.
  void bindDiscovery(DiscoveryProvider discovery) {
    if (identical(_boundDiscovery, discovery)) return;

    _detachDiscovery();
    _boundDiscovery = discovery;
    _discoveryListener = () {
      syncDiscoveredDevices(discovery.devices);
    };
    discovery.addListener(_discoveryListener!);
    _syncTarget(discovery.devices, notify: false);
  }

  /// Sends the currently selected items to [selectedTarget] via HTTPS/HTTP.
  Future<void> sendSelectedItems(
    DiscoveredDevice localDevice, {
    String? pin,
  }) async {
    final target = _selectedTarget;
    final client = _transferClient;
    if (_disposed || target == null || _selectedItems.isEmpty || isTransferring) {
      return;
    }

    if (client == null) {
      _transferStatus = TransferStatus.failed;
      _transferError = 'Transfer client is not configured';
      _lastSecurityException = null;
      _notifySafely();
      return;
    }

    final hasDirectories = _selectedItems.any((item) => item.isDirectory);
    _transferError = null;
    _lastSecurityException = null;
    _transferProgress = 0.0;
    _isPreparingFolders = hasDirectories;
    _transferStatus =
        hasDirectories
            ? TransferStatus.pending
            : TransferStatus.awaitingApproval;
    _notifySafely();

    try {
      await client.sendFiles(
        target: target,
        sender: localDevice,
        items: List<TransferItem>.unmodifiable(_selectedItems),
        pin: pin,
        onProgress: (progress) {
          if (_disposed) return;
          _isPreparingFolders = false;
          _transferProgress = progress.fraction;
          _notifySafely();
        },
        onStatusChanged: (status) {
          if (_disposed) return;
          _isPreparingFolders = false;
          _transferStatus = status;
          if (status == TransferStatus.completed) {
            _transferProgress = 1.0;
          }
          _notifySafely();
        },
      );
    } on TransferSecurityException catch (error) {
      if (_disposed) return;
      _isPreparingFolders = false;
      _lastSecurityException = error;
      _transferStatus = TransferStatus.failed;
      _transferError = error.message;
      _notifySafely();
    } catch (error) {
      if (_disposed) return;
      _isPreparingFolders = false;
      _lastSecurityException = null;
      _transferStatus = TransferStatus.failed;
      _transferError = error.toString();
      _notifySafely();
    } finally {
      _isPreparingFolders = false;
    }
  }

  /// Opens the multi-file picker and appends any newly selected files.
  Future<void> addFiles() async {
    if (_disposed || _isPicking) return;

    _isPicking = true;
    _errorMessage = null;
    _notifySafely();

    try {
      final picked = await _filePickerDatasource.pickFiles();
      if (_disposed) return;

      final existingPaths = _selectedItems.map((item) => item.path).toSet();
      for (final item in picked) {
        if (existingPaths.add(item.path)) {
          _selectedItems.add(item);
        }
      }
    } catch (error) {
      if (_disposed) return;
      _errorMessage = 'Could not pick files: $error';
    } finally {
      _isPicking = false;
      _notifySafely();
    }
  }

  /// Opens the folder picker and appends the selected folder if not already queued.
  Future<void> addFolder() async {
    if (_disposed || _isPicking) return;

    _isPicking = true;
    _errorMessage = null;
    _notifySafely();

    try {
      final folder = await _filePickerDatasource.pickDirectory();
      if (_disposed || folder == null) return;

      final alreadyAdded = _selectedItems.any(
        (item) => item.path == folder.path,
      );
      if (!alreadyAdded) {
        _selectedItems.add(folder);
      }
    } catch (error) {
      if (_disposed) return;
      _errorMessage = 'Could not pick folder: $error';
    } finally {
      _isPicking = false;
      _notifySafely();
    }
  }

  /// Converts dropped filesystem [paths] to items, deduplicates by path,
  /// appends any new items, and returns the count added.
  Future<int> addDroppedPaths(List<String> paths) async {
    if (_disposed || paths.isEmpty) return 0;

    _errorMessage = null;
    try {
      final resolved = await _filePickerDatasource.itemsFromPaths(paths);
      if (_disposed || resolved.isEmpty) return 0;

      final existingPaths = _selectedItems.map((item) => item.path).toSet();
      var addedCount = 0;
      for (final item in resolved) {
        if (existingPaths.add(item.path)) {
          _selectedItems.add(item);
          addedCount++;
        }
      }

      if (addedCount > 0) {
        _notifySafely();
      }
      return addedCount;
    } catch (error) {
      if (_disposed) return 0;
      _errorMessage = 'Could not add dropped items: $error';
      _notifySafely();
      return 0;
    }
  }

  /// Removes the item matching [itemId] from the queue.
  void removeItem(String itemId) {
    final initialLength = _selectedItems.length;
    _selectedItems.removeWhere((item) => item.id == itemId);
    if (_selectedItems.length != initialLength) {
      _notifySafely();
    }
  }

  /// Clears all selected files and folders.
  void clearItems() {
    if (_selectedItems.isEmpty) return;
    _selectedItems.clear();
    _notifySafely();
  }

  /// Connects to a peer from a QR code or manual direct-connect [payload].
  void connectFromPairingPayload(PairingPayload payload) {
    _selectedTarget = payload.device;
    _isManualTarget = true;
    _notifySafely();
  }

  /// Selects [device] as the transfer target, or clears selection when `null`.
  void selectTarget(DiscoveredDevice? device) {
    if (_selectedTarget == device && !_isManualTarget) return;
    _selectedTarget = device;
    _isManualTarget = false;
    _notifySafely();
  }

  /// Toggles selection of [device].
  void toggleTarget(DiscoveredDevice device) {
    if (_selectedTarget?.id == device.id) {
      selectTarget(null);
    } else {
      selectTarget(device);
    }
  }

  /// Clears [selectedTarget] if it is no longer present in [availableDevices],
  /// or refreshes its metadata if it was updated. Manual/QR targets are kept.
  void syncDiscoveredDevices(List<DiscoveredDevice> availableDevices) {
    _syncTarget(availableDevices, notify: true);
  }

  void _syncTarget(
    List<DiscoveredDevice> availableDevices, {
    required bool notify,
  }) {
    final current = _selectedTarget;
    if (current == null || _isManualTarget) return;

    DiscoveredDevice? match;
    for (final device in availableDevices) {
      if (device.id == current.id) {
        match = device;
        break;
      }
    }

    if (match == null) {
      _selectedTarget = null;
      if (notify) _notifySafely();
    } else if (match != current) {
      _selectedTarget = match;
      if (notify) _notifySafely();
    }
  }

  void _detachDiscovery() {
    final discovery = _boundDiscovery;
    final listener = _discoveryListener;
    if (discovery != null && listener != null) {
      discovery.removeListener(listener);
    }
    _boundDiscovery = null;
    _discoveryListener = null;
  }

  void _notifySafely() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _detachDiscovery();
    super.dispose();
  }
}
