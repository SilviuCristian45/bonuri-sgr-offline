import 'package:bonuri_sgr/models/sgr_voucher.dart';
import 'package:bonuri_sgr/providers/app_provider.dart';
import 'package:flutter_test/flutter_test.dart';

SgrVoucher _makeVoucher({
  required String id,
  required String storeName,
  required double amount,
  bool isUsed = false,
  String barcode = '1234567890123456',
  String? notes,
  DateTime? expiryDate,
}) {
  final now = DateTime.now();
  return SgrVoucher(
    id: id,
    storeName: storeName,
    amount: amount,
    issueDate: now,
    expiryDate: expiryDate ?? now.add(const Duration(days: 60)),
    barcodeValue: barcode,
    barcodeType: 'code128',
    notes: notes,
    isUsed: isUsed,
    usedAt: isUsed ? now : null,
    createdAt: now,
  );
}

void main() {
  group('AppProvider search filtering', () {
    final voucher = _makeVoucher(
      id: '1',
      storeName: 'LaDoiPași',
      amount: 9.50,
      barcode: '59400112233445566',
      notes: 'Kaufland Militari lângă intrare',
    );

    test('găsește după magazin ignorând diacriticele și majusculele', () {
      expect(AppProvider.matchesSearchQuery(voucher, 'ladoipasi'), isTrue);
      expect(AppProvider.matchesSearchQuery(voucher, 'PAȘI'), isTrue);
    });

    test('găsește după sumă cu virgulă sau punct', () {
      expect(AppProvider.matchesSearchQuery(voucher, '9,50'), isTrue);
      expect(AppProvider.matchesSearchQuery(voucher, '9.50'), isTrue);
    });

    test('găsește după notițe sau secvență din codul de bare', () {
      expect(AppProvider.matchesSearchQuery(voucher, 'militari'), isTrue);
      expect(AppProvider.matchesSearchQuery(voucher, '33445566'), isTrue);
      expect(AppProvider.matchesSearchQuery(voucher, 'auchan'), isFalse);
    });
  });

  group('AppProvider store stats', () {
    test('agregă și sortează magazinele după suma totală descrescător', () {
      final vouchers = [
        _makeVoucher(id: '1', storeName: 'Lidl', amount: 5.00),
        _makeVoucher(id: '2', storeName: 'Lidl', amount: 10.00, isUsed: true),
        _makeVoucher(id: '3', storeName: 'Kaufland', amount: 22.50),
      ];

      final stats = AppProvider.computeStoreStats(vouchers);
      expect(stats.length, 2);
      expect(stats.first.storeName, 'Kaufland');
      expect(stats.first.totalAmount, 22.50);
      expect(stats.first.activeAmount, 22.50);
      expect(stats.first.recoveredAmount, 0.0);

      expect(stats[1].storeName, 'Lidl');
      expect(stats[1].totalAmount, 15.00);
      expect(stats[1].activeAmount, 5.00);
      expect(stats[1].recoveredAmount, 10.00);
      expect(stats[1].activeCount, 1);
      expect(stats[1].usedCount, 1);
    });
  });

  group('AppProvider backup reminder rules', () {
    final now = DateTime(2026, 12, 15, 19, 0);

    test('nu deranjează utilizatorul când are sub 5 bonuri', () {
      expect(
        AppProvider.evaluateBackupReminder(
          totalVoucherCount: 4,
          lastBackupAt: null,
          vouchersAddedSinceBackup: 4,
          dismissedInSession: false,
          now: now,
        ),
        isFalse,
      );
    });

    test('amintește când are >=5 bonuri și nu a făcut niciodată backup', () {
      expect(
        AppProvider.evaluateBackupReminder(
          totalVoucherCount: 5,
          lastBackupAt: null,
          vouchersAddedSinceBackup: 5,
          dismissedInSession: false,
          now: now,
        ),
        isTrue,
      );
    });

    test('nu amintește dacă ultimul backup e recent și sub 10 bonuri noi', () {
      expect(
        AppProvider.evaluateBackupReminder(
          totalVoucherCount: 12,
          lastBackupAt: now.subtract(const Duration(days: 5)),
          vouchersAddedSinceBackup: 3,
          dismissedInSession: false,
          now: now,
        ),
        isFalse,
      );
    });

    test('amintește după 30+ zile sau 10+ bonuri noi fără backup', () {
      expect(
        AppProvider.evaluateBackupReminder(
          totalVoucherCount: 8,
          lastBackupAt: now.subtract(const Duration(days: 31)),
          vouchersAddedSinceBackup: 1,
          dismissedInSession: false,
          now: now,
        ),
        isTrue,
      );
      expect(
        AppProvider.evaluateBackupReminder(
          totalVoucherCount: 15,
          lastBackupAt: now.subtract(const Duration(days: 2)),
          vouchersAddedSinceBackup: 10,
          dismissedInSession: false,
          now: now,
        ),
        isTrue,
      );
    });

    test('respectă ascunderea în sesiunea curentă', () {
      expect(
        AppProvider.evaluateBackupReminder(
          totalVoucherCount: 20,
          lastBackupAt: null,
          vouchersAddedSinceBackup: 20,
          dismissedInSession: true,
          now: now,
        ),
        isFalse,
      );
    });
  });
}
