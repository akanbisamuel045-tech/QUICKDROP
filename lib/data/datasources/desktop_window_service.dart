import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:window_manager/window_manager.dart';

/// Abstraction for configuring native desktop window chrome and dimensions.
abstract class DesktopWindowService {
  /// Applies initial window size, minimum size, centering, and title.
  Future<void> configureWindow();
}

/// [DesktopWindowService] backed by `window_manager` on Windows and macOS.
class WindowManagerDesktopService implements DesktopWindowService {
  const WindowManagerDesktopService();

  static const Size initialSize = Size(960, 680);
  static const Size minimumSize = Size(640, 520);
  static const String windowTitle = 'QuickDrop';

  @override
  Future<void> configureWindow() async {
    if (kIsWeb || !(Platform.isWindows || Platform.isMacOS)) return;

    try {
      await windowManager.ensureInitialized();
      final isMacOS = Platform.isMacOS;
      final options = WindowOptions(
        size: initialSize,
        minimumSize: minimumSize,
        center: true,
        title: windowTitle,
        titleBarStyle: isMacOS ? TitleBarStyle.hidden : TitleBarStyle.normal,
        windowButtonVisibility: true,
      );
      await windowManager.waitUntilReadyToShow(options, () async {
        await windowManager.show();
        await windowManager.focus();
      });
    } catch (_) {
      // Safely ignore in headless test or unsupported desktop environments.
    }
  }
}

