import 'package:flutter/material.dart';
import 'package:quickdrop/core/app_constants.dart';
import 'package:quickdrop/data/datasources/device_info_service.dart';
import 'package:quickdrop/data/datasources/download_directory_service.dart';
import 'package:quickdrop/data/datasources/file_picker_datasource.dart';
import 'package:quickdrop/data/datasources/settings_storage_service.dart';
import 'package:quickdrop/domain/entities/app_settings.dart';
import 'package:uuid/uuid.dart';

/// Manages persistent user preferences, OS device name, and save location.
class SettingsProvider extends ChangeNotifier {
  final SettingsStorageService _storageService;
  final DeviceInfoService _deviceInfoService;
  final DownloadDirectoryService _downloadDirectoryService;
  final FilePickerDatasource _filePickerDatasource;
  final String? _initialDeviceId;
  final String _fallbackDeviceName;

  AppSettings _settings = const AppSettings();
  bool _isInitialized = false;
  Future<void>? _initializeFuture;
  String _defaultDeviceName;
  String _defaultSavePath = '';
  String _deviceId;
  String? _errorMessage;
  bool _disposed = false;

  SettingsProvider({
    required SettingsStorageService storageService,
    required DeviceInfoService deviceInfoService,
    required DownloadDirectoryService downloadDirectoryService,
    required FilePickerDatasource filePickerDatasource,
    String? initialDeviceId,
    String? initialDeviceName,
  }) : _storageService = storageService,
       _deviceInfoService = deviceInfoService,
       _downloadDirectoryService = downloadDirectoryService,
       _filePickerDatasource = filePickerDatasource,
       _initialDeviceId = initialDeviceId,
       _fallbackDeviceName =
           (initialDeviceName?.trim().isNotEmpty == true)
               ? initialDeviceName!.trim()
               : 'QuickDrop Device',
       _defaultDeviceName =
           (initialDeviceName?.trim().isNotEmpty == true)
               ? initialDeviceName!.trim()
               : 'QuickDrop Device',
       _deviceId = initialDeviceId ?? const Uuid().v4();

  /// Current immutable settings snapshot.
  AppSettings get settings => _settings;

  /// Whether [initialize] has completed at least once.
  bool get isInitialized => _isInitialized;

  /// Stable device ID persisted across app launches.
  String get deviceId => _deviceId;

  /// OS-reported default device name.
  String get defaultDeviceName => _defaultDeviceName;

  /// Effective name advertised to nearby peers.
  String get effectiveDeviceName =>
      _settings.customDeviceName?.trim().isNotEmpty == true
          ? _settings.customDeviceName!.trim()
          : _defaultDeviceName;

  /// Whether the user has set a custom device name override.
  bool get hasCustomDeviceName =>
      _settings.customDeviceName?.trim().isNotEmpty == true;

  /// Default platform `Downloads/QuickDrop` (or iOS `Documents/QuickDrop`) path.
  String get defaultSavePath => _defaultSavePath;

  /// Effective folder path where received files are saved.
  String get effectiveSavePath =>
      _settings.customSavePath?.trim().isNotEmpty == true
          ? _settings.customSavePath!.trim()
          : _defaultSavePath;

  /// Whether the user has chosen a custom save folder override.
  bool get hasCustomSavePath =>
      _settings.customSavePath?.trim().isNotEmpty == true;

  /// Selected theme mode preference.
  AppThemePreference get themePreference => _settings.themePreference;

  /// Flutter [ThemeMode] derived from [themePreference].
  ThemeMode get themeMode => switch (_settings.themePreference) {
    AppThemePreference.system => ThemeMode.system,
    AppThemePreference.light => ThemeMode.light,
    AppThemePreference.dark => ThemeMode.dark,
  };

  /// Whether incoming transfers are accepted automatically without prompting.
  bool get autoAcceptTransfers => _settings.autoAcceptTransfers;

  /// Whether the device stays awake during active transfers.
  bool get keepScreenAwake => _settings.keepScreenAwake;

  /// Whether receiving starts automatically when QuickDrop launches.
  bool get autoStartReceiving => _settings.autoStartReceiving;

  /// Configured TCP port for the embedded HTTPS/HTTP server.
  int get serverPort => _settings.serverPort;

  /// Latest validation or persistence error message, if any.
  String? get errorMessage => _errorMessage;

  /// Loads persisted settings and resolves OS defaults (idempotent).
  Future<void> initialize() {
    if (_isInitialized) return Future<void>.value();
    return _initializeFuture ??= _runInitialize();
  }

  Future<void> _runInitialize() async {
    try {
      final loaded = await _storageService.load();
      if (_disposed) return;

      _settings = loaded;
      var needsSave = false;

      if (_initialDeviceId != null && _initialDeviceId.isNotEmpty) {
        _deviceId = _initialDeviceId;
      } else if (loaded.persistedDeviceId != null &&
          loaded.persistedDeviceId!.isNotEmpty) {
        _deviceId = loaded.persistedDeviceId!;
      } else {
        _settings = _settings.copyWith(persistedDeviceId: _deviceId);
        needsSave = true;
      }

      try {
        final resolvedName = await _deviceInfoService.getDefaultDeviceName();
        if (resolvedName.trim().isNotEmpty) {
          _defaultDeviceName = resolvedName.trim();
        }
      } catch (_) {
        _defaultDeviceName = _fallbackDeviceName;
      }

      try {
        _defaultSavePath =
            await _downloadDirectoryService.getDefaultQuickDropDirectory();
      } catch (_) {
        _defaultSavePath = '';
      }

      if (needsSave) {
        await _storageService.save(_settings);
      }

      _isInitialized = true;
      _errorMessage = null;
      _notifySafely();
    } catch (error) {
      _initializeFuture = null;
      if (_disposed) return;
      _errorMessage = 'Could not load settings: $error';
      _notifySafely();
    }
  }

  /// Updates the custom device name, or clears it when empty or equal to default.
  Future<void> setDeviceName(String rawName) async {
    final trimmed = rawName.trim();
    final updated =
        trimmed.isEmpty || trimmed == _defaultDeviceName
            ? _settings.copyWith(clearCustomDeviceName: true)
            : _settings.copyWith(customDeviceName: trimmed);
    await _persist(updated);
  }

  /// Restores the OS default device name.
  Future<void> resetDeviceName() async {
    await _persist(_settings.copyWith(clearCustomDeviceName: true));
  }

  /// Opens the platform folder picker and persists the selected save location.
  Future<bool> pickSaveDirectory() async {
    _errorMessage = null;
    try {
      final picked = await _filePickerDatasource.pickDirectory();
      if (_disposed || picked == null) return false;
      return setSavePath(picked.path);
    } catch (error) {
      if (_disposed) return false;
      _errorMessage = 'Could not select folder: $error';
      _notifySafely();
      return false;
    }
  }

  /// Validates and persists a custom save directory [path].
  Future<bool> setSavePath(String path) async {
    final trimmed = path.trim();
    final validationError =
        await _downloadDirectoryService.validateCustomDirectory(trimmed);
    if (_disposed) return false;

    if (validationError != null) {
      _errorMessage = validationError;
      _notifySafely();
      return false;
    }

    _errorMessage = null;
    await _persist(_settings.copyWith(customSavePath: trimmed));
    return true;
  }

  /// Restores the default `Downloads/QuickDrop` save folder.
  Future<void> resetSavePath() async {
    _errorMessage = null;
    await _persist(_settings.copyWith(clearCustomSavePath: true));
  }

  /// Updates the app theme preference.
  Future<void> setThemePreference(AppThemePreference preference) async {
    if (_settings.themePreference == preference) return;
    await _persist(_settings.copyWith(themePreference: preference));
  }

  /// Toggles automatic acceptance of incoming transfers.
  Future<void> setAutoAcceptTransfers(bool enabled) async {
    if (_settings.autoAcceptTransfers == enabled) return;
    await _persist(_settings.copyWith(autoAcceptTransfers: enabled));
  }

  /// Toggles wakelock retention during active transfers.
  Future<void> setKeepScreenAwake(bool enabled) async {
    if (_settings.keepScreenAwake == enabled) return;
    await _persist(_settings.copyWith(keepScreenAwake: enabled));
  }

  /// Toggles automatic start of receiving when the app launches.
  Future<void> setAutoStartReceiving(bool enabled) async {
    if (_settings.autoStartReceiving == enabled) return;
    await _persist(_settings.copyWith(autoStartReceiving: enabled));
  }

  /// Validates (`1024..65535`) and updates the transfer server TCP port.
  Future<bool> setServerPort(int port) async {
    if (port < 1024 || port > 65535) {
      _errorMessage = 'Port must be between 1024 and 65535.';
      _notifySafely();
      return false;
    }
    _errorMessage = null;
    await _persist(_settings.copyWith(serverPort: port));
    return true;
  }

  /// Clears any displayed settings error message.
  void clearError() {
    if (_errorMessage == null) return;
    _errorMessage = null;
    _notifySafely();
  }

  /// Resets all preferences to defaults while preserving [deviceId].
  Future<void> resetAllSettings() async {
    _errorMessage = null;
    await _persist(
      AppSettings(
        persistedDeviceId: _settings.persistedDeviceId ?? _deviceId,
        serverPort: AppConstants.defaultPort,
      ),
    );
  }

  Future<void> _persist(AppSettings updated) async {
    if (_disposed) return;
    _settings = updated;
    _errorMessage = null;
    _notifySafely();
    try {
      await _storageService.save(updated);
    } catch (error) {
      if (_disposed) return;
      _errorMessage = 'Could not save settings: $error';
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
    super.dispose();
  }
}

