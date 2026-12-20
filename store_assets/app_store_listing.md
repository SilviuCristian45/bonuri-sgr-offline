# Text Listing & Checklist Apple App Store — Bonuri Garanție

Ghid complet cu toate textele, dimensiunile și răspunsurile pregătite pentru **App Store Connect** (`ro.bonurigarantie.app`).

---

## 1. Metadata App Store Connect (Română)

### App Name (15 / 30 caractere)
```
Bonuri Garanție
```

### Subtitle (29 / 30 caractere)
```
Portofel offline bonuri SGR
```

### Promotional Text (166 / 170 caractere — editabil oricând fără review nou)
```
Scanează local bonurile SGR, calculează automat combinația optimă la casă și primește alerte înainte de expirare. 100% offline, fără cont, fără cloud, fără reclame.
```

### Keywords (98 / 100 caractere — separate prin virgulă, fără spații după virgulă)
```
bonuri,garantie,sgr,reciclare,returo,portofel,voucher,cod de bare,scanner,ocr,offline,sticle,doze
```

### Description (Română)
```
Nu mai pierde bonurile de garanție-returnare (SGR) rătăcite prin buzunare sau pungi! Bonuri Garanție este un portofel 100% local și privat care te ajută să scanezi, să organizezi și să folosești rapid voucherele tale de reciclare înainte să expire.

Ai 3 scanări gratuite în fiecare lună. Dacă aplicația ți-a fost de folos, poți susține dezvoltarea ei printr-o plată unică, la prețul afișat în App Store, care deblochează scanările nelimitate pe viață. Adăugarea manuală este gratuită.

FUNCȚIONALITĂȚI PRINCIPALE:
• Scanare rapidă 100% pe dispozitiv (OCR + Cod de bare): Fotografiază bonul sau importă mai multe poze odată din galerie. Aplicația recunoaște automat local magazinul, suma în RON, data emiterii, valabilitatea și codul de bare, păstrând și poza originală.
• Mod Casă de Marcat inteligent: Afișează codul de bare mare pe fundal alb pur (cu mod Fullscreen Landscape și comutare rapidă între codul generat și poza bonului), crește luminozitatea la maxim, menține ecranul aprins și trece automat la următorul bon activ al aceluiași magazin.
• Calculator „Cât am de plătit?” la casă: Introdu suma de plată și aplicația selectează automat combinația optimă de bonuri ≤ suma introdusă, prioritizând bonurile care expiră cel mai curând.
• Trimite bonul în familie (fără cloud): Generează o imagine curată tip Wallet Pass (cod de bare mare pe fundal alb) pe care o poți trimite instant prin Mesaje sau WhatsApp.
• Organizare clară & Impact SGR: Sumă disponibilă pe fiecare magazin, etichete de filială/locație, introducere rapidă după numărul de ambalaje (× 0,50 RON), căutare instantanee, gesturi swipe, grupare pe magazine și statistici „Impactul tău SGR”.
• Alerte locale & „Șterse recent” (7 zile): Notificări locale configurabile cu 30, 7 și 1 zi înainte de expirare. Bonurile șterse din greșeală pot fi restaurate timp de 7 zile.
• Confidențialitate totală & Backup ZIP criptat AES-256: Fără conturi, fără cloud, fără reclame și fără colectare de date. Protecție opțională cu Face ID / Touch ID / codul telefonului și export/restaurare locală .zip (opțional criptat cu parolă AES-256).

NOTĂ IMPORTANTĂ:
Bonuri Garanție este o aplicație independentă cu scop educațional și utilitar, neafiliată cu RetuRO sau cu lanțurile comerciale. Aplicația are rol de organizare și evidență personală și nu înlocuiește oficial bonul fizic tipărit pe hârtie acolo unde comerciantul solicită prezentarea acestuia.
```

### What's New in This Version
```
Prima versiune Bonuri Garanție: scanare locală OCR + cod de bare, Mod Casă de Marcat cu Fullscreen Landscape, calculator de sumă la casă, trimitere bon ca imagine Wallet Pass, alerte locale de expirare, statistici SGR, backup ZIP criptat AES-256 și coș de gunoi (7 zile).
```

---

## 2. Categorie, Preț & App Privacy (Nutrition Label)

- **Primary Category:** Utilities (sau Finance)
- **Secondary Category:** Productivity
- **Price:** Descărcare gratuită, fără reclame. Achiziție neconsumabilă în aplicație pentru scanări nelimitate.
- **Age Rating:** `4+` (toate întrebările de conținut sensibil = None)
- **App Privacy (Data Collection):**
  - *Do you or your third-party partners collect data from this app?* → **No, we do not collect data from this app.**
  - (Toată procesarea OCR, stocarea SQLite, notificările și backup-ul ZIP rulează 100% local pe dispozitiv.)

---

## 3. App Review Information (Note pentru reviewer-ul Apple)

Copiază textul de mai jos în câmpul **Notes** din secțiunea *App Review Information* (reduce mult riscul de respingere la prima verificare):

```
Bonuri Garanție is a 100% offline personal utility app for organizing Romanian deposit-return (SGR) recycling vouchers.

• No app account is required. Receipt scanning and storage work offline. The free tier includes three successful scans per calendar month.
• Open the “Susține dezvoltarea aplicației” banner to test the non-consumable purchase (unlimited_scans_lifetime) and “Restaurează achiziția” to restore it. Once unlocked, unlimited scanning is available offline.
• Optional biometric/passcode app lock can be toggled in Settings and gracefully allows access on devices without passcode configured.
• Camera and Photo Library permissions are used strictly on-device (Google ML Kit on-device OCR & barcode scanning) to read receipt details; no images or data ever leave the device.
• Users can also add a voucher manually ("Scanează bon" -> "Adaugă manual") to test all features without needing a physical receipt.
• Independent utility app — not affiliated with RetuRO or any retail chain (clearly disclosed on first launch, in Terms, and in the Store listing).
```

---

## 4. Materiale grafice pregătite pentru App Store Connect

- **App Icon (`1024×1024 px`, PNG fără transparență / no alpha):**
  - [`app_icon_1024_no_alpha.png`](./app_icon_1024_no_alpha.png)
- **iPhone 6.7" / 6.9" Screenshots (`1290×2796 px` — 6 ecrane curate, fără mărci înregistrate):**
  - `store_assets/screenshots/app_store_6_7/01_dashboard.png`
  - `store_assets/screenshots/app_store_6_7/02_checkout.png`
  - `store_assets/screenshots/app_store_6_7/03_calculator.png`
  - `store_assets/screenshots/app_store_6_7/04_form_sgr.png`
  - `store_assets/screenshots/app_store_6_7/05_stats.png`
  - `store_assets/screenshots/app_store_6_7/06_dark_mode.png`
- **iPhone cu Dynamic Island, format mediu (`1206×2622 px`):** [Ecranul principal](./screenshots/app_store_6_3/01_dashboard.png)
- **iPad de 13 inchi (`2064×2752 px`):** [Ecranul principal](./screenshots/app_store_ipad_13/01_dashboard.png)
  > *Notă:* App Store Connect acceptă direct setul de 6.7" (`1290×2796`) și îl scalează automat pentru ecranele mai mici (6.5" / 5.5") dacă nu încarci seturi separate.

---

## 5. Checklist rapid iOS (pe macOS cu Xcode)

- [ ] Cont Apple Developer Program activ ($99/an).
- [ ] În Xcode (`ios/Runner.xcworkspace`), verifică **Bundle Identifier:** `ro.bonurigarantie.app` și **Signing & Capabilities** (Team-ul tău).
- [ ] Verifică descrierile permisiunilor în `ios/Runner/Info.plist`:
  - `NSCameraUsageDescription` (scanare bonuri SGR local pe dispozitiv)
  - `NSPhotoLibraryUsageDescription` (import poze bonuri din galerie)
  - `NSFaceIDUsageDescription` (blocare opțională a aplicației cu Face ID)
- [ ] Rulează `flutter build ipa --release` pe macOS și încarcă `.ipa` în App Store Connect prin **Transporter** sau Xcode Organizer.
- [ ] Adaugă URL-ul public de Privacy Policy (același Google Sites ca la Google Play) și Support URL.
- [ ] Trimite spre **App Review**.
