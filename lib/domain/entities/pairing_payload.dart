import 'package:quickdrop/domain/entities/discovered_device.dart';

/// Immutable pairing bundle encoded in QuickDrop QR codes and connect URIs.
class PairingPayload {
  final DiscoveredDevice device;
  final String? pin;
  final String? hotspotSsid;

  const PairingPayload({
    required this.device,
    this.pin,
    this.hotspotSsid,
  });

  PairingPayload copyWith({
    DiscoveredDevice? device,
    String? pin,
    String? hotspotSsid,
  }) {
    return PairingPayload(
      device: device ?? this.device,
      pin: pin ?? this.pin,
      hotspotSsid: hotspotSsid ?? this.hotspotSsid,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PairingPayload &&
        other.device == device &&
        other.pin == pin &&
        other.hotspotSsid == hotspotSsid;
  }

  @override
  int get hashCode => Object.hash(device, pin, hotspotSsid);

  @override
  String toString() {
    return 'PairingPayload('
        'device: $device, '
        'pin: $pin, '
        'hotspotSsid: $hotspotSsid'
        ')';
  }
}

