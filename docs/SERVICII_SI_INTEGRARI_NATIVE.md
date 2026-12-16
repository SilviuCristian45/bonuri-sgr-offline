# 3. Servicii de Business și Integrări Native

Acest document explică în detaliu logica internă a fiecărui serviciu din `lib/services/` și contractele cu codul nativ Android/iOS.

---

## 3.1 OCR și parsare bonuri (`OcrScannerService` + `SgrReceiptParser`)

### Pipeline-ul de scanare (`lib/services/ocr_scanner_service.dart`)

Toate căile de intrare — cameră/galerie singulară (`scanFromSource`), selecție multiplă din galerie (`scanMultipleFromGallery`) și imagini primite prin Android Share (`scanFromFilePaths`) — converg în metoda privată `_processPickedPath(...)`:

1. **Captură / selecție imagine:** `ImagePicker` cu `imageQuality: 80`, `maxWidth: 1600`, `maxHeight: 2400`, rulat **obligatoriu** în `AuthService.instance.runWithoutRelock(...)`.
2. **Copiere locală:** `saveCompressedBackupImage` copiază imaginea în `<AppDocuments>/voucher_images/sgr_<uuid><ext>`.
3. **Analiză ML Kit (100% on-device):**
   - `TextRecognizer(script: TextRecognitionScript.latin)` (scripturile asiatice nu sunt incluse; vezi `proguard-rules.pro`);
   - `BarcodeScanner(formats: [BarcodeFormat.all])`.
   - În modurile batch, instanțele `TextRecognizer` și `BarcodeScanner` sunt create o singură dată și închise în `finally` pentru performanță și eliberarea resurselor native.
4. **Selecția codului de bare:** Dacă ML Kit detectează mai multe coduri pe aceeași poză, acestea sunt sortate descrescător după lungimea lui `rawValue` (bonurile SGR au de regulă coduri 1D lungi de 16–24 caractere). Formatul ML Kit este mapat la string-uri (`code128`, `ean13`, `ean8`, `itf`, `code39`, `code93`, `upca`, `upce`, `qr`, `pdf417`, `datamatrix`; default `code128`).
5. **Parsare & validare:** Se apelează `SgrReceiptParser.parse(...)`.
   - Dacă `parsed.isLikelyReceipt == false` → șterge copia imaginii și aruncă `NotAnSgrReceiptException`.
   - La orice altă eroare → șterge copia imaginii și aruncă `ReceiptScanException`.

### Heuristicile parserului (`lib/services/sgr_receipt_parser.dart`)

`SgrReceiptParser` este 100% pur Dart (zero dependențe native), fiind testat extensiv în `test/sgr_receipt_parser_test.dart`. Mai întâi normalizează textul eliminând diacriticele românești (`_removeDiacritics`), apoi rulează 5 etape:

#### A. Detecția magazinului (`detectStore`) — 4 niveluri în ordine
1. **Magazine cunoscute (`_storePatterns`):** 13 lanțuri predefinite (`Lidl`, `Kaufland`, `Carrefour`, `Penny`, `Mega Image`, `Profi`, `Auchan`, `Selgros`, `Metro`, `LaDoiPași`, `Supeco`, `Annabella`, `Diana`), cu regex-uri pentru nume, greșeli OCR frecvente (`l[i1l]dl`, `carref[o0]ur`, `kaufl[a@]nd`) și indicii secundare de brand (ex. `rewe romania` → Penny, `act for good` → Carrefour, `sa reciclezi e mai usor decat crezi` → Kaufland, `shop & go` / `connect card` → Mega Image).
2. **Indicii combinate (când logo-ul grafic lipsește din OCR):** `tomra` + `valabilitate voucher 12 luni` → `Lidl`.
3. **Magazine personalizate (`customStores`):** salvate anterior de utilizator în SQLite (lungime >= 3 caractere, match case-insensitive fără diacritice).
4. **Fallback universal din antet:** inspectează primele 8 linii non-goale (>= 3 caractere), ignoră liniile generice (`_ignoredHeaderPatterns`: `bon`, `voucher`, `sgr`, `tomra`, `rvm`, `total`, `ron`, linii doar cu cifre etc.), elimină prefixele/sufixele juridice (`S.C.`, `S.R.L.`, `S.A.`) și formatează rezultatul cu `_toSmartTitleCase`. Dacă nimic nu se potrivește, returnează `('Magazin necunoscut', false)` (care în `VoucherFormScreen` se transformă în câmp gol pentru completare rapidă).

#### B. Detecția sumei (`detectAmount`) — scoring pe 4 pattern-uri
Colectează toți candidații valizi (`0 < val <= 5000`) cu o prioritate de bază:
1. `priority: 100` — după cuvinte-cheie (`total|valoare|suma|voucher|garantie`) urmate de sumă cu 2 zecimale (`,` sau `.`).
2. `priority: 80` — valută înainte: `RON 1.50`, `LEI 2,00`.
3. `priority: 80` — valută după: `0,50 RON`, `9,00RON`.
4. `priority: 30` *(doar dacă 1–3 nu au găsit nimic)* — orice număr cu 2 zecimale care este multiplu exact de `0,50 RON` (`_isSgrMultiple`).

**Sortarea finală:** `score = priority + (_isSgrMultiple(val) ? 25 : 0)`. La egalitate de scor câștigă **valoarea mai mare** (astfel `Total: 9,00 RON` câștigă în fața unei linii unitare `0,50 RON`).

#### C. Data emiterii (`detectIssueDate`) și data expirării (`detectExpiryDate`)
- **Emitere:** elimină mai întâi segmentele de după `valabil pana la` / `expira` (`_stripExpiryDateClauses`) ca să nu confunde data expirării cu cea a emiterii, apoi extrage prima dată validă (an între `2020..2040`) în ordinea:
  1. `DD-MMM-YYYY` / `DD MMM YYYY` cu luni în română și engleză (`_monthMap`: `IAN`/`JAN`, `MAI`/`MAY`, `NOI`/`NOV` etc.);
  2. `YYYY-MM-DD`;
  3. `DD.MM.YYYY` / `DD/MM/YYYY` / `DD-MM-YYYY`.
  Fallback: data curentă.
- **Expirare:** caută în ordine:
  1. Dată explicită după `valabil pana la` / `expira` / `expiry` / `valid until` (și `>= issueDate`);
  2. Durată în luni (`12 luni`, `6 luni`, max 60);
  3. Durată în ani (`1 an`, `2 ani`, max 5);
  4. Durată în zile (`30 zile`, `90 de zile`, max 1095);
  5. Default SGR România: **`+12 luni`** (`_addMonths` tratează corect finalurile de lună, ex. 31 ian + 1 lună → 28/29 feb).

#### D. Fallback OCR pentru codul de bare (`detectBarcodeFromOcr`)
Dacă ML Kit nu a citit codul de bare grafic, caută pe linii un șir numeric de `16–24` cifre (fie compact, fie grupat cu spații/cratime sub bare) și îl alege pe cel mai lung.

#### E. Validarea non-bonurilor (`_evaluateIsLikelyReceipt`)
Acceptă imaginea ca bon SGR dacă oricare dintre condiții e adevărată:
- există un cod de bare detectat (ML Kit sau OCR 16–24 cifre);
- **sau** există text OCR + (`amount != null` și cel puțin un indiciu: magazin cunoscut / >=1 cuvânt-cheie / dată explicită);
- **sau** `isKnownStore` și (>=1 cuvânt-cheie sau dată explicită);
- **sau** cel puțin `2` cuvinte-cheie din `_receiptKeywordPattern` (`sgr`, `returo`, `voucher`, `bon`, `garantie`, `tomra`, `rvm`, `recicl*`, `valabil*`, `ron`, `lei` etc.).

---

## 3.2 Securitate și Autentificare (`AuthService` + `AuthGate`)

### Decizia la pornire (`AuthService.resolveStartupDecision`)

Proiectată să fie **sigură pentru reviewer-ii Google Play / App Store** (care testează adesea pe emulatoare fără PIN configurat):

| `isAppLockEnabled` | `DeviceSecurityStatus` | Decizie (`StartupAuthDecision`) | Comportament în `AuthGate` |
| :---: | :---: | :--- | :--- |
| `false` | oricare | `allowImmediateAccess` | Intră direct în aplicație (`unlocked`). |
| `true` | `secured` | `requireUnlock` | Afișează ecranul blocat și declanșează prompt-ul nativ `local_auth`. |
| `true` | `unsecured` | `offerContinueWithoutLock` | Afișează ecranul de recomandare cu 3 opțiuni: „Deschide setările de securitate”, „Continuă fără blocare” (dezactivează `isAppLockEnabled`) sau „Reverifică”. |

### Cum verifică securitatea (`checkDeviceSecurity`)
1. **Pe Android:** apelează canalul nativ `ro.sgr.bonuri/device_security` → `isDeviceSecure` (`KeyguardManager.isDeviceSecure`). Dacă returnează `false`, rezultatul este imediat `unsecured` (evită false-positive-uri din `local_auth` pe unele dispozitive Android).
2. Verifică `local_auth.isDeviceSupported() || local_auth.canCheckBiometrics`.
3. În caz de excepție: **fail-closed** (`DeviceSecurityStatus.unsecured`).

### Mecanismul `runWithoutRelock` (Invariant critic!)

Când utilizatorul deschide camera, galeria, selectorul de fișiere sau Share Sheet, aplicația Flutter trece în `AppLifecycleState.paused`/`hidden`, iar la întoarcere primește `resumed`. Fără protecție, dacă `lockTimeoutSeconds == 0` sau utilizatorul a stat >30s în cameră/galerie, `AuthGate` ar bloca aplicația exact la întoarcere!

**Soluția implementată în `AuthService`:**
- `runWithoutRelock(action)` incrementează `_activeSystemFlowCount`, setează `_suppressNextLock = true`, execută acțiunea și decrementează contorul în `finally`.
- `_suppressNextLock` **rămâne `true`** până când `AuthGate.didChangeAppLifecycleState(resumed)` apelează `consumeLockSuppression()` (care îl consumă o singură dată și resetează `_backgroundedAt = null`).
- **Regulă de dezvoltare:** Orice apel nou către un plugin care părăsește temporar Activity-ul aplicației (cameră, picker, share, intent extern) **TREBUIE** înfășurat în `AuthService.instance.runWithoutRelock(() => ...)`.

---

## 3.3 Backup și Restaurare ZIP AES-256 (`BackupService`)

Fișier: `lib/services/backup_service.dart`. Teste: `test/backup_encryption_test.dart`.

### Formatul arhivei (`schemaVersion = 1`)

- Nume fișier generat în temp: `sgr_backup_YYYY-MM-DD.zip` sau `sgr_backup_YYYY-MM-DD_criptat.zip`.
- Criptare opțională: **WinZip AES-256** prin `ZipEncoder(password: ...)` din `package:archive`.
- Conținut intern:
  - `backup.json`:
    ```json
    {
      "schemaVersion": 1,
      "app": "bonuri_sgr",
      "exportedAt": "2026-12-16T18:30:00.000",
      "encrypted": true,
      "vouchers": [
        {
          "id": "...",
          "storeName": "Lidl",
          "branchLocation": "Militari",
          "amount": 4.5,
          "issueDate": "...",
          "expiryDate": "...",
          "barcodeValue": "...",
          "barcodeType": "code128",
          "imageFile": "images/<id>_sgr_<uuid>.jpg",
          "notes": null,
          "isUsed": false,
          "usedAt": null,
          "rawOcrText": "...",
          "createdAt": "..."
        }
      ],
      "customStores": ["Băcănia Verde"]
    }
    ```
  - `images/<voucherId>_<basename>` — copiile pozelor care există pe disc.
  - **Notă:** Bonurile din coșul de gunoi (`deletedAt != null`) NU sunt exportate (pentru că `exportBackupZip` apelează `getAllVouchers()` cu `includeDeleted: false`).

### Fluxul de import și garanțiile de siguranță

1. `pickBackupZipPath()` — rulează `FilePicker` în `runWithoutRelock`.
2. `isBackupFileEncrypted(zipPath)` — citește doar header-ele din directorul central ZIP (`(header.generalPurposeBitFlag & 0x1) != 0`), fără decompresie.
3. Dacă e criptată, `SettingsScreen` afișează `_DecryptBackupDialog` care verifică parola cu `verifyBackupPassword(...)` înainte de a întreba modul de restaurare.
4. `decodeBackupBytes(...)` decodează cu `verify: true` **și** forțează citirea `file.content` pentru toate fișierele din arhivă. Dacă parola e greșită sau arhiva a fost coruptă/modificată (`ArchivePasswordException` / `ArchiveMacException`), aruncă `BackupPasswordException` **înainte** ca modul `replace` să șteargă baza de date locală!
5. Validare `_extractAndValidatePayload`: verifică existența lui `backup.json`, `decoded['app'] == 'bonuri_sgr'` și `decoded['vouchers'] is List`.
6. Restaurare:
   - `BackupRestoreMode.replace`: șterge toate bonurile, magazinele custom și imaginile din `voucher_images/`, apoi importă tot din ZIP.
   - `BackupRestoreMode.merge`: sare peste bonurile al căror `id` **sau** `dedupeKey` există deja local.
7. La final: reprogramează toate notificările (`NotificationService.instance.rescheduleAll`).

---

## 3.4 Notificări Locale (`NotificationService`)

Fișier: `lib/services/notification_service.dart`.

- **Canal Android:** `id = 'sgr_voucher_expiry'`, `importance = Importance.high`, `priority = Priority.high`.
- **Fus orar:** `Europe/Bucharest` (cu fallback `tz.UTC`).
- **ID determinist pe 31 biți:**
  ```dart
  final hash = voucherId.codeUnits.fold<int>(17, (acc, c) => (acc * 31 + c) & 0x0FFFFFFF);
  return (hash % 20000000) * 100 + daysBefore;
  ```
  Garantează că ID-ul încape în `int` 32-bit Android (`< 2.000.000.100`), nu colizionează între pragurile `30`, `7`, `1` ale aceluiași bon și poate fi anulat determinist fără a salva ID-urile în DB.
- **Mod programare Android:** `AndroidScheduleMode.inexactAllowWhileIdle` — notificările se livrează și în Doze Mode fără să eșueze dacă utilizatorul revocă permisiunea de alarme exacte (`SCHEDULE_EXACT_ALARM`).
- **Supraviețuire la reboot Android:** În `AndroidManifest.xml` sunt înregistrați `ScheduledNotificationReceiver` și `ScheduledNotificationBootReceiver` (`BOOT_COMPLETED`, `MY_PACKAGE_REPLACED`), plus resincronizarea din `main.dart`.
- **Atenție la extindere:** `cancelForVoucher` iterează lista hardcodată `const [30, 7, 1]`. Dacă adaugi un nou prag (ex. 14 zile), actualizează și această listă!

---

## 3.5 Partajare Wallet Pass PNG (`VoucherShareService`)

Fișier: `lib/services/voucher_share_service.dart`.

Permite trimiterea unui bon individual (din `VoucherDetailScreen`) sau a mai multor bonuri (din `HomeScreen` — toate bonurile active ale unui magazin sau selecția Calculatorului) pe WhatsApp / Share Sheet:

- **Randare Canvas (`renderWalletPassPng`):**
  - Dimensiuni: `1080 × 720 px` (cod 1D) sau `1080 × 920 px` (QR).
  - Fundal **alb pur (`#FFFFFF`)** + quiet zone generoasă (ideal pentru scannerele laser/optice de la casă).
  - Conține: bandă superioară verde `#0D9468`, etichetă `BON GARANȚIE SGR`, nume magazin + filială, sumă mare în dreapta sus, barele codului generate direct cu `barcode.make(...)` (elementele `BarcodeBar` cu `el.black == true`), valoarea codului text centrată sub bare, și footer cu datele `Emis:` / `Expiră:`.
- **Fallback fără cod de bare:** dacă un bon nu are `barcodeValue`, dar are o poză originală pe disc, `shareVouchers` atașează direct poza originală.
- **Suprimare re-blocare:** `SharePlus.instance.share(...)` rulează în `AuthService.instance.runWithoutRelock(...)`.

---

## 3.6 Integrări Native Android & iOS

### Atenție critică: Numele canalelor vs. Application ID

| Element | Valoare exactă în cod |
| :--- | :--- |
| Android `applicationId` / `namespace` | `ro.bonurigarantie.app` |
| Acțiuni Intent Android (`BonuriWidgetProvider`, `shortcuts.xml`) | `ro.bonurigarantie.app.ACTION_SCAN`, `ACTION_CHECKOUT`, `ACTION_MANUAL` |
| MethodChannel Securitate (`AuthService` ↔ `MainActivity.kt`) | **`ro.sgr.bonuri/device_security`** |
| MethodChannel UX Bridge (`HomeWidgetService` ↔ `MainActivity.kt`) | **`ro.sgr.bonuri/ux_bridge`** |

> **Atenție:** Păstrează exact șirurile `ro.sgr.bonuri/...` pe ambele părți (Dart și Kotlin) — nu le redenumi din reflex în `ro.bonurigarantie.app/...` fără să le schimbi sincron în ambele locuri!

### Contractul complet al MethodChannel-urilor (`MainActivity.kt`)

| Canal | Direcție | Metodă | Argumente / Return | Rol |
| :--- | :--- | :--- | :--- | :--- |
| `ro.sgr.bonuri/device_security` | Dart → Android | `isDeviceSecure` | `()` → `bool` | Apelează `KeyguardManager.isDeviceSecure`. |
| `ro.sgr.bonuri/ux_bridge` | Dart → Android | `consumeLaunchAction` | `()` → `String?` (`scan_camera` / `open_checkout` / `add_manual`) | Preia și golește acțiunea primită la cold start (`onCreate`). |
| `ro.sgr.bonuri/ux_bridge` | Dart → Android | `consumeSharedImages` | `()` → `List<String>` | Preia și golește căile imaginilor primite prin Share la cold start. |
| `ro.sgr.bonuri/ux_bridge` | Dart → Android | `updateHomeWidget` | `Map {totalActive, activeCount, urgentText, hasUrgent}` → `void` | Salvează în `SharedPreferences("bonuri_home_widget")` și reîmprospătează toate instanțele `BonuriWidgetProvider`. |
| `ro.sgr.bonuri/ux_bridge` | Android → Dart | `onLaunchAction` | `String` | Trimis din `onNewIntent` când aplicația e deja pornită (warm start). |
| `ro.sgr.bonuri/ux_bridge` | Android → Dart | `onSharedImages` | `List<String>` | Trimis din `onNewIntent` când utilizatorul trimite poze prin Share către aplicația deja pornită. |

### Componente native Android

1. **`MainActivity.kt`:**
   - **Extinde `FlutterFragmentActivity`** (obligatoriu pentru `local_auth` / BiometricPrompt).
   - `android:launchMode="singleTop"` în manifest (pentru a primi `onNewIntent` fără a deschide instanțe duplicate).
   - `extractSharedImagePaths`: acceptă `ACTION_SEND` și `ACTION_SEND_MULTIPLE` cu `mimeType="image/*"`, copiază imediat stream-urile `content://` în `cacheDir/shared_incoming/shared_<uuid><ext>` (cu suport Android 13+ `getParcelableExtra(..., Uri::class.java)` și fallback pre-Tiramisu).
2. **`BonuriWidgetProvider.kt` + `res/layout/bonuri_widget.xml` + `res/xml/bonuri_widget_info.xml`:**
   - Widget 4×2 (`updatePeriodMillis="0"`, actualizat reactiv de fiecare dată când `AppProvider.reloadData()` rulează).
   - Suportă automat Light & Dark Mode prin `res/values/colors.xml` și `res/values-night/colors.xml`.
   - 3 zone clicabile: cardul (deschide aplicația), `+ Scanează` (`ACTION_SCAN`), `La casă` (`ACTION_CHECKOUT`).
3. **`SgrQuickSettingsTileService.kt` (`@RequiresApi(N)`):**
   - Tile în bara de setări rapide Android („Bonuri SGR”).
   - În `onStartListening()`: citește din `bonuri_home_widget`, setează `tile.subtitle` (Android 10+) cu suma activă sau `"Scanează"` și `tile.state = STATE_ACTIVE / STATE_INACTIVE`.
   - În `onClick()`: dacă `activeCount > 0` deschide `ACTION_CHECKOUT`, altfel `ACTION_SCAN`, folosind `startActivityAndCollapse(PendingIntent)` pe Android 14+ (`UPSIDE_DOWN_CAKE`) și varianta `Intent` pe versiunile anterioare.
4. **App Shortcuts (`res/xml/shortcuts.xml`):**
   - La apăsare lungă pe iconița aplicației: `scan_camera`, `open_checkout`, `add_manual`.

### Diferențe Android vs. iOS

| Funcționalitate | Android | iOS |
| :--- | :---: | :---: |
| OCR + Barcode ML Kit (on-device) | Da | Da |
| Biometrie / PIN telefon (`local_auth`) | Da (+ `KeyguardManager` nativ) | Da (`NSFaceIDUsageDescription`) |
| Notificări locale de expirare | Da (+ BootReceiver) | Da (`DarwinInitializationSettings`) |
| Backup ZIP AES-256 & Share PNG | Da | Da |
| Home Screen Widget | Da (`BonuriWidgetProvider.kt`) | Nu încă (necesită WidgetKit Extension în Xcode) |
| Quick Settings Tile & App Shortcuts | Da | Nu (Android-only / necesită Quick Actions iOS) |
| Share-to-App (primire poze din Galerie/WhatsApp) | Da (`ACTION_SEND*`) | Nu încă (necesită Share Extension în Xcode) |

Pe iOS, `HomeWidgetService` verifică `if (!Platform.isAndroid) return;` în toate metodele, deci codul Dart rulează curat fără excepții.
