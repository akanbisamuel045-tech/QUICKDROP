import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:basic_utils/basic_utils.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Self-signed X.509 certificate, private key, and SHA-256 fingerprint bundle.
class TlsIdentity {
  final String certificatePem;
  final String privateKeyPem;
  final String certFingerprint;

  const TlsIdentity({
    required this.certificatePem,
    required this.privateKeyPem,
    required this.certFingerprint,
  });

  /// Builds a Dart [SecurityContext] configured with this certificate and key.
  SecurityContext buildSecurityContext() {
    final context = SecurityContext();
    context.useCertificateChainBytes(utf8.encode(certificatePem));
    context.usePrivateKeyBytes(utf8.encode(privateKeyPem));
    return context;
  }
}

/// Generates, hashes, caches, and persists self-signed TLS certificates for
/// QuickDrop local-network HTTPS transfers.
class TlsCertificateManager {
  static const String _certFileName = 'quickdrop_tls_cert.pem';
  static const String _keyFileName = 'quickdrop_tls_key.pem';

  final Future<String> Function()? _storageDirectoryResolver;
  final int _rsaKeySize;

  TlsIdentity? _cachedIdentity;

  TlsCertificateManager({
    Future<String> Function()? storageDirectoryResolver,
    int rsaKeySize = 2048,
  }) : _storageDirectoryResolver = storageDirectoryResolver,
       _rsaKeySize = rsaKeySize;

  /// Returns a cached or persisted [TlsIdentity], generating a new 2048-bit RSA
  /// self-signed certificate if none exists yet.
  Future<TlsIdentity> getOrCreateIdentity() async {
    final cached = _cachedIdentity;
    if (cached != null) return cached;

    final storageDir = await _tryResolveStorageDirectory();
    if (storageDir != null) {
      final loaded = await _tryLoadFromDirectory(storageDir);
      if (loaded != null) {
        _cachedIdentity = loaded;
        return loaded;
      }
    }

    final generated = _generateIdentity();
    _cachedIdentity = generated;

    if (storageDir != null) {
      await _trySaveToDirectory(storageDir, generated);
    }

    return generated;
  }

  TlsIdentity _generateIdentity() {
    final keyPair = CryptoUtils.generateRSAKeyPair(keySize: _rsaKeySize);
    final publicKey = keyPair.publicKey as RSAPublicKey;
    final privateKey = keyPair.privateKey as RSAPrivateKey;

    final csrPem = X509Utils.generateRsaCsrPem(
      const <String, String>{
        'CN': 'QuickDrop Local Peer',
        'O': 'QuickDrop',
      },
      privateKey,
      publicKey,
    );

    final serialBytes = List<int>.generate(8, (_) => Random.secure().nextInt(256));
    serialBytes[0] &= 0x7F; // Ensure positive ASN.1 integer.
    final serialBigInt = serialBytes.fold<BigInt>(
      BigInt.zero,
      (acc, byte) => (acc << 8) | BigInt.from(byte),
    );
    final serialNumber = serialBigInt == BigInt.zero ? '1' : serialBigInt.toString();

    final certPem = X509Utils.generateSelfSignedCertificate(
      privateKey,
      csrPem,
      3650,
      sans: const <String>['localhost'],
      extKeyUsage: const <ExtendedKeyUsage>[ExtendedKeyUsage.SERVER_AUTH],
      cA: false,
      serialNumber: serialNumber,
    ).replaceAll('\r\n', '\n');

    final privateKeyPem = CryptoUtils.encodeRSAPrivateKeyToPem(privateKey);
    final fingerprint = computeFingerprintFromPem(certPem);

    return TlsIdentity(
      certificatePem: certPem,
      privateKeyPem: privateKeyPem,
      certFingerprint: fingerprint,
    );
  }

  Future<String?> _tryResolveStorageDirectory() async {
    final resolver = _storageDirectoryResolver;
    if (resolver != null) {
      try {
        return await resolver();
      } catch (_) {
        return null;
      }
    }

    try {
      final dir = await getApplicationSupportDirectory();
      return dir.path;
    } catch (_) {
      return null;
    }
  }

  Future<TlsIdentity?> _tryLoadFromDirectory(String directoryPath) async {
    try {
      final certFile = File(p.join(directoryPath, _certFileName));
      final keyFile = File(p.join(directoryPath, _keyFileName));
      if (!await certFile.exists() || !await keyFile.exists()) return null;

      final certPem = await certFile.readAsString();
      final keyPem = await keyFile.readAsString();
      if (!certPem.contains(X509Utils.BEGIN_CERT) ||
          !keyPem.contains(CryptoUtils.BEGIN_PRIVATE_KEY)) {
        return null;
      }

      final identity = TlsIdentity(
        certificatePem: certPem,
        privateKeyPem: keyPem,
        certFingerprint: computeFingerprintFromPem(certPem),
      );
      // Validate that Dart's SecurityContext can parse both PEM files.
      identity.buildSecurityContext();
      return identity;
    } catch (_) {
      return null;
    }
  }

  Future<void> _trySaveToDirectory(
    String directoryPath,
    TlsIdentity identity,
  ) async {
    try {
      final dir = Directory(directoryPath);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      await File(p.join(directoryPath, _certFileName))
          .writeAsString(identity.certificatePem);
      await File(p.join(directoryPath, _keyFileName))
          .writeAsString(identity.privateKeyPem);
    } catch (_) {
      // Fall back to in-memory cache if persistence fails.
    }
  }

  /// Computes the lowercase 64-character SHA-256 hex digest of DER bytes.
  static String computeFingerprintFromDer(List<int> derBytes) {
    return sha256.convert(derBytes).toString().toLowerCase();
  }

  /// Computes the lowercase 64-character SHA-256 hex digest of a PEM certificate.
  static String computeFingerprintFromPem(String certPem) {
    final cleaned = certPem
        .replaceAll(X509Utils.BEGIN_CERT, '')
        .replaceAll(X509Utils.END_CERT, '')
        .replaceAll(RegExp(r'\s+'), '');
    return computeFingerprintFromDer(base64Decode(cleaned));
  }
}

