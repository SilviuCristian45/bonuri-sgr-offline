# Semnare Producție Android (Google Play) — Bonuri Garanție

Proiectul este configurat în `android/app/build.gradle.kts` să citească automat `android/key.properties` pentru build-urile de release (`.aab` / `.apk`). Dacă `android/key.properties` nu există local, build-ul folosește automat fallback pe cheia de debug ca să nu eșueze compilarea.

> **Important:** `android/key.properties`, `*.jks` și `*.keystore` sunt adăugate în `.gitignore`. Nu urca niciodată keystore-ul sau parolele în Git! Păstrează o copie de siguranță a fișierului `.jks` într-un loc sigur (ex. manager de parole / stocare criptată).

---

## 1. Generare Upload Keystore (`keytool`)

Rulează următoarea comandă în PowerShell (din folderul rădăcină al proiectului):

```powershell
keytool -genkey -v `
  -keystore android/app/upload-keystore.jks `
  -storetype JKS `
  -keyalg RSA `
  -keysize 2048 `
  -validity 10000 `
  -alias upload
```

Vei fi întrebat parola keystore-ului, parola cheii și datele tale (nume, organizație, oraș, cod țară `RO`).

---

## 2. Creare `android/key.properties`

Creează fișierul `android/key.properties` cu următorul conținut (înlocuind parolele cu cele alese la pasul 1):

```properties
storePassword=PAROLA_KEYSTORE_ALEASA
keyPassword=PAROLA_CHEII_ALEASA
keyAlias=upload
storeFile=upload-keystore.jks
```

*(Notă: `storeFile=upload-keystore.jks` este relativ la folderul `android/app/`.)*

---

## 3. Generare App Bundle (`.aab`) semnat pentru Google Play

După crearea `android/key.properties`, rulează:

```powershell
flutter build appbundle --release
```

Fișierul rezultat gata de încărcat în Google Play Console va fi:
`build/app/outputs/bundle/release/app-release.aab`

## 4. Verificarea APK-urilor de release

Pentru distribuție directă, generează APK-urile cu `flutter build apk --release --split-per-abi`. Verifică semnătura fiecărui APK pe care îl distribui din `build/app/outputs/flutter-apk/`. Exemplul folosește Android SDK Build Tools 37.0.0 și keystore-ul din secțiunea 2.

```powershell
& "$env:LOCALAPPDATA\Android\sdk\build-tools\37.0.0\apksigner.bat" verify --print-certs build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
keytool -list -v -keystore android/app/upload-keystore.jks -alias upload
```

Compară amprenta SHA-256 a certificatului din cele două rezultate, ignorând separatoarele și diferențele de majuscule. Dacă APK-ul are certificatul „Android Debug”, reia semnarea cu cheia de release și verifică din nou fișierul înainte de distribuție.
