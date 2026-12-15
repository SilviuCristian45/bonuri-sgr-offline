import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/app_settings_model.dart';
import '../models/sgr_voucher.dart';
import 'auth_service.dart';
import 'database_service.dart';
import 'notification_service.dart';
import 'ocr_scanner_service.dart';

enum BackupRestoreMode {
  merge,
  replace,
}

class BackupImportResult {
  const BackupImportResult({
    required this.importedCount,
    required this.skippedDuplicates,
    required this.restoredImagesCount,
    required this.customStoresCount,
  });

  final int importedCount;
  final int skippedDuplicates;
  final int restoredImagesCount;
  final int customStoresCount;
}

class BackupService {
  BackupService._();
  static final BackupService instance = BackupService._();

  static const _backupJsonFileName = 'backup.json';
  static const _backupSchemaVersion = 1;

  /// Creează arhiva ZIP (`sgr_backup_YYYY-MM-DD.zip`) cu toate bonurile,
  /// magazinele personalizate și imaginile salvate, apoi deschide meniul de partajare/salvare.
  Future<File> exportBackupZip({bool shareImmediately = true}) async {
    final vouchers = await DatabaseService.instance.getAllVouchers();
    final customStores = await DatabaseService.instance.getCustomStores();

    final archive = Archive();
    final serializedVouchers = <Map<String, dynamic>>[];

    for (final voucher in vouchers) {
      String? relativeImageName;
      if (voucher.imagePath != null && voucher.imagePath!.isNotEmpty) {
        final imageFile = File(voucher.imagePath!);
        if (await imageFile.exists()) {
          final baseName = '${voucher.id}_${p.basename(imageFile.path)}';
          relativeImageName = 'images/$baseName';
          final bytes = await imageFile.readAsBytes();
          archive.addFile(ArchiveFile(relativeImageName, bytes.length, bytes));
        }
      }
      serializedVouchers.add(
        voucher.toBackupJson(relativeImageName: relativeImageName),
      );
    }

    final payload = {
      'schemaVersion': _backupSchemaVersion,
      'app': 'bonuri_sgr',
      'exportedAt': DateTime.now().toIso8601String(),
      'vouchers': serializedVouchers,
      'customStores': customStores,
    };

    final jsonBytes = utf8.encode(
      const JsonEncoder.withIndent('  ').convert(payload),
    );
    archive.addFile(
      ArchiveFile(_backupJsonFileName, jsonBytes.length, jsonBytes),
    );

    final zipData = ZipEncoder().encode(archive);
    final tempDir = await getTemporaryDirectory();
    final dateTag = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final zipPath = p.join(tempDir.path, 'sgr_backup_$dateTag.zip');
    final zipFile = File(zipPath);
    await zipFile.writeAsBytes(zipData, flush: true);

    if (shareImmediately) {
      await AuthService.instance.runWithoutRelock(
        () => SharePlus.instance.share(
          ShareParams(
            files: [XFile(zipFile.path, mimeType: 'application/zip')],
            subject: 'Backup Bonuri SGR ($dateTag)',
            text:
                'Arhivă backup Bonuri SGR: ${vouchers.length} bonuri, ${customStores.length} magazine personalizate.',
          ),
        ),
      );
    }

    return zipFile;
  }

  /// Deschide selectorul de fișiere pentru a alege un fișier `.zip` de backup.
  Future<String?> pickBackupZipPath() async {
    final files = await AuthService.instance.runWithoutRelock(
      () => FilePicker.pickFiles(
        dialogTitle: 'Selectează arhiva backup Bonuri SGR (.zip)',
        type: FileType.custom,
        allowedExtensions: ['zip'],
      ),
    );
    if (files.isEmpty) return null;
    return files.first.path;
  }

  /// Validează și restaurează o arhivă `.zip` în modul ales (Îmbinare sau Suprascriere).
  Future<BackupImportResult> importBackupZip({
    required String zipPath,
    required BackupRestoreMode mode,
    required AppSettingsModel settings,
  }) async {
    final zipFile = File(zipPath);
    if (!await zipFile.exists()) {
      throw const FormatException('Fișierul selectat nu există.');
    }

    final bytes = await zipFile.readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);

    final backupEntry = archive.files
        .where((f) => f.isFile && f.name == _backupJsonFileName)
        .firstOrNull;
    if (backupEntry == null) {
      throw const FormatException(
        'Arhiva ZIP nu conține fișierul valid backup.json.',
      );
    }

    final decoded = jsonDecode(utf8.decode(backupEntry.content as List<int>));
    if (decoded is! Map<String, dynamic> ||
        decoded['vouchers'] is! List ||
        decoded['app'] != 'bonuri_sgr') {
      throw const FormatException(
        'Structura backup.json nu este validă pentru Bonuri SGR.',
      );
    }

    final db = DatabaseService.instance;
    final imagesDir = await OcrScannerService.instance.getImagesDirectory();

    if (mode == BackupRestoreMode.replace) {
      await db.deleteAllVouchers();
      await db.deleteAllCustomStores();
      if (await imagesDir.exists()) {
        await for (final entity in imagesDir.list()) {
          if (entity is File) {
            try {
              await entity.delete();
            } catch (_) {}
          }
        }
      }
    }

    final existingVouchers = await db.getAllVouchers();
    final existingIds = existingVouchers.map((v) => v.id).toSet();
    final existingKeys = existingVouchers.map((v) => v.dedupeKey).toSet();

    final imageArchiveMap = <String, ArchiveFile>{
      for (final file in archive.files)
        if (file.isFile && file.name.startsWith('images/')) file.name: file,
    };

    var importedCount = 0;
    var skippedDuplicates = 0;
    var restoredImagesCount = 0;

    final rawVouchers = decoded['vouchers'] as List;
    for (final item in rawVouchers) {
      if (item is! Map<String, dynamic>) continue;

      final candidate = SgrVoucher.fromBackupJson(item);
      if (mode == BackupRestoreMode.merge &&
          (existingIds.contains(candidate.id) ||
              existingKeys.contains(candidate.dedupeKey))) {
        skippedDuplicates++;
        continue;
      }

      String? restoredImagePath;
      final imageRelPath = item['imageFile'] as String?;
      if (imageRelPath != null && imageArchiveMap.containsKey(imageRelPath)) {
        final imageEntry = imageArchiveMap[imageRelPath]!;
        final safeName = p.basename(imageRelPath);
        final targetPath = p.join(imagesDir.path, safeName);
        await File(targetPath).writeAsBytes(
          imageEntry.content as List<int>,
          flush: true,
        );
        restoredImagePath = targetPath;
        restoredImagesCount++;
      }

      final voucherToSave = candidate.copyWith(imagePath: restoredImagePath);
      await db.insertVoucher(voucherToSave);
      existingIds.add(voucherToSave.id);
      existingKeys.add(voucherToSave.dedupeKey);
      importedCount++;
    }

    var customStoresCount = 0;
    final rawStores = decoded['customStores'];
    if (rawStores is List) {
      for (final store in rawStores) {
        if (store is String && store.trim().isNotEmpty) {
          await db.addCustomStore(store.trim());
          customStoresCount++;
        }
      }
    }

    // Reprogramează notificările pentru toate bonurile active după import.
    final allVouchers = await db.getAllVouchers();
    await NotificationService.instance.rescheduleAll(allVouchers, settings);

    return BackupImportResult(
      importedCount: importedCount,
      skippedDuplicates: skippedDuplicates,
      restoredImagesCount: restoredImagesCount,
      customStoresCount: customStoresCount,
    );
  }
}
