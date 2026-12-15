# Bonuri Garanție (`ro.bonurigarantie.app`)

Aplicație mobilă Flutter (Android & iOS), **100% locală (offline-first)**, pentru scanarea, organizarea și gestionarea bonurilor/voucherelor de garanție-returnare (SGR).

> **Notă:** Aplicație independentă cu scop educațional și utilitar, neafiliată cu RetuRO sau cu lanțurile comerciale. Nu înlocuiește bonul fizic pe hârtie acolo unde magazinul solicită prezentarea acestuia.

---

## 1. Cerințe de sistem

- **Flutter SDK** (proiectul a fost construit cu Flutter 3.50+ / Dart 3.14+)
- **Android SDK** (`compileSdk = 37`, `minSdk = 23`) + **Java 17** (inclusă în Android Studio JBR)
- **VS Code** (cu extensiile *Flutter* și *Dart*) sau **Android Studio**
- *(Opțional, doar pentru iOS)* macOS + **Xcode** + **CocoaPods**

Verifică mediul local oricând cu:

```powershell
flutter doctor -v
```

---

## 2. Structura proiectului

```text
lib/
├── main.dart                         # Punct de intrare, Provider, MaterialApp, teme Light/Dark
├── models/
│   ├── sgr_voucher.dart              # Modelul bonului + deduplicare + serializare SQLite/JSON
│   └── app_settings_model.dart       # Preferințe (temă, blocare, notificări, termeni)
├── providers/
│   └── app_provider.dart             # State management (Provider + SharedPreferences)
├── services/
│   ├── auth_service.dart             # Biometrie / PIN telefon + KeyguardManager + suprimare re-blocare
│   ├── database_service.dart         # Baza de date locală SQLite (sqflite)
│   ├── ocr_scanner_service.dart      # Cameră/Galerie + Google ML Kit OCR & Barcode (on-device)
│   ├── sgr_receipt_parser.dart       # Parser regex/euristici pentru magazine, sume, date, coduri
│   ├── notification_service.dart     # Notificări locale de expirare (30 / 7 / 1 zile)
│   └── backup_service.dart           # Export & Import/Restore local ZIP (JSON + poze)
├── theme/
│   └── app_theme.dart                # Sistemul de design Light & Dark (AppPalette + AppTheme)
├── screens/
│   ├── home_screen.dart              # Dashboard (total RON, filtre, chips magazine, scanare)
│   ├── voucher_detail_screen.dart    # Mod Casă de Marcat (Wallet Pass, swipe, luminozitate, wakelock)
│   ├── voucher_form_screen.dart      # Confirmare / editare rapidă + verificare duplicate
│   ├── settings_screen.dart          # Aspect, Securitate, Notificări, Backup ZIP, Informații
│   └── terms_screen.dart             # First-launch consent + pagina completă Termeni și condiții
└── widgets/
    ├── auth_gate.dart                # Protecție la pornire și revenire din background
    └── voucher_card.dart             # Card bon din lista principală

test/
├── sgr_receipt_parser_test.dart      # Teste parser OCR + detecție poze nevalide
└── voucher_and_auth_test.dart        # Teste duplicate, AuthService și persistare temă

store_assets/
├── PUBLISH_CHECKLIST.md              # Checklist complet pas-cu-pas pentru Google Play
├── RELEASE_SIGNING.md                # Comenzi keytool + configurare android/key.properties
├── privacy_policy.md                 # Politica de confidențialitate (gata de Google Sites)
├── play_store_listing.md             # Titlu, descrieri și setări Data Safety
├── SCREENSHOTS_GUIDE.md              # Ghid capturi de ecran fără mărci înregistrate
└── feature_graphic.png               # Grafică Google Play (1024×500 px)
```

---

## 3. Comenzi zilnice de dezvoltare

### Instalare / actualizare dependențe
```powershell
flutter pub get
```

### Rulare în mod Debug (telefon conectat pe USB sau emulator)
```powershell
# Listează dispozitivele disponibile
flutter devices

# Pornește aplicația cu Hot Reload (apasă 'r' în terminal pentru reload, 'R' pentru restart)
flutter run
```

### Analiză statică (verifică erori și avertismente)
```powershell
flutter analyze
```

### Rulare teste unitare
```powershell
# Rulează toate testele
flutter test

# Rulează un singur fișier de test
flutter test test/sgr_receipt_parser_test.dart
```

### Curățare cache (util dacă Gradle sau Flutter se blochează după un update)
```powershell
flutter clean
flutter pub get
```

---

## 4. Comenzi de Build (Android & iOS)

### APK Debug (pentru testare rapidă)
```powershell
flutter build apk --debug
# Rezultat: build\app\outputs\flutter-apk\app-debug.apk
```

### APK Release optimizat pe arhitecturi (recomandat pentru instalare directă pe telefon)
```powershell
flutter build apk --release --split-per-abi
```
Fișiere generate în `build\app\outputs\flutter-apk\`:
- **`app-arm64-v8a-release.apk`** (~38 MB) — pentru aproape toate telefoanele Android moderne (64-bit)
- `app-armeabi-v7a-release.apk` (~31 MB) — telefoane Android mai vechi (32-bit)
- `app-x86_64-release.apk` (~41 MB) — emulatoare / tablete Intel

### Android App Bundle `.aab` (obligatoriu pentru Google Play Console)
```powershell
flutter build appbundle --release
# Rezultat: build\app\outputs\bundle\release\app-release.aab
```

> **Notă semnare:** Dacă `android/key.properties` există (vezi [`store_assets/RELEASE_SIGNING.md`](store_assets/RELEASE_SIGNING.md)), build-ul release semnează automat cu cheia ta de producție. Dacă nu există, folosește fallback pe cheia de debug pentru build-uri locale.

### Regenerare iconițe aplicație (dacă modifici `assets/icon/app_icon*.png`)
```powershell
dart run flutter_launcher_icons
```

### Build iOS (doar pe macOS cu Xcode)
```bash
flutter build ipa --release
```

---

## 5. Mentenanță & Update-uri viitoare

- **Creșterea versiunii înainte de un update pe Google Play:**
  Editează linia `version:` din `pubspec.yaml`:
  ```yaml
  version: 1.0.1+2   # <versionName>+<versionCode> (versionCode trebuie să crească mereu: +1, +2, +3...)
  ```
- **Adăugarea unui magazin nou în recunoașterea OCR:**
  Editează `knownStores` și `_storePatterns` din `lib/services/sgr_receipt_parser.dart` și adaugă un test nou în `test/sgr_receipt_parser_test.dart`.
- **De ce există `kotlin.incremental=false` în `android/gradle.properties`:**
  Pe Windows, când cache-ul Pub este pe `C:` și proiectul pe `E:`, compiler-ul incremental Kotlin poate da eroare la închiderea cache-ului. Flag-ul previne complet această eroare.
- **De ce există `android/app/proguard-rules.pro`:**
  Conține regulile `-dontwarn` pentru scripturile asiatice opționale nefolosite din `google_mlkit_text_recognition`, astfel încât R8 să poată optimiza build-ul de release.
- **Publicare pe Google Play:**
  Urmează pas cu pas [`store_assets/PUBLISH_CHECKLIST.md`](store_assets/PUBLISH_CHECKLIST.md).
