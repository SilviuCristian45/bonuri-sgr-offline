import 'package:bonuri_sgr/services/scan_access_service.dart';
import 'package:bonuri_sgr/widgets/scan_support.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Promo and developer access use their own validation', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final access = ScanAccessService.instance;
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger = tester.binding.defaultBinaryMessenger;
    Uri? openedUrl;
    messenger.setMockMethodCallHandler(launcher, (call) async {
      expect(call.method, 'launch');
      expect(call.arguments['useWebView'], isFalse);
      openedUrl = Uri.parse(call.arguments['url'] as String);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));

    await _openScanSupport(tester);
    await tester.tap(find.text('Folosește un cod promoțional'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Validează în Google Play'));
    await tester.pumpAndSettle();
    expect(find.text('Introdu codul promoțional.'), findsOneWidget);
    expect(openedUrl, isNull);

    await tester.enterText(find.byType(TextFormField), '  TEST+CODE  ');
    await tester.tap(find.text('Validează în Google Play'));
    await tester.pumpAndSettle();
    expect(openedUrl?.host, 'play.google.com');
    expect(openedUrl?.path, '/redeem');
    expect(openedUrl?.queryParameters['code'], 'TEST+CODE');
    expect(access.isUnlimited, isFalse);

    final ownerButton = find.text('Acces de dezvoltator');
    if (!ScanAccessService.ownerAccessAvailable) {
      expect(ownerButton, findsNothing);
      expect(await access.unlockWithOwnerPassword('feature-fixture'), isFalse);
      expect(access.isUnlimited, isFalse);
      return;
    }

    await tester.tap(ownerButton);
    await tester.pumpAndSettle();
    final passwordField = find.byType(TextField);
    expect(tester.widget<TextField>(passwordField).obscureText, isTrue);
    await tester.enterText(passwordField, 'wrong-password');
    await tester.tap(find.text('Deblochează'));
    await tester.pumpAndSettle();
    expect(find.text('Parolă incorectă.'), findsOneWidget);
    expect(access.isUnlimited, isFalse);

    await tester.enterText(passwordField, 'feature-fixture');
    await tester.tap(find.text('Deblochează'));
    await tester.pumpAndSettle();
    expect(find.text('Scanări nelimitate activate'), findsOneWidget);
    expect(access.isUnlimited, isTrue);
    await access.checkScanAvailable();
    await access.recordSuccessfulScan();
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));
}

Future<void> _openScanSupport(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showScanSupport(context),
            child: const Text('Deschide opțiunile'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Deschide opțiunile'));
  await tester.pumpAndSettle();
}
