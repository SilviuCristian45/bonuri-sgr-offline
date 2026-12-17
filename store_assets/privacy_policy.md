# Politica de Confidențialitate — Bonuri Garanție

**Ultima actualizare:** 17 decembrie 2026

Aplicația mobilă **Bonuri Garanție** respectă pe deplin confidențialitatea utilizatorilor săi. Această politică explică modul în care aplicația gestionează datele și permisiunile dispozitivului.

---

## 1. Funcționare offline implicit & Sincronizare opțională E2EE (Zero-Knowledge)

**Bonuri Garanție** funcționează **implicit 100% offline**, direct pe dispozitivul tău (sincronizarea este **dezactivată implicit**):

- **Nu colectăm** date personale (email, nume, telefon), locație, telemetrie, analytics sau statistici de utilizare.
- **Nu vindem** și **nu partajăm** date cu terți și nu integrăm SDK-uri de publicitate sau tracking.
- **Nu necesită** crearea unui cont de utilizator și funcționează complet fără conexiune la internet.
- **Sincronizare opțională (opt-in):** Doar dacă activezi explicit sincronizarea din *Setări → Sincronizare (opțional)*, aplicația se conectează la serverul ales (implicit `https://bonuri.duckdns.org` sau propria ta instanță self-hosted) folosind o cheie privată generată pe telefon. Toate bonurile și pozele sunt criptate end-to-end pe dispozitiv (**AES-256-GCM**) înainte de transmitere — serverul primește doar un identificator anonim (hash) și date criptate pe care nu le poate decripta. Poți dezactiva sincronizarea sau poți **șterge definitiv** toate datele de pe server oricând, cu un singur tap din *Setări*.

Toate informațiile introduse sau scanate (baza de date SQLite, imaginile bonurilor și preferințele aplicației) rămân stocate exclusiv în memoria internă privată a dispozitivului tău și pot fi șterse oricând prin ștergerea bonurilor sau dezinstalarea aplicației.

---

## 2. Permisiunile solicitate și scopul lor

Aplicația solicită doar permisiunile strict necesare funcționalităților locale:

- **Cameră și Galerie foto (`CAMERA` / acces poze):** Folosite exclusiv pentru a fotografia sau importa poze ale bonurilor de garanție-returnare și pentru a rula local pe dispozitiv recunoașterea de text (OCR) și citirea codului de bare. Implicit, imaginile nu părăsesc telefonul; doar dacă activezi opțional sincronizarea E2EE, copiile lor sunt criptate pe dispozitiv (`AES-256-GCM`) înainte de a fi sincronizate.
- **Acces la internet (`INTERNET` — utilizat exclusiv opțional):** Neutilizat cât timp sincronizarea este dezactivată (starea implicită). Dacă activezi explicit sincronizarea din *Setări*, este folosit strict pentru comunicarea HTTPS cu serverul ales (`bonuri.duckdns.org` sau serverul tău self-hosted).
- **Biometrie / Securitate dispozitiv (`USE_BIOMETRIC` / Face ID / PIN telefon):** Folosite opțional, la alegerea utilizatorului, pentru a proteja accesul local la aplicație. Datele biometrice sunt gestionate exclusiv de sistemul de operare (Android/iOS) și nu sunt accesate sau stocate de aplicație.
- **Notificări și Alarme locale (`POST_NOTIFICATIONS`, `SCHEDULE_EXACT_ALARM`, `RECEIVE_BOOT_COMPLETED`):** Folosite exclusiv pentru a programa alerte locale pe telefon înainte de expirarea bonurilor active salvate de tine.
- **Stocare / Selector fișiere & Partajare (Backup ZIP & Trimite bon):** Folosite doar la acțiunea explicită a utilizatorului — pentru a exporta/importa o arhivă `.zip` locală (opțional criptată AES-256 cu parolă), pentru a primi o poză de bon prin meniul Share al sistemului sau pentru a trimite o imagine Wallet Pass a unui bon către aplicația aleasă de tine.

---

## 3. Aplicație independentă (Lipsa afilierii)

**Bonuri Garanție** este un proiect independent creat cu scop educațional și utilitar, menit să reducă pierderea bonurilor pe hârtie și să faciliteze gestionarea acestora. Aplicația **nu este afiliată, asociată, sponsorizată sau aprobată** de RetuRO / Sistemul de Garanție-Returnare sau de vreun lanț comercial ori magazin.

---

## 4. Contact

Pentru întrebări, sugestii sau solicitări legate de această politică de confidențialitate, ne poți contacta la:

**Email:** `[email-contact@domeniu.ro]`
