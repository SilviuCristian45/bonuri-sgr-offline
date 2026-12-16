# 5. Ghid Practic de Dezvoltare, Testare și Mentenanță (Fără AI)

Acest ghid este manualul tău operațional: cum rulezi, testezi, extinzi, depanezi și publici aplicația pas cu pas.

---

## 5.1 Cerințe de mediu și comenzi zilnice

### Mediu recomandat
- **Flutter SDK:** 3.50+ / **Dart SDK:** `^3.14.0`
- **Android:** `compileSdk = 37`, `minSdk = 23`, **Java 17** (JBR din Android Studio)
- **iOS (opțional):** macOS + Xcode + CocoaPods

### Comenzi esențiale (PowerShell / Windows)

```powershell
# Verificare mediu local
flutter doctor -v

# Instalare / actualizare dependențe
flutter pub get

# Rulare pe telefon / emulator cu Hot Reload ('r' reload, 'R' restart)
flutter run

# Analiză statică (trebuie să returneze "No issues found!")
flutter analyze

# Rulare completă a testelor unitare (34 teste în 4 fișiere)
flutter test

# Rulare un singur fișier de test
flutter test test/sgr_receipt_parser_test.dart

# Curățare completă când Gradle sau Flutter se blochează
flutter clean; flutter pub get
```

---

## 5.2 Suita de teste unitare (ce acoperă fiecare fișier)

Rulează `flutter test` **înainte și după** orice modificare. Nu ai nevoie de emulator; toate testele rulează pe VM-ul Dart în ~2 secunde:

| Fișier de test | Ce verifică |
| :--- | :--- |
| `test/sgr_receipt_parser_test.dart` | Detecție Lidl (indicii combinate Tomra + 12 luni), Carrefour (DD-MMM-YYYY EN), Penny/REWE (`9,00RON`, luni RO), Kaufland (slogan + 30 zile), magazin generic necunoscut (`S.C. ... S.R.L.`), magazin personalizat (`customStores`), respingere imagini goale / non-bonuri. |
| `test/voucher_and_auth_test.dart` | Deduplicare `SgrVoucher.findDuplicateByBarcode` (trim/lowercase, `excludeId`, gol), `AuthService.runWithoutRelock` + `consumeLockSuppression`, `resolveStartupDecision` (toate cele 3 ramuri), persistarea `ThemeMode` în `SharedPreferences`. |
| `test/backup_encryption_test.dart` | Arhive ZIP necriptate vs. criptate WinZip AES-256, detecție din header (`isZipEncrypted`), aruncarea `BackupPasswordException(wrongPassword: false)` la lipsă parolă, `wrongPassword: true` la parolă greșită și respingerea unei arhive modificate (MAC invalid). |
| `test/ux_features_test.dart` | Căutare fără diacritice/majuscule + sumă cu virgulă/punct + filială + notițe + cod de bare (`matchesSearchQuery`), agregare & sortare `computeStoreStats`, toate regulile `evaluateBackupReminder`, algoritmul Knapsack `selectOptimalVouchersForTarget` (inclusiv tie-break pe expirare), soft-delete & serializare `branchLocation`/`deletedAt`. |

---

## 5.3 Rețete pas-cu-pas de mentenanță („Cum fac dacă...”)

### 1. Cum adaugi un magazin nou în recunoașterea OCR

1. Deschide `lib/services/sgr_receipt_parser.dart`.
2. Adaugă numele oficial (cu diacriticele corecte) în lista `knownStores` (l. ~29).
3. Adaugă o intrare identică ca cheie în `_storePatterns` (l. ~45) cu regex-uri **fără diacritice** (pentru că textul este trecut prin `_removeDiacritics` înainte de matching!):
   ```dart
   'Cora': [
     RegExp(r'\bcora\b', caseSensitive: false),
     RegExp(r'romania\s+hypermarche', caseSensitive: false),
   ],
   ```
4. *(Opțional)* Dacă bonurile magazinului au un indiciu combinat când logo-ul nu se citește, adaugă-l la pasul 2 din `detectStore()`.
5. Adaugă un test în `test/sgr_receipt_parser_test.dart` cu text OCR real și rulează `flutter test`.

---

### 2. Cum repari o problemă de parsare OCR (flux TDD)

1. Scanează bonul problematic în aplicație, deschide cardul **„Text OCR detectat”** din `VoucherFormScreen` și copiază textul exact (este `SelectableText`).
2. Creează un nou `test(...)` în `test/sgr_receipt_parser_test.dart` cu acel text OCR și valorile așteptate (`storeName`, `amount`, `issueDate`, `expiryDate`, `barcodeValue`).
3. Rulează `flutter test test/sgr_receipt_parser_test.dart` — confirmă că testul pică exact pe bug-ul observat.
4. Ajustează regex-ul / scorul în `lib/services/sgr_receipt_parser.dart` (`detectStore`, `detectAmount`, `detectIssueDate`, `detectExpiryDate`, `detectBarcodeFromOcr` sau `_evaluateIsLikelyReceipt`).
5. Rulează `flutter test` — verifică să treacă atât testul nou, cât și toate testele vechi (zero regresii).

---

### 3. Cum adaugi un câmp nou în `SgrVoucher`

Checklist complet (atinge exact aceste 8 locuri):

1. **Model (`lib/models/sgr_voucher.dart`):**
   - Adaugă câmpul în constructor, ca `final`, în `copyWith(...)` (cu flag `clear<Field> = false` dacă e nullable!), în `toMap()`, `fromMap()`, `toBackupJson()` și `fromBackupJson()`.
2. **Migrare SQLite (`lib/services/database_service.dart`):**
   - Crește `_dbVersion` (ex. `2` → `3`);
   - Adaugă coloana în `CREATE TABLE` din `_onCreate`;
   - Adaugă `if (oldVersion < 3) { await db.execute('ALTER TABLE $_vouchersTable ADD COLUMN <col> <TYPE>'); }` în `_onUpgrade`.
3. **Backup (`lib/services/backup_service.dart`):**
   - Dacă formatul rămâne backward-compatible (câmp opțional cu default în `fromBackupJson`), `_backupSchemaVersion` poate rămâne `1` (sau crește-l dacă faci schimbări incompatibile).
4. **Formular (`lib/screens/voucher_form_screen.dart`):**
   - Adaugă controller/stare în `initState()` (toate 3 ramurile: editare, OCR, manual), `dispose()`, widget în `build()` și salvare în `_save()`.
5. **Afișare (`lib/screens/voucher_detail_screen.dart` & `lib/widgets/voucher_card.dart`):**
   - Afișează noul câmp în cardul de detalii (`_DetailRow`) și, dacă e relevant, pe `VoucherCard` sau în `VoucherShareService.renderWalletPassPng`.
6. **Căutare (`lib/providers/app_provider.dart`):**
   - Dacă vrei ca noul câmp să fie căutabil din bara de căutare, adaugă-l în `AppProvider.matchesSearchQuery`.
7. **Teste:**
   - Adaugă un test de round-trip `SgrVoucher.fromMap(v.toMap())` și `fromBackupJson(toBackupJson())` în `test/ux_features_test.dart`.
8. **Verificare:** `flutter analyze` + `flutter test` + test manual pe o bază de date existentă (upgrade v2 → v3) și pe o instalare curată (v3).

---

### 4. Cum adaugi o setare nouă în aplicație

1. `lib/models/app_settings_model.dart`: adaugă câmpul (cu valoare implicită în constructor) și parametru în `copyWith`.
2. `lib/providers/app_provider.dart`:
   - adaugă constanta `static const _kNumeCheie = '...';`;
   - citește-o în `_loadSettings()`;
   - scrie-o în `updateSettings(...)`.
3. `lib/screens/settings_screen.dart`: adaugă controlul UI (SwitchListTile / ListTile) care apelează `provider.updateSettings(s.copyWith(...))`.

---

### 5. Cum adaugi un prag nou de notificare (ex. 14 zile)

**Atenție — există 4 locuri cuplate:**
1. `AppSettingsModel`: adaugă `notify14Days` și include `14` în `enabledWarningDays`.
2. `AppProvider`: adaugă cheia SharedPreferences `_kNotif14`, încărcare/salvare în `_loadSettings` și `updateSettings`.
3. `SettingsScreen`: adaugă `SwitchListTile` cu `rescheduleNotifications: true`.
4. **`NotificationService.cancelForVoucher` (`lib/services/notification_service.dart`):** adaugă `14` în lista `const [30, 7, 1]` → `const [30, 14, 7, 1]`! Dacă uiți pasul 4, notificările vechi de 14 zile nu vor mai fi anulate când ștergi sau marchezi bonul ca folosit.

---

### 6. Cum adaugi o acțiune nouă de lansare rapidă (Widget / Shortcut / QS Tile)

1. Definește acțiunea Intent în `BonuriWidgetProvider.kt` (ex. `ACTION_STATS = "ro.bonurigarantie.app.ACTION_STATS"`).
2. Mapeaz-o în `MainActivity.kt` → `extractLaunchAction(intent)` la un string (ex. `"open_stats"`).
3. Adaug-o în `QuickLaunchAction` și `_parseAction` din `lib/services/home_widget_service.dart`.
4. Trateaz-o în `HomeScreen._handleQuickLaunchAction(...)`.
5. Leag-o la un buton din `bonuri_widget.xml` + `BonuriWidgetProvider.kt` sau la un `<shortcut>` nou în `android/app/src/main/res/xml/shortcuts.xml`.

---

## 5.4 Capcane cunoscute și invarianți critici („Gotchas”)

Aceste detalii sunt cele mai ușor de stricat din greșeală atunci când lucrezi fără AI:

1. **R8 Full Mode vs. Google ML Kit (`android/app/proguard-rules.pro`):**
   - În build-urile **Release** (AGP 8+/9+), R8 Full Mode elimină constructorii `<init>()` ai claselor `ComponentRegistrar` instantiate prin reflecție de ML Kit. Aplicația funcționează perfect în Debug, dar **crapă la prima scanare în Release** dacă ștergi regulile `-keep class * implements com.google.firebase.components.ComponentRegistrar { public <init>(); }` din `proguard-rules.pro`!
2. **`MainActivity` trebuie să extindă `FlutterFragmentActivity`:**
   - Nu schimba niciodată `FlutterFragmentActivity()` în `FlutterActivity()` în `MainActivity.kt` — altfel `local_auth` nu va putea afișa dialogul de amprentă/PIN pe Android.
3. **Numele MethodChannel-urilor NU coincid cu `applicationId`:**
   - `applicationId` este `ro.bonurigarantie.app`, dar canalele sunt `ro.sgr.bonuri/device_security` și `ro.sgr.bonuri/ux_bridge`. Dacă le modifici, trebuie schimbate identic în `MainActivity.kt`, `auth_service.dart` și `home_widget_service.dart`.
4. **Orice flux extern de sistem trebuie înfășurat în `AuthService.instance.runWithoutRelock`:**
   - Cameră, Galerie, FilePicker, SharePlus etc. Altfel `AuthGate` va bloca aplicația la întoarcere.
5. **`kotlin.incremental=false` în `android/gradle.properties`:**
   - Previne o eroare a compilatorului Kotlin incremental pe Windows când proiectul și cache-ul Pub sunt pe partiții diferite (ex. `C:` și `E:`). Nu-l șterge pe Windows.
6. **`coreLibraryDesugaring` în `android/app/build.gradle.kts`:**
   - Necesar pentru `flutter_local_notifications` pe Android API < 26 (`isCoreLibraryDesugaringEnabled = true` + `desugar_jdk_libs:2.1.4`).
7. **Duplicare minoră cunoscută (`resolveBarcode`):**
   - `VoucherShareService.resolveBarcode` (`lib/services/voucher_share_service.dart`) și `VoucherDetailScreen._resolveBarcode` (`lib/screens/voucher_detail_screen.dart`) au aceeași logică de mapare tip cod de bare (`ean13`, `ean8`, `itf`, `code39`, `qr`, fallback `code128`). Dacă adaugi un nou format de cod de bare, actualizează ambele metode (sau înlocuiește `_resolveBarcode` cu apel direct la `VoucherShareService.resolveBarcode`, așa cum face deja `_FullscreenBarcodeScreen`).
8. **`Dismissible.confirmDismiss` în `HomeScreen`:**
   - Returnează intenționat `false` după ce declanșează mutația în `AppProvider`, deoarece rebuild-ul reactiv elimină oricum cardul din listă. Schimbarea lui la `true` poate produce erori Flutter de widget încă prezent în arbore la anulări/filtre.
9. **Backup-ul nu include coșul de gunoi:**
   - `BackupService.exportBackupZip` citește `DatabaseService.instance.getAllVouchers()` (`includeDeleted: false`). Asta e intenționat, dar merită știut dacă un utilizator întreabă de ce bonurile din „Șterse recent” nu apar în backup.

---

## 5.5 Build, semnare și publicare Release

### 1. Creșterea versiunii (`pubspec.yaml`)
Înainte de fiecare publicare pe Google Play sau App Store, actualizează linia `version:`:
```yaml
version: 1.0.1+2   # <versionName>+<versionCode>
```
`versionCode` (numărul după `+`) **trebuie să fie strict crescător** la fiecare upload.

### 2. Semnare Android Release
- `android/app/build.gradle.kts` caută automat fișierul `android/key.properties` (care **NU** se comite în Git!).
- Dacă există → semnează cu keystore-ul de producție.
- Dacă lipsește → folosește fallback pe cheia `debug` (util doar pentru testare locală; Google Play o respinge).
- Pentru generarea keystore-ului și formatul `android/key.properties`, vezi [`store_assets/RELEASE_SIGNING.md`](../store_assets/RELEASE_SIGNING.md).

### 3. Comenzi de build

```powershell
# Verificare obligatorie înainte de build
flutter analyze
flutter test

# APK Release split per ABI (pentru instalare directă pe telefon — cel mai mic fișier)
flutter build apk --release --split-per-abi
# Rezultat: build\app\outputs\flutter-apk\app-arm64-v8a-release.apk (telefoane moderne)

# Android App Bundle (.aab) — obligatoriu pentru Google Play Console
flutter build appbundle --release
# Rezultat: build\app\outputs\bundle\release\app-release.aab

# Regenerare iconițe dacă modifici assets/icon/app_icon*.png
dart run flutter_launcher_icons
```

Pe macOS (pentru App Store):
```bash
flutter build ipa --release
```

Checklist-ul complet de publicare în Google Play este în [`store_assets/PUBLISH_CHECKLIST.md`](../store_assets/PUBLISH_CHECKLIST.md).

---

## 5.6 Depanare rapidă (Troubleshooting)

| Simptom | Cauză probabilă | Soluție |
| :--- | :--- | :--- |
| Build Gradle eșuează cu eroare Kotlin cache pe Windows | Compiler incremental cross-drive | Verifică `kotlin.incremental=false` în `android/gradle.properties`, apoi rulează `flutter clean; flutter pub get`. |
| Scanarea OCR funcționează în Debug, dar crapă în Release | R8 a eliminat clasele ML Kit | Verifică `android/app/proguard-rules.pro` (regulile `ComponentRegistrar` și `com.google.mlkit.**`). |
| Biometria nu se deschide sau aruncă eroare pe Android | `MainActivity` nu extinde `FlutterFragmentActivity` | Verifică linia `class MainActivity : FlutterFragmentActivity()` în `MainActivity.kt`. |
| Aplicația cere amprenta imediat după ce faci o poză / exporți backup | Fluxul extern nu e înfășurat în `runWithoutRelock` | Înfășoară apelul în `AuthService.instance.runWithoutRelock(() => ...)`. |
| Notificările nu ajung pe Android 12+ | Permisiunea `POST_NOTIFICATIONS` refuzată sau baterie restricționată | Testează cu butonul „Testează notificarea” din Setări; verifică permisiunile aplicației în Setări Android. |
| Widget-ul Android arată date vechi | `reloadData()` nu a fost apelat după o modificare în DB | Orice mutație pe bonuri trebuie să treacă prin `AppProvider` (care apelează `reloadData()` → `HomeWidgetService.updateFromVouchers`). |
| Importul ZIP criptat spune „Parolă incorectă sau arhivă coruptă” | Parolă greșită sau arhivă creată cu altă metodă decât ZIP standard / WinZip AES-256 | Verifică parola; arhivele generate din aplicație folosesc standardul WinZip AES-256 din `package:archive`. |
