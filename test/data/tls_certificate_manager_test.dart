import 'dart:io';

import 'package:basic_utils/basic_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickdrop/data/datasources/tls_certificate_manager.dart';

void main() {
  group('TlsCertificateManager', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('quickdrop_tls_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'generates valid PEM cert/key, 64-char SHA-256 fingerprint, and SecurityContext',
      () async {
        final manager = TlsCertificateManager(
          storageDirectoryResolver: () async => tempDir.path,
        );

        final identity = await manager.getOrCreateIdentity();

        expect(identity.certificatePem, contains(X509Utils.BEGIN_CERT));
        expect(identity.certificatePem, contains(X509Utils.END_CERT));
        expect(identity.privateKeyPem, contains(CryptoUtils.BEGIN_PRIVATE_KEY));
        expect(identity.privateKeyPem, contains(CryptoUtils.END_PRIVATE_KEY));
        expect(
          identity.certFingerprint,
          matches(RegExp(r'^[0-9a-f]{64}$')),
        );

        // SecurityContext must load both cert and private key cleanly.
        expect(() => identity.buildSecurityContext(), returnsNormally);

        // A second manager pointing at the same directory should reuse the cert.
        final secondManager = TlsCertificateManager(
          storageDirectoryResolver: () async => tempDir.path,
        );
        final reloaded = await secondManager.getOrCreateIdentity();
        expect(reloaded.certFingerprint, equals(identity.certFingerprint));
        expect(reloaded.certificatePem, equals(identity.certificatePem));
        expect(reloaded.privateKeyPem, equals(identity.privateKeyPem));
      },
    );
  });
}

