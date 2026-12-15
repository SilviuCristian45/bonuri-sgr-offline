import 'package:bonuri_sgr/models/sgr_voucher.dart';
import 'package:bonuri_sgr/providers/app_provider.dart';
import 'package:bonuri_sgr/services/auth_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('SgrVoucher duplicate detection', () {
    final now = DateTime(2025, 3, 1);
    final vouchers = [
      SgrVoucher(
        id: 'v1',
        storeName: 'Lidl',
        amount: 3.50,
        issueDate: now,
        expiryDate: DateTime(2026, 3, 1),
        barcodeValue: '98765432101234567890',
        barcodeType: 'code128',
        createdAt: now,
      ),
      SgrVoucher(
        id: 'v2',
        storeName: 'Kaufland',
        amount: 1.00,
        issueDate: now,
        expiryDate: DateTime(2026, 3, 1),
        barcodeValue: '',
        barcodeType: 'code128',
        createdAt: now,
      ),
    ];

    test('detectează duplicat după barcodeValue (cu spații sau majuscule)', () {
      final dup = SgrVoucher.findDuplicateByBarcode(
        vouchers,
        '  98765432101234567890  ',
      );
      expect(dup, isNotNull);
      expect(dup!.id, 'v1');
    });

    test('nu raportează duplicat pentru același bon la editare (excludeId)', () {
      final dup = SgrVoucher.findDuplicateByBarcode(
        vouchers,
        '98765432101234567890',
        excludeId: 'v1',
      );
      expect(dup, isNull);
    });

    test('ignoră codurile de bare goale', () {
      final dup = SgrVoucher.findDuplicateByBarcode(vouchers, '   ');
      expect(dup, isNull);
    });
  });

  group('AuthService lock suppression', () {
    test('suprimă re-blocarea pe durata și imediat după un flux extern de sistem', () async {
      final auth = AuthService.instance;
      expect(auth.isLockSuppressed, isFalse);

      await auth.runWithoutRelock(() async {
        expect(auth.isLockSuppressed, isTrue);
      });

      // Flag-ul rămâne activ până la consumarea lui în AuthGate la `resumed`
      expect(auth.consumeLockSuppression(), isTrue);
      // A doua apelare returnează false (comportament normal de re-blocare)
      expect(auth.consumeLockSuppression(), isFalse);
    });

    test('cere deblocare când dispozitivul e securizat și blocarea e activă', () {
      final decision = AuthService.resolveStartupDecision(
        securityStatus: DeviceSecurityStatus.secured,
        isAppLockEnabled: true,
      );
      expect(decision, StartupAuthDecision.requireUnlock);
    });

    test('oferă continuarea fără blocare când dispozitivul NU are securitate setată', () {
      final decision = AuthService.resolveStartupDecision(
        securityStatus: DeviceSecurityStatus.unsecured,
        isAppLockEnabled: true,
      );
      expect(decision, StartupAuthDecision.offerContinueWithoutLock);
    });

    test('permite acces imediat când utilizatorul a dezactivat blocarea aplicației', () {
      final decisionSecured = AuthService.resolveStartupDecision(
        securityStatus: DeviceSecurityStatus.secured,
        isAppLockEnabled: false,
      );
      final decisionUnsecured = AuthService.resolveStartupDecision(
        securityStatus: DeviceSecurityStatus.unsecured,
        isAppLockEnabled: false,
      );
      expect(decisionSecured, StartupAuthDecision.allowImmediateAccess);
      expect(decisionUnsecured, StartupAuthDecision.allowImmediateAccess);
    });
  });

  group('ThemeMode persistence', () {
    test('salvează și persistă themeMode în SharedPreferences', () async {
      SharedPreferences.setMockInitialValues({});
      final provider = AppProvider();
      expect(provider.settings.themeMode, ThemeMode.system);

      await provider.setThemeMode(ThemeMode.dark);
      expect(provider.settings.themeMode, ThemeMode.dark);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('theme_mode'), ThemeMode.dark.index);

      await provider.setThemeMode(ThemeMode.light);
      expect(provider.settings.themeMode, ThemeMode.light);
      expect(prefs.getInt('theme_mode'), ThemeMode.light.index);
    });
  });
}
