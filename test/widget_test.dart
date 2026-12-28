import 'dart:async';
import 'dart:io' show SecurityContext;

import 'package:flutter_test/flutter_test.dart';
import 'package:quickdrop/data/datasources/file_picker_datasource.dart';
import 'package:quickdrop/domain/entities/discovered_device.dart';
import 'package:quickdrop/domain/entities/transfer_payload.dart';
import 'package:quickdrop/domain/repositories/discovery_repository.dart';
import 'package:quickdrop/domain/repositories/transfer_repository.dart';
import 'package:quickdrop/main.dart';

class _StubDiscoveryRepository implements DiscoveryRepository {
  final StreamController<List<DiscoveredDevice>> _controller =
      StreamController<List<DiscoveredDevice>>.broadcast();

  @override
  Stream<List<DiscoveredDevice>> get discoveredDevices => _controller.stream;

  @override
  Future<void> startAdvertising({required DiscoveredDevice localDevice}) async {}

  @override
  Future<void> stopAdvertising() async {}

  @override
  Future<void> startDiscovery({required String localDeviceId}) async {}

  @override
  Future<void> stopDiscovery() async {}

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

class _StubFilePickerDatasource implements FilePickerDatasource {
  @override
  Future<List<TransferItem>> pickFiles() async => const <TransferItem>[];

  @override
  Future<TransferItem?> pickDirectory() async => null;

  @override
  Future<List<TransferItem>> itemsFromPaths(List<String> paths) async =>
      const <TransferItem>[];
}

class _StubTransferServer implements TransferServerRepository {
  @override
  int? get boundPort => null;

  @override
  bool get isRunning => false;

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
  }) async => port;

  @override
  Future<void> stop() async {}
}

class _StubTransferClient implements TransferClientRepository {
  @override
  Future<void> sendFiles({
    required DiscoveredDevice target,
    required DiscoveredDevice sender,
    required List<TransferItem> items,
    String? pin,
    void Function(TransferProgress progress)? onProgress,
    void Function(TransferStatus status)? onStatusChanged,
  }) async {}
}

void main() {
  testWidgets('QuickDropApp renders HomeShell with Send and Receive tabs', (
    WidgetTester tester,
  ) async {
    final repo = _StubDiscoveryRepository();
    addTearDown(repo.dispose);

    await tester.pumpWidget(
      QuickDropApp(
        discoveryRepository: repo,
        filePickerDatasource: _StubFilePickerDatasource(),
        transferServer: _StubTransferServer(),
        transferClient: _StubTransferClient(),
        localDeviceId: 'test-device',
      ),
    );
    await tester.pump();

    expect(find.text('Send'), findsWidgets);
    expect(find.text('Receive'), findsWidgets);
    expect(find.text('Settings'), findsWidgets);
    expect(find.text('Files to Send'), findsOneWidget);
    expect(find.text('Nearby Devices'), findsOneWidget);

    await tester.tap(find.text('Receive').first);
    await tester.pump();

    expect(find.text('Ready to Receive'), findsOneWidget);

    await tester.tap(find.text('Settings').first);
    await tester.pump();

    expect(find.text('Device Name'), findsOneWidget);
    expect(find.text('Save Folder'), findsOneWidget);
  });
}
