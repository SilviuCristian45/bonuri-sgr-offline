import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:bonuri_sgr/services/backup_service.dart';
import 'package:flutter_test/flutter_test.dart';

Archive _buildSampleBackupArchive() {
  final archive = Archive();
  final payload = {
    'schemaVersion': 1,
    'app': 'bonuri_sgr',
    'exportedAt': '2026-12-15T19:00:00.000',
    'vouchers': [
      {
        'id': 'v-1',
        'storeName': 'Lidl',
        'amount': 4.50,
        'imageFile': 'images/v-1_bon.jpg',
      },
    ],
    'customStores': ['Magazin Colț'],
  };
  final jsonBytes = utf8.encode(jsonEncode(payload));
  archive.addFile(ArchiveFile('backup.json', jsonBytes.length, jsonBytes));

  final fakeImage = Uint8List.fromList(List<int>.generate(256, (i) => i));
  archive.addFile(
    ArchiveFile('images/v-1_bon.jpg', fakeImage.length, fakeImage),
  );
  return archive;
}

void main() {
  group('BackupService ZIP encryption (AES-256)', () {
    test('arhivele necriptate sunt detectate ca necriptate și decodate fără parolă', () {
      final zipBytes = BackupService.encodeBackupArchive(
        _buildSampleBackupArchive(),
      );

      expect(BackupService.isZipEncrypted(zipBytes), isFalse);

      final decoded = BackupService.decodeBackupBytes(zipBytes);
      final jsonFile =
          decoded.files.firstWhere((f) => f.name == 'backup.json');
      final jsonMap =
          jsonDecode(utf8.decode(jsonFile.content as List<int>))
              as Map<String, dynamic>;
      expect(jsonMap['app'], 'bonuri_sgr');
      expect((jsonMap['vouchers'] as List).length, 1);
    });

    test('arhivele cu parolă sunt criptate AES-256 și decriptate exact cu parola corectă', () {
      const secret = 'SGR-Parola#2026!';
      final zipBytes = BackupService.encodeBackupArchive(
        _buildSampleBackupArchive(),
        password: secret,
      );

      expect(BackupService.isZipEncrypted(zipBytes), isTrue);

      final decoded = BackupService.decodeBackupBytes(
        zipBytes,
        password: secret,
      );
      final jsonFile =
          decoded.files.firstWhere((f) => f.name == 'backup.json');
      final jsonMap =
          jsonDecode(utf8.decode(jsonFile.content as List<int>))
              as Map<String, dynamic>;
      expect(jsonMap['app'], 'bonuri_sgr');
      expect((jsonMap['customStores'] as List).first, 'Magazin Colț');

      final imageFile =
          decoded.files.firstWhere((f) => f.name == 'images/v-1_bon.jpg');
      expect(
        imageFile.content as List<int>,
        List<int>.generate(256, (i) => i),
      );
    });

    test('arhiva criptată fără parolă aruncă BackupPasswordException(wrongPassword: false)', () {
      final zipBytes = BackupService.encodeBackupArchive(
        _buildSampleBackupArchive(),
        password: 'parola-secreta',
      );

      expect(
        () => BackupService.decodeBackupBytes(zipBytes),
        throwsA(
          isA<BackupPasswordException>()
              .having((e) => e.wrongPassword, 'wrongPassword', isFalse),
        ),
      );
    });

    test('arhiva criptată cu parolă greșită aruncă BackupPasswordException(wrongPassword: true)', () {
      final zipBytes = BackupService.encodeBackupArchive(
        _buildSampleBackupArchive(),
        password: 'parola-corecta',
      );

      expect(
        () => BackupService.decodeBackupBytes(
          zipBytes,
          password: 'parola-gresita',
        ),
        throwsA(
          isA<BackupPasswordException>()
              .having((e) => e.wrongPassword, 'wrongPassword', isTrue),
        ),
      );
    });

    test('arhiva criptată modificată (MAC invalid) este respinsă', () {
      const secret = 'parola-integritate';
      final zipBytes = List<int>.from(
        BackupService.encodeBackupArchive(
          _buildSampleBackupArchive(),
          password: secret,
        ),
      );

      // Modifică un byte din zona de date criptate a primei intrări
      zipBytes[80] ^= 0xFF;

      expect(
        () => BackupService.decodeBackupBytes(zipBytes, password: secret),
        throwsA(isA<BackupPasswordException>()),
      );
    });
  });
}
