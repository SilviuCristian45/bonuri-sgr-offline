# 2. Model de Date și Persistență

Aplicația stochează date în **4 locuri locale** pe dispozitiv:
1. **SQLite** (`bonuri_sgr.db`) — bonurile SGR și magazinele personalizate;
2. **`SharedPreferences`** — setările utilizatorului (Dart) și cache-ul de afișare pentru Widget/Quick Settings Tile (Android nativ);
3. **`FlutterSecureStorage` (Android Keystore / iOS Keychain)** — cheia secretă E2EE (`bonuri_sgr_sync_secret_b64`), folosită doar dacă utilizatorul activează sincronizarea opțională;
4. **Sistemul de fișiere** — fotografiile originale ale bonurilor (`voucher_images/`) și fișiere temporare de share/import.

---

## 2.1 Modelul `SgrVoucher` (`lib/models/sgr_voucher.dart`)

### Câmpuri

| Câmp | Tip Dart | Coloană SQLite | Nullable | Descriere |
| :--- | :--- | :--- | :---: | :--- |
| `id` | `String` | `id TEXT PRIMARY KEY` | Nu | UUID v4 generat la salvare în `VoucherFormScreen`. |
| `storeName` | `String` | `storeName TEXT NOT NULL` | Nu | Numele lanțului/magazinului (ex. `Lidl`, `Kaufland`, `Băcănia Verde`). |
| `branchLocation` | `String?` | `branchLocation TEXT` | Da | Filială / locație opțională (ex. `Militari`, `Piața Sudului`). Adăugată în DB v2. |
| `amount` | `double` | `amount REAL NOT NULL` | Nu | Valoarea bonului în RON (de obicei multiplu de `0.50`). |
| `issueDate` | `DateTime` | `issueDate TEXT NOT NULL` | Nu | Data emiterii (stocată ca ISO-8601). |
| `expiryDate` | `DateTime` | `expiryDate TEXT NOT NULL` | Nu | Data expirării (stocată ca ISO-8601). |
| `barcodeValue` | `String` | `barcodeValue TEXT NOT NULL` | Nu | Valoarea codului de bare (poate fi `''` dacă bonul a fost adăugat fără cod). |
| `barcodeType` | `String` | `barcodeType TEXT NOT NULL` | Nu | Formatul codului: `code128`, `ean13`, `ean8`, `itf`, `code39`, `qr` (default `code128`). |
| `imagePath` | `String?` | `imagePath TEXT` | Da | Calea absolută locală către fotografia bonului în `voucher_images/`. |
| `notes` | `String?` | `notes TEXT` | Da | Notițe personale opționale. |
| `isUsed` | `bool` | `isUsed INTEGER NOT NULL DEFAULT 0` | Nu | `1`/`0` în SQLite, `true`/`false` în JSON backup. |
| `usedAt` | `DateTime?` | `usedAt TEXT` | Da | Momentul marcării ca folosit (folosit în `StatsScreen` pentru evoluția lunară). |
| `deletedAt` | `DateTime?` | `deletedAt TEXT` | Da | Momentul mutării în coșul de gunoi (soft-delete). Adăugată în DB v2. |
| `rawOcrText` | `String` | `rawOcrText TEXT NOT NULL DEFAULT ''` | Nu | Textul brut returnat de ML Kit OCR (vizibil în `VoucherFormScreen` în ExpansionTile). |
| `createdAt` | `DateTime` | `createdAt TEXT NOT NULL` | Nu | Data/ora creării înregistrării în aplicație. |
| `updatedAt` | `DateTime?` | `updatedAt TEXT` | Da | Timestamp UTC al ultimei modificări (folosit la Delta Sync LWW). Adăugată în DB v3. |
| `imageBlobId` | `String?` | `imageBlobId TEXT` | Da | UUID v4 stabil al imaginii criptate pe serverul de sync (evită re-upload-ul pozei). Adăugată în DB v3. |

### Semantica stărilor și getter-elor calculate

Starea unui bon este derivată determinist (nu există o coloană separată `status`):

- **`isDeleted`**: `deletedAt != null`.
- **`isExpired`**: `!isDeleted && !isUsed && DateTime.now().isAfter(_expiryEndOfDay)` — unde `_expiryEndOfDay` este ora `23:59:59` din ziua lui `expiryDate` (bonul rămâne valabil pe tot parcursul zilei de expirare!).
- **`isActive`**: `!isDeleted && !isUsed && !isExpired`.
- **`daysUntilExpiry`**: diferența în zile calendaristice (fără ore/minute) dintre `expiryDate` și data de azi (`0` = azi, `1` = mâine, `< 0` = expirat).
- **`urgency` (`VoucherExpiryUrgency`)**:
  - `used` dacă `isUsed == true`;
  - `expired` dacă `daysUntilExpiry < 0`;
  - `critical` dacă `0 <= daysUntilExpiry < 7` (roșu în UI);
  - `warning` dacă `7 <= daysUntilExpiry < 30` (chihlimbar în UI);
  - `safe` dacă `daysUntilExpiry >= 30` (verde smarald în UI).
- **`daysLeftInTrash`**: `(7 - DateTime.now().difference(deletedAt!).inDays).clamp(0, 7)`. Constanta `SgrVoucher.trashRetentionDays = 7`.

### Cheia de deduplicare (`dedupeKey`)

Folosită la importul backup-ului în modul `merge`:
- Dacă `barcodeValue` nu e gol: `'bc:${barcodeValue.trim().toLowerCase()}'`.
- Dacă `barcodeValue` este gol: `'meta:${storeName.trim().toLowerCase()}|${amount.toStringAsFixed(2)}|YYYY-MM-DD'` (folosind `issueDate`).

La salvarea din UI (`VoucherFormScreen`), `DatabaseService.instance.findVoucherByBarcode(...)` compară codurile fără a ține cont de majuscule, de spațiile obișnuite, de taburi sau de caracterele de linie nouă (LF). Implicit caută bonurile cu `deletedAt IS NULL` și permite excluderea bonului curent prin `excludeId`. La adăugare, dacă prima căutare nu găsește un duplicat, formularul caută și în „Șterse recent” cu `onlyDeleted: true`, începând cu bonul șters cel mai recent.

---

## 2.2 Schema SQLite (`lib/services/database_service.dart`)

Fișierul bazei de date: `<getDatabasesPath()>/bonuri_sgr.db`.  
Versiune curentă: **`_dbVersion = 3`**.

### Tabele și indecși

```sql
CREATE TABLE vouchers (
  id TEXT PRIMARY KEY,
  storeName TEXT NOT NULL,
  branchLocation TEXT,
  amount REAL NOT NULL,
  issueDate TEXT NOT NULL,
  expiryDate TEXT NOT NULL,
  barcodeValue TEXT NOT NULL,
  barcodeType TEXT NOT NULL,
  imagePath TEXT,
  notes TEXT,
  isUsed INTEGER NOT NULL DEFAULT 0,
  usedAt TEXT,
  deletedAt TEXT,
  rawOcrText TEXT NOT NULL DEFAULT '',
  createdAt TEXT NOT NULL,
  updatedAt TEXT,
  imageBlobId TEXT
);

CREATE TABLE custom_stores (
  name TEXT PRIMARY KEY,
  createdAt TEXT NOT NULL
);

CREATE INDEX idx_vouchers_expiry ON vouchers(expiryDate);
CREATE INDEX idx_vouchers_store  ON vouchers(storeName);
```

### Migrări SQLite (`v1 -> v2 -> v3`)

- **v1 → v2** (implementată în `_onUpgrade`):
  ```dart
  if (oldVersion < 2) {
    await db.execute('ALTER TABLE $_vouchersTable ADD COLUMN branchLocation TEXT');
    await db.execute('ALTER TABLE $_vouchersTable ADD COLUMN deletedAt TEXT');
  }
  ```
- **v2 → v3** (implementată în `_onUpgrade`, pentru sincronizare E2EE):
  ```dart
  if (oldVersion < 3) {
    await db.execute('ALTER TABLE $_vouchersTable ADD COLUMN updatedAt TEXT');
    await db.execute('ALTER TABLE $_vouchersTable ADD COLUMN imageBlobId TEXT');
    await db.execute('UPDATE $_vouchersTable SET updatedAt = createdAt WHERE updatedAt IS NULL');
  }
  ```
  ```
- **Regula de aur pentru o migrare viitoare (`v2 → v3`):**
  1. Incrementează `_dbVersion` la `3`.
  2. Adaugă noua coloană în `CREATE TABLE` din `_onCreate` (pentru instalări noi de la zero).
  3. Adaugă un bloc separat `if (oldVersion < 3) { await db.execute('ALTER TABLE ...'); }` în `_onUpgrade` (păstrând blocul `if (oldVersion < 2)` intact, pentru utilizatorii care sar direct de la v1 la v3!).
  4. Dacă coloana este `NOT NULL`, specifică obligatoriu un `DEFAULT` în `ALTER TABLE` (cerință SQLite).

### Mecanismul Coș de Gunoi (Soft Delete — 7 zile)

1. La ștergerea din `HomeScreen` sau `VoucherDetailScreen`, `AppProvider.deleteVoucher`:
   - anulează notificările bonului;
   - apelează `DatabaseService.softDeleteVoucher(id, DateTime.now())` (setează `deletedAt`, **fără** a șterge imaginea de pe disc);
   - reîncarcă starea (`reloadData()`).
2. `getAllVouchers()` are implicit `includeDeleted = false` (`WHERE deletedAt IS NULL`), deci bonurile din coș nu apar în dashboard, statistici, widget și **nu** sunt incluse în exportul de backup ZIP.
3. **Purjarea automată** rulează la fiecare apel `AppProvider.reloadData()` (inclusiv la fiecare pornire a aplicației):
   - `cutoff = DateTime.now().subtract(Duration(days: 7))`;
   - `purgeExpiredDeletedVouchers(cutoff)` șterge definitiv rândurile din SQLite cu `deletedAt < cutoff` și returnează lista lor;
   - `AppProvider` șterge apoi de pe disc imaginile asociate (`_deleteImageFileIfPresent`).
4. Utilizatorul poate restaura (`restoreVoucher` → setează `deletedAt = NULL` și reprogramează notificările dacă bonul e încă activ) sau șterge definitiv manual din `TrashScreen` (`permanentlyDeleteVoucher` / `emptyTrash`).

---

## 2.3 `AppSettingsModel` și cheile `SharedPreferences`

### Chei Dart (`AppProvider`, `lib/providers/app_provider.dart`)

| Cheie `SharedPreferences` | Tip | Default | Proprietate `AppSettingsModel` |
| :--- | :--- | :--- | :--- |
| `is_app_lock_enabled` | `bool` | `true` | `isAppLockEnabled` |
| `lock_timeout_seconds` | `int` | `30` | `lockTimeoutSeconds` (`0`, `30`, `60`, `300`) |
| `notif_hour` | `int` | `10` | `notificationHour` |
| `notif_minute` | `int` | `0` | `notificationMinute` |
| `notif_30_days` | `bool` | `true` | `notify30Days` |
| `notif_7_days` | `bool` | `true` | `notify7Days` |
| `notif_1_day` | `bool` | `true` | `notify1Day` |
| `theme_mode` | `int` | `ThemeMode.system.index` (`0`) | `themeMode` (`0`=system, `1`=light, `2`=dark) |
| `auto_max_brightness` | `bool` | `true` | `autoMaxBrightness` |
| `has_accepted_terms` | `bool` | `false` | `hasAcceptedTerms` |
| `group_by_store` | `bool` | `false` | `groupByStore` |
| `last_backup_at` | `String?` (ISO-8601) | `null` | `lastBackupAt` |
| `vouchers_added_since_backup` | `int` | `0` | `vouchersAddedSinceBackup` |

> **Notă:** `SharedPreferences` în Flutter pe Android folosește fișierul intern `FlutterSharedPreferences` cu prefix `flutter.`.

### Chei native Android (Widget & Quick Settings Tile)

Fișier `SharedPreferences` separat: **`bonuri_home_widget`** (`Context.MODE_PRIVATE`), scris din `MainActivity.kt` la apelul `updateHomeWidget` și citit din `BonuriWidgetProvider.kt` și `SgrQuickSettingsTileService.kt`:

| Cheie | Tip | Default | Rol |
| :--- | :--- | :--- | :--- |
| `total_active` | `String` | `"0,00 RON"` | Suma totală activă formatată cu virgulă (afișată în Widget și ca subtitlu pe QS Tile Android 10+). |
| `active_count` | `int` | `0` | Numărul de bonuri active (decide și dacă QS Tile deschide „La casă” sau „Scanează”). |
| `urgent_text` | `String` | `"Niciun bon activ momentan"` | Linia de stare cu cel mai urgent bon din Widget. |
| `has_urgent` | `bool` | `false` | Dacă cel mai urgent bon expiră în `<= 14` zile (colorează textul cu `widget_warning`). |

---

## 2.4 Stocarea fișierelor și ciclul de viață al imaginilor

Aplicația manipulează fișiere în 3 directoare:

| Director | Cum se obține | Conținut | Curățare |
| :--- | :--- | :--- | :--- |
| `<AppDocuments>/voucher_images/` | `OcrScannerService.getImagesDirectory()` | Pozele permanente ale bonurilor: `sgr_<uuid>.<ext>` (sau `<id>_<basename>` la restore din backup). | Șterse la: (1) eșec/respingere OCR; (2) anulare `VoucherFormScreen.dispose()`; (3) anulare la mijlocul unui batch; (4) ștergere definitivă / purjare după 7 zile din coș; (5) restore în modul `replace`. |
| `<Android cacheDir>/shared_incoming/` | `MainActivity.kt` (`extractSharedImagePaths`) | Copii temporare ale imaginilor primite prin Android Share (`content://` URI-urile expiră după închiderea intent-ului). | Șterse în blocul `finally` din `HomeScreen._handleSharedImagePaths()`. |
| `<TempDir>/` | `getTemporaryDirectory()` | Arhive ZIP exportate (`sgr_backup_YYYY-MM-DD[_criptat].zip`) și imagini Wallet Pass PNG generate pentru partajare (`bon_sgr_<store>_<idx>_<id6>.png`). | Gestionate/curățate periodic de sistemul de operare. |

### Atenție la imagini orfane

Dacă adaugi vreodată un nou flux de scanare care apelează `OcrScannerService` și deschide `VoucherFormScreen`, asigură-te că:
- pasezi `savedImagePath` către `VoucherFormScreen` (care șterge automat imaginea în `dispose()` dacă utilizatorul apasă Back fără să salveze);
- în cazul unui flux cu mai multe rezultate (batch), dacă utilizatorul anulează la bonul `i`, ștergi explicit imaginile `i+1 .. n-1` (vezi `HomeScreen._startBatchGalleryScan` și `_handleSharedImagePaths`).
