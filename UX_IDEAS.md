# 5 Idei de Dezvoltare UX — Bonuri Garanție

Propuneri concrete, 100% compatibile cu arhitectura **offline-first** a aplicației, gândite să facă experiența zilnică la automatul SGR și la casa de marcat mult mai rapidă, mai intuitivă și mai prietenoasă.

---

## 1. Mod „La Casă” inteligent cu avans automat și total pe magazin

**Problema UX actuală:**
La casa de marcat, când ai mai multe bonuri de la același magazin (ex. 4 bonuri Lidl) și e coadă în spate, trebuie să filtrezi manual magazinul, să intri pe un bon, să îl marchezi ca folosit, apoi să glisezi manual la următorul și să calculezi în minte cât ai scăzut deja din cumpărături.

**Ce aduce îmbunătățirea:**
- **Sumă disponibilă direct pe chip-ul fiecărui magazin** din Dashboard (ex. `Lidl · 24,50 RON`), astfel încât vezi dintr-o privire câți bani ai disponibili pentru magazinul în care intri.
- **Buton rapid „La casă”** lângă chip-ul selectat, care deschide direct modul Wallet Pass pe bonurile active ale acelui magazin.
- **Avans automat în sesiunea de casă:** imediat ce apeși *„Marchează ca folosit”*, aplicația trece lin la următorul bon activ al aceluiași magazin și afișează discret sus progresul sesiunii (ex. `Scăzut acum: 12,50 RON • Rămase: 2 bonuri`).
- **Scurtături Android (App Shortcuts):** la apăsare lungă pe iconița aplicației de pe ecranul telefonului apar acțiuni directe precum *„Scanează bon”* sau *„Deschide bonuri active”*.

**Impact UX:** Elimină stresul și atingerile inutile exact în momentul critic (la coadă la casă).
**Complexitate estimată:** Mică–Medie.

---

## 2. Cameră integrată cu chenar de ghidare, lanternă și scanare în serie (Batch Scan)

**Problema UX actuală:**
Scanarea folosește aplicația externă de cameră (deschide camera → poză → confirmare → analiză → formular → salvare). Când vii de la aparatul RVM cu 3–5 bonuri sau când e lumină slabă în parcarea supermarketului, procesul devine repetitiv, iar pozele pot ieși neclare.

**Ce aduce îmbunătățirea:**
- **Ecran de cameră integrat în aplicație** cu chenar semitransparent de încadrare pentru bon/cod de bare, **buton de lanternă (torch)** și feedback haptic discret când codul de bare este detectat live.
- **Buton „Salvează și scanează următorul”** pe ecranul *Confirmă bon*, pentru a introduce rapid 3–5 bonuri la rând fără să te întorci de fiecare dată în Dashboard.
- **Import multiplu din Galerie:** posibilitatea de a selecta mai multe poze de bonuri odată, procesate pe rând într-un flux asistat.

**Impact UX:** Reduce la jumătate timpul de adăugare a bonurilor și crește rata de recunoaștere corectă din prima încercare.
**Complexitate estimată:** Medie.

---

## 3. Widget pe ecranul principal + Banner discret „Expiră curând”

**Problema UX actuală:**
Cel mai frecvent motiv pentru care utilizatorii pierd banii din bonurile SGR este că uită că au bonuri active când intră la cumpărături sau observă prea târziu că un bon a expirat.

**Ce aduce îmbunătățirea:**
- **Home Screen Widget (Light & Dark)** care afișează direct pe ecranul telefonului:
  - suma totală disponibilă (RON);
  - următorul bon care expiră (ex. `Kaufland · 7,50 RON · expiră în 4 zile`);
  - 2 butoane rapide: **„Scanează”** și **„La casă”**.
- **Banner discret de atenționare în Dashboard** (vizibil doar când există bonuri care expiră în următoarele 14 zile), care la un singur tap afișează bonurile urgente.

**Impact UX:** Păstrează bonurile în câmpul vizual fără notificări agasante și previne expirarea lor.
**Complexitate estimată:** Medie (pentru widget Android/iOS) / Foarte mică (pentru banner).

---

## 4. Gesturi rapide pe card (Swipe) + Căutare instantanee și Grupare pe magazine

**Problema UX actuală:**
Când se adună 15–30 de bonuri, găsirea unui bon specific (după o notiță precum *„Kaufland Militari”*, după sumă sau cod de bare) necesită scroll manual, iar marcarea rapidă ca *Folosit* cere deschiderea ecranului de detalii.

**Ce aduce îmbunătățirea:**
- **Swipe pe cardurile din listă:**
  - glisare spre dreapta pe un bon activ → **Marchează ca folosit** instant, cu SnackBar **„Anulează (Undo)”** timp de 5 secunde (fără popup-uri enervante);
  - glisare spre stânga pe un bon folosit/expirat → **Ștergere rapidă** cu confirmare.
- **Căutare instantanee în AppBar** (iconiță lupă) care filtrează pe loc după magazin, sumă, notițe sau cod de bare.
- **Vizualizare opțională grupată pe magazine** (ex. `Lidl — 4 bonuri · 18,00 RON`, expandabil cu un tap).

**Impact UX:** Face navigarea și curățenia zilnică în listă extrem de fluide, cu o singură mână.
**Complexitate estimată:** Mică.

---

## 5. Mini-statistici motivante „Impactul tău SGR” + Reminder prietenos de backup

**Problema UX actuală:**
Utilizatorul vede doar totalul recuperat în RON, dar îi lipsește un feedback vizual plăcut despre progresul său de reciclare. În plus, fiind o aplicație **100% offline**, mulți utilizatori uită să își facă backup înainte să schimbe sau să reseteze telefonul.

**Ce aduce îmbunătățirea:**
- **Card / pagină curată „Impactul tău SGR”:**
  - număr estimat de ambalaje reciclate (calculat simplu: `total RON / 0,50 RON`, ex. *„142 ambalaje reciclate”*);
  - evoluție lunară (cât ai recuperat luna aceasta vs. luna trecută);
  - top magazine unde reciclezi cel mai des.
- **Reminder discret de backup** (ex. dacă au trecut peste 30 de zile de la ultimul export și s-au adăugat bonuri noi): afișează o notă discretă în Setări (sau un banner opțional) cu un singur buton care deschide direct exportul **ZIP criptat AES-256**.

**Impact UX:** Crește satisfacția și retenția utilizatorului, protejându-i în același timp datele fără cloud.
**Complexitate estimată:** Mică.

---

## Rezumat prioritizare sugerată

| # | Idee | Impact UX | Efort implementare | Ordine recomandată |
| :-: | :--- | :---: | :---: | :---: |
| 1 | Mod „La Casă” cu avans automat + sumă pe chip | Foarte mare | Mic–Mediu | **Prioritatea 1** |
| 4 | Swipe pe card + Căutare instantanee | Mare | Mic | **Prioritatea 2** |
| 5 | Statistici SGR + Reminder prietenos de backup | Mediu–Mare | Mic | **Prioritatea 3** |
| 3 | Banner „Expiră curând” + Home Screen Widget | Mare | Mic / Mediu | **Prioritatea 4** |
| 2 | Cameră live integrată + Batch Scan | Foarte mare | Mediu | **Prioritatea 5** |
