import 'dart:async';

import 'package:bonsoir/bonsoir.dart';
import 'package:quickdrop/core/app_constants.dart';

/// Base type for normalized mDNS discovery events emitted by a datasource.
sealed class MdnsServiceEvent {
  /// The mDNS service instance name.
  final String serviceName;

  /// TXT record attributes associated with the service.
  final Map<String, String> attributes;

  /// Discovery backend that produced this event (e.g., `'mdns'` or `'udp'`).
  final String source;

  const MdnsServiceEvent({
    required this.serviceName,
    required this.attributes,
    this.source = 'mdns',
  });
}

/// Emitted when a discovered mDNS service is resolved to a host and port.
final class MdnsServiceResolvedEvent extends MdnsServiceEvent {
  /// Resolved host name or IP address, if provided by the platform.
  final String? host;

  /// Resolved TCP port reported by mDNS.
  final int port;

  const MdnsServiceResolvedEvent({
    required super.serviceName,
    required this.host,
    required this.port,
    required super.attributes,
    super.source = 'mdns',
  });
}

/// Emitted when a previously visible mDNS service leaves the network.
final class MdnsServiceLostEvent extends MdnsServiceEvent {
  const MdnsServiceLostEvent({
    required super.serviceName,
    super.attributes = const <String, String>{},
    super.source = 'mdns',
  });
}

/// Abstraction over platform mDNS broadcasting and discovery.
abstract class MdnsDiscoveryDatasource {
  /// Stream of normalized mDNS discovery events.
  Stream<MdnsServiceEvent> get events;

  /// Starts advertising a service with the given [serviceName], [port], and TXT [attributes].
  Future<void> startBroadcast({
    required String serviceName,
    required int port,
    required Map<String, String> attributes,
  });

  /// Stops the active service broadcast, if any.
  Future<void> stopBroadcast();

  /// Starts discovering peer services on the local network.
  Future<void> startDiscovery();

  /// Stops discovering peer services, if active.
  Future<void> stopDiscovery();

  /// Releases all underlying platform and stream resources.
  Future<void> dispose();
}

/// [MdnsDiscoveryDatasource] implementation backed by `bonsoir` 5.x.
class BonsoirMdnsDiscoveryDatasource implements MdnsDiscoveryDatasource {
  final String _serviceType;
  final StreamController<MdnsServiceEvent> _eventController =
      StreamController<MdnsServiceEvent>.broadcast();

  BonsoirBroadcast? _broadcast;
  BonsoirDiscovery? _discovery;
  StreamSubscription<BonsoirDiscoveryEvent>? _discoverySubscription;
  bool _disposed = false;

  BonsoirMdnsDiscoveryDatasource({
    String serviceType = AppConstants.serviceType,
  }) : _serviceType = serviceType;

  @override
  Stream<MdnsServiceEvent> get events => _eventController.stream;

  @override
  Future<void> startBroadcast({
    required String serviceName,
    required int port,
    required Map<String, String> attributes,
  }) async {
    await stopBroadcast();
    if (_disposed) return;

    final service = BonsoirService(
      name: serviceName,
      type: _serviceType,
      port: port,
      attributes: attributes,
    );
    final broadcast = BonsoirBroadcast(service: service);
    await broadcast.ready;
    if (_disposed) {
      if (!broadcast.isStopped) {
        await broadcast.stop();
      }
      return;
    }

    _broadcast = broadcast;
    await broadcast.start();
  }

  @override
  Future<void> stopBroadcast() async {
    final broadcast = _broadcast;
    _broadcast = null;
    if (broadcast != null && !broadcast.isStopped) {
      await broadcast.stop();
    }
  }

  @override
  Future<void> startDiscovery() async {
    await stopDiscovery();
    if (_disposed) return;

    final discovery = BonsoirDiscovery(type: _serviceType);
    await discovery.ready;
    if (_disposed) {
      if (!discovery.isStopped) {
        await discovery.stop();
      }
      return;
    }

    _discovery = discovery;
    _discoverySubscription = discovery.eventStream?.listen((event) {
      _handleDiscoveryEvent(discovery, event);
    });
    await discovery.start();
  }

  @override
  Future<void> stopDiscovery() async {
    await _discoverySubscription?.cancel();
    _discoverySubscription = null;

    final discovery = _discovery;
    _discovery = null;
    if (discovery != null && !discovery.isStopped) {
      await discovery.stop();
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await stopDiscovery();
    await stopBroadcast();
    await _eventController.close();
  }

  void _handleDiscoveryEvent(
    BonsoirDiscovery discovery,
    BonsoirDiscoveryEvent event,
  ) {
    if (_disposed || _eventController.isClosed) return;

    switch (event.type) {
      case BonsoirDiscoveryEventType.discoveryServiceFound:
        event.service?.resolve(discovery.serviceResolver);
        break;
      case BonsoirDiscoveryEventType.discoveryServiceResolved:
        final service = event.service;
        if (service is ResolvedBonsoirService) {
          _eventController.add(
            MdnsServiceResolvedEvent(
              serviceName: service.name,
              host: service.host,
              port: service.port,
              attributes: Map<String, String>.unmodifiable(service.attributes),
            ),
          );
        }
        break;
      case BonsoirDiscoveryEventType.discoveryServiceLost:
        final service = event.service;
        if (service != null) {
          _eventController.add(
            MdnsServiceLostEvent(
              serviceName: service.name,
              attributes: Map<String, String>.unmodifiable(service.attributes),
            ),
          );
        }
        break;
      case BonsoirDiscoveryEventType.discoveryStarted:
      case BonsoirDiscoveryEventType.discoveryServiceResolveFailed:
      case BonsoirDiscoveryEventType.discoveryStopped:
      case BonsoirDiscoveryEventType.unknown:
        break;
    }
  }
}

/// Combines multiple [MdnsDiscoveryDatasource] backends (e.g., mDNS + UDP LAN)
/// with per-backend fault isolation so discovery stays online if one backend fails.
class CompositeMdnsDiscoveryDatasource implements MdnsDiscoveryDatasource {
  final List<MdnsDiscoveryDatasource> _datasources;
  final StreamController<MdnsServiceEvent> _eventController =
      StreamController<MdnsServiceEvent>.broadcast();
  final List<StreamSubscription<MdnsServiceEvent>> _subscriptions =
      <StreamSubscription<MdnsServiceEvent>>[];

  bool _disposed = false;

  CompositeMdnsDiscoveryDatasource(List<MdnsDiscoveryDatasource> datasources)
    : _datasources = List<MdnsDiscoveryDatasource>.unmodifiable(datasources) {
    for (final datasource in _datasources) {
      _subscriptions.add(
        datasource.events.listen((event) {
          if (!_disposed && !_eventController.isClosed) {
            _eventController.add(event);
          }
        }, onError: (_) {}),
      );
    }
  }

  @override
  Stream<MdnsServiceEvent> get events => _eventController.stream;

  @override
  Future<void> startBroadcast({
    required String serviceName,
    required int port,
    required Map<String, String> attributes,
  }) async {
    await _runAll(
      (ds) => ds.startBroadcast(
        serviceName: serviceName,
        port: port,
        attributes: attributes,
      ),
    );
  }

  @override
  Future<void> stopBroadcast() async {
    for (final ds in _datasources) {
      try {
        await ds.stopBroadcast();
      } catch (_) {}
    }
  }

  @override
  Future<void> startDiscovery() async {
    await _runAll((ds) => ds.startDiscovery());
  }

  @override
  Future<void> stopDiscovery() async {
    for (final ds in _datasources) {
      try {
        await ds.stopDiscovery();
      } catch (_) {}
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final sub in _subscriptions) {
      await sub.cancel();
    }
    _subscriptions.clear();
    for (final ds in _datasources) {
      try {
        await ds.dispose();
      } catch (_) {}
    }
    await _eventController.close();
  }

  Future<void> _runAll(
    Future<void> Function(MdnsDiscoveryDatasource ds) action,
  ) async {
    if (_datasources.isEmpty || _disposed) return;

    Object? lastError;
    StackTrace? lastStackTrace;
    var succeeded = 0;

    for (final ds in _datasources) {
      try {
        await action(ds);
        succeeded++;
      } catch (error, stackTrace) {
        lastError = error;
        lastStackTrace = stackTrace;
      }
    }

    if (succeeded == 0 && lastError != null) {
      Error.throwWithStackTrace(lastError, lastStackTrace!);
    }
  }
}

