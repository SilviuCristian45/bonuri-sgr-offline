# Politica de Confidențialitate — Bonuri Garanție

**Ultima actualizare:** 16 decembrie 2026

Aplicația mobilă **Bonuri Garanție** respectă pe deplin confidențialitatea utilizatorilor săi. Această politică explică modul în care aplicația gestionează datele și permisiunile dispozitivului.

---

## 1. Funcționare 100% offline — Nicio colectare de date

**Bonuri Garanție** funcționează integral local, direct pe dispozitivul tău (offline-first):

- **Nu colectăm** date personale, date de identificare, locație, telemetrie sau statistici de utilizare.
- **Nu transmitem** și **nu stocăm** bonuri, fotografii, coduri de bare sau orice alte informații pe servere externe sau în servicii cloud.
- **Nu vindem** și **nu partajăm** date cu terți și nu integrăm SDK-uri de publicitate sau tracking.
- Nu necesită crearea unui cont de utilizator și nu necesită conexiune la internet pentru a funcționa.

Toate informațiile introduse sau scanate (baza de date SQLite, imaginile bonurilor și preferințele aplicației) rămân stocate exclusiv în memoria internă privată a dispozitivului tău și pot fi șterse oricând prin ștergerea bonurilor sau dezinstalarea aplicației.

---

## 2. Permisiunile solicitate și scopul lor

Aplicația solicită doar permisiunile strict necesare funcționalităților locale:

- **Cameră și Galerie foto (`CAMERA` / acces poze):** Folosite exclusiv pentru a fotografia sau importa poze ale bonurilor de garanție-returnare și pentru a rula local pe dispozitiv recunoașterea de text (OCR) și citirea codului de bare. Imaginile nu părăsesc niciodată telefonul.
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
