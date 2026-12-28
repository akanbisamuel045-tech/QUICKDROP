import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:quickdrop/core/app_constants.dart';
import 'package:quickdrop/data/datasources/folder_archive_service.dart';
import 'package:quickdrop/data/models/transfer_dto.dart';
import 'package:quickdrop/domain/entities/incoming_transfer_request.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';
import 'package:quickdrop/domain/repositories/transfer_repository.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';
import 'package:uuid/uuid.dart';

class _ActiveTransferSession {
  final String requestId;
  final String token;
  final Map<String, TransferItem> itemsById;
  final Set<String> completedItemIds = <String>{};
  final int totalBytes;
  int bytesTransferred = 0;

  _ActiveTransferSession({
    required this.requestId,
    required this.token,
    required List<TransferItem> items,
  }) : itemsById = {for (final item in items) item.id: item},
       totalBytes = items.fold<int>(0, (sum, item) => sum + item.sizeBytes);

  bool get isComplete => completedItemIds.length == itemsById.length;
}

/// Embedded `shelf` HTTP/HTTPS server receiving QuickDrop files and folders.
class LocalHttpServer implements TransferServerRepository {
  final Uuid _uuid;
  final Duration _approvalTimeout;
  final DateTime Function() _clock;
  final int _maxPinAttempts;
  final Duration _rateLimitWindow;
  final FolderArchiveService _folderArchiveService;
  final Future<Directory> Function() _tempDirectoryResolver;
  final Map<String, _ActiveTransferSession> _sessions =
      <String, _ActiveTransferSession>{};
  final Map<String, List<DateTime>> _failedPinAttemptsByIp =
      <String, List<DateTime>>{};

  HttpServer? _server;
  String? _saveDirectory;
  String? _requiredPin;
  bool _requirePin = false;
  IncomingTransferHandler? _onIncomingRequest;
  void Function(TransferProgress progress)? _onProgress;
  void Function(
    String requestId,
    TransferStatus status, {
    String? savedPath,
    String? error,
  })?
  _onStatusChanged;
  Future<String> Function(String savedPath, {required bool isDirectory})?
  _onItemSaved;

  LocalHttpServer({
    Uuid? uuid,
    Duration approvalTimeout = const Duration(seconds: 60),
    DateTime Function()? clock,
    int maxPinAttempts = 5,
    Duration rateLimitWindow = const Duration(seconds: 60),
    FolderArchiveService? folderArchiveService,
    Future<Directory> Function()? tempDirectoryResolver,
  }) : _uuid = uuid ?? const Uuid(),
       _approvalTimeout = approvalTimeout,
       _clock = clock ?? DateTime.now,
       _maxPinAttempts = maxPinAttempts,
       _rateLimitWindow = rateLimitWindow,
       _folderArchiveService = folderArchiveService ?? ArchiveFolderService(),
       _tempDirectoryResolver =
           tempDirectoryResolver ?? (() async => Directory.systemTemp);

  @override
  int? get boundPort => _server?.port;

  @override
  bool get isRunning => _server != null;

  @override
  Future<int> start({
    required int port,
    required String saveDirectory,
    required IncomingTransferHandler onIncomingRequest,
    SecurityContext? securityContext,
    String? requiredPin,
    bool requirePin = false,
    void Function(TransferProgress progress)? onProgress,
    void Function(
      String requestId,
      TransferStatus status, {
      String? savedPath,
      String? error,
    })?
    onStatusChanged,
    Future<String> Function(String savedPath, {required bool isDirectory})?
    onItemSaved,
  }) async {
    await stop();

    await Directory(saveDirectory).create(recursive: true);

    _saveDirectory = saveDirectory;
    _requiredPin = requiredPin;
    _requirePin = requirePin;
    _onIncomingRequest = onIncomingRequest;
    _onProgress = onProgress;
    _onStatusChanged = onStatusChanged;
    _onItemSaved = onItemSaved;

    final router =
        Router()
          ..get('/api/v1/health', _handleHealth)
          ..post('/api/v1/transfer/prepare', _handlePrepare)
          ..post('/api/v1/transfer/upload', _handleUpload);

    final server = await shelf_io.serve(
      router.call,
      InternetAddress.anyIPv4,
      port,
      securityContext: securityContext,
    );
    _server = server;
    return server.port;
  }

  @override
  Future<void> stop() async {
    _sessions.clear();
    _failedPinAttemptsByIp.clear();
    final server = _server;
    _server = null;
    _saveDirectory = null;
    _requiredPin = null;
    _requirePin = false;
    _onIncomingRequest = null;
    _onProgress = null;
    _onStatusChanged = null;
    _onItemSaved = null;

    if (server != null) {
      await server.close(force: true);
    }
  }

  Response _handleHealth(Request request) {
    return _jsonResponse(
      HttpStatus.ok,
      <String, dynamic>{
        'status': 'ok',
        'v': AppConstants.protocolVersion,
      },
    );
  }

  Future<Response> _handlePrepare(Request request) async {
    final handler = _onIncomingRequest;
    if (handler == null) {
      return _jsonResponse(
        HttpStatus.serviceUnavailable,
        const PrepareTransferResponseDto(
          accepted: false,
          reason: 'Receiver is not ready',
        ).toJson(),
      );
    }

    final connectionInfo = request.context['shelf.io.connection_info'];
    final remoteIp =
        connectionInfo is HttpConnectionInfo
            ? connectionInfo.remoteAddress.address
            : null;

    PrepareTransferRequestDto dto;
    try {
      final rawBody = await request.readAsString();
      final decoded = jsonDecode(rawBody);
      if (decoded is! Map<String, dynamic>) {
        return _jsonResponse(
          HttpStatus.badRequest,
          const PrepareTransferResponseDto(
            accepted: false,
            reason: 'Expected JSON object body',
          ).toJson(),
        );
      }

      dto = PrepareTransferRequestDto.fromJson(
        decoded,
        fallbackSenderIp: remoteIp,
      );
    } on FormatException catch (error) {
      return _jsonResponse(
        HttpStatus.badRequest,
        PrepareTransferResponseDto(
          accepted: false,
          reason: error.message,
        ).toJson(),
      );
    }

    if (dto.items.isEmpty) {
      return _jsonResponse(
        HttpStatus.badRequest,
        const PrepareTransferResponseDto(
          accepted: false,
          reason: 'Transfer request must include at least one item',
        ).toJson(),
      );
    }

    // Validate 4-digit PIN and enforce rolling rate limiting BEFORE prompting user.
    if (_requirePin) {
      final clientIp = remoteIp ?? 'unknown';
      final now = _clock();
      final cutoff = now.subtract(_rateLimitWindow);
      final attempts =
          (_failedPinAttemptsByIp[clientIp] ?? <DateTime>[])
            ..removeWhere((timestamp) => timestamp.isBefore(cutoff));

      if (attempts.length >= _maxPinAttempts) {
        _failedPinAttemptsByIp[clientIp] = attempts;
        return _jsonResponse(
          HttpStatus.tooManyRequests,
          const PrepareTransferResponseDto(
            accepted: false,
            pinRequired: true,
            reason: 'rate_limited',
          ).toJson(),
        );
      }

      final providedPin = dto.pin?.trim() ?? '';
      final expectedPin = _requiredPin?.trim() ?? '';
      if (providedPin.isEmpty) {
        return _jsonResponse(
          HttpStatus.unauthorized,
          const PrepareTransferResponseDto(
            accepted: false,
            pinRequired: true,
            reason: 'invalid_pin',
          ).toJson(),
        );
      }

      if (expectedPin.isEmpty ||
          !_constantTimeEquals(providedPin, expectedPin)) {
        attempts.add(now);
        _failedPinAttemptsByIp[clientIp] = attempts;
        return _jsonResponse(
          HttpStatus.unauthorized,
          const PrepareTransferResponseDto(
            accepted: false,
            pinRequired: true,
            reason: 'invalid_pin',
          ).toJson(),
        );
      }

      _failedPinAttemptsByIp.remove(clientIp);
    }

    final incomingRequest = IncomingTransferRequest(
      id: dto.requestId,
      sender: dto.sender,
      items: dto.items,
      status: TransferStatus.awaitingApproval,
      receivedAt: _clock(),
    );

    bool accepted;
    String? declineReason;
    try {
      accepted = await handler(incomingRequest).timeout(_approvalTimeout);
      if (!accepted) {
        declineReason = 'Declined by receiver';
      }
    } on TimeoutException {
      accepted = false;
      declineReason = 'Approval timed out';
    } catch (error) {
      accepted = false;
      declineReason = 'Receiver error: $error';
    }

    if (!accepted) {
      _onStatusChanged?.call(
        dto.requestId,
        TransferStatus.cancelled,
        error: declineReason,
      );
      return _jsonResponse(
        HttpStatus.forbidden,
        PrepareTransferResponseDto(
          accepted: false,
          reason: declineReason,
        ).toJson(),
      );
    }

    final sessionToken = _uuid.v4();
    _sessions[dto.requestId] = _ActiveTransferSession(
      requestId: dto.requestId,
      token: sessionToken,
      items: dto.items,
    );

    return _jsonResponse(
      HttpStatus.ok,
      PrepareTransferResponseDto(
        accepted: true,
        sessionToken: sessionToken,
      ).toJson(),
    );
  }

  Future<Response> _handleUpload(Request request) async {
    final query = request.url.queryParameters;
    final requestId = query['requestId']?.trim();
    final itemId = query['itemId']?.trim();
    final token = query['token']?.trim();

    if (requestId == null ||
        requestId.isEmpty ||
        itemId == null ||
        itemId.isEmpty ||
        token == null ||
        token.isEmpty) {
      return _jsonResponse(
        HttpStatus.unauthorized,
        const <String, dynamic>{'error': 'Missing authentication parameters'},
      );
    }

    final session = _sessions[requestId];
    if (session == null || !_constantTimeEquals(session.token, token)) {
      return _jsonResponse(
        HttpStatus.unauthorized,
        const <String, dynamic>{'error': 'Invalid or expired session token'},
      );
    }

    final item = session.itemsById[itemId];
    if (item == null) {
      return _jsonResponse(
        HttpStatus.notFound,
        const <String, dynamic>{'error': 'Unknown itemId for session'},
      );
    }

    if (session.completedItemIds.contains(itemId)) {
      return _jsonResponse(
        HttpStatus.conflict,
        const <String, dynamic>{'error': 'Item already uploaded'},
      );
    }

    final saveDirectory = _saveDirectory;
    if (saveDirectory == null) {
      return _jsonResponse(
        HttpStatus.serviceUnavailable,
        const <String, dynamic>{'error': 'Save directory unavailable'},
      );
    }

    String savedPath;
    if (item.isDirectory) {
      final result = await _receiveAndExtractDirectory(
        request: request,
        session: session,
        item: item,
        saveDirectory: saveDirectory,
      );
      if (result.errorResponse != null) {
        return result.errorResponse!;
      }
      savedPath = result.savedPath!;
    } else {
      final targetPath = _resolveSafeUniquePath(
        saveDirectory: saveDirectory,
        rawName: item.name,
        fallbackId: item.id,
      );
      final targetFile = File(targetPath);
      final errorResponse = await _streamRequestToFile(
        request: request,
        session: session,
        targetFile: targetFile,
        deleteOnError: true,
      );
      if (errorResponse != null) {
        return errorResponse;
      }
      savedPath = targetPath;
    }

    final onItemSaved = _onItemSaved;
    if (onItemSaved != null) {
      try {
        savedPath = await onItemSaved(savedPath, isDirectory: item.isDirectory);
      } catch (error) {
        _sessions.remove(requestId);
        _onStatusChanged?.call(
          requestId,
          TransferStatus.failed,
          error: 'Could not finalize saved item: $error',
        );
        return _jsonResponse(
          HttpStatus.internalServerError,
          <String, dynamic>{'error': 'Could not finalize saved item: $error'},
        );
      }
    }

    session.completedItemIds.add(itemId);
    if (session.isComplete) {
      _sessions.remove(requestId);
      if (session.totalBytes == 0) {
        _onProgress?.call(
          TransferProgress(
            requestId: requestId,
            bytesTransferred: 0,
            totalBytes: 0,
          ),
        );
      }
      _onStatusChanged?.call(
        requestId,
        TransferStatus.completed,
        savedPath: savedPath,
      );
    }

    return _jsonResponse(
      HttpStatus.ok,
      <String, dynamic>{
        'status': 'saved',
        'itemId': itemId,
        'fileName': p.basename(savedPath),
      },
    );
  }

  Future<({String? savedPath, Response? errorResponse})>
  _receiveAndExtractDirectory({
    required Request request,
    required _ActiveTransferSession session,
    required TransferItem item,
    required String saveDirectory,
  }) async {
    final tempDir = await _tempDirectoryResolver();
    await tempDir.create(recursive: true);
    final tempZipFile = File(
      p.join(tempDir.path, 'quickdrop_recv_${_uuid.v4()}.zip'),
    );

    try {
      final streamError = await _streamRequestToFile(
        request: request,
        session: session,
        targetFile: tempZipFile,
        deleteOnError: true,
      );
      if (streamError != null) {
        return (savedPath: null, errorResponse: streamError);
      }

      final extractedDir = await _folderArchiveService.extractZipSafely(
        zipFile: tempZipFile,
        destinationParentDir: Directory(saveDirectory),
        folderName: item.name,
      );
      return (savedPath: extractedDir.path, errorResponse: null);
    } on FormatException catch (error) {
      _sessions.remove(session.requestId);
      _onStatusChanged?.call(
        session.requestId,
        TransferStatus.failed,
        error: 'Invalid archive: ${error.message}',
      );
      return (
        savedPath: null,
        errorResponse: _jsonResponse(
          HttpStatus.badRequest,
          <String, dynamic>{'error': 'Invalid archive: ${error.message}'},
        ),
      );
    } catch (error) {
      _sessions.remove(session.requestId);
      _onStatusChanged?.call(
        session.requestId,
        TransferStatus.failed,
        error: 'Extraction failed: $error',
      );
      return (
        savedPath: null,
        errorResponse: _jsonResponse(
          HttpStatus.internalServerError,
          <String, dynamic>{'error': 'Extraction failed: $error'},
        ),
      );
    } finally {
      try {
        if (await tempZipFile.exists()) {
          await tempZipFile.delete();
        }
      } catch (_) {}
    }
  }

  Future<Response?> _streamRequestToFile({
    required Request request,
    required _ActiveTransferSession session,
    required File targetFile,
    required bool deleteOnError,
  }) async {
    IOSink? sink;
    try {
      sink = targetFile.openWrite();
      await for (final chunk in request.read()) {
        sink.add(chunk);
        session.bytesTransferred += chunk.length;
        _onProgress?.call(
          TransferProgress(
            requestId: session.requestId,
            bytesTransferred: session.bytesTransferred,
            totalBytes: session.totalBytes,
          ),
        );
      }
      await sink.flush();
      await sink.close();
      sink = null;
      return null;
    } catch (error) {
      try {
        await sink?.close();
      } catch (_) {}
      if (deleteOnError) {
        try {
          if (await targetFile.exists()) {
            await targetFile.delete();
          }
        } catch (_) {}
      }

      _sessions.remove(session.requestId);
      _onStatusChanged?.call(
        session.requestId,
        TransferStatus.failed,
        error: 'Upload failed: $error',
      );
      return _jsonResponse(
        HttpStatus.internalServerError,
        <String, dynamic>{'error': 'Upload failed: $error'},
      );
    }
  }

  String _resolveSafeUniquePath({
    required String saveDirectory,
    required String rawName,
    required String fallbackId,
  }) {
    final normalizedRaw = rawName.replaceAll('\\', '/').replaceAll('\x00', '');
    var baseName = p.posix.basename(normalizedRaw).trim();
    if (baseName.isEmpty || baseName == '.' || baseName == '..') {
      baseName = 'file_$fallbackId';
    }

    final canonicalDir = p.canonicalize(saveDirectory);
    final ext = p.extension(baseName);
    final stem = p.basenameWithoutExtension(baseName);
    final safeStem = stem.isEmpty ? 'file_$fallbackId' : stem;

    var attempt = 0;
    while (true) {
      final candidateName =
          attempt == 0 ? '$safeStem$ext' : '$safeStem ($attempt)$ext';
      final candidatePath = p.join(canonicalDir, candidateName);
      if (!p.isWithin(canonicalDir, p.canonicalize(candidatePath))) {
        throw StateError('Resolved upload path escaped save directory');
      }
      if (!File(candidatePath).existsSync()) {
        return candidatePath;
      }
      attempt++;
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

  static Response _jsonResponse(int statusCode, Map<String, dynamic> body) {
    return Response(
      statusCode,
      body: jsonEncode(body),
      headers: const <String, String>{
        HttpHeaders.contentTypeHeader: 'application/json; charset=utf-8',
      },
    );
  }
}
