import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';
import 'package:uuid/uuid.dart';

/// Abstraction over platform file and directory selection dialogs and drops.
abstract class FilePickerDatasource {
  /// Opens a multi-file picker dialog and returns selected items.
  ///
  /// Returns an empty list if the user cancels the dialog.
  Future<List<TransferItem>> pickFiles();

  /// Opens a directory picker dialog and returns the selected folder item.
  ///
  /// Returns `null` if the user cancels the dialog.
  Future<TransferItem?> pickDirectory();

  /// Inspects raw filesystem [paths] (e.g., from desktop drag-and-drop) and
  /// returns corresponding [TransferItem]s, safely skipping invalid entries.
  Future<List<TransferItem>> itemsFromPaths(List<String> paths);
}

/// [FilePickerDatasource] implementation backed by `file_picker` 11.x.
class PluginFilePickerDatasource implements FilePickerDatasource {
  final Uuid _uuid;

  PluginFilePickerDatasource({Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  @override
  Future<List<TransferItem>> pickFiles() async {
    final result = await FilePicker.pickFiles(allowMultiple: true);
    if (result == null || result.files.isEmpty) {
      return const <TransferItem>[];
    }

    final items = <TransferItem>[];
    for (final file in result.files) {
      final path = file.path?.trim();
      if (path == null || path.isEmpty) continue;

      items.add(
        TransferItem(
          id: _uuid.v4(),
          name: file.name,
          path: path,
          sizeBytes: file.size < 0 ? 0 : file.size,
          isDirectory: false,
          mimeType: _inferMimeType(file.name),
        ),
      );
    }
    return items;
  }

  @override
  Future<TransferItem?> pickDirectory() async {
    final rawPath = await FilePicker.getDirectoryPath();
    if (rawPath == null) return null;

    final path = rawPath.trim();
    if (path.isEmpty) return null;

    final totalSize = await _computeDirectorySize(Directory(path));

    return TransferItem(
      id: _uuid.v4(),
      name: _extractBasename(path),
      path: path,
      sizeBytes: totalSize,
      isDirectory: true,
      mimeType: null,
    );
  }

  @override
  Future<List<TransferItem>> itemsFromPaths(List<String> paths) async {
    final items = <TransferItem>[];

    for (final rawPath in paths) {
      final path = rawPath.trim();
      if (path.isEmpty) continue;

      try {
        final type = await FileSystemEntity.type(path, followLinks: false);
        if (type == FileSystemEntityType.file) {
          final size = await File(path).length();
          final name = _extractBasename(path);
          items.add(
            TransferItem(
              id: _uuid.v4(),
              name: name,
              path: path,
              sizeBytes: size < 0 ? 0 : size,
              isDirectory: false,
              mimeType: _inferMimeType(name),
            ),
          );
        } else if (type == FileSystemEntityType.directory) {
          final totalSize = await _computeDirectorySize(Directory(path));
          items.add(
            TransferItem(
              id: _uuid.v4(),
              name: _extractBasename(path),
              path: path,
              sizeBytes: totalSize,
              isDirectory: true,
              mimeType: null,
            ),
          );
        }
      } catch (_) {
        // Safely skip missing or unreadable entries.
      }
    }

    return items;
  }

  static Future<int> _computeDirectorySize(Directory directory) async {
    var total = 0;
    try {
      await for (final entity in directory.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is File) {
          try {
            total += await entity.length();
          } catch (_) {
            // Safely ignore unreadable files.
          }
        }
      }
    } catch (_) {
      // Safely ignore unreadable directory entries.
    }
    return total;
  }

  static String _extractBasename(String path) {
    final normalized = path.replaceAll(RegExp(r'[/\\]+$'), '');
    if (normalized.isEmpty) return path;

    final parts = normalized.split(RegExp(r'[/\\]'));
    return parts.isEmpty || parts.last.isEmpty ? path : parts.last;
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
      _ => null,
    };
  }
}
