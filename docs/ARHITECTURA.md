# 1. Arhitectură, Structură și Fluxuri

## 1.1 Principii arhitecturale

Aplicația **Bonuri Garanție** urmează o arhitectură simplă, predictibilă, potrivită pentru mentenanță pe termen lung de către un singur dezvoltator:

1. **100% Offline-First:** Nu există apeluri HTTP, backend, conturi sau sincronizare cloud. Toate datele trăiesc în SQLite, `SharedPreferences` și directorul local `voucher_images/`.
2. **Un singur `ChangeNotifier` global (`AppProvider`):** Toată starea partajată a aplicației (bonuri, coș de gunoi, magazine personalizate, setări, filtre, căutare, sortare) este gestionată centralizat cu `package:provider`.
3. **Servicii Singleton stateless/encapsulate (`lib/services/`):** Fiecare responsabilitate tehnică (SQLite, OCR, Parser, Backup, Notificări, Autentificare, Widget/Bridge, Share PNG) este izolată într-un serviciu cu instanță unică (`*.instance`), iar logica pură (parsing, criptare, scoring, knapsack, reguli de autentificare) este expusă ca metode `static` pentru testare unitară fără emulatoare sau pluginuri native.
4. **UI bazat pe `material_ui`:** Aplicația importă `package:material_ui/material_ui.dart` (wrapper/pachet compatibil Material 3 declarativ definit în `pubspec.yaml`, Dart SDK `^3.14.0`) împreună cu o extensie de temă proprie `AppPalette` (`lib/theme/app_theme.dart`).

---

## 1.2 Diagrama de ansamblu

```mermaid
flowchart TD
    Main["main.dart (init intl, Notificări, AppProvider)"]
    AuthGate["AuthGate (biometrie / PIN telefon)"]
    TermsGate["TermsConsentGate (acord prima rulare)"]
    Home["HomeScreen (Dashboard, căutare, swipe, calculator)"]

    Detail["VoucherDetailScreen (Mod Casă / Wallet Pass)"]
    Form["VoucherFormScreen (Confirmare OCR / Editare / Batch)"]
    Stats["StatsScreen (Impact SGR)"]
    Settings["SettingsScreen (Setări & Backup ZIP)"]
    Trash["TrashScreen (Coș gunoi 7 zile)"]
    Terms["TermsScreen (Termeni compleți)"]

    Provider["AppProvider (ChangeNotifier — Sursă unică de adevăr)"]

    DB["DatabaseService (SQLite: bonuri_sgr.db v2)"]
    Prefs["SharedPreferences (Setări aplicație)"]
    Notif["NotificationService (Alarme locale 30/7/1z)"]
    OCR["OcrScannerService (ImagePicker + ML Kit)"]
    Parser["SgrReceiptParser (Regex / Euristici pure Dart)"]
    Backup["BackupService (ZIP / WinZip AES-256)"]
    Share["VoucherShareService (Canvas PNG 1080px)"]
    Auth["AuthService (local_auth + KeyguardManager)"]
    Widget["HomeWidgetService (MethodChannel ux_bridge)"]

    Android["Android Native (MainActivity.kt, BonuriWidgetProvider.kt, SgrQuickSettingsTileService.kt, shortcuts.xml)"]

    Main --> AuthGate --> TermsGate --> Home
    Home --> Detail
    Home --> Form
    Home --> Stats
    Home --> Settings
    Settings --> Trash
    Settings --> Terms
    Detail --> Form

    Home <--> Provider
    Detail <--> Provider
    Form <--> Provider
    Stats <--> Provider
    Settings <--> Provider
    Trash <--> Provider
    AuthGate <--> Auth

    Provider --> DB
    Provider --> Prefs
    Provider --> Notif
    Provider --> Widget

    Home --> OCR
    OCR --> Parser
    OCR --> Auth
    Settings --> Backup
    Backup --> DB
    Backup --> Notif
    Backup --> Auth
    Detail --> Share
    Home --> Share
    Share --> Auth

    Auth <--> Android
    Widget <--> Android
```

---

## 1.3 Harta completă a fișierelor

### Cod Dart (`lib/`)

```text
lib/
├── main.dart                           # Punct de intrare, inițializare, MaterialApp (ro_RO, teme)
├── models/
│   ├── sgr_voucher.dart                # Model bon SGR + stări/urgențe + deduplicare + serializare SQLite/Backup
│   └── app_settings_model.dart         # Model imutabil pentru preferințe (temă, blocare, notificări, backup)
├── providers/
│   └── app_provider.dart               # State management global + statistici + 0/1 Knapsack + orchestrare CRUD
├── services/
│   ├── auth_service.dart               # Verificare KeyguardManager + local_auth + suprimare re-blocare
│   ├── backup_service.dart             # Export/Import ZIP (necriptat sau AES-256), merge/replace
│   ├── database_service.dart           # SQLite (tabelele vouchers + custom_stores, migrări, soft-delete)
│   ├── home_widget_service.dart        # Bridge Android: Widget, App Shortcuts, QS Tile, Share-to-App
│   ├── notification_service.dart       # Notificări locale de expirare (30/7/1 zile, Europe/Bucharest)
│   ├── ocr_scanner_service.dart        # ImagePicker (single/batch) + ML Kit OCR & Barcode + salvare poze
│   ├── sgr_receipt_parser.dart         # Parser pur Dart (magazine, sume, date, coduri de bare, validare)
│   └── voucher_share_service.dart      # Randare PNG „Wallet Pass” (Canvas 1080px) + SharePlus
├── theme/
│   └── app_theme.dart                  # AppPalette (Light/Dark) + ThemeData Material 3 + tabularFigures
├── widgets/
│   ├── auth_gate.dart                  # Ecran blocare / recomandare securitate + observer AppLifecycleState
│   └── voucher_card.dart               # Card bon din lista principală cu monogramă și badge de urgență
└── screens/
    ├── home_screen.dart                # Dashboard + Calculator sumă + Batch/Share flow + Swipe + Grupare
    ├── voucher_detail_screen.dart      # Mod Casă de Marcat (PageView, Wakelock, luminozitate, Fullscreen)
    ├── voucher_form_screen.dart        # Creare / confirmare OCR / editare bon + verificare duplicate
    ├── stats_screen.dart               # Impactul tău SGR (ambalaje estimate, evoluție lunară, top magazine)
    ├── settings_screen.dart            # Aspect, Securitate, Notificări, Backup criptat, Coș, Informații
    ├── trash_screen.dart               # „Șterse recent” (coș de gunoi cu retenție 7 zile)
    └── terms_screen.dart               # TermsConsentGate (prima deschidere) + pagina Termeni și condiții
```

### Cod nativ și configurări (`android/` & `ios/`)

```text
android/
├── gradle.properties                                           # Memorie Gradle + kotlin.incremental=false
└── app/
    ├── build.gradle.kts                                        # compileSdk=37, minSdk=23, Java 17, desugaring, signing
    ├── proguard-rules.pro                                      # Reguli R8 critice pentru ML Kit ComponentRegistrar
    └── src/main/
        ├── AndroidManifest.xml                                 # Permisiuni, Intent-uri Share, Widget, QS Tile, BootReceiver
        ├── kotlin/ro/bonurigarantie/app/
        │   ├── MainActivity.kt                                 # FlutterFragmentActivity + 2 MethodChannel-uri + Share-to-App
        │   ├── BonuriWidgetProvider.kt                         # Home Screen Widget 4×2 + PendingIntent-uri
        │   └── SgrQuickSettingsTileService.kt                  # Quick Settings Tile („Bonuri SGR”)
        └── res/
            ├── layout/bonuri_widget.xml                        # Layout XML al widget-ului de pe Home Screen
            ├── xml/bonuri_widget_info.xml                      # Metadate dimensiuni widget (min 250×110dp, 4×2)
            ├── xml/shortcuts.xml                               # 3 App Shortcuts (Scanează, La casă, Manual)
            ├── drawable/                                       # Resurse grafice widget + iconiță QS Tile (ic_qs_sgr.xml)
            └── values/ & values-night/                         # Culori Light/Dark pentru widget + strings + styles

ios/Runner/
├── AppDelegate.swift                                           # Standard FlutterAppDelegate (FlutterImplicitEngineDelegate)
└── Info.plist                                                  # Descrieri permisiuni Face ID, Cameră, Galerie
```

### Teste unitare (`test/`)

```text
test/
├── sgr_receipt_parser_test.dart        # Detecție magazine (inclusiv indicii secundare & custom), sume, date, non-bonuri
├── voucher_and_auth_test.dart          # Deduplicare barcode, AuthService lock suppression & decizii pornire, ThemeMode
├── backup_encryption_test.dart         # ZIP necriptat vs AES-256, parole greșite, lipsă parolă, detecție tampering MAC
└── ux_features_test.dart               # Căutare fără diacritice, statistici magazine, reminder backup, Knapsack, soft-delete
```

---

## 1.4 Fluxul de pornire (Boot Sequence)

La lansarea aplicației (`lib/main.dart`), execuția are loc exact în această ordine:

1. `WidgetsFlutterBinding.ensureInitialized()` — inițializează engine-ul Flutter pentru canalele native.
2. `await initializeDateFormatting('ro_RO')` — încarcă tabelele de localizare pentru `DateFormat` (ex. numele lunilor în română în `StatsScreen`).
3. `await NotificationService.instance.initialize()` — încarcă baza de date `timezone`, setează fusul orar `Europe/Bucharest`, inițializează pluginul și solicită permisiunile OS de notificare.
4. `final provider = AppProvider(); await provider.initialize();`:
   - citește toate preferințele din `SharedPreferences` (`_loadSettings()`);
   - apelează `reloadData()`:
     - purjează definitiv din SQLite + disc bonurile aflate în coșul de gunoi de peste 7 zile;
     - încarcă `_vouchers` (`deletedAt IS NULL`), `_deletedVouchers` (`deletedAt IS NOT NULL`) și `_customStores`;
     - trimite asincron (`unawaited`) sumarul bonurilor active către widget-ul nativ Android (`HomeWidgetService.instance.updateFromVouchers`).
5. `unawaited(NotificationService.instance.rescheduleAll(...))` — reprogramează în fundal notificările pentru toate bonurile active (util după restart telefon sau actualizări OS).
6. `runApp(...)` montează `ChangeNotifierProvider<AppProvider>.value` -> `BonuriSgrApp`:
   - **`AuthGate`** (primul strat): verifică dacă blocarea este activă și dacă telefonul are securitate configurată; doar în starea `_GateStatus.unlocked` afișează copilul;
   - **`TermsConsentGate`** (al doilea strat): dacă `settings.hasAcceptedTerms == false`, blochează butonul Back (`PopScope(canPop: false)`) și afișează ecranul de consimțământ la prima rulare;
   - **`HomeScreen`** (ecranul principal): în `initState()` + `addPostFrameCallback`, verifică mai întâi dacă există imagini venite prin Android Share-to-App (`consumePendingSharedImages()`), iar dacă nu, verifică dacă există o acțiune rapidă din Widget / App Shortcut / QS Tile (`consumePendingLaunchAction()`).

---

## 1.5 State Management (`AppProvider`)

`lib/providers/app_provider.dart` este nucleul logic al UI-ului.

### Date păstrate în memorie

| Câmp | Tip | Sursă | Observații |
| :--- | :--- | :--- | :--- |
| `_vouchers` | `List<SgrVoucher>` | SQLite (`deletedAt IS NULL`) | Expus imutabil prin `allVouchers`. |
| `_deletedVouchers` | `List<SgrVoucher>` | SQLite (`deletedAt IS NOT NULL`) | Expus imutabil prin `deletedVouchers` (coșul de gunoi). |
| `_customStores` | `List<String>` | SQLite (`custom_stores`) | Salvat automat când utilizatorul adaugă un bon cu un magazin care nu e în `SgrReceiptParser.knownStores`. |
| `_settings` | `AppSettingsModel` | `SharedPreferences` | Actualizat atomar prin `updateSettings(...)`. |
| `_statusFilter` | `VoucherStatusFilter` | Memorie (default `active`) | `active` / `used` / `expired`. |
| `_selectedStore` | `String?` | Memorie (default `null`) | Resetat la `null` în `reloadData()` dacă magazinul nu mai există în lista curentă. |
| `_sortMode` | `VoucherSortMode` | Memorie (default `expiryAsc`) | `expiryAsc`, `amountDesc`, `newestFirst`. |
| `_searchQuery` | `String` | Memorie | Normalizat fără diacritice românești (`ăâîșşțţ`) în `matchesSearchQuery`. |
| `_backupReminderDismissed` | `bool` | Memorie (doar pe sesiune) | Ascunde bannerul de backup până la următoarea repornire a aplicației. |

### Reguli importante din `AppProvider`

- **Estimare ambalaje SGR:** `1 ambalaj = 0,50 RON` → `(suma / 0.50).round()`.
- **Reminder discret de backup (`evaluateBackupReminder`):**
  Returnează `true` dacă:
  - nu a fost ascuns în sesiunea curentă (`!dismissedInSession`);
  - există cel puțin `5` bonuri în total (`totalVoucherCount >= 5`);
  - **și** cel puțin una dintre condiții: nu s-a făcut niciodată backup (`lastBackupAt == null`), **sau** au trecut `>= 30` zile de la ultimul backup, **sau** s-au adăugat `>= 10` bonuri noi de la ultimul backup.
- **Calculator bonuri la casă (`selectOptimalVouchersForTarget`):**
  Rezolvă problema **0/1 Knapsack (Subset Sum)** pentru a găsi combinația de bonuri active ale unui magazin cu suma maximă `<= targetAmount`:
  1. Convertește toate sumele RON în **bani întregi** (`(amount * 100).round()`) pentru a elimina erorile de virgulă mobilă (`double`).
  2. Filtrează doar bonurile active cu `valoare <= targetBani` și le sortează după `expiryDate ASC` (cel mai urgent primul), apoi `amount DESC`.
  3. Dacă suma tuturor candidaților e `<= targetBani`, îi returnează direct pe toți.
  4. Altfel, rulează programare dinamică cu un `Map<int, List<int>> dp` (cheie = suma în bani, valoare = indicii bonurilor), limitat la `maxStates = 6000` pentru a proteja memoria/CPU.
  5. **Proprietate cheie de prioritizare:** pentru că iterăm bonurile în ordinea expirării și inserăm în `dp` doar dacă `!dp.containsKey(nextSum)`, prima combinație care atinge o anumită sumă este păstrată — garantând că la egalitate de sumă sunt preferate bonurile care expiră cel mai curând. Se oprește imediat dacă atinge `targetBani` exact.
- **Metodă pentru teste:** `seedForTesting(...)` (marcată `@visibleForTesting`) permite popularea stării fără SQLite/SharedPreferences în teste.

---

## 1.6 Dependențe externe (`pubspec.yaml`)

Versiune Dart SDK: `^3.14.0`. Versiune aplicație curentă: `1.0.0+1`.

| Pachet | Rol în aplicație | Unde este folosit |
| :--- | :--- | :--- |
| `material_ui` | Componentele UI Material 3 (`Scaffold`, `ThemeData`, `AppBar` etc.) | Toate ecranele, widget-urile, tema |
| `flutter_localizations` | Localizare `GlobalWidgetsLocalizations` / `GlobalMaterialLocalizations` pentru `ro_RO` | `lib/main.dart` |
| `provider` | State management (`ChangeNotifierProvider`, `watch`, `read`, `select`) | `main.dart`, `app_provider.dart`, toate ecranele |
| `sqflite` | Baza de date locală SQLite (`bonuri_sgr.db`) | `database_service.dart` |
| `path` & `path_provider` | Construire căi cross-platform (`voucher_images/`, director temporar) | `database_service.dart`, `ocr_scanner_service.dart`, `backup_service.dart`, `voucher_share_service.dart` |
| `shared_preferences` | Persistarea preferințelor (`AppSettingsModel`) | `app_provider.dart` |
| `uuid` | Generare ID-uri unice v4 pentru bonuri și nume de fișiere imagine | `ocr_scanner_service.dart`, `voucher_form_screen.dart` |
| `image_picker` | Captură cameră, import imagine singulară și `pickMultiImage` (Batch) | `ocr_scanner_service.dart`, `home_screen.dart` |
| `google_mlkit_text_recognition` | OCR 100% on-device (script Latin) | `ocr_scanner_service.dart` |
| `google_mlkit_barcode_scanning` | Citire coduri de bare 1D/2D 100% on-device | `ocr_scanner_service.dart` |
| `barcode_widget` | Randare coduri de bare pe ecran (`BarcodeWidget`) și generare bare pentru Canvas (`Barcode.make`) | `voucher_detail_screen.dart`, `voucher_share_service.dart` |
| `local_auth` & `local_auth_android` | Autentificare cu biometrie / PIN / model / parolă dispozitiv | `auth_service.dart` |
| `app_settings` | Deschiderea directă a setărilor de securitate ale telefonului | `auth_service.dart` |
| `flutter_local_notifications` | Programare și anulare notificări locale de expirare | `notification_service.dart` |
| `timezone` | Fus orar `Europe/Bucharest` pentru `zonedSchedule` | `notification_service.dart` |
| `archive` | Creare/citire arhive ZIP + criptare/decriptare standard WinZip AES-256 | `backup_service.dart` |
| `file_picker` | Selector fișiere OS pentru importul arhivei `.zip` | `backup_service.dart` |
| `share_plus` | Meniul nativ de partajare (export backup ZIP și trimitere imagini Wallet Pass PNG) | `backup_service.dart`, `voucher_share_service.dart` |
| `screen_brightness` | Ridicare luminozitate la `1.0` și resetare automată la ieșirea din Mod Casă | `voucher_detail_screen.dart` |
| `wakelock_plus` | Menținerea ecranului aprins în Mod Casă de Marcat | `voucher_detail_screen.dart` |
| `intl` | Formatare date (`dd.MM.yyyy`, `MMMM yyyy` în `ro_RO`) | `main.dart`, ecrane, servicii |
| `cupertino_icons` | Iconițe iOS standard | Template Flutter |
| `flutter_lints` *(dev)* | Reguli statice de analiză (`analysis_options.yaml`) | `flutter analyze` |
| `flutter_launcher_icons` *(dev)* | Generare iconițe Android/iOS din `assets/icon/app_icon*.png` | `dart run flutter_launcher_icons` |
