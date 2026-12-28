import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Resolved destination instructing the server where to stream incoming files
/// and whether post-write Android MediaStore export is required.
class SaveDirectoryTarget {
  final String displayPath;
  final String serverWritePath;
  final bool useAndroidMediaStore;
  final String? mediaStoreBaseRelativePath;

  const SaveDirectoryTarget({
    required this.displayPath,
    required this.serverWritePath,
    required this.useAndroidMediaStore,
    this.mediaStoreBaseRelativePath,
  });

  @override
  String toString() {
    return 'SaveDirectoryTarget('
        'displayPath: $displayPath, '
        'serverWritePath: $serverWritePath, '
        'useAndroidMediaStore: $useAndroidMediaStore, '
        'mediaStoreBaseRelativePath: $mediaStoreBaseRelativePath'
        ')';
  }
}

/// Manages QuickDrop's default `Downloads/QuickDrop` folder, custom path
/// validation, and Android Scoped Storage MediaStore export.
abstract class DownloadDirectoryService {
  /// Returns (and attempts to create) the default `QuickDrop` save directory.
  Future<String> getDefaultQuickDropDirectory();

  /// Prepares the server write path and finalization strategy for [preferredDirectory].
  Future<SaveDirectoryTarget> prepareTransferDestination(
    String preferredDirectory,
  );

  /// Finalizes a saved file or extracted directory (e.g., exporting from staging
  /// to Android MediaStore or notifying MediaScanner) and returns its final path.
  Future<String> finalizeSavedItem({
    required String savedPath,
    required bool isDirectory,
    required SaveDirectoryTarget target,
  });

  /// Validates whether [path] can be used as a save folder.
  ///
  /// Returns `null` if valid, or a user-friendly error message otherwise.
  Future<String?> validateCustomDirectory(String path);
}

/// Default platform implementation of [DownloadDirectoryService].
class PlatformDownloadDirectoryService implements DownloadDirectoryService {
  static const String folderName = 'QuickDrop';
  static const String androidFallbackQuickDropDir =
      '/storage/emulated/0/Download/$folderName';
  static const MethodChannel _channel = MethodChannel(
    'com.quickdrop.quickdrop/platform',
  );

  final bool? _isAndroidOverride;
  final bool? _isIosOverride;
  final Future<Directory> Function()? _downloadsDirResolver;
  final Future<Directory> Function()? _documentsDirResolver;
  final Future<Directory> Function()? _supportDirResolver;
  final Future<bool> Function(String path)? _directWriteProbeOverride;
  final Future<String?> Function()? _androidDefaultDirOverride;
  final Future<String?> Function({
    required String sourcePath,
    required String relativeDir,
    required String fileName,
    String? mimeType,
  })?
  _mediaStoreExporterOverride;
  final Future<void> Function(String path)? _mediaScannerOverride;

  const PlatformDownloadDirectoryService({
    bool? isAndroidOverride,
    bool? isIosOverride,
    Future<Directory> Function()? downloadsDirResolver,
    Future<Directory> Function()? documentsDirResolver,
    Future<Directory> Function()? supportDirResolver,
    Future<bool> Function(String path)? directWriteProbeOverride,
    Future<String?> Function()? androidDefaultDirOverride,
    Future<String?> Function({
      required String sourcePath,
      required String relativeDir,
      required String fileName,
      String? mimeType,
    })?
    mediaStoreExporterOverride,
    Future<void> Function(String path)? mediaScannerOverride,
  }) : _isAndroidOverride = isAndroidOverride,
       _isIosOverride = isIosOverride,
       _downloadsDirResolver = downloadsDirResolver,
       _documentsDirResolver = documentsDirResolver,
       _supportDirResolver = supportDirResolver,
       _directWriteProbeOverride = directWriteProbeOverride,
       _androidDefaultDirOverride = androidDefaultDirOverride,
       _mediaStoreExporterOverride = mediaStoreExporterOverride,
       _mediaScannerOverride = mediaScannerOverride;

  bool get _isAndroid =>
      _isAndroidOverride ??
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  bool get _isIos =>
      _isIosOverride ??
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS);

  /// Extracts a MediaStore-compatible relative path (e.g., `Download/QuickDrop`
  /// or `Documents/MyFolder`) from an Android shared-storage absolute path.
  ///
  /// Returns `null` if [rawPath] is not inside Download or Documents.
  static String? extractAndroidMediaStoreRelativePath(String rawPath) {
    final normalized = rawPath
        .replaceAll('\\', '/')
        .replaceAll(RegExp(r'/+$'), '');
    if (normalized.isEmpty) return null;

    const prefixes = <(String, String)>[
      ('/storage/emulated/0/Download', 'Download'),
      ('/sdcard/Download', 'Download'),
      ('/storage/emulated/0/Documents', 'Documents'),
      ('/sdcard/Documents', 'Documents'),
    ];

    for (final (prefix, rootName) in prefixes) {
      if (normalized == prefix) {
        return rootName;
      }
      if (normalized.startsWith('$prefix/')) {
        final suffix = normalized.substring(prefix.length + 1);
        final segments =
            suffix
                .split('/')
                .where(
                  (segment) =>
                      segment.isNotEmpty && segment != '.' && segment != '..',
                )
                .toList();
        return segments.isEmpty ? rootName : '$rootName/${segments.join('/')}';
      }
    }

    return null;
  }

  @override
  Future<String> getDefaultQuickDropDirectory() async {
    if (_isAndroid) {
      try {
        final path =
            _androidDefaultDirOverride != null
                ? await _androidDefaultDirOverride()
                : await _channel.invokeMethod<String>('getDefaultQuickDropDir');
        final cleaned = path?.trim();
        if (cleaned != null && cleaned.isNotEmpty) {
          return cleaned;
        }
      } on MissingPluginException {
        // Use standard public Download/QuickDrop fallback.
      } on PlatformException {
        // Use standard public Download/QuickDrop fallback.
      }
      return androidFallbackQuickDropDir;
    }

    if (_isIos) {
      final docsDir =
          await (_documentsDirResolver?.call() ??
              getApplicationDocumentsDirectory());
      final targetPath = p.join(docsDir.path, folderName);
      await Directory(targetPath).create(recursive: true);
      return targetPath;
    }

    Directory? baseDir;
    if (_downloadsDirResolver != null) {
      baseDir = await _downloadsDirResolver();
    } else {
      baseDir =
          await getDownloadsDirectory() ??
          await (_documentsDirResolver?.call() ??
              getApplicationDocumentsDirectory());
    }
    final targetPath = p.join(baseDir.path, folderName);
    await Directory(targetPath).create(recursive: true);
    return targetPath;
  }

  @override
  Future<SaveDirectoryTarget> prepareTransferDestination(
    String preferredDirectory,
  ) async {
    final cleaned = preferredDirectory.trim();
    if (_isAndroid) {
      final canWriteDirectly = await _canWriteDirectly(cleaned);
      final relativePath = extractAndroidMediaStoreRelativePath(cleaned);

      if (!canWriteDirectly && relativePath != null) {
        final supportDir =
            await (_supportDirResolver?.call() ??
                getApplicationSupportDirectory());
        final stagingDir = Directory(p.join(supportDir.path, 'incoming_staging'));
        await stagingDir.create(recursive: true);
        return SaveDirectoryTarget(
          displayPath: cleaned,
          serverWritePath: stagingDir.path,
          useAndroidMediaStore: true,
          mediaStoreBaseRelativePath: relativePath,
        );
      }
    }

    await Directory(cleaned).create(recursive: true);
    return SaveDirectoryTarget(
      displayPath: cleaned,
      serverWritePath: cleaned,
      useAndroidMediaStore: false,
    );
  }

  @override
  Future<String> finalizeSavedItem({
    required String savedPath,
    required bool isDirectory,
    required SaveDirectoryTarget target,
  }) async {
    if (!target.useAndroidMediaStore) {
      if (_isAndroid) {
        await _scanSavedPath(savedPath, isDirectory: isDirectory);
      }
      return savedPath;
    }

    final baseRelativeDir = target.mediaStoreBaseRelativePath;
    if (baseRelativeDir == null || baseRelativeDir.isEmpty) {
      return savedPath;
    }

    if (!isDirectory) {
      final file = File(savedPath);
      try {
        final exportedPath = await _exportFileToMediaStore(
          sourcePath: savedPath,
          relativeDir: baseRelativeDir,
          fileName: p.basename(savedPath),
          mimeType: _inferMimeType(savedPath),
        );
        return exportedPath ?? p.join(target.displayPath, p.basename(savedPath));
      } finally {
        try {
          if (await file.exists()) {
            await file.delete();
          }
        } catch (_) {}
      }
    }

    final stagedDir = Directory(savedPath);
    final rootFolderName = p.basename(savedPath);
    try {
      await for (final entity in stagedDir.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File) continue;
        final relativeFromRoot = p
            .relative(entity.path, from: stagedDir.path)
            .replaceAll('\\', '/');
        final relativeParent = p.posix.dirname(relativeFromRoot);
        final mediaStoreDir =
            relativeParent == '.' || relativeParent.isEmpty
                ? '$baseRelativeDir/$rootFolderName'
                : '$baseRelativeDir/$rootFolderName/$relativeParent';

        await _exportFileToMediaStore(
          sourcePath: entity.path,
          relativeDir: mediaStoreDir,
          fileName: p.basename(entity.path),
          mimeType: _inferMimeType(entity.path),
        );
      }
      return p.join(target.displayPath, rootFolderName);
    } finally {
      try {
        if (await stagedDir.exists()) {
          await stagedDir.delete(recursive: true);
        }
      } catch (_) {}
    }
  }

  @override
  Future<String?> validateCustomDirectory(String path) async {
    final cleaned = path.trim();
    if (cleaned.isEmpty) {
      return 'Please select a valid folder.';
    }

    if (await _canWriteDirectly(cleaned)) {
      return null;
    }

    if (_isAndroid && extractAndroidMediaStoreRelativePath(cleaned) != null) {
      return null;
    }

    return 'QuickDrop cannot write to this folder due to OS storage permissions. '
        'Choose a folder inside Downloads or Documents.';
  }

  Future<bool> _canWriteDirectly(String dirPath) async {
    if (_directWriteProbeOverride != null) {
      return _directWriteProbeOverride(dirPath);
    }

    try {
      final dir = Directory(dirPath);
      await dir.create(recursive: true);
      final probeFile = File(
        p.join(
          dir.path,
          '.quickdrop_write_probe_${DateTime.now().microsecondsSinceEpoch}',
        ),
      );
      await probeFile.writeAsString('', flush: true);
      await probeFile.delete();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<String?> _exportFileToMediaStore({
    required String sourcePath,
    required String relativeDir,
    required String fileName,
    String? mimeType,
  }) {
    if (_mediaStoreExporterOverride != null) {
      return _mediaStoreExporterOverride(
        sourcePath: sourcePath,
        relativeDir: relativeDir,
        fileName: fileName,
        mimeType: mimeType,
      );
    }
    return _channel.invokeMethod<String>(
      'exportToMediaStore',
      <String, dynamic>{
        'sourcePath': sourcePath,
        'relativeDir': relativeDir,
        'fileName': fileName,
        'mimeType': mimeType,
      },
    );
  }

  Future<void> _scanSavedPath(
    String savedPath, {
    required bool isDirectory,
  }) async {
    try {
      if (!isDirectory) {
        await _invokeScanFile(savedPath);
        return;
      }
      final dir = Directory(savedPath);
      if (!await dir.exists()) return;
      await for (final entity in dir.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is File) {
          await _invokeScanFile(entity.path);
        }
      }
    } catch (_) {
      // Best-effort MediaScanner notification only.
    }
  }

  Future<void> _invokeScanFile(String path) async {
    if (_mediaScannerOverride != null) {
      await _mediaScannerOverride(path);
      return;
    }
    try {
      await _channel.invokeMethod<bool>(
        'scanFile',
        <String, dynamic>{'path': path},
      );
    } catch (_) {}
  }

  static String? _inferMimeType(String fileName) {
    final dotIndex = fileName.lastIndexOf('.');
    if (dotIndex < 0 || dotIndex == fileName.length - 1) return null;

    final ext = fileName.substring(dotIndex + 1).toLowerCase();
    return switch (ext) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'gif' => 'image/gif',
      'webp' => 'image/webp',
      'svg' => 'image/svg+xml',
      'pdf' => 'application/pdf',
      'txt' || 'md' || 'log' => 'text/plain',
      'json' => 'application/json',
      'csv' => 'text/csv',
      'zip' => 'application/zip',
      'mp3' => 'audio/mpeg',
      'wav' => 'audio/wav',
      'mp4' => 'video/mp4',
      'mov' => 'video/quicktime',
      _ => 'application/octet-stream',
    };
  }
}

