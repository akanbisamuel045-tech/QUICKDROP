import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Opens a received file or folder using the operating system's default handler.
abstract class FileOpenerService {
  /// Opens [path] in the OS default app or file manager.
  ///
  /// Returns `null` on success, or a user-friendly error message on failure.
  Future<String?> openFile(String path, {bool isDirectory = false});
}

/// Cross-platform [FileOpenerService] implementation for Android, iOS, macOS,
/// Windows, and Linux.
class PlatformFileOpenerService implements FileOpenerService {
  static const MethodChannel _channel = MethodChannel(
    'com.quickdrop.quickdrop/platform',
  );

  const PlatformFileOpenerService();

  @override
  Future<String?> openFile(String path, {bool isDirectory = false}) async {
    final cleaned = path.trim();
    if (cleaned.isEmpty) {
      return 'File path is unavailable.';
    }

    if (kIsWeb) {
      return 'Opening local files is not supported on web.';
    }

    try {
      if (Platform.isWindows) {
        final exists =
            isDirectory
                ? await Directory(cleaned).exists()
                : await File(cleaned).exists();
        if (!exists) {
          return 'Could not find the saved item at $cleaned.';
        }
        await Process.start(
          'explorer.exe',
          <String>[cleaned],
          mode: ProcessStartMode.detached,
        );
        return null;
      }

      if (Platform.isMacOS) {
        final exists =
            isDirectory
                ? await Directory(cleaned).exists()
                : await File(cleaned).exists();
        if (!exists) {
          return 'Could not find the saved item at $cleaned.';
        }
        await Process.start(
          'open',
          <String>[cleaned],
          mode: ProcessStartMode.detached,
        );
        return null;
      }

      if (Platform.isLinux) {
        final exists =
            isDirectory
                ? await Directory(cleaned).exists()
                : await File(cleaned).exists();
        if (!exists) {
          return 'Could not find the saved item at $cleaned.';
        }
        await Process.start(
          'xdg-open',
          <String>[cleaned],
          mode: ProcessStartMode.detached,
        );
        return null;
      }

      if (Platform.isAndroid || Platform.isIOS) {
        final opened = await _channel.invokeMethod<bool>(
          'openFile',
          <String, dynamic>{
            'path': cleaned,
            'isDirectory': isDirectory,
          },
        );
        if (opened == false) {
          return 'No app was found to open this item.';
        }
        return null;
      }

      return 'Opening files is not supported on this platform.';
    } on PlatformException catch (error) {
      return error.message ?? 'Could not open the received item.';
    } catch (error) {
      return 'Could not open the received item: $error';
    }
  }
}

