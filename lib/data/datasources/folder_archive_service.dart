import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

/// Abstraction for compressing directories into temporary ZIP archives and
/// safely extracting received folder archives.
abstract class FolderArchiveService {
  /// Recursively compresses [sourceDir] into a temporary `.zip` file inside [tempDir].
  Future<File> zipDirectory({
    required Directory sourceDir,
    required Directory tempDir,
  });

  /// Safely extracts [zipFile] into a collision-free subdirectory named
  /// [folderName] inside [destinationParentDir], rejecting Zip Slip entries.
  Future<Directory> extractZipSafely({
    required File zipFile,
    required Directory destinationParentDir,
    required String folderName,
  });
}

/// File-backed [FolderArchiveService] implemented with `archive` 4.x.
class ArchiveFolderService implements FolderArchiveService {
  final Uuid _uuid;

  ArchiveFolderService({Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  @override
  Future<File> zipDirectory({
    required Directory sourceDir,
    required Directory tempDir,
  }) async {
    if (!await sourceDir.exists()) {
      throw FileSystemException('Directory not found', sourceDir.path);
    }

    await tempDir.create(recursive: true);
    final zipPath = p.join(tempDir.path, 'quickdrop_dir_${_uuid.v4()}.zip');
    final encoder = ZipFileEncoder();

    try {
      encoder.create(zipPath, level: ZipFileEncoder.gzip);
      await encoder.addDirectory(sourceDir, includeDirName: false);
      await encoder.close();
      return File(zipPath);
    } catch (_) {
      try {
        await encoder.close();
      } catch (_) {}
      final partial = File(zipPath);
      if (await partial.exists()) {
        try {
          await partial.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }

  @override
  Future<Directory> extractZipSafely({
    required File zipFile,
    required Directory destinationParentDir,
    required String folderName,
  }) async {
    await destinationParentDir.create(recursive: true);

    final targetDirPath = _resolveSafeUniqueDirectoryPath(
      destinationParentDir: destinationParentDir.path,
      rawFolderName: folderName,
    );
    final canonicalTargetDir = p.canonicalize(targetDirPath);
    final targetDir = Directory(p.normalize(targetDirPath));

    final inputStream = InputFileStream(zipFile.path);
    Archive? archive;
    var createdTargetDir = false;

    try {
      archive = ZipDecoder().decodeStream(inputStream, throwOnError: true);

      // Pre-validate every entry before creating any files on disk.
      final validatedEntries = <({ArchiveFile entry, String targetPath})>[];
      for (final entry in archive) {
        if (entry.isSymbolicLink) {
          throw FormatException(
            'Refusing to extract symbolic link entry: ${entry.name}',
          );
        }

        final safeEntryPath = _validateAndResolveEntryPath(
          canonicalTargetDir: canonicalTargetDir,
          entryName: entry.name,
        );
        if (safeEntryPath == null) continue;
        validatedEntries.add((entry: entry, targetPath: safeEntryPath));
      }

      await targetDir.create(recursive: true);
      createdTargetDir = true;

      for (final record in validatedEntries) {
        final entry = record.entry;
        final entryTargetPath = record.targetPath;

        if (entry.isDirectory || entry.name.endsWith('/')) {
          await Directory(entryTargetPath).create(recursive: true);
        } else {
          final parentDir = Directory(p.dirname(entryTargetPath));
          if (!await parentDir.exists()) {
            await parentDir.create(recursive: true);
          }

          final output = OutputFileStream(entryTargetPath);
          try {
            entry.writeContent(output);
          } finally {
            await output.close();
          }
        }
      }

      return targetDir;
    } catch (_) {
      if (createdTargetDir) {
        try {
          if (await targetDir.exists()) {
            await targetDir.delete(recursive: true);
          }
        } catch (_) {}
      }
      rethrow;
    } finally {
      archive?.clear();
      await inputStream.close();
    }
  }

  String _resolveSafeUniqueDirectoryPath({
    required String destinationParentDir,
    required String rawFolderName,
  }) {
    final normalizedRaw =
        rawFolderName.replaceAll('\\', '/').replaceAll('\x00', '');
    var safeName = p.posix.basename(normalizedRaw).trim();
    if (safeName.isEmpty || safeName == '.' || safeName == '..') {
      safeName = 'Received Folder';
    }

    final canonicalParent = p.canonicalize(destinationParentDir);
    var attempt = 0;
    while (true) {
      final candidateName =
          attempt == 0 ? safeName : '$safeName ($attempt)';
      final candidatePath = p.join(canonicalParent, candidateName);
      if (!p.isWithin(canonicalParent, p.canonicalize(candidatePath))) {
        throw StateError('Resolved folder path escaped destination directory');
      }
      if (!Directory(candidatePath).existsSync() &&
          !File(candidatePath).existsSync()) {
        return candidatePath;
      }
      attempt++;
    }
  }

  String? _validateAndResolveEntryPath({
    required String canonicalTargetDir,
    required String entryName,
  }) {
    if (entryName.contains('\x00')) {
      throw FormatException('Zip Slip detected: null byte in entry "$entryName"');
    }

    final normalized = entryName.replaceAll('\\', '/');
    if (normalized.isEmpty) return null;

    if (normalized.startsWith('/') ||
        p.posix.isAbsolute(normalized) ||
        p.isAbsolute(normalized) ||
        RegExp(r'^[a-zA-Z]:').hasMatch(normalized)) {
      throw FormatException(
        'Zip Slip detected: absolute path entry "$entryName"',
      );
    }

    final segments = normalized.split('/').where((s) => s.isNotEmpty).toList();
    if (segments.isEmpty) return null;

    for (final segment in segments) {
      if (segment == '..') {
        throw FormatException(
          'Zip Slip detected: path traversal in entry "$entryName"',
        );
      }
    }

    final cleanSegments = segments.where((s) => s != '.').toList();
    if (cleanSegments.isEmpty) return null;

    final resolved = p.normalize(p.joinAll([canonicalTargetDir, ...cleanSegments]));
    if (!p.isWithin(canonicalTargetDir, resolved)) {
      throw FormatException(
        'Zip Slip detected: entry "$entryName" escapes target directory',
      );
    }

    return resolved;
  }
}

