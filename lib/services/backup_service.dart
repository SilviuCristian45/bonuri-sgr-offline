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

/// Strategia de restaurare a unei arhive de backup ZIP.
enum BackupRestoreMode {
  /// Păstrează bonurile locale și adaugă doar bonurile noi (deduplicate după `id` și `dedupeKey`).
  merge,

  /// Șterge complet baza de date și imaginile locale, apoi încarcă exact conținutul arhivei.
  replace,
}

/// Excepție aruncată când arhiva ZIP este criptată și parola lipsește, e greșită sau MAC-ul e invalid.
class BackupPasswordException implements Exception {
  const BackupPasswordException({required this.wrongPassword});

  /// `true` dacă utilizatorul a introdus o parolă greșită (sau MAC invalid),
  /// `false` dacă arhiva este criptată dar nu s-a furnizat nicio parolă.
  final bool wrongPassword;

  String get userMessage => wrongPassword
      ? 'Parolă incorectă sau arhivă coruptă. Încearcă din nou.'
      : 'Această arhivă de backup este protejată cu parolă.';

  @override
  String toString() => 'BackupPasswordException(wrongPassword: $wrongPassword)';
}

/// Rezumatul operației de import/restaurare returnat către UI (`SettingsScreen`).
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

/// Serviciu local de Export & Import/Restore în format ZIP (necriptat sau WinZip AES-256).
///
/// Structura arhivei (`schemaVersion = 1`):
/// - `backup.json` — metadate (`app: "bonuri_sgr"`), lista de bonuri active/folosite/expirate
///   (fără coșul de gunoi) și `customStores`;
/// - `images/<voucherId>_<basename>` — fotografiile bonurilor asociate.
///
/// Invariant critic de siguranță: la import, [decodeBackupBytes] citește și verifică MAC/CRC
/// pentru toate fișierele *înainte* de a șterge baza de date în modul [BackupRestoreMode.replace].
class BackupService {
  BackupService._();
  static final BackupService instance = BackupService._();

  static const _backupJsonFileName = 'backup.json';
  static const _backupSchemaVersion = 1;

  /// Codează o arhivă ZIP, opțional criptată WinZip AES-256 dacă [password] nu este gol.
  static List<int> encodeBackupArchive(
    Archive archive, {
    String? password,
  }) {
    final normalizedPassword =
        (password != null && password.isNotEmpty) ? password : null;
    final encoder = ZipEncoder(password: normalizedPassword);
    return encoder.encode(archive);
  }

  /// Verifică rapid din header-ele ZIP (fără decompresie) dacă arhiva este protejată cu parolă.
  static bool isZipEncrypted(List<int> bytes) {
    final directory = ZipDirectory();
    directory.read(InputMemoryStream(bytes));
    return directory.fileHeaders.any(
      (header) => (header.generalPurposeBitFlag & 0x1) != 0,
    );
  }

  /// Verifică dacă fișierul `.zip` de pe disc este protejat cu parolă.
  Future<bool> isBackupFileEncrypted(String zipPath) async {
    final zipFile = File(zipPath);
    if (!await zipFile.exists()) {
      throw const FormatException('Fișierul selectat nu există.');
    }
    final bytes = await zipFile.readAsBytes();
    try {
      return isZipEncrypted(bytes);
    } catch (_) {
      throw const FormatException(
        'Fișierul selectat nu este o arhivă ZIP validă.',
      );
    }
  }

  /// Decodează și verifică integritatea/criptarea unei arhive ZIP de backup.
  /// Aruncă [BackupPasswordException] dacă parola lipsește sau este greșită.
  static Archive decodeBackupBytes(
    List<int> bytes, {
    String? password,
  }) {
    final normalizedPassword =
        (password != null && password.isNotEmpty) ? password : null;
    try {
      final archive = ZipDecoder().decodeBytes(
        bytes,
        verify: true,
        password: normalizedPassword,
      );
      // Forțează citirea și verificarea MAC/CRC pentru toate fișierele înainte de a modifica DB-ul.
      for (final file in archive.files) {
        if (file.isFile) {
          file.content;
        }
      }
      return archive;
    } on ArchivePasswordException {
      throw BackupPasswordException(wrongPassword: normalizedPassword != null);
    } on ArchiveMacException {
      throw BackupPasswordException(wrongPassword: normalizedPassword != null);
    }
  }

  /// Verifică dacă parola furnizată decriptează corect fișierul ZIP și conține un `backup.json` valid.
  Future<void> verifyBackupPassword({
    required String zipPath,
    required String password,
  }) async {
    final zipFile = File(zipPath);
    if (!await zipFile.exists()) {
      throw const FormatException('Fișierul selectat nu există.');
    }
    final bytes = await zipFile.readAsBytes();
    final archive = decodeBackupBytes(bytes, password: password);
    _extractAndValidatePayload(archive);
  }

  static Map<String, dynamic> _extractAndValidatePayload(Archive archive) {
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
    return decoded;
  }

  /// Creează arhiva ZIP (`sgr_backup_YYYY-MM-DD.zip` sau `..._criptat.zip`) cu toate bonurile,
  /// magazinele personalizate și imaginile salvate, apoi deschide meniul de partajare/salvare.
  Future<File> exportBackupZip({
    bool shareImmediately = true,
    String? password,
  }) async {
    final vouchers = await DatabaseService.instance.getAllVouchers();
    final customStores = await DatabaseService.instance.getCustomStores();
    final isEncrypted = password != null && password.isNotEmpty;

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
      'encrypted': isEncrypted,
      'vouchers': serializedVouchers,
      'customStores': customStores,
    };

    final jsonBytes = utf8.encode(
      const JsonEncoder.withIndent('  ').convert(payload),
    );
    archive.addFile(
      ArchiveFile(_backupJsonFileName, jsonBytes.length, jsonBytes),
    );

    final zipData = encodeBackupArchive(archive, password: password);
    final tempDir = await getTemporaryDirectory();
    final dateTag = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final fileName = isEncrypted
        ? 'sgr_backup_${dateTag}_criptat.zip'
        : 'sgr_backup_$dateTag.zip';
    final zipPath = p.join(tempDir.path, fileName);
    final zipFile = File(zipPath);
    await zipFile.writeAsBytes(zipData, flush: true);

    if (shareImmediately) {
      await AuthService.instance.runWithoutRelock(
        () => SharePlus.instance.share(
          ShareParams(
            files: [XFile(zipFile.path, mimeType: 'application/zip')],
            subject: isEncrypted
                ? 'Backup Criptat Bonuri SGR ($dateTag)'
                : 'Backup Bonuri SGR ($dateTag)',
            text:
                'Arhivă backup Bonuri SGR${isEncrypted ? ' (criptată AES-256)' : ''}: ${vouchers.length} bonuri, ${customStores.length} magazine personalizate.',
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

  /// Validează și restaurează o arhivă `.zip` (necriptată sau criptată AES-256)
  /// în modul ales (Îmbinare sau Suprascriere).
  Future<BackupImportResult> importBackupZip({
    required String zipPath,
    required BackupRestoreMode mode,
    required AppSettingsModel settings,
    String? password,
  }) async {
    final zipFile = File(zipPath);
    if (!await zipFile.exists()) {
      throw const FormatException('Fișierul selectat nu există.');
    }

    final bytes = await zipFile.readAsBytes();
    final archive = decodeBackupBytes(bytes, password: password);
    final decoded = _extractAndValidatePayload(archive);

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
