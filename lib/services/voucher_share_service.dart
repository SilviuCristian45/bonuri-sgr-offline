import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:barcode_widget/barcode_widget.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/sgr_voucher.dart';
import 'auth_service.dart';

/// Generează o imagine PNG curată tip „Wallet Pass” (fundal alb, contrast maxim)
/// gata de trimis pe WhatsApp / Share Sheet în familie și scanat direct la casă.
class VoucherShareService {
  VoucherShareService._();
  static final VoucherShareService instance = VoucherShareService._();

  /// Mapează tipul salvat în DB (`code128`, `ean13`, `ean8`, `itf`, `code39`, `qr`)
  /// la generatorul `Barcode` potrivit, cu fallback sigur pe `Code 128` dacă valoarea
  /// nu respectă lungimea/formatul strict al standardului (ex. EAN-13 != 13 cifre).
  static Barcode resolveBarcode(String type, String value) {
    switch (type.toLowerCase()) {
      case 'ean13':
        if (RegExp(r'^\d{13}$').hasMatch(value)) return Barcode.ean13();
        return Barcode.code128();
      case 'ean8':
        if (RegExp(r'^\d{8}$').hasMatch(value)) return Barcode.ean8();
        return Barcode.code128();
      case 'itf':
        if (RegExp(r'^\d+$').hasMatch(value) && value.length.isEven) {
          return Barcode.itf();
        }
        return Barcode.code128();
      case 'code39':
        return Barcode.code39();
      case 'qr':
        return Barcode.qrCode();
      default:
        return Barcode.code128();
    }
  }

  /// Randează un bon individual într-o imagine PNG curată (1080px lățime) cu cod de bare scanabil.
  Future<Uint8List> renderWalletPassPng(SgrVoucher voucher) async {
    const double width = 1080;
    final bool isQr = voucher.barcodeType.toLowerCase() == 'qr';
    final double height = isQr ? 920 : 720;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, width, height));

    // Fundal alb pur (ideal pentru orice scanner laser/optic de la casă)
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width, height),
      Paint()..color = const Color(0xFFFFFFFF),
    );

    // Bandă superioară verde smarald
    const accentColor = Color(0xFF0D9468);
    const darkText = Color(0xFF111827);
    const mutedText = Color(0xFF6B7280);
    const borderColor = Color(0xFFE5E7EB);

    canvas.drawRect(
      const Rect.fromLTWH(0, 0, width, 18),
      Paint()..color = accentColor,
    );

    // Etichetă superioară
    _drawText(
      canvas,
      'BON GARANȚIE SGR',
      offset: const Offset(56, 48),
      style: const TextStyle(
        color: accentColor,
        fontSize: 24,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.8,
      ),
      maxWidth: 600,
    );

    // Numele magazinului
    _drawText(
      canvas,
      voucher.storeName,
      offset: const Offset(56, 86),
      style: const TextStyle(
        color: darkText,
        fontSize: 48,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.6,
      ),
      maxWidth: 660,
    );

    // Filială / locație (dacă există)
    final branch = voucher.branchLocation?.trim() ?? '';
    if (branch.isNotEmpty) {
      _drawText(
        canvas,
        'Filială: $branch',
        offset: const Offset(56, 146),
        style: const TextStyle(
          color: mutedText,
          fontSize: 26,
          fontWeight: FontWeight.w500,
        ),
        maxWidth: 660,
      );
    }

    // Suma mare în colțul din dreapta sus
    final amountStr = voucher.amount.toStringAsFixed(2).replaceAll('.', ',');
    _drawText(
      canvas,
      amountStr,
      offset: const Offset(720, 56),
      style: const TextStyle(
        color: darkText,
        fontSize: 72,
        fontWeight: FontWeight.w800,
        letterSpacing: -1.5,
      ),
      maxWidth: 304,
      textAlign: TextAlign.right,
    );
    _drawText(
      canvas,
      'RON',
      offset: const Offset(720, 138),
      style: const TextStyle(
        color: accentColor,
        fontSize: 28,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.2,
      ),
      maxWidth: 304,
      textAlign: TextAlign.right,
    );

    // Separator
    canvas.drawLine(
      const Offset(56, 206),
      const Offset(width - 56, 206),
      Paint()
        ..color = borderColor
        ..strokeWidth = 2,
    );

    // Zonă cod de bare pe fundal alb pur cu quiet zone generoasă
    final barcodeValue = voucher.barcodeValue.trim();
    if (barcodeValue.isNotEmpty) {
      final barcode = resolveBarcode(voucher.barcodeType, barcodeValue);
      final double bcWidth = isQr ? 420 : 880;
      final double bcHeight = isQr ? 420 : 250;
      final double bcLeft = (width - bcWidth) / 2;
      final double bcTop = isQr ? 248 : 264;

      try {
        final elements = barcode.make(
          barcodeValue,
          width: bcWidth,
          height: bcHeight,
          drawText: false,
        );
        final blackPaint = Paint()..color = const Color(0xFF000000);
        for (final el in elements) {
          if (el is BarcodeBar && el.black) {
            canvas.drawRect(
              Rect.fromLTWH(
                bcLeft + el.left,
                bcTop + el.top,
                el.width,
                el.height,
              ),
              blackPaint,
            );
          }
        }
      } catch (_) {
        // Fallback: afișăm doar codul text mare mai jos.
      }

      // Valoarea codului de bare centrată sub bare
      _drawText(
        canvas,
        barcodeValue,
        offset: Offset(56, bcTop + bcHeight + 28),
        style: const TextStyle(
          color: darkText,
          fontSize: 32,
          fontWeight: FontWeight.w700,
          letterSpacing: 3.0,
        ),
        maxWidth: width - 112,
        textAlign: TextAlign.center,
      );
    } else {
      _drawText(
        canvas,
        'Fără cod de bare salvat',
        offset: const Offset(56, 360),
        style: const TextStyle(
          color: mutedText,
          fontSize: 30,
          fontWeight: FontWeight.w600,
        ),
        maxWidth: width - 112,
        textAlign: TextAlign.center,
      );
    }

    // Separator inferior
    final double footerY = height - 104;
    canvas.drawLine(
      Offset(56, footerY - 22),
      Offset(width - 56, footerY - 22),
      Paint()
        ..color = borderColor
        ..strokeWidth = 2,
    );

    final dateFmt = DateFormat('dd.MM.yyyy');
    _drawText(
      canvas,
      'Emis: ${dateFmt.format(voucher.issueDate)}',
      offset: Offset(56, footerY),
      style: const TextStyle(
        color: mutedText,
        fontSize: 26,
        fontWeight: FontWeight.w500,
      ),
      maxWidth: 460,
    );
    _drawText(
      canvas,
      'Expiră: ${dateFmt.format(voucher.expiryDate)}',
      offset: Offset(520, footerY),
      style: const TextStyle(
        color: darkText,
        fontSize: 26,
        fontWeight: FontWeight.w700,
      ),
      maxWidth: 504,
      textAlign: TextAlign.right,
    );

    final picture = recorder.endRecording();
    final image = await picture.toImage(width.toInt(), height.toInt());
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return byteData!.buffer.asUint8List();
  }

  /// Partajează unul sau mai multe bonuri ca imagini Wallet Pass PNG (ex. WhatsApp).
  Future<void> shareVouchers(List<SgrVoucher> vouchers) async {
    if (vouchers.isEmpty) return;

    final tempDir = await getTemporaryDirectory();
    final files = <XFile>[];

    for (var i = 0; i < vouchers.length; i++) {
      final v = vouchers[i];
      if (v.barcodeValue.trim().isEmpty &&
          v.imagePath != null &&
          File(v.imagePath!).existsSync()) {
        files.add(XFile(v.imagePath!));
        continue;
      }

      final bytes = await renderWalletPassPng(v);
      final safeStore = v.storeName
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '_');
      final filePath = p.join(
        tempDir.path,
        'bon_sgr_${safeStore}_${i + 1}_${v.id.substring(0, 6)}.png',
      );
      final file = File(filePath);
      await file.writeAsBytes(bytes, flush: true);
      files.add(XFile(file.path, mimeType: 'image/png'));
    }

    final total = vouchers.fold<double>(0.0, (s, v) => s + v.amount);
    final totalStr = '${total.toStringAsFixed(2).replaceAll('.', ',')} RON';
    final shareText = vouchers.length == 1
        ? 'Bon SGR ${vouchers.first.storeName} · $totalStr'
        : '${vouchers.length} bonuri SGR (${vouchers.first.storeName}) · Total $totalStr';

    await AuthService.instance.runWithoutRelock(
      () => SharePlus.instance.share(
        ShareParams(
          files: files,
          text: shareText,
          subject: shareText,
        ),
      ),
    );
  }

  void _drawText(
    Canvas canvas,
    String text, {
    required Offset offset,
    required TextStyle style,
    required double maxWidth,
    TextAlign textAlign = TextAlign.left,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: ui.TextDirection.ltr,
      textAlign: textAlign,
      maxLines: 1,
      ellipsis: '…',
    )..layout(minWidth: maxWidth, maxWidth: maxWidth);
    painter.paint(canvas, offset);
  }
}
