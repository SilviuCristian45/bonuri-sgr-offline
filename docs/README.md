# Documentație de Dezvoltare — Bonuri Garanție

Aceasta este documentația tehnică completă a aplicației **Bonuri Garanție** (`ro.bonurigarantie.app` / pachet Dart `bonuri_sgr`), scrisă pentru a permite înțelegerea, modificarea, depanarea și lansarea aplicației **fără a depinde de un asistent AI**.

> **Context:** Aplicație Flutter (Android & iOS), **100% offline-first**, fără servere, fără conturi și fără telemetrie. Toate datele (baza SQLite, imaginile bonurilor, setările) și procesările (OCR, citire coduri de bare, criptare backup ZIP AES-256) rulează exclusiv local pe dispozitiv.

---

## Cuprins și navigare rapidă

| Document | Ce găsești în el |
| :--- | :--- |
| **[1. Arhitectură și Fluxuri](ARHITECTURA.md)** | Diagrama sistemului, structura completă de fișiere, ordinea de inițializare la pornire, `AppProvider`, algoritmul Knapsack al calculatorului de casă și rolul fiecărei dependențe din `pubspec.yaml`. |
| **[2. Model de Date și Persistență](MODEL_DATE_SI_PERSISTENTA.md)** | Modelul `SgrVoucher` (stări, urgențe, deduplicare), schema SQLite (`bonuri_sgr.db` v2), soft-delete & coș de gunoi (7 zile), `AppSettingsModel`, toate cheile `SharedPreferences` (Dart + Android) și stocarea imaginilor pe disc. |
| **[3. Servicii și Integrări Native](SERVICII_SI_INTEGRARI_NATIVE.md)** | Pipeline-ul OCR & `SgrReceiptParser`, autentificarea locală (`AuthService` + `AuthGate` + `runWithoutRelock`), backup ZIP AES-256 (`BackupService`), notificări locale (`NotificationService`), randare Wallet Pass PNG (`VoucherShareService`), MethodChannel-urile Android, Home Widget, Quick Settings Tile, App Shortcuts, Share-to-App și diferențele iOS. |
| **[4. UI, Temă și Ecrane](UI_SI_ECRANE.md)** | Sistemul de design (`AppPalette` Light/Dark, `material_ui`, `tabularFigures`), fiecare ecran detaliat cu fluxurile și interacțiunile lui (`HomeScreen`, `VoucherDetailScreen`, `VoucherFormScreen`, `StatsScreen`, `SettingsScreen`, `TrashScreen`, `TermsScreen`). |
| **[5. Ghid de Dezvoltare și Mentenanță](GHID_DEZVOLTARE_SI_MENTENANTA.md)** | Setup mediu, comenzi zilnice, suita de teste, **rețete pas-cu-pas** („Cum adaug un magazin / un câmp în DB / o setare / un prag de notificare”), **invarianți critici & capcane cunoscute** (R8 ML Kit, `FlutterFragmentActivity`, naming canale) și depanare. |
| **[6. Specificație Serviciu Sync (Go + PostgreSQL, E2EE)](SYNC_PROTOCOL.md)** | Blueprint pentru viitorul serviciu opțional de sincronizare în Go (repository separat): cheie Vault E2EE fără cont, API `/v1`, PostgreSQL + filesystem blobs (fără S3), scripturi backup/restore, deploy bare-metal pe VPS + opțional Docker. |

---

## „Ce vreau să fac?” → Unde mă uit direct

- **Vreau să adaug un magazin nou în recunoașterea OCR:**
  → [Ghid Mentenanță — Rețeta 1](GHID_DEZVOLTARE_SI_MENTENANTA.md#1-cum-adaugi-un-magazin-nou-în-recunoașterea-ocr) + `lib/services/sgr_receipt_parser.dart`
- **OCR citește greșit suma, data sau codul de bare pe un bon real:**
  → [Servicii — SgrReceiptParser](SERVICII_SI_INTEGRARI_NATIVE.md#1-ocr-și-parsare-bonuri-ocrscannerservice--sgrreceiptparser) + [Rețeta 2](GHID_DEZVOLTARE_SI_MENTENANTA.md#2-cum-repari-o-problemă-de-parsare-ocr-flux-tdd)
- **Vreau să adaug un câmp nou pe un bon (`SgrVoucher`):**
  → [Model de Date — Migrări SQLite](MODEL_DATE_SI_PERSISTENTA.md#migrări-sqlite-v1--v2-și-cum-faci-v2--v3) + [Rețeta 3 (checklist complet)](GHID_DEZVOLTARE_SI_MENTENANTA.md#3-cum-adaugi-un-câmp-nou-în-sgrvoucher)
- **Aplicația se re-blochează când revin dintr-un ecran de sistem (cameră / picker / share):**
  → [Servicii — Mecanismul `runWithoutRelock`](SERVICII_SI_INTEGRARI_NATIVE.md#mecanismul-runwithoutrelock-invariant-critic)
- **Build-ul Android Release crapă la scanare OCR (dar Debug merge):**
  → [Ghid Mentenanță — R8 Full Mode și ML Kit](GHID_DEZVOLTARE_SI_MENTENANTA.md#capcane-cunoscute-și-invarianți-critici-gotchas) + `android/app/proguard-rules.pro`
- **Widget-ul Android / App Shortcuts / Share-to-App nu mai răspund:**
  → [Servicii — Integrări Native Android](SERVICII_SI_INTEGRARI_NATIVE.md#6-integrări-native-android--ios) + `android/app/src/main/kotlin/ro/bonurigarantie/app/MainActivity.kt`
- **Vreau să fac un update în Google Play / App Store:**
  → [Ghid Mentenanță — Build & Release](GHID_DEZVOLTARE_SI_MENTENANTA.md#build-semnare-și-publicare-release) + `store_assets/PUBLISH_CHECKLIST.md` + `store_assets/RELEASE_SIGNING.md`

---

## Fișiere auxiliare deja existente în proiect

Pe lângă folderul `docs/`, următoarele documente din repository rămân relevante:

- [`README.md`](../README.md) — prezentare scurtă și comenzi rapide de zi cu zi;
- [`store_assets/PUBLISH_CHECKLIST.md`](../store_assets/PUBLISH_CHECKLIST.md) — checklist complet pentru Google Play Console;
- [`store_assets/RELEASE_SIGNING.md`](../store_assets/RELEASE_SIGNING.md) — generare keystore (`keytool`) și configurare `android/key.properties`;
- [`store_assets/SCREENSHOTS_GUIDE.md`](../store_assets/SCREENSHOTS_GUIDE.md) — ghid capturi de ecran pentru magazine;
- [`store_assets/play_store_listing.md`](../store_assets/play_store_listing.md), [`store_assets/app_store_listing.md`](../store_assets/app_store_listing.md) și [`store_assets/privacy_policy.md`](../store_assets/privacy_policy.md) — texte de listare și politica de confidențialitate;
- [`UX_IDEAS.md`](../UX_IDEAS.md) — propunerile inițiale de UX (majoritatea deja implementate în versiunea curentă, cu excepția camerei live integrate cu chenar/lanternă).
