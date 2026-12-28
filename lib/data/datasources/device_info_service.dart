import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Resolves the operating system's human-readable default device name.
abstract class DeviceInfoService {
  /// Returns the default recognizable name for this device.
  Future<String> getDefaultDeviceName();
}

/// Default [DeviceInfoService] using native platform channels on Android, iOS,
/// and macOS, and hostname inspection on Windows/Linux (or as fallback).
class PlatformDeviceInfoService implements DeviceInfoService {
  static const MethodChannel _channel = MethodChannel(
    'com.quickdrop.quickdrop/platform',
  );

  final Future<String?> Function()? _nativeNameLoader;
  final String Function()? _hostnameLoader;
  final bool? _useNativeChannelOverride;

  const PlatformDeviceInfoService({
    Future<String?> Function()? nativeNameLoader,
    String Function()? hostnameLoader,
    bool? useNativeChannelOverride,
    bool? isMobileOverride,
  }) : _nativeNameLoader = nativeNameLoader,
       _hostnameLoader = hostnameLoader,
       _useNativeChannelOverride = useNativeChannelOverride ?? isMobileOverride;

  @override
  Future<String> getDefaultDeviceName() async {
    final supportsNativeNameChannel =
        _useNativeChannelOverride ??
        (!kIsWeb &&
            (defaultTargetPlatform == TargetPlatform.android ||
                defaultTargetPlatform == TargetPlatform.iOS ||
                defaultTargetPlatform == TargetPlatform.macOS));

    if (supportsNativeNameChannel) {
      try {
        final nativeName =
            _nativeNameLoader != null
                ? await _nativeNameLoader()
                : await _channel.invokeMethod<String>('getDeviceName');
        final cleaned = nativeName?.trim();
        if (cleaned != null && cleaned.isNotEmpty) {
          return cleaned;
        }
      } on MissingPluginException {
        // Fall through to hostname fallback.
      } on PlatformException {
        // Fall through to hostname fallback.
      }
    }

    try {
      final rawHost = _hostnameLoader?.call() ?? Platform.localHostname;
      final cleanedHost = _stripLocalSuffix(rawHost).trim();
      if (cleanedHost.isNotEmpty && cleanedHost.toLowerCase() != 'localhost') {
        return cleanedHost;
      }
    } catch (_) {
      // Fall through to static fallback.
    }

    return 'QuickDrop Device';
  }

  static String _stripLocalSuffix(String host) {
    final trimmed = host.trim();
    if (trimmed.toLowerCase().endsWith('.local')) {
      return trimmed.substring(0, trimmed.length - 6);
    }
    return trimmed;
  }
}
