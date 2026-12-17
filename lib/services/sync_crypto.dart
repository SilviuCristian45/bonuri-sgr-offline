import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Cheile derivate determinist dintr-un [syncSecret] de 32 bytes prin HKDF-SHA256.
class DerivedSyncKeys {
  const DerivedSyncKeys({
    required this.authTokenBytes,
    required this.authTokenBase64Url,
    required this.vaultId,
    required this.encryptionKey,
  });

  final Uint8List authTokenBytes;
  final String authTokenBase64Url;
  final String vaultId;
  final SecretKey encryptionKey;
}

/// Criptografie client-side (Zero-Knowledge E2EE) conform `docs/SYNC_PROTOCOL.md`:
/// - generare secret 256-bit (CSPRNG) + codare prietenoasă Base32 (`SGR-XXXX-...`);
/// - derivare HKDF-SHA256 separată pentru `authToken` și `encryptionKey`;
/// - `vaultId = hex(SHA256(authToken))`;
/// - criptare AES-256-GCM cu nonce aleatoriu (12 bytes) + AAD (`vaultId:itemId`).
class SyncCrypto {
  SyncCrypto._();

  static const int _wireVersion = 0x01;
  static const int _nonceLength = 12;
  static const int _macLength = 16;

  static const _salt = 'bonuri-sgr-v1';
  static const _infoAuth = 'auth-token';
  static const _infoEncryption = 'e2ee-aes256gcm';

  // Alfabet Crockford Base32 (exact 32 caractere, fără I, L, O, U).
  static const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  static final _hkdf = Hkdf(
    hmac: Hmac.sha256(),
    outputLength: 32,
  );
  static final _aesGcm = AesGcm.with256bits();
  static final _sha256 = Sha256();

  /// Generează un secret aleatoriu criptografic de 32 bytes (256 biți).
  static Uint8List generateSyncSecret() {
    final rng = Random.secure();
    return Uint8List.fromList(List<int>.generate(32, (_) => rng.nextInt(256)));
  }

  /// Formatează secretul de 32 bytes într-o cheie lizibilă `SGR-XXXX-XXXX-...`.
  static String encodeRecoveryKey(Uint8List secret) {
    final sb = StringBuffer();
    var buffer = 0;
    var bitsLeft = 0;
    for (final byte in secret) {
      buffer = (buffer << 8) | (byte & 0xFF);
      bitsLeft += 8;
      while (bitsLeft >= 5) {
        bitsLeft -= 5;
        sb.write(_alphabet[(buffer >> bitsLeft) & 0x1F]);
      }
    }
    if (bitsLeft > 0) {
      sb.write(_alphabet[(buffer << (5 - bitsLeft)) & 0x1F]);
    }
    final raw = sb.toString();
    final groups = <String>[];
    for (var i = 0; i < raw.length; i += 4) {
      final end = (i + 4 < raw.length) ? i + 4 : raw.length;
      groups.add(raw.substring(i, end));
    }
    return 'SGR-${groups.join('-')}';
  }

  /// Decodează cheia `SGR-XXXX-...` (ignorând spațiile, cratimele și majusculele)
  /// înapoi la cei 32 bytes ai secretului. Aruncă [FormatException] dacă este invalidă.
  static Uint8List decodeRecoveryKey(String input) {
    var cleaned = input.trim().toUpperCase();
    if (cleaned.startsWith('SGR-')) {
      cleaned = cleaned.substring(4);
    } else if (cleaned.startsWith('SGR')) {
      cleaned = cleaned.substring(3);
    }
    cleaned = cleaned.replaceAll(RegExp(r'[\s\-_]'), '');
    if (cleaned.isEmpty) {
      throw const FormatException('Cheia de sincronizare este goală.');
    }

    final out = <int>[];
    var buffer = 0;
    var bitsLeft = 0;
    for (var i = 0; i < cleaned.length; i++) {
      final ch = cleaned[i];
      final val = _alphabet.indexOf(ch);
      if (val < 0) {
        throw FormatException('Caracter invalid în cheia de sincronizare: $ch');
      }
      buffer = (buffer << 5) | val;
      bitsLeft += 5;
      if (bitsLeft >= 8) {
        bitsLeft -= 8;
        out.add((buffer >> bitsLeft) & 0xFF);
      }
    }

    if (out.length != 32) {
      throw const FormatException(
        'Cheia de sincronizare este incompletă sau invalidă.',
      );
    }
    return Uint8List.fromList(out);
  }

  /// Derivare deterministă HKDF-SHA256 din [syncSecret] → `authToken`, `vaultId`, `encryptionKey`.
  static Future<DerivedSyncKeys> deriveKeys(Uint8List syncSecret) async {
    final ikm = SecretKey(syncSecret);
    final saltBytes = utf8.encode(_salt);

    final authKey = await _hkdf.deriveKey(
      secretKey: ikm,
      nonce: saltBytes,
      info: utf8.encode(_infoAuth),
    );
    final encKey = await _hkdf.deriveKey(
      secretKey: ikm,
      nonce: saltBytes,
      info: utf8.encode(_infoEncryption),
    );

    final authBytes = Uint8List.fromList(await authKey.extractBytes());
    final authTokenBase64Url = base64UrlEncode(authBytes).replaceAll('=', '');

    final hash = await _sha256.hash(authBytes);
    final vaultId = hash.bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();

    return DerivedSyncKeys(
      authTokenBytes: authBytes,
      authTokenBase64Url: authTokenBase64Url,
      vaultId: vaultId,
      encryptionKey: encKey,
    );
  }

  /// Criptează [plaintext] în format binar: `0x01 || nonce(12) || ciphertext || mac(16)`.
  static Future<Uint8List> encryptBytes({
    required Uint8List plaintext,
    required SecretKey encryptionKey,
    required String vaultId,
    required String itemId,
  }) async {
    final nonce = _aesGcm.newNonce();
    final aad = utf8.encode('$vaultId:$itemId');
    final box = await _aesGcm.encrypt(
      plaintext,
      secretKey: encryptionKey,
      nonce: nonce,
      aad: aad,
    );

    final result = BytesBuilder(copy: false)
      ..addByte(_wireVersion)
      ..add(box.nonce)
      ..add(box.cipherText)
      ..add(box.mac.bytes);
    return result.toBytes();
  }

  /// Decriptează un payload binar criptat cu [encryptBytes], verificând versiunea, AAD și GCM tag.
  static Future<Uint8List> decryptBytes({
    required Uint8List encrypted,
    required SecretKey encryptionKey,
    required String vaultId,
    required String itemId,
  }) async {
    const minLen = 1 + _nonceLength + _macLength;
    if (encrypted.length < minLen) {
      throw const FormatException('Payload criptat prea scurt.');
    }
    if (encrypted[0] != _wireVersion) {
      throw FormatException(
        'Versiune de criptare nesuportată: ${encrypted[0]}.',
      );
    }

    final nonce = encrypted.sublist(1, 1 + _nonceLength);
    final macStart = encrypted.length - _macLength;
    final cipherText = encrypted.sublist(1 + _nonceLength, macStart);
    final macBytes = encrypted.sublist(macStart);

    final box = SecretBox(
      cipherText,
      nonce: nonce,
      mac: Mac(macBytes),
    );
    final aad = utf8.encode('$vaultId:$itemId');
    final clear = await _aesGcm.decrypt(
      box,
      secretKey: encryptionKey,
      aad: aad,
    );
    return Uint8List.fromList(clear);
  }
}
