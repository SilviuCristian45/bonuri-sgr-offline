import 'package:bonuri_sgr/models/sgr_voucher.dart';
import 'package:bonuri_sgr/providers/app_provider.dart';
import 'package:flutter_test/flutter_test.dart';

SgrVoucher _makeVoucher({
  required String id,
  required String storeName,
  required double amount,
  bool isUsed = false,
  String barcode = '1234567890123456',
  String? branchLocation,
  String? notes,
  DateTime? expiryDate,
  DateTime? deletedAt,
}) {
  final now = DateTime.now();
  return SgrVoucher(
    id: id,
    storeName: storeName,
    branchLocation: branchLocation,
    amount: amount,
    issueDate: now,
    expiryDate: expiryDate ?? now.add(const Duration(days: 60)),
    barcodeValue: barcode,
    barcodeType: 'code128',
    notes: notes,
    isUsed: isUsed,
    usedAt: isUsed ? now : null,
    deletedAt: deletedAt,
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

  group('Smart target amount checkout selector', () {
    final now = DateTime.now();

    test('alege combinația optimă <= sumă țintă și prioritizează expirarea apropiată', () {
      final v1 = _makeVoucher(
        id: 'urgent_5',
        storeName: 'Lidl',
        amount: 5.00,
        expiryDate: now.add(const Duration(days: 3)),
      );
      final v2 = _makeVoucher(
        id: 'later_5',
        storeName: 'Lidl',
        amount: 5.00,
        expiryDate: now.add(const Duration(days: 90)),
      );
      final v3 = _makeVoucher(
        id: 'mid_11_50',
        storeName: 'Lidl',
        amount: 11.50,
        expiryDate: now.add(const Duration(days: 20)),
      );
      final v4 = _makeVoucher(
        id: 'small_4',
        storeName: 'Lidl',
        amount: 4.00,
        expiryDate: now.add(const Duration(days: 40)),
      );

      final selected = AppProvider.selectOptimalVouchersForTarget(
        [v2, v4, v3, v1],
        16.80,
      );

      final sum = selected.fold<double>(0.0, (s, v) => s + v.amount);
      expect(sum, closeTo(16.50, 0.001));
      // Trebuie să aleagă urgent_5 (expiră în 3 zile) + mid_11_50, NU later_5!
      expect(selected.map((v) => v.id), ['urgent_5', 'mid_11_50']);
    });

    test('returnează listă goală dacă toate bonurile depășesc suma țintă', () {
      final v1 = _makeVoucher(id: '1', storeName: 'Lidl', amount: 12.00);
      final v2 = _makeVoucher(id: '2', storeName: 'Lidl', amount: 8.50);
      expect(
        AppProvider.selectOptimalVouchersForTarget([v1, v2], 5.00),
        isEmpty,
      );
    });
  });

  group('Branch location & Trash (soft delete)', () {
    test('caută și după filială ignorând diacriticele', () {
      final v = _makeVoucher(
        id: 'b1',
        storeName: 'Mega Image',
        branchLocation: 'Piața Sudului',
        amount: 6.50,
      );
      expect(AppProvider.matchesSearchQuery(v, 'piata sudului'), isTrue);
      expect(AppProvider.matchesSearchQuery(v, 'militari'), isFalse);
    });

    test('bonul șters (deletedAt != null) nu mai este activ și serializarea păstrează câmpurile', () {
      final deletedAt = DateTime.now().subtract(const Duration(days: 2));
      final v = _makeVoucher(
        id: 't1',
        storeName: 'Kaufland',
        branchLocation: 'Militari',
        amount: 7.00,
        deletedAt: deletedAt,
      );

      expect(v.isDeleted, isTrue);
      expect(v.isActive, isFalse);
      expect(v.isExpired, isFalse);
      expect(v.daysLeftInTrash, 5);

      final roundTrip = SgrVoucher.fromMap(v.toMap());
      expect(roundTrip.branchLocation, 'Militari');
      expect(roundTrip.isDeleted, isTrue);
    });
  });
}
