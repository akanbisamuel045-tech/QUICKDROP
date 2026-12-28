import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:quickdrop/data/datasources/folder_archive_service.dart';
import 'package:quickdrop/data/datasources/tls_certificate_manager.dart';
import 'package:quickdrop/data/models/transfer_dto.dart';
import 'package:quickdrop/domain/entities/discovered_device.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';
import 'package:quickdrop/domain/repositories/transfer_repository.dart';
import 'package:uuid/uuid.dart';

/// Streaming `dart:io` HTTP/HTTPS client with certificate fingerprint pinning
/// and temporary folder zipping for mixed file/folder batches.
class HttpTransferClient implements TransferClientRepository {
  final Uuid _uuid;
  final HttpClient Function() _httpClientFactory;
  final FolderArchiveService _folderArchiveService;
  final Future<Directory> Function() _tempDirectoryResolver;

  HttpTransferClient({
    Uuid? uuid,
    HttpClient Function()? httpClientFactory,
    FolderArchiveService? folderArchiveService,
    Future<Directory> Function()? tempDirectoryResolver,
  }) : _uuid = uuid ?? const Uuid(),
       _httpClientFactory = httpClientFactory ?? HttpClient.new,
       _folderArchiveService = folderArchiveService ?? ArchiveFolderService(),
       _tempDirectoryResolver =
           tempDirectoryResolver ?? (() async => Directory.systemTemp);

  @override
  Future<void> sendFiles({
    required DiscoveredDevice target,
    required DiscoveredDevice sender,
    required List<TransferItem> items,
    String? pin,
    void Function(TransferProgress progress)? onProgress,
    void Function(TransferStatus status)? onStatusChanged,
  }) async {
    if (items.isEmpty) return;

    final useHttps = target.supportedProtocols.contains('https');
    final client = _httpClientFactory();
    final tempZipFiles = <File>[];
    final uploadFilesByItemId = <String, File>{};
    var certificateMismatch = false;
    var emittedTerminalStatus = false;

    if (useHttps) {
      final expectedFingerprint = target.certFingerprint?.trim().toLowerCase();
      client.badCertificateCallback = (cert, host, port) {
        if (expectedFingerprint == null || expectedFingerprint.isEmpty) {
          // Manual "Connect by IP" has no pre-advertised fingerprint (TOFU).
          return true;
        }
        final actualFingerprint =
            TlsCertificateManager.computeFingerprintFromDer(cert.der);
        final matches = _constantTimeEquals(
          actualFingerprint,
          expectedFingerprint,
        );
        if (!matches) {
          certificateMismatch = true;
        }
        return matches;
      };
    }

    Uri buildUri(String path, [Map<String, String>? queryParameters]) {
      final authority = '${target.ipAddress}:${target.port}';
      return useHttps
          ? Uri.https(authority, path, queryParameters)
          : Uri.http(authority, path, queryParameters);
    }

    try {
      final preparedItems = <TransferItem>[];
      var totalBytes = 0;

      for (final item in items) {
        if (item.isDirectory) {
          final sourceDir = Directory(item.path);
          if (!await sourceDir.exists()) {
            throw FileSystemException('Directory not found', item.path);
          }

          final tempDir = await _tempDirectoryResolver();
          final zipFile = await _folderArchiveService.zipDirectory(
            sourceDir: sourceDir,
            tempDir: tempDir,
          );
          tempZipFiles.add(zipFile);

          final zipLength = await zipFile.length();
          totalBytes += zipLength;
          preparedItems.add(
            item.copyWith(sizeBytes: zipLength),
          );
          uploadFilesByItemId[item.id] = zipFile;
        } else {
          final file = File(item.path);
          if (!await file.exists()) {
            throw FileSystemException('File not found', item.path);
          }
          final fileLength = await file.length();
          totalBytes += fileLength;
          preparedItems.add(item.copyWith(sizeBytes: fileLength));
          uploadFilesByItemId[item.id] = file;
        }
      }

      final requestId = _uuid.v4();
      final prepareUri = buildUri('/api/v1/transfer/prepare');

      onStatusChanged?.call(TransferStatus.awaitingApproval);

      final preparePayload = jsonEncode(
        PrepareTransferRequestDto(
          requestId: requestId,
          sender: sender,
          items: preparedItems,
          pin: pin?.trim().isNotEmpty == true ? pin!.trim() : null,
        ).toJson(),
      );
      final prepareBytes = utf8.encode(preparePayload);

      final prepareRequest = await client.postUrl(prepareUri);
      prepareRequest.headers.contentType = ContentType.json;
      prepareRequest.contentLength = prepareBytes.length;
      prepareRequest.add(prepareBytes);

      final prepareResponse = await prepareRequest.close();
      final prepareBody = await utf8.decoder.bind(prepareResponse).join();

      if (prepareResponse.statusCode == HttpStatus.tooManyRequests) {
        throw const RateLimitedException();
      }

      if (prepareResponse.statusCode == HttpStatus.unauthorized) {
        if (pin == null || pin.trim().isEmpty) {
          throw const PinRequiredException();
        }
        throw const InvalidPinException();
      }

      if (prepareResponse.statusCode == HttpStatus.forbidden) {
        onStatusChanged?.call(TransferStatus.cancelled);
        emittedTerminalStatus = true;
        return;
      }

      if (prepareResponse.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Prepare request failed with status ${prepareResponse.statusCode}: $prepareBody',
          uri: prepareUri,
        );
      }

      final decoded = jsonDecode(prepareBody);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Invalid prepare response body');
      }
      final responseDto = PrepareTransferResponseDto.fromJson(decoded);
      if (!responseDto.accepted) {
        onStatusChanged?.call(TransferStatus.cancelled);
        emittedTerminalStatus = true;
        return;
      }

      final sessionToken = responseDto.sessionToken;
      if (sessionToken == null || sessionToken.isEmpty) {
        throw const FormatException('Missing sessionToken in prepare response');
      }

      onStatusChanged?.call(TransferStatus.transferring);

      var bytesSent = 0;
      for (final item in preparedItems) {
        final uploadFile = uploadFilesByItemId[item.id]!;
        final uploadUri = buildUri(
          '/api/v1/transfer/upload',
          <String, String>{
            'requestId': requestId,
            'itemId': item.id,
            'token': sessionToken,
          },
        );

        final uploadRequest = await client.postUrl(uploadUri);
        uploadRequest.headers.contentType = ContentType.binary;
        uploadRequest.contentLength = item.sizeBytes;

        final progressStream = uploadFile.openRead().transform(
          StreamTransformer<List<int>, List<int>>.fromHandlers(
            handleData: (chunk, sink) {
              bytesSent += chunk.length;
              onProgress?.call(
                TransferProgress(
                  requestId: requestId,
                  bytesTransferred: bytesSent,
                  totalBytes: totalBytes,
                ),
              );
              sink.add(chunk);
            },
          ),
        );

        await uploadRequest.addStream(progressStream);
        final uploadResponse = await uploadRequest.close();
        final uploadBody = await utf8.decoder.bind(uploadResponse).join();

        if (uploadResponse.statusCode != HttpStatus.ok) {
          throw HttpException(
            'Upload failed for ${item.name} with status '
            '${uploadResponse.statusCode}: $uploadBody',
            uri: uploadUri,
          );
        }
      }

      if (totalBytes == 0) {
        onProgress?.call(
          TransferProgress(
            requestId: requestId,
            bytesTransferred: 0,
            totalBytes: 0,
          ),
        );
      }

      onStatusChanged?.call(TransferStatus.completed);
      emittedTerminalStatus = true;
    } catch (_) {
      if (!emittedTerminalStatus) {
        onStatusChanged?.call(TransferStatus.failed);
      }
      if (certificateMismatch) {
        throw const CertificateMismatchException();
      }
      rethrow;
    } finally {
      client.close(force: true);
      for (final tempZip in tempZipFiles) {
        try {
          if (await tempZip.exists()) {
            await tempZip.delete();
          }
        } catch (_) {}
      }
    }
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
