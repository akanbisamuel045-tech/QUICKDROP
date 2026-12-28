import 'package:quickdrop/domain/entities/discovered_device.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';

/// JSON payload sent by a sender to `POST /api/v1/transfer/prepare`.
class PrepareTransferRequestDto {
  final String requestId;
  final DiscoveredDevice sender;
  final List<TransferItem> items;
  final String? pin;

  const PrepareTransferRequestDto({
    required this.requestId,
    required this.sender,
    required this.items,
    this.pin,
  });

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'requestId': requestId,
      if (pin != null) 'pin': pin,
      'sender': <String, dynamic>{
        'id': sender.id,
        'name': sender.name,
        'ipAddress': sender.ipAddress,
        'port': sender.port,
        'deviceType': sender.deviceType.name,
        'supportedProtocols': sender.supportedProtocols,
      },
      'items':
          items
              .map(
                (item) => <String, dynamic>{
                  'id': item.id,
                  'name': item.name,
                  'sizeBytes': item.sizeBytes,
                  'isDirectory': item.isDirectory,
                  'mimeType': item.mimeType,
                },
              )
              .toList(),
    };
  }

  factory PrepareTransferRequestDto.fromJson(
    Map<String, dynamic> json, {
    String? fallbackSenderIp,
  }) {
    final requestId = json['requestId'];
    if (requestId is! String || requestId.trim().isEmpty) {
      throw const FormatException('Missing or invalid requestId');
    }

    final rawPin = json['pin'];
    final pin = rawPin is String ? rawPin.trim() : null;

    final senderJson = json['sender'];
    if (senderJson is! Map<String, dynamic>) {
      throw const FormatException('Missing or invalid sender object');
    }

    final senderId = senderJson['id'];
    final senderName = senderJson['name'];
    final senderPort = senderJson['port'];
    if (senderId is! String || senderId.trim().isEmpty) {
      throw const FormatException('Missing or invalid sender.id');
    }
    if (senderName is! String || senderName.trim().isEmpty) {
      throw const FormatException('Missing or invalid sender.name');
    }
    if (senderPort is! int || senderPort < 1 || senderPort > 65535) {
      throw const FormatException('Missing or invalid sender.port');
    }

    final rawIp = senderJson['ipAddress'];
    final trimmedIp = rawIp is String ? rawIp.trim() : '';
    final resolvedIp =
        (trimmedIp.isEmpty || trimmedIp == '0.0.0.0')
            ? (fallbackSenderIp?.trim().isNotEmpty == true
                ? fallbackSenderIp!.trim()
                : '0.0.0.0')
            : trimmedIp;

    final rawType = senderJson['deviceType'];
    final deviceType = _parseDeviceType(rawType is String ? rawType : null);

    final rawProtocols = senderJson['supportedProtocols'];
    final supportedProtocols =
        rawProtocols is List
            ? rawProtocols.whereType<String>().toList()
            : const <String>['http'];

    final sender = DiscoveredDevice(
      id: senderId.trim(),
      name: senderName.trim(),
      ipAddress: resolvedIp,
      port: senderPort,
      deviceType: deviceType,
      supportedProtocols: supportedProtocols,
      lastSeen: DateTime.now(),
    );

    final itemsJson = json['items'];
    if (itemsJson is! List) {
      throw const FormatException('Missing or invalid items list');
    }

    final items = <TransferItem>[];
    for (final entry in itemsJson) {
      if (entry is! Map<String, dynamic>) {
        throw const FormatException('Invalid item entry in items list');
      }
      final itemId = entry['id'];
      final itemName = entry['name'];
      final sizeBytes = entry['sizeBytes'];
      final isDirectory = entry['isDirectory'];
      final mimeType = entry['mimeType'];

      if (itemId is! String || itemId.trim().isEmpty) {
        throw const FormatException('Missing or invalid item.id');
      }
      if (itemName is! String || itemName.trim().isEmpty) {
        throw const FormatException('Missing or invalid item.name');
      }
      if (sizeBytes is! int || sizeBytes < 0) {
        throw const FormatException('Missing or invalid item.sizeBytes');
      }
      if (isDirectory is! bool) {
        throw const FormatException('Missing or invalid item.isDirectory');
      }

      items.add(
        TransferItem(
          id: itemId.trim(),
          name: itemName.trim(),
          path: '',
          sizeBytes: sizeBytes,
          isDirectory: isDirectory,
          mimeType: mimeType is String ? mimeType : null,
        ),
      );
    }

    return PrepareTransferRequestDto(
      requestId: requestId.trim(),
      sender: sender,
      items: items,
      pin: pin?.isEmpty == true ? null : pin,
    );
  }

  static DeviceType _parseDeviceType(String? raw) {
    if (raw == null || raw.isEmpty) return DeviceType.unknown;
    final normalized = raw.trim().toLowerCase();
    for (final type in DeviceType.values) {
      if (type.name == normalized) return type;
    }
    return DeviceType.unknown;
  }
}

/// JSON payload returned by a receiver from `POST /api/v1/transfer/prepare`.
class PrepareTransferResponseDto {
  final bool accepted;
  final String? sessionToken;
  final String? reason;
  final bool pinRequired;

  const PrepareTransferResponseDto({
    required this.accepted,
    this.sessionToken,
    this.reason,
    this.pinRequired = false,
  });

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'accepted': accepted,
      'pinRequired': pinRequired,
      if (sessionToken != null) 'sessionToken': sessionToken,
      if (reason != null) 'reason': reason,
    };
  }

  factory PrepareTransferResponseDto.fromJson(Map<String, dynamic> json) {
    final accepted = json['accepted'];
    if (accepted is! bool) {
      throw const FormatException('Missing or invalid accepted field');
    }
    final sessionToken = json['sessionToken'];
    final reason = json['reason'];
    final pinRequired = json['pinRequired'];
    return PrepareTransferResponseDto(
      accepted: accepted,
      sessionToken: sessionToken is String ? sessionToken : null,
      reason: reason is String ? reason : null,
      pinRequired: pinRequired is bool ? pinRequired : false,
    );
  }
}
