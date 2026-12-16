import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'auth_service.dart';
import 'sgr_receipt_parser.dart';

/// Rezultatul unei scanări individuale reușite (date parsate + calea imaginii salvate local).
class ScanResult {
  const ScanResult({
    required this.parsedReceipt,
    required this.savedImagePath,
  });

  final ParsedSgrReceipt parsedReceipt;
  final String savedImagePath;
}

/// Rezultatul unei scanări în serie (Batch din Galerie sau Share-to-App cu mai multe poze).
class BatchScanSummary {
  const BatchScanSummary({
    required this.validResults,
    required this.skippedNonReceiptCount,
    required this.failedCount,
  });

  final List<ScanResult> validResults;
  final int skippedNonReceiptCount;
  final int failedCount;

  int get totalProcessed =>
      validResults.length + skippedNonReceiptCount + failedCount;
}

/// Aruncată când imaginea nu pare să fie un bon SGR (filtrată de `SgrReceiptParser.isLikelyReceipt`).
class NotAnSgrReceiptException implements Exception {
  const NotAnSgrReceiptException();
}

/// Aruncată când fișierul imagine nu poate fi citit/procesat tehnic de ML Kit.
class ReceiptScanException implements Exception {
  const ReceiptScanException(this.userMessage);
  final String userMessage;
}

/// Serviciu 100% on-device pentru captură/import imagini, OCR (ML Kit Latin) și citire coduri de bare.
///
/// Ciclul de viață al imaginilor:
/// 1. Imaginea selectată este copiată imediat în `<AppDocuments>/voucher_images/sgr_<uuid><ext>`.
/// 2. Se rulează local `TextRecognizer` + `BarcodeScanner` și se parsează cu [SgrReceiptParser].
/// 3. Dacă imaginea nu este bon SGR sau procesarea eșuează, copia este ștearsă imediat.
/// 4. Dacă utilizatorul anulează salvarea în `VoucherFormScreen`, curățarea se face în `dispose()`.
///
/// Important: Toate apelurile `ImagePicker` rulează în `AuthService.instance.runWithoutRelock`
/// pentru a evita re-blocarea aplicației la întoarcerea din cameră/galerie.
class OcrScannerService {
  OcrScannerService._();
  static final OcrScannerService instance = OcrScannerService._();

  final ImagePicker _picker = ImagePicker();
  final Uuid _uuid = const Uuid();

  /// Capturează sau importă o imagine, rulează local OCR + Barcode Scanning
  /// și salvează o copie comprimată a imaginii în directorul aplicației.
  Future<ScanResult?> scanFromSource(
    ImageSource source, {
    List<String> customStores = const [],
  }) async {
    final picked = await AuthService.instance.runWithoutRelock(
      () => _picker.pickImage(
        source: source,
        imageQuality: 80,
        maxWidth: 1600,
        maxHeight: 2400,
      ),
    );
    if (picked == null) return null;

    final textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);
    final barcodeScanner = BarcodeScanner(formats: [BarcodeFormat.all]);
    try {
      return await _processPickedPath(
        picked.path,
        textRecognizer: textRecognizer,
        barcodeScanner: barcodeScanner,
        customStores: customStores,
      );
    } finally {
      await textRecognizer.close();
      await barcodeScanner.close();
    }
  }

  /// Permite selectarea și analiza în serie a mai multor poze din galerie (Batch Scan).
  /// Returnează `null` dacă utilizatorul a anulat selecția.
  Future<BatchScanSummary?> scanMultipleFromGallery({
    List<String> customStores = const [],
    void Function(int current, int total)? onProgress,
  }) async {
    final pickedList = await AuthService.instance.runWithoutRelock(
      () => _picker.pickMultiImage(
        imageQuality: 80,
        maxWidth: 1600,
        maxHeight: 2400,
      ),
    );
    if (pickedList.isEmpty) return null;

    final validResults = <ScanResult>[];
    var skippedNonReceipt = 0;
    var failedCount = 0;

    final textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);
    final barcodeScanner = BarcodeScanner(formats: [BarcodeFormat.all]);

    try {
      for (var i = 0; i < pickedList.length; i++) {
        onProgress?.call(i + 1, pickedList.length);
        try {
          final res = await _processPickedPath(
            pickedList[i].path,
            textRecognizer: textRecognizer,
            barcodeScanner: barcodeScanner,
            customStores: customStores,
          );
          validResults.add(res);
        } on NotAnSgrReceiptException {
          skippedNonReceipt++;
        } catch (e, st) {
          debugPrint('Batch scan item ${i + 1} failed: $e\n$st');
          failedCount++;
        }
      }
    } finally {
      await textRecognizer.close();
      await barcodeScanner.close();
    }

    return BatchScanSummary(
      validResults: validResults,
      skippedNonReceiptCount: skippedNonReceipt,
      failedCount: failedCount,
    );
  }

  /// Procesează o listă de căi locale de imagini (ex. primite prin Android Share Sheet).
  Future<BatchScanSummary> scanFromFilePaths(
    List<String> filePaths, {
    List<String> customStores = const [],
    void Function(int current, int total)? onProgress,
  }) async {
    final validResults = <ScanResult>[];
    var skippedNonReceipt = 0;
    var failedCount = 0;

    final textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);
    final barcodeScanner = BarcodeScanner(formats: [BarcodeFormat.all]);

    try {
      for (var i = 0; i < filePaths.length; i++) {
        onProgress?.call(i + 1, filePaths.length);
        try {
          final res = await _processPickedPath(
            filePaths[i],
            textRecognizer: textRecognizer,
            barcodeScanner: barcodeScanner,
            customStores: customStores,
          );
          validResults.add(res);
        } on NotAnSgrReceiptException {
          skippedNonReceipt++;
        } catch (e, st) {
          debugPrint('Shared image ${i + 1} failed: $e\n$st');
          failedCount++;
        }
      }
    } finally {
      await textRecognizer.close();
      await barcodeScanner.close();
    }

    return BatchScanSummary(
      validResults: validResults,
      skippedNonReceiptCount: skippedNonReceipt,
      failedCount: failedCount,
    );
  }

  Future<ScanResult> _processPickedPath(
    String sourcePath, {
    required TextRecognizer textRecognizer,
    required BarcodeScanner barcodeScanner,
    List<String> customStores = const [],
  }) async {
    final savedPath = await saveCompressedBackupImage(sourcePath);
    final inputImage = InputImage.fromFilePath(savedPath);

    try {
      final recognizedText = await textRecognizer.processImage(inputImage);
      final barcodes = await barcodeScanner.processImage(inputImage);

      String? barcodeValue;
      String? barcodeType;

      if (barcodes.isNotEmpty) {
        // Prioritizează codurile de bare 1D numerice/alfanumerice lungi (tipice bonurilor SGR)
        final sorted = [...barcodes]..sort((a, b) {
            final lenA = (a.rawValue ?? '').length;
            final lenB = (b.rawValue ?? '').length;
            return lenB.compareTo(lenA);
          });
        final best = sorted.first;
        barcodeValue = best.rawValue ?? best.displayValue;
        barcodeType = _mapBarcodeFormat(best.format);
      }

      final parsed = SgrReceiptParser.parse(
        ocrText: recognizedText.text,
        scannedBarcodeValue: barcodeValue,
        scannedBarcodeType: barcodeType,
        customStores: customStores,
      );

      if (!parsed.isLikelyReceipt) {
        await _deleteSilently(savedPath);
        throw const NotAnSgrReceiptException();
      }

      return ScanResult(
        parsedReceipt: parsed,
        savedImagePath: savedPath,
      );
    } on NotAnSgrReceiptException {
      rethrow;
    } catch (e, st) {
      debugPrint('OcrScannerService.scanFromSource failed: $e\n$st');
      await _deleteSilently(savedPath);
      throw const ReceiptScanException(
        'Imaginea selectată nu a putut fi citită. Încearcă o altă poză clară a bonului SGR.',
      );
    }
  }

  Future<void> _deleteSilently(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) {
        await f.delete();
      }
    } catch (_) {}
  }

  /// Returnează directorul dedicat pentru imaginile bonurilor.
  Future<Directory> getImagesDirectory() async {
    final appDir = await getApplicationDocumentsDirectory();
    final imagesDir = Directory(p.join(appDir.path, 'voucher_images'));
    if (!await imagesDir.exists()) {
      await imagesDir.create(recursive: true);
    }
    return imagesDir;
  }

  /// Copiază imaginea în directorul local intern al aplicației ca backup permanent.
  Future<String> saveCompressedBackupImage(String sourcePath) async {
    final imagesDir = await getImagesDirectory();
    final ext = p.extension(sourcePath).isNotEmpty ? p.extension(sourcePath) : '.jpg';
    final fileName = 'sgr_${_uuid.v4()}$ext';
    final targetPath = p.join(imagesDir.path, fileName);
    await File(sourcePath).copy(targetPath);
    return targetPath;
  }

  static String _mapBarcodeFormat(BarcodeFormat format) {
    switch (format) {
      case BarcodeFormat.code128:
        return 'code128';
      case BarcodeFormat.code39:
        return 'code39';
      case BarcodeFormat.code93:
        return 'code93';
      case BarcodeFormat.ean13:
        return 'ean13';
      case BarcodeFormat.ean8:
        return 'ean8';
      case BarcodeFormat.itf:
        return 'itf';
      case BarcodeFormat.upca:
        return 'upca';
      case BarcodeFormat.upce:
        return 'upce';
      case BarcodeFormat.qrCode:
        return 'qr';
      case BarcodeFormat.pdf417:
        return 'pdf417';
      case BarcodeFormat.dataMatrix:
        return 'datamatrix';
      default:
        return 'code128';
    }
  }
}
