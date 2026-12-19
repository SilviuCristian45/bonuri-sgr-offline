# 4. Sistem de Design, UI și Ecrane

## 4.1 Sistemul de design (`lib/theme/app_theme.dart`)

Aplicația folosește un stil minimalist cu contrast clar, borduri fine de `1px` fără umbre grele (`elevation: 0` pe carduri, dialoguri și AppBar) și suport nativ pentru **Light Mode**, **Dark Mode** și **Sistem**.

### `AppPalette` (ThemeExtension)

Orice widget accesează paleta curentă prin extensia `context.palette`:

| Token | Light Mode | Dark Mode | Utilizare |
| :--- | :--- | :--- | :--- |
| `background` | `#F6F7F8` | `#0E1114` | Fundal `Scaffold` și `AppBar` |
| `surface` | `#FFFFFF` | `#161B22` | Carduri, câmpuri input, dialoguri, bottom sheets |
| `surfaceSubtle` | `#F0F2F4` | `#1F2630` | Monograme, pastile neutre, segmente neselectate |
| `border` | `#E5E7EB` | `#262D37` | Borduri `1px` și `Divider` |
| `textPrimary` | `#111827` | `#F3F4F6` | Titluri, sume RON, valori principale |
| `textSecondary` | `#6B7280` | `#9CA3AF` | Etichete, date secundare, iconițe discrete |
| `accent` / `accentSoft` | `#0D9468` / 10% | `#10B981` / 12% | Verde smarald — acțiuni primare, butoane, highlight |
| `danger` / `dangerSoft` | `#B91C1C` / 10% | `#F87171` / 12% | Expirat, urgență `< 7 zile`, ștergere |
| `warning` / `warningSoft` | `#B45309` / 10% | `#FBBF24` / 12% | Urgență `7–29 zile`, banner „Expiră curând” |
| `safe` / `safeSoft` | `#0D9468` / 10% | `#34D399` / 12% | Urgență `>= 30 zile` |

### Convenții UI constante în tot proiectul

1. **Cifre tabulare (`AppTheme.tabularFigures`):** Folosite pe toate sumele RON, datele, contoarele și codurile de bare, pentru aliniere verticală curată.
2. **Formatare sume RON:** Două zecimale cu virgulă românească (`amount.toStringAsFixed(2).replaceAll('.', ',')`), urmat de `RON`.
3. **Zona codului de bare este MEREU `#FFFFFF` cu bare `#000000`:** Chiar și în Dark Mode, cardul de cod de bare și modul fullscreen folosesc fundal alb pur (scannerele laser din magazine nu citesc coduri inversate pe fundal închis).
4. **`SafeArea(top: false)` pe body-urile ecranelor:** Previne suprapunerea conținutului cu bara de navigare gestuală/3-butoane de jos pe Android/iOS (în `HomeScreen`, padding-ul inferior al listei adaugă `96 + MediaQuery.paddingOf(context).bottom` pentru FAB).
5. **Import UI:** Aplicația importă `package:material_ui/material_ui.dart` în locul `package:flutter/material.dart`.

---

## 4.2 Harta ecranelor și fluxurilor UX

### 1. `AuthGate` (`lib/widgets/auth_gate.dart`)
- Înfășoară întreaga aplicație.
- Observă `AppLifecycleState` prin `WidgetsBindingObserver`:
  - la `paused`/`hidden`: înregistrează `_backgroundedAt` (dacă e deblocată, blocarea e activă și `AuthService.instance.isLockSuppressed == false`);
  - la `resumed`: consumă mai întâi suprimarea (`consumeLockSuppression()`), apoi verifică dacă `elapsed >= settings.lockTimeoutSeconds`; dacă da, re-cere autentificarea.
- Are 4 stări interne (`_GateStatus`): `checking`, `offerSecuritySetup`, `locked`, `unlocked`.

### 2. `TermsConsentGate` și `TermsScreen` (`lib/screens/terms_screen.dart`)
- `TermsConsentGate` verifică `settings.hasAcceptedTerms`. Dacă e `false`, afișează `_FirstLaunchTermsScreen` cu `PopScope(canPop: false)` (nu se poate trece de el cu Back) și 4 puncte esențiale (nu ține loc de bon fizic, neafiliat RetuRO, scop utilitar/educațional, 100% offline).
- `TermsScreen` este pagina completă cu cele 5 secțiuni, accesibilă atât din ecranul de consimțământ, cât și din `SettingsScreen`.

### 3. `HomeScreen` (`lib/screens/home_screen.dart`) — Dashboard
Cel mai mare ecran din aplicație (~1890 linii); conține și bottom sheet-ul privat `_TargetAmountCheckoutSheet`.

- **AppBar:**
  - Normal: titlu „Bonuri Garanție” + acțiuni: Căutare, Statistici (`StatsScreen`), Meniu sortare & grupare (`expiryAsc`, `amountDesc`, `newestFirst`, `toggleGroup`), Setări (`SettingsScreen`).
  - În mod căutare (`_isSearchOpen == true`): `TextField` live care apelează `provider.setSearchQuery(...)` și ascunde temporar cardul sumar și bannerele pentru a lăsa loc rezultatelor.
- **Card sumar („DISPONIBIL”):**
  - Total activ (RON), butoane rapide **Calculator** (`_openTargetAmountSheet`) și **„La casă”** (`_openQuickCheckout`), număr bonuri active și „Total recuperat” (clicabil → `StatsScreen`).
- **Bannere contextuale:**
  - *Expiră curând*: apare dacă există bonuri active care expiră în `<= 14 zile`; tap deschide direct cel mai urgent bon în `VoucherDetailScreen`.
  - *Reminder backup*: apare conform `provider.shouldRemindBackup`; buton „Backup” (deschide `SettingsScreen`) și „X” (ascunde pentru sesiunea curentă).
- **Filtre & Chips:**
  - `SegmentedButton<VoucherStatusFilter>`: `Active (N)` / `Folosite (N)` / `Expirate (N)`.
  - Listă orizontală de `FilterChip` pentru magazinele prezente, fiecare afișând și suma activă disponibilă (`Lidl · 24,50 RON`).
  - Când un magazin cu bonuri active este selectat pe tab-ul `Active`, apare o bară rapidă cu 3 acțiuni: **„La casă · Magazin (N)”**, **Calculator sumă** și **Trimite toate bonurile active ale magazinului** (`VoucherShareService`).
  - Pe tab-ul `Folosite` apare bara „Șterge toate” / „Șterge (Magazin)” (mută în coșul de gunoi de 7 zile).
- **Lista de bonuri:**
  - Fie grupată pe magazine (`ExpansionTile` per magazin, sortate descrescător după suma totală, expandate automat dacă sunt `<= 3` magazine), fie listă plată.
  - Fiecare card este înfășurat în `Dismissible`:
    - **Bon activ — swipe dreapta (`startToEnd`)**: marchează bonul ca folosit și afișează mesajul cu „Anulează” timp de 5 secunde.
    - **Bon folosit/expirat — swipe stânga (`endToStart`)**: cere confirmare, mută bonul în „Șterse recent” și afișează timp de 5 secunde mesajul cu „Anulează”, care restaurează bonul.
    - *Notă tehnică:* `confirmDismiss` returnează mereu `false` și lasă `AppProvider` să elimine/actualizeze itemul din listă prin rebuild reactiv, evitând erorile Flutter *„A dismissed Dismissible widget is still part of the tree”*.
- **FAB „Scanează bon” (`_openAddOptionsSheet`):**
  1. Scanează cu camera (cu suport de buclă „Salvează și scanează alt bon”);
  2. Importă din galerie (1 imagine);
  3. Importă mai multe bonuri — Batch (selectează N poze, rulează OCR cu overlay progres „Se analizează bonul X din Y”, apoi deschide secvențial `VoucherFormScreen` cu `batchIndex`/`batchTotal`);
  4. Adaugă manual.
- **`_TargetAmountCheckoutSheet` (Calculator bonuri la casă):**
  - Permite alegerea magazinului și introducerea sumei de plată (cu preseturi `10 / 20 / 30 / 50 RON`).
  - Rulează live `AppProvider.selectOptimalVouchersForTarget(...)`, afișează suma acoperită, restul de plată și pastilele bonurilor alese.
  - Deschide `VoucherDetailScreen` cu `customSessionVoucherIds` și `sessionBannerLabel`, sau partajează direct selecția ca imagini PNG.

### 4. `VoucherDetailScreen` (`lib/screens/voucher_detail_screen.dart`) — Mod Casă de Marcat
- **Parametri:** `voucherId` (obligatoriu), `customSessionVoucherIds` (opțional — din Calculator), `sessionBannerLabel` (opțional).
- **Inițializare sesiune:** Dacă `customSessionVoucherIds` nu e dat și bonul inițial e activ, încarcă automat toate bonurile active ale aceluiași magazin (`activeVouchersForStore`) într-un `PageView` sortat după expirare.
- **Hardware lifecycle:**
  - `initState()`: activează `WakelockPlus.enable()`, și în `addPostFrameCallback` ridică luminozitatea la `1.0` dacă `settings.autoMaxBrightness == true`.
  - `dispose()`: apelează `WakelockPlus.disable()` și `ScreenBrightness.instance.resetApplicationScreenBrightness()`.
- **Interacțiuni:**
  - Toggle **„Cod generat” ↔ „Poză bon”** (dacă există poză salvată; tap pe poză deschide `Dialog.fullscreen` cu `InteractiveViewer` zoom 0.8x–5x).
  - Tap pe codul de bare sau buton **„Mărește (Landscape)”** → `_FullscreenBarcodeScreen` (forțează orientarea `landscapeLeft`/`landscapeRight` + `SystemUiMode.immersiveSticky`, și revine la `edgeToEdge` + toate orientările în `dispose()`).
  - **„Copiază codul”** → `Clipboard.setData`.
  - **„Marchează ca folosit”** → actualizează `AppProvider`, actualizează contorul sesiunii (`_sessionRecoveredAmount`, `_sessionUsedCount`), afișează SnackBar cu **Undo** (5 secunde) și, dacă mai există un bon activ în sesiune, face **avans automat** în `PageView` după 320 ms.
  - Acțiuni în AppBar: Partajare PNG (`VoucherShareService`), Editare (`VoucherFormScreen`), Ștergere (mutare în coș + pop dacă sesiunea a rămas goală).

### 5. `VoucherFormScreen` (`lib/screens/voucher_form_screen.dart`)
- **3 moduri:** Editare (`existingVoucher`), Confirmare OCR/Batch (`parsedReceipt` + `savedImagePath`), Adăugare manuală.
- **Input rapid pentru sumă:**
  - Butoane stepper `±0,50 RON`;
  - Chips rapide `2,50 / 5,00 / 10,00 / 15,00 RON`;
  - Mod alternativ **„Nr. ambalaje”** (introduci ex. `14` → calculează automat `7,00 RON`, sincronizat bidirecțional).
- **Autocomplete magazin & chips filiale recente:**
  - Sugerează `provider.allAvailableStores` (`knownStores` + `customStores`);
  - Sub câmpul „Filială / Locație” afișează ultimele filiale folosite (`recentBranchesForStore`, prioritizând magazinul ales).
- **Expirare:** Preseturile `+30 zile`, `+6 luni` și `+12 luni` se calculează de la data emiterii. Dacă expirarea era la un an de la emitere sau ajunge înaintea noii date de emitere, formularul o recalculează la un an de la noua dată. Dacă OCR nu găsește data expirării, formularul folosește valoarea implicită fără să afișeze un avertisment.
- **Detecție duplicate la salvare:** Pentru un cod de bare completat, caută întâi printre bonurile din afara coșului. Dacă găsește un duplicat, afișează magazinul, suma, data și starea bonului și cere confirmare înainte de salvare.
- **Duplicat în „Șterse recent”:** La adăugare, dacă găsește codul doar în coș, dialogul afișează și câte zile mai sunt până la ștergerea definitivă. Poți alege „Restaurează”, „Salvează ca nou” sau „Anulează”.
- **Text OCR brut:** Dacă `_rawOcrText` nu e gol, este afișat într-un `ExpansionTile` cu `SelectableText` (util atât pentru utilizator, cât și pentru depanarea parserului OCR!).
- **Curățare orfani în `dispose()`:** Dacă `!_isEditing && !_didSave && widget.savedImagePath != null`, șterge fișierul imagine de pe disc.

### 6. `StatsScreen` (`lib/screens/stats_screen.dart`)
Ecran read-only (`StatelessWidget`) conectat la `AppProvider`:
- Card hero cu numărul estimat de ambalaje reciclate (`~X ambalaje`, 0,50 RON/ambalaj), total recuperat și disponibil acum;
- Evoluție lunară: luna curentă (adăugate vs. recuperate) și luna trecută (recuperate);
- Stare portofel: contoare `Active / Folosite / Expirate`;
- Top magazine: bare proporționale de progres cu suma totală, numărul de bonuri și defalcarea `Activ / Recuperat`.

### 7. `SettingsScreen` (`lib/screens/settings_screen.dart`)
Organizat în 5 secțiuni:
1. **ASPECT:** `SegmentedButton<ThemeMode>` (Sistem/Luminos/Întunecat) + buton rapid în AppBar + switch „Luminozitate maximă la casă”.
2. **SECURITATE:** Switch „Blocare aplicație” (verifică `checkDeviceSecurity()` înainte de activare), dialog „Re-blocare după background” (`0s / 30s / 60s / 300s`), link către setările de securitate ale telefonului.
3. **NOTIFICĂRI:** `showTimePicker` pentru ora notificărilor + switch-uri 30/7/1 zile (fiecare declanșează `rescheduleNotifications: true`) + „Testează notificarea”.
4. **BACKUP:** Stare ultim backup + contor bonuri noi, „Exportă Backup (ZIP)” (dialog `_ExportBackupDialog` cu parolă opțională minim 4 caractere), „Importă / Restaurează (ZIP)” (detecție criptare → `_DecryptBackupDialog` → dialog `Îmbinare` vs `Suprascriere`), și link către „Șterse recent” (`TrashScreen`) cu badge de număr.
5. **INFORMAȚII:** Link către `TermsScreen` + „Despre Bonuri Garanție”.

Din Setări se deschide și `SyncSettingsScreen`. Cu sincronizarea activată, rândul „Pe server” se reîmprospătează la încheierea unei sincronizări și afișează bonurile, pozele, spațiul ocupat și limita de stocare, dacă serverul o raportează. Dacă serverul raportează un număr pozitiv de înregistrări șterse, acestea apar separat.

### 8. `TrashScreen` (`lib/screens/trash_screen.dart`)
Afișează bonurile din `provider.deletedVouchers` cu zilele rămase din retenția de 7 zile, buton individual „Restaurează”, buton „Șterge definitiv” (cu dialog de confirmare) și buton „Golește” în AppBar.

### 9. `VoucherCard` (`lib/widgets/voucher_card.dart`)
Componentă reutilizabilă (`StatelessWidget`) care afișează monograma primei litere, magazinul, filiala, data expirării, badge-ul colorat după `VoucherExpiryUrgency`, suma RON și butonul opțional de ștergere.
