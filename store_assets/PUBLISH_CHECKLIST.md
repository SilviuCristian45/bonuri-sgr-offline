# Checklist Publicare Google Play — Bonuri Garanție (`ro.bonurigarantie.app`)

Ghid complet, pas cu pas, pentru publicarea aplicației **Bonuri Garanție** pe Google Play Console. Bifează fiecare pas pe măsură ce îl finalizezi.

---

## 1. Pregătire locală & Semnare de producție

> Vezi instrucțiunile detaliate și comanda exactă `keytool` în [`RELEASE_SIGNING.md`](./RELEASE_SIGNING.md).

- [ ] Generează keystore-ul de producție (`android/app/upload-keystore.jks`) cu comanda `keytool` din `RELEASE_SIGNING.md`.
- [ ] Fă **backup imediat** pentru `upload-keystore.jks` într-un loc sigur (ex. folder privat în Google Drive) și salvează **separat** parolele (`storePassword`, `keyPassword`, `keyAlias`) într-un password manager.
- [ ] Creează fișierul `android/key.properties` cu datele keystore-ului (verifică în `git status` că **NU** apare ca fișier de comis — este deja ignorat în `.gitignore`).
- [ ] Rulează build-ul final semnat de producție:
  ```powershell
  flutter build appbundle --release
  ```
- [ ] Confirmă că pachetul semnat există la `build/app/outputs/bundle/release/app-release.aab`.

---

## 2. Privacy Policy publică (Google Sites)

> Folosește textul pregătit în [`privacy_policy.md`](./privacy_policy.md).

- [ ] Deschide [Google Sites](https://sites.google.com/) și creează o pagină nouă (ex. „Bonuri Garanție — Politica de Confidențialitate”).
- [ ] Copiază conținutul din `privacy_policy.md` și **înlocuiește `[email-contact@domeniu.ro]`** cu adresa ta reală de contact pentru suport.
- [ ] Publică site-ul cu vizibilitate **Publică** (oricine are link-ul poate vizualiza pagina, fără autentificare).
- [ ] Testează URL-ul într-o fereastră Incognito și salvează-l pentru pasul 4:
  - **URL Privacy Policy:** `https://sites.google.com/view/...`

---

## 3. Materiale grafice & Screenshot-uri curate

> Respectă regulile anti-impersonation din [`SCREENSHOTS_GUIDE.md`](./SCREENSHOTS_GUIDE.md) — **fără logo-uri sau nume reale de supermarketuri** în capturi!

- [ ] Instalează aplicația pe telefon/emulator și introdu cele 4–5 bonuri demonstrative generice din `SCREENSHOTS_GUIDE.md` (`Supermarket Central`, `Magazin Cartier`, `Hipermarket Nord`).
- [ ] Realizează **4–5 capturi de ecran curate** (format portret 9:16, min. 1080×1920 px):
  - [ ] Dashboard (Acasă — cu total disponibil, active, recuperat și badge-uri colorate)
  - [ ] Mod Casă de Marcat (cod de bare mare pe fundal alb, indicator `1 / 2`, luminozitate maximă)
  - [ ] Formular confirmare / adăugare bon
  - [ ] Setări (blocare opțională, notificări, backup ZIP)
  - [ ] *(Opțional)* Dashboard în Dark Mode
- [ ] Pregătește grafica promoțională deja generată: [`feature_graphic.png`](./feature_graphic.png) (`1024×500 px`).
- [ ] Pregătește iconița aplicației: [`../assets/icon/app_icon.png`](../assets/icon/app_icon.png) (`1024×1024 px` — Google Play acceptă direct `512×512 px` sau redimensionează curat la `512×512 px` PNG fără transparență; dacă Play Console cere exact `512×512 px`, exportă o copie redimensionată la `512×512 px`).

---

## 4. Configurare Google Play Console (în ordinea exactă)

### 4.1 Crearea aplicației
- [ ] Deschide [Google Play Console](https://play.google.com/console/) → **Create app**.
- [ ] Completează:
  - **App name:** `Bonuri Garanție`
  - **Default language:** `Romanian (ro)`
  - **App or game:** `App`
  - **Free or paid:** `Free`
- [ ] Bifează declarațiile Google Play (Developer Program Policies, US export laws) și apasă **Create app**.

### 4.2 Secțiunea „App content” (Policy → App content)
- [ ] **Privacy policy:** introdu URL-ul public Google Sites de la Pasul 2.
- [ ] **App access:** selectează **„All functionality in my app is available without any access restrictions”** (aplicația nu necesită cont/login și nu blochează accesul pe dispozitive fără PIN/amprentă).
- [ ] **Ads:** selectează **„No, my app does not contain ads”**.
- [ ] **Content rating:** completează chestionarul IARC (categoria *Utility, Productivity, Communication, or Other* → toate întrebările despre violență, conținut sensibil, interacțiune online = *No*) și aplică rating-ul generat.
- [ ] **Target audience and content:** selectează grupa de vârstă **18 and over** (sau general 13+/18+, **fără targetare copii sub 13 ani**) și confirmă că listarea din store nu se adresează neintenționat copiilor.
- [ ] **News apps:** selectează **„No”**.
- [ ] **COVID-19 contact tracing / status apps:** selectează **„My app is not a publicly available COVID-19 contact tracing or status app”**.
- [ ] **Data safety:**
  - *Does your app collect or share any of the required user data types?* → **No** (aplicația este 100% offline/locală, fără servere, fără analytics, fără partajare cu terți).
- [ ] **Government apps:** selectează **„No”** (aplicație independentă, neafiliată cu instituții sau cu RetuRO).
- [ ] **Financial features:** selectează **„My app doesn't provide any financial features”** (nu procesează plăți, transferuri sau servicii bancare — este doar un organizator local de bonuri).
- [ ] **Health apps:** selectează **„My app does not have any health features”**.

### 4.3 Secțiunea „Main store listing” (Grow → Store presence → Main store listing)
> Copiază textele gata verificate din [`play_store_listing.md`](./play_store_listing.md).

- [ ] **App name:** `Bonuri Garanție`
- [ ] **Short description:** copiază descrierea scurtă (74/80 caractere) din `play_store_listing.md`.
- [ ] **Full description:** copiază descrierea completă din `play_store_listing.md` (include disclaimer-ul de aplicație independentă).
- [ ] **App icon:** încarcă iconița (`512×512 px`, PNG).
- [ ] **Feature graphic:** încarcă [`feature_graphic.png`](./feature_graphic.png) (`1024×500 px`).
- [ ] **Phone screenshots:** încarcă cele 4–5 capturi curate de la Pasul 3.
- [ ] **Store settings (App category & contact details):**
  - Categorie: **Tools** (Utilitare) sau **Finance** (Finanțe)
  - Email suport: același email real folosit în Privacy Policy.
- [ ] Apasă **Save**.

### 4.4 Achiziția pentru scanări nelimitate

Planul gratuit include **3 scanări reușite pe lună calendaristică**. Adăugarea manuală este gratuită, iar imaginile nerecunoscute ca bonuri SGR nu consumă din limită. Plata unică de **5 lei în România** deblochează scanările nelimitate pe viață, fără abonament. Bannerul explică faptul că plata susține dezvoltarea aplicației.

- [ ] În **Monetize with Play → Products → One-time products**, creează produsul `unlimited_scans_lifetime`, cu numele „Scanări nelimitate pe viață”. Alege opțiunea **Buy**, setează prețul de **5,00 RON** pentru România și activează produsul. [Instrucțiuni Google Play](https://support.google.com/googleplay/android-developer/answer/16430488)
- [ ] În App Store Connect, creează produsul `unlimited_scans_lifetime` ca **Non-Consumable** și alege pentru România nivelul de preț disponibil cel mai apropiat de 5 lei. Aplicația afișează prețul furnizat de magazin. [Instrucțiuni App Store Connect](https://developer.apple.com/help/app-store-connect/manage-in-app-purchases/set-a-price-for-an-in-app-purchase/)
- [ ] Pe un canal de test Google Play și în sandbox-ul Apple, verifică afișarea prețului, limita la a patra scanare, plata unică, anularea, scanarea fără internet după cumpărare și restaurarea după reinstalare cu același cont de magazin.

#### Acces promoțional pe Android

- [ ] În Play Console, creează o promoție cu coduri de unică folosință pentru `unlimited_scans_lifetime` și notează data expirării. Un cod valid acordă același acces pe viață ca achiziția. [Instrucțiuni pentru coduri promoționale](https://support.google.com/googleplay/android-developer/answer/6321495)
- [ ] Testează cu un cont Google Play care nu deține deja produsul. Din bannerul **Susține dezvoltarea aplicației**, alege **Folosește un cod promoțional**, introdu codul și confirmă în Google Play.
- [ ] Revino în aplicație și verifică activarea scanărilor nelimitate. Verifică și **Restaurează achiziția** după reinstalare, cu același cont Google Play.

#### Acces de dezvoltator

Opțiunea **Acces de dezvoltator** apare în banner când buildul include `BONURI_OWNER_PASSWORD_SHA256`. Parola deblochează scanările local pe dispozitiv. Fișierul local al parolei este `%LOCALAPPDATA%\BonuriGarantie\acces-dezvoltator.txt`.

Pentru un AAB cu acces de dezvoltator, calculează amprenta din fișierul local și transmite-o la build:

```powershell
$ownerPasswordPath = Join-Path $env:LOCALAPPDATA 'BonuriGarantie\acces-dezvoltator.txt'
$ownerVerifier = python -c "from hashlib import sha256; from pathlib import Path; import sys; print(sha256(Path(sys.argv[1]).read_bytes().strip()).hexdigest())" $ownerPasswordPath
if ($LASTEXITCODE -eq 0) {
    flutter build appbundle --release --dart-define="BONURI_OWNER_PASSWORD_SHA256=$ownerVerifier"
}
```

Comanda standard de build de la Pasul 1 produce un AAB fără câmpul de acces de dezvoltator.

---

## 5. Closed Testing (obligatoriu pentru conturi personale noi)

- [ ] Mergi la **Test and release → Testing → Closed testing → Manage track** (track-ul *Closed testing - Alpha*).
- [ ] La **Countries / regions**, selectează **Romania** (sau toate țările dorite).
- [ ] La **Testers**, creează o listă nouă de email-uri cu **cel puțin 12 testeri** (adrese Gmail valide ale prietenilor/colegilor) și salvează.
- [ ] Creează un release nou (**Create new release**):
  - [ ] Încarcă `build/app/outputs/bundle/release/app-release.aab` (semnat cu cheia ta de producție de la Pasul 1!).
  - [ ] Adaugă note scurte de versiune în română (ex. *„Prima versiune Bonuri Garanție: scanare locală OCR + cod de bare, Mod Casă de Marcat, notificări expirare și backup ZIP.”*).
  - [ ] Apasă **Next → Save → Send changes for review**.
- [ ] După aprobarea versiunii de Closed Testing, copiază **link-ul de opt-in** (Web link / Android link) din tab-ul *Testers* și trimite-l celor minim 12 testeri.
- [ ] Confirmă că **cel puțin 12 testeri** au acceptat invitația (opt-in) și au instalat aplicația, și menține testarea activă timp de **14 zile consecutive**.
- [ ] Colectează feedback de la testeri și, dacă este nevoie, publică un mic update în timpul celor 14 zile (Google Play apreciază activitatea reală de testare).

---

## 6. Publicare în Producție

- [ ] După finalizarea celor **14 zile consecutive** cu minim 12 testeri activi, accesează **Dashboard** → apasă **Apply for production access**.
- [ ] Completează scurtul chestionar de producție (descrie clar cum ai testat aplicația cu testerii, ce feedback ai primit și că aplicația este un portofel 100% offline pentru organizarea bonurilor de reciclare).
- [ ] După aprobarea accesului în Producție, mergi la **Closed testing** → apasă **Promote release → Production** (sau creează un release nou în *Production* cu cel mai recent `.aab`).
- [ ] Apasă **Send changes for review** și așteaptă aprobarea finală pentru listarea publică în Google Play Store!
