/// Theme mode preference persisted in [AppSettings].
enum AppThemePreference { system, light, dark }

/// Immutable user preferences for QuickDrop (pure Dart, no Flutter imports).
class AppSettings {
  static const int defaultServerPort = 53317;

  final String? customDeviceName;
  final String? customSavePath;
  final AppThemePreference themePreference;
  final bool autoAcceptTransfers;
  final bool keepScreenAwake;
  final bool autoStartReceiving;
  final int serverPort;
  final String? persistedDeviceId;

  const AppSettings({
    this.customDeviceName,
    this.customSavePath,
    this.themePreference = AppThemePreference.system,
    this.autoAcceptTransfers = false,
    this.keepScreenAwake = true,
    this.autoStartReceiving = false,
    this.serverPort = defaultServerPort,
    this.persistedDeviceId,
  });

  AppSettings copyWith({
    String? customDeviceName,
    bool clearCustomDeviceName = false,
    String? customSavePath,
    bool clearCustomSavePath = false,
    AppThemePreference? themePreference,
    bool? autoAcceptTransfers,
    bool? keepScreenAwake,
    bool? autoStartReceiving,
    int? serverPort,
    String? persistedDeviceId,
  }) {
    return AppSettings(
      customDeviceName:
          clearCustomDeviceName
              ? null
              : (customDeviceName ?? this.customDeviceName),
      customSavePath:
          clearCustomSavePath ? null : (customSavePath ?? this.customSavePath),
      themePreference: themePreference ?? this.themePreference,
      autoAcceptTransfers: autoAcceptTransfers ?? this.autoAcceptTransfers,
      keepScreenAwake: keepScreenAwake ?? this.keepScreenAwake,
      autoStartReceiving: autoStartReceiving ?? this.autoStartReceiving,
      serverPort: serverPort ?? this.serverPort,
      persistedDeviceId: persistedDeviceId ?? this.persistedDeviceId,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AppSettings &&
        other.customDeviceName == customDeviceName &&
        other.customSavePath == customSavePath &&
        other.themePreference == themePreference &&
        other.autoAcceptTransfers == autoAcceptTransfers &&
        other.keepScreenAwake == keepScreenAwake &&
        other.autoStartReceiving == autoStartReceiving &&
        other.serverPort == serverPort &&
        other.persistedDeviceId == persistedDeviceId;
  }

  @override
  int get hashCode => Object.hash(
    customDeviceName,
    customSavePath,
    themePreference,
    autoAcceptTransfers,
    keepScreenAwake,
    autoStartReceiving,
    serverPort,
    persistedDeviceId,
  );

  @override
  String toString() {
    return 'AppSettings('
        'customDeviceName: $customDeviceName, '
        'customSavePath: $customSavePath, '
        'themePreference: $themePreference, '
        'autoAcceptTransfers: $autoAcceptTransfers, '
        'keepScreenAwake: $keepScreenAwake, '
        'autoStartReceiving: $autoStartReceiving, '
        'serverPort: $serverPort, '
        'persistedDeviceId: $persistedDeviceId'
        ')';
  }
}

