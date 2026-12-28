import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:quickdrop/domain/entities/app_settings.dart';

/// Persistence contract for QuickDrop user preferences.
abstract class SettingsStorageService {
  /// Loads persisted settings, returning defaults when missing or unreadable.
  Future<AppSettings> load();

  /// Persists [settings] durably.
  Future<void> save(AppSettings settings);
}

/// JSON-file implementation storing `quickdrop_settings.json` in app support storage.
class JsonFileSettingsStorageService implements SettingsStorageService {
  static const String fileName = 'quickdrop_settings.json';

  final Future<Directory> Function()? _directoryResolver;

  const JsonFileSettingsStorageService({
    Future<Directory> Function()? directoryResolver,
  }) : _directoryResolver = directoryResolver;

  Future<File> _resolveFile() async {
    final dir =
        await (_directoryResolver?.call() ?? getApplicationSupportDirectory());
    await dir.create(recursive: true);
    return File(p.join(dir.path, fileName));
  }

  @override
  Future<AppSettings> load() async {
    try {
      final file = await _resolveFile();
      if (!await file.exists()) {
        return const AppSettings();
      }
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return const AppSettings();
      }
      return _fromJson(decoded);
    } catch (_) {
      return const AppSettings();
    }
  }

  @override
  Future<void> save(AppSettings settings) async {
    final file = await _resolveFile();
    final encoded = jsonEncode(_toJson(settings));
    await file.writeAsString(encoded, flush: true);
  }

  static Map<String, dynamic> _toJson(AppSettings settings) {
    return <String, dynamic>{
      'customDeviceName': settings.customDeviceName,
      'customSavePath': settings.customSavePath,
      'themePreference': settings.themePreference.name,
      'autoAcceptTransfers': settings.autoAcceptTransfers,
      'keepScreenAwake': settings.keepScreenAwake,
      'autoStartReceiving': settings.autoStartReceiving,
      'serverPort': settings.serverPort,
      'persistedDeviceId': settings.persistedDeviceId,
    };
  }

  static AppSettings _fromJson(Map<String, dynamic> json) {
    final rawTheme = json['themePreference'] as String?;
    final theme = switch (rawTheme) {
      'light' => AppThemePreference.light,
      'dark' => AppThemePreference.dark,
      _ => AppThemePreference.system,
    };

    final rawPort = json['serverPort'];
    final port =
        rawPort is int && rawPort >= 1024 && rawPort <= 65535
            ? rawPort
            : AppSettings.defaultServerPort;

    final rawDeviceName = (json['customDeviceName'] as String?)?.trim();
    final rawSavePath = (json['customSavePath'] as String?)?.trim();
    final rawDeviceId = (json['persistedDeviceId'] as String?)?.trim();

    return AppSettings(
      customDeviceName:
          rawDeviceName != null && rawDeviceName.isNotEmpty
              ? rawDeviceName
              : null,
      customSavePath:
          rawSavePath != null && rawSavePath.isNotEmpty ? rawSavePath : null,
      themePreference: theme,
      autoAcceptTransfers: json['autoAcceptTransfers'] as bool? ?? false,
      keepScreenAwake: json['keepScreenAwake'] as bool? ?? true,
      autoStartReceiving: json['autoStartReceiving'] as bool? ?? false,
      serverPort: port,
      persistedDeviceId:
          rawDeviceId != null && rawDeviceId.isNotEmpty ? rawDeviceId : null,
    );
  }
}

/// In-memory [SettingsStorageService] useful for tests and ephemeral sessions.
class InMemorySettingsStorageService implements SettingsStorageService {
  AppSettings _settings;

  InMemorySettingsStorageService([
    AppSettings initial = const AppSettings(),
  ]) : _settings = initial;

  @override
  Future<AppSettings> load() async => _settings;

  @override
  Future<void> save(AppSettings settings) async {
    _settings = settings;
  }
}

