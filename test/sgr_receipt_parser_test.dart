import 'package:bonuri_sgr/services/sgr_receipt_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SgrReceiptParser', () {
    test('detectează bon Lidl din indicii secundare Tomra + Valabilitate 12 luni', () {
      const ocrText = '''
TOMRA
Sistemul de Garantie-Returnare
10.03.2024 14:22
PET 0.5L - 3 x 0,50 RON
Total: 1,50 RON
Valabilitate voucher 12 luni
98765432101234567890
''';

      final parsed = SgrReceiptParser.parse(ocrText: ocrText);

      expect(parsed.storeName, 'Lidl');
      expect(parsed.isKnownStore, isTrue);
      expect(parsed.amount, 1.50);
      expect(parsed.issueDate, DateTime(2024, 3, 10));
      expect(parsed.expiryDate, DateTime(2025, 3, 10));
      expect(parsed.barcodeValue, '98765432101234567890');
    });

    test('detectează bon Carrefour cu dată DD-MMM-YYYY în engleză și sumă cu punct', () {
      const ocrText = '''
Aplicația Carrefour
Act for Good - Voucher SGR
Data: 13-JAN-2025
Ambalaje SGR: 6 buc
RON 3.00
Valabil 6 luni de la emitere
1234 5678 9012 3456 78
''';

      final parsed = SgrReceiptParser.parse(ocrText: ocrText);

      expect(parsed.storeName, 'Carrefour');
      expect(parsed.isKnownStore, isTrue);
      expect(parsed.amount, 3.00);
      expect(parsed.issueDate, DateTime(2025, 1, 13));
      expect(parsed.expiryDate, DateTime(2025, 7, 13));
      expect(parsed.barcodeValue, '123456789012345678');
    });

    test('detectează bon Penny (REWE) cu format Total: 9,00RON și dată în română', () {
      const ocrText = '''
REWE ROMANIA - PENNY MARKET
RVM X Proline
05-MAI-2025 09:15
Total: 9,00RON
Valabilitate: 1 an
''';

      final parsed = SgrReceiptParser.parse(
        ocrText: ocrText,
        scannedBarcodeValue: '594123456789012345',
        scannedBarcodeType: 'code128',
      );

      expect(parsed.storeName, 'Penny');
      expect(parsed.isKnownStore, isTrue);
      expect(parsed.amount, 9.00);
      expect(parsed.issueDate, DateTime(2025, 5, 5));
      expect(parsed.expiryDate, DateTime(2026, 5, 5));
      expect(parsed.barcodeValue, '594123456789012345');
      expect(parsed.barcodeType, 'code128');
    });

    test('detectează bon Kaufland din slogan secundar și expirare 30 zile', () {
      const ocrText = '''
Să reciclezi e mai ușor decât crezi!
Voucher garanție-returnare
06.12.2023
0,50 RON
Valabil 30 zile
990011223344556677
''';

      final parsed = SgrReceiptParser.parse(ocrText: ocrText);

      expect(parsed.storeName, 'Kaufland');
      expect(parsed.isKnownStore, isTrue);
      expect(parsed.amount, 0.50);
      expect(parsed.issueDate, DateTime(2023, 12, 6));
      expect(parsed.expiryDate, DateTime(2024, 1, 5));
      expect(parsed.barcodeValue, '990011223344556677');
    });

    test('suport universal pentru un magazin generic necunoscut și default 12 luni', () {
      const ocrText = '''
S.C. MARKET COLTUL STRAZII S.R.L.
Voucher SGR RetuRO
Data: 2025-02-10
Valoare: 4,50 RON
11223344556677889900
''';

      final parsed = SgrReceiptParser.parse(ocrText: ocrText);

      expect(parsed.storeName, 'Market Coltul Strazii');
      expect(parsed.isKnownStore, isFalse);
      expect(parsed.amount, 4.50);
      expect(parsed.issueDate, DateTime(2025, 2, 10));
      expect(parsed.expiryDate, DateTime(2026, 2, 10));
      expect(parsed.barcodeValue, '11223344556677889900');
    });

    test('recunoaște magazin personalizat salvat anterior de utilizator', () {
      const ocrText = '''
BĂCĂNIA VERDE CLUJ
13-IAN-2025
RON 2.50
''';

      final parsed = SgrReceiptParser.parse(
        ocrText: ocrText,
        customStores: const ['Băcănia Verde'],
      );

      expect(parsed.storeName, 'Băcănia Verde');
      expect(parsed.isKnownStore, isTrue);
      expect(parsed.isLikelyReceipt, isTrue);
      expect(parsed.amount, 2.50);
      expect(parsed.issueDate, DateTime(2025, 1, 13));
    });

    test('corectează erorile OCR în numele lunii (ex. 16-0EC-2026 -> 16.12.2026)', () {
      const sample = '''
RON
Valabilitate voucher 12 luni
4x Doza SGR
20101650200 0000 192436138
Receipt 36138
16.50
Tomra 9
17:01:01 16-0EC-2026
''';
      final parsed = SgrReceiptParser.parse(
        ocrText: sample,
        referenceDate: DateTime(2026, 12, 17),
      );

      expect(parsed.isLikelyReceipt, isTrue);
      expect(parsed.amount, 16.50);
      expect(parsed.issueDate, DateTime(2026, 12, 16));
      expect(parsed.expiryDate, DateTime(2027, 12, 16));
      expect(parsed.hasDetectedIssueDate, isTrue);
      expect(parsed.hasDetectedExpiry, isTrue);
      expect(parsed.hasDetectedAmount, isTrue);
    });

    test('recunoaște toate lunile chiar când OCR confundă litere și cifre', () {
      const monthVariants = [
        ['1AN', '1ANUARIE', '1ANUARY'],
        ['F38', 'FE8RUARIE'],
        ['M4R', 'M4RTIE'],
        ['4PR', '4PRILIE'],
        ['MA1', 'M4Y'],
        ['1UN', '1UNIE'],
        ['1U1', '1ULIE'],
        ['AU6', 'AU6UST'],
        ['53P', '53PTEMBRIE'],
        ['0C7', '0CTOBER'],
        ['N0V', 'N01EMBRIE'],
        ['0EC', 'OEC', 'D3CEM8ER'],
      ];
      for (final (index, variants) in monthVariants.indexed) {
        for (final month in variants) {
          final parsed = SgrReceiptParser.parse(
            ocrText: 'Voucher SGR Carrefour\nData: 13–$month–2O26\nTotal: 2,50 RON',
            referenceDate: DateTime(2026, 12, 20),
          );
          expect(parsed.isLikelyReceipt, isTrue, reason: month);
          expect(parsed.hasDetectedIssueDate, isTrue, reason: month);
          expect(parsed.issueDate, DateTime(2026, index + 1, 13), reason: month);
        }
      }
    });

    test('corectează cifrele OCR din date numerice și din expirarea explicită', () {
      final parsed = SgrReceiptParser.parse(
        ocrText: '''
Voucher SGR Carrefour
Data: 2O26-O1-|3
Valabil până la 3O.1Z.2O26
Total: 2,50 RON
''',
        referenceDate: DateTime(2026, 12, 20),
      );
      expect(parsed.hasDetectedIssueDate, isTrue);
      expect(parsed.issueDate, DateTime(2026, 1, 13));
      expect(parsed.hasDetectedExpiry, isTrue);
      expect(parsed.expiryDate, DateTime(2026, 12, 30));
    });

    test('marchează datele imposibile sau lunile necunoscute ca nedetectate', () {
      final fallback = DateTime(2026, 12, 20);
      for (final date in ['31-4PR-2O26', '29-FE8-2O26', '13-XYZ-2026', 'ID-DEC-ZOZS']) {
        final parsed = SgrReceiptParser.parse(
          ocrText: 'Voucher SGR Carrefour\nData: $date\nTotal: 2,50 RON',
          referenceDate: fallback,
        );
        expect(parsed.isLikelyReceipt, isTrue, reason: date);
        expect(parsed.hasDetectedIssueDate, isFalse, reason: date);
        expect(parsed.issueDate, fallback, reason: date);
      }
    });

    test('semnalează câmpurile nedetectate din OCR (pentru evidențiere cu roșu)', () {
      const partial = '''
VOUCHER SGR
Total: 5,00 RON
''';
      final parsed = SgrReceiptParser.parse(
        ocrText: partial,
        referenceDate: DateTime(2026, 12, 17),
      );

      expect(parsed.hasDetectedAmount, isTrue);
      expect(parsed.hasDetectedStore, isFalse);
      expect(parsed.hasDetectedIssueDate, isFalse);
      expect(parsed.hasDetectedExpiry, isFalse);
      expect(parsed.hasDetectedBarcode, isFalse);
      expect(parsed.hasMissingFields, isTrue);
    });

    test('respinge o poză aleatorie fără text și fără cod de bare', () {
      final parsed = SgrReceiptParser.parse(ocrText: '');
      expect(parsed.isLikelyReceipt, isFalse);
    });

    test('respinge o poză cu text irelevant (ex. meme sau captură de ecran)', () {
      const randomText = '''
Salut! Ne vedem diseară la cafea?
La mulți ani și vacanță plăcută!
''';
      final parsed = SgrReceiptParser.parse(ocrText: randomText);
      expect(parsed.isLikelyReceipt, isFalse);
    });
  });
}
