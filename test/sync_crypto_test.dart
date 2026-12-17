import 'dart:convert';
import 'dart:typed_data';

import 'package:bonuri_sgr/models/app_settings_model.dart';
import 'package:bonuri_sgr/services/sync_crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SyncCrypto E2EE', () {
    test('default settings dezactivează sincronizarea și setează bonuri.duckdns.org', () {
      const s = AppSettingsModel();
      expect(s.isSyncEnabled, isFalse);
      expect(s.syncServerUrl, 'https://bonuri.duckdns.org');
    });

    test('encode/decode recovery key păstrează exact cei 32 bytes ai secretului', () {
      final secret = SyncCrypto.generateSyncSecret();
      expect(secret.length, 32);

      final encoded = SyncCrypto.encodeRecoveryKey(secret);
      expect(encoded.startsWith('SGR-'), isTrue);

      final decoded = SyncCrypto.decodeRecoveryKey(encoded);
      expect(decoded, equals(secret));

      // Ignoră litere mici, spații și cratime.
      final messy = encoded.toLowerCase().replaceAll('-', '  ');
      expect(SyncCrypto.decodeRecoveryKey(messy), equals(secret));
    });

    test('deriveKeys produce vaultId 64 hex determinist și chei separate', () async {
      final secret = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
      final k1 = await SyncCrypto.deriveKeys(secret);
      final k2 = await SyncCrypto.deriveKeys(secret);

      expect(k1.vaultId, equals(k2.vaultId));
      expect(RegExp(r'^[a-f0-9]{64}$').hasMatch(k1.vaultId), isTrue);
      expect(k1.authTokenBase64Url, equals(k2.authTokenBase64Url));

      final encBytes = await k1.encryptionKey.extractBytes();
      expect(encBytes, isNot(equals(k1.authTokenBytes)));
    });

    test('encryptBytes / decryptBytes AES-256-GCM verifică integritatea și AAD', () async {
      final secret = SyncCrypto.generateSyncSecret();
      final keys = await SyncCrypto.deriveKeys(secret);
      final clear = Uint8List.fromList(utf8.encode('{"storeName":"Lidl","amount":12.5}'));

      final encrypted = await SyncCrypto.encryptBytes(
        plaintext: clear,
        encryptionKey: keys.encryptionKey,
        vaultId: keys.vaultId,
        itemId: 'voucher-1',
      );
      expect(encrypted[0], 0x01);

      final decrypted = await SyncCrypto.decryptBytes(
        encrypted: encrypted,
        encryptionKey: keys.encryptionKey,
        vaultId: keys.vaultId,
        itemId: 'voucher-1',
      );
      expect(decrypted, equals(clear));

      // AAD diferit (alt itemId) trebuie respins.
      expect(
        () => SyncCrypto.decryptBytes(
          encrypted: encrypted,
          encryptionKey: keys.encryptionKey,
          vaultId: keys.vaultId,
          itemId: 'voucher-2',
        ),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );

      // Modificarea unui byte din ciphertext trebuie respinsă.
      final tampered = Uint8List.fromList(encrypted);
      tampered[20] ^= 0xFF;
      expect(
        () => SyncCrypto.decryptBytes(
          encrypted: tampered,
          encryptionKey: keys.encryptionKey,
          vaultId: keys.vaultId,
          itemId: 'voucher-1',
        ),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
    });
  });
}
