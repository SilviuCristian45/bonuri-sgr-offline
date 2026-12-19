# Specificație Arhitectură & Protocol — Serviciu Sync Opțional (Go + PostgreSQL, E2EE, Self-Hostable)

> **Status:** Implementat și activ în producție (`bonuri-sgr-sync` pe `https://bonuri.duckdns.org` + client E2EE opțional în aplicația Flutter, dezactivat implicit).  
> **Principiu de bază:** Aplicația mobilă **Bonuri Garanție** rămâne **100% offline-first**. Conectarea la serverul public sau la o instanță self-hosted este **complet opțională (opt-in)** și **criptată end-to-end (Zero-Knowledge)**.

---

## 1. Obiective și decizii de arhitectură

1. **Repository separat (Go):** Serverul trăiește într-un repository propriu (`bonuri-sgr-sync`), decuplat de ciclul de release mobil, dar comunicând printr-un contract HTTP versiunat (`/v1/...`).
2. **De ce Go (`net/http` + PostgreSQL `pgx/v5` + Filesystem):**
   - **Un singur binar static** (~15 MB, pure Go — fără CGO, ușor de cross-compilat `GOOS=linux GOARCH=amd64 go build` direct de pe Windows), zero dependențe runtime (`node_modules`, Python, JVM).
   - Consum minuscul de resurse (~15–25 MB RAM la idle) → ideal pe un VPS bare-metal **fără Docker** (cu `systemd` + `PostgreSQL` + `Caddy`).
   - Cod simplu, explicit, extrem de ușor de citit și întreținut pe termen lung **fără AI** (biblioteca standard `net/http` din Go 1.22+ oferă routing modern cu metode și path params: `PUT /v1/vault/blobs/{blobId}`).
   - **PostgreSQL 16/17** pentru metadate și înregistrările criptate: tranzacții ACID robuste la concurență reală (`SELECT ... FOR UPDATE` pe vault pentru secvență `seq` strict monotonă și calcul exact de cotă), indecși compuși performanți, `pg_dump`/`pg_restore` matur și fiabil pentru backup/restore.
   - **Opțional Docker:** același binar rulează cu `docker compose up -d` (2 servicii: `bonuri-sync` + `postgres:17-alpine`) pentru utilizatorii care preferă self-hosting containerizat.
3. **Fără S3 — imagini criptate într-un folder local pe VPS:**
   - Metadatele și bonurile JSON criptate stau în **PostgreSQL** (`sync` DB).
   - Fotografiile criptate ale bonurilor stau pe **filesystem** în `BLOBS_DIR` (ex. `/var/lib/bonuri-sync/blobs` pe VPS sau `/data/blobs` în Docker), sharded pe directoare, pentru a nu umfla baza de date și dump-urile Postgres.
4. **Fără conturi de utilizator (Zero-Knowledge Vault Key):**
   - Zero emailuri, zero parole pe server, zero SMTP, zero date personale (PII).
   - Serverul vede exclusiv un `vault_id` anonim (hash) și payload-uri/blob-uri criptate AES-256-GCM pe care nici administratorul VPS-ului nu le poate decripta (esențial deoarece codurile de bare SGR au valoare financiară directă la casa de marcat).

---

## 2. Identificare unică fără cont și Criptografie E2EE (Client-Side)

### 2.1 Generarea și derivarea cheilor (în aplicația Flutter)

La activarea sincronizării („Creează seif nou”):
1. Telefonul generează 32 de bytes aleatorii criptografici (`CSPRNG`) = **`syncSecret`**.
2. Secretul este afișat utilizatorului într-un format ușor de copiat/salvat (Base32 fără caractere ambigue, ex. `SGR-XXXX-XXXX-XXXX-...`) și ca **QR Code** (care include opțional și `serverUrl` + `serverAccessKey` pentru instanțe self-hosted).
3. Din `syncSecret`, clientul derivă local prin **HKDF-SHA256** (cu etichete de domeniu distincte) două chei independente:
   - **`authToken`** = `HKDF-SHA256(ikm: syncSecret, salt: "bonuri-sgr-v1", info: "auth-token", len: 32)` → trimis în header-ul HTTP `Authorization: Bearer <base64url(authToken)>`.
   - **`encryptionKey`** = `HKDF-SHA256(ikm: syncSecret, salt: "bonuri-sgr-v1", info: "e2ee-aes256gcm", len: 32)` → **rămâne strict pe dispozitiv**, stocat local în `flutter_secure_storage` (Keystore / Keychain). Nu este trimis **niciodată** la server.

### 2.2 Autentificarea pe server (Go)

- La fiecare request protejat, serverul citește `Bearer <authToken>` și calculează:
  - `vault_id = hex(SHA256(authToken))` (64 caractere hex lowercase).
- Serverul **nu stochează `authToken`**, ci doar `vault_id` în PostgreSQL.
- Astfel, `vault_id` identifică unic și determinist utilizatorul pe toate dispozitivele pe care introduce aceeași cheie `syncSecret`.

### 2.3 Formatul datelor criptate

Atât fiecare înregistrare de bon (JSON), cât și fiecare imagine (JPEG/PNG) sunt criptate local cu **AES-256-GCM**:
- `nonce`: 12 bytes aleatorii unici per criptare;
- `ciphertext`: payload criptat;
- `tag`: 16 bytes authentication tag (integritate);
- **AAD (Additional Authenticated Data):** `vault_id + ":" + item_id` (previne mutarea unui ciphertext dintr-un record/vault în altul);
- Format binar în transport / pe disc: `version(1 byte = 0x01) || nonce(12 bytes) || ciphertext || tag(16 bytes)`.

---

## 3. Strategia de sincronizare (Delta Sync — Last-Write-Wins)

### 3.1 Date locale și ciclul de viață al ștergerilor

Pentru sincronizarea incrementală între dispozitive, migrarea SQLite `v2 → v3` a adăugat două câmpuri pe `SgrVoucher`.
- `updatedAt` (`DateTime` UTC, actualizat la orice editare, marcare folosit, mutare în coș sau restaurare);
- `imageBlobId` (`String?` — UUID v4 stabil al imaginii asociate, pentru a evita re-upload-ul pozei când doar se marchează bonul ca folosit).

**Notă — Ciclul de viață al ștergerilor (2 niveluri):**
1. **Soft-delete („Șterse recent”, 7 zile):** se propagă prin câmpul `deletedAt` (`deleted: true` pe server), astfel încât și celelalte dispozitive mută bonul în coș fără a-l re-urca.
2. **Ștergere definitivă (din *Șterse recent*, *Golește coșul* sau expirarea automată după 7 zile):**
   - Clientul șterge imediat poza criptată de pe server prin `DELETE /v1/vault/blobs/{imageBlobId}` (eliberând cota de 50 MB).
   - Clientul trimite un **tombstone golit de date sensibile** (`deleted: true`, `purged: true`, fără `barcodeValue`, fără `notes`, fără `rawOcrText` și cu `imageBlobId: null`).
   - Celelalte dispozitive, la primirea unui item cu `purged: true`, elimină definitiv bonul și imaginea locală din SQLite/disc.

### 3.2 Fluxul de sincronizare (Pull → Merge → Push)

1. **Pull metadata:** `GET /v1/vault/changes?since=<lastServerSeq>&limit=200`
   - Serverul folosește un **număr de secvență monoton (`seq` BIGINT)** per vault (NU ceasul telefonului, care poate fi dereglat!).
   - Clientul decriptează fiecare item primit și face merge local: dacă itemul nu există local sau `remote.updatedAt > local.updatedAt`, îl aplică în SQLite; dacă are `imageBlobId` lipsă local, îl descarcă prin `GET /v1/vault/blobs/{blobId}`.
2. **Push blobs noi:** pentru bonurile locale modificate care au imagini neîncărcate încă, clientul urcă imaginea criptată (`PUT /v1/vault/blobs/{blobId}`).
3. **Push metadata:** `POST /v1/vault/changes` trimite bonurile modificate local (criptate) împreună cu `updatedAtMs` (pentru conflict resolution LWW). Serverul blochează tranzacțional rândul vault-ului (`SELECT ... FOR UPDATE`), incrementează `latest_seq`, face upsert și returnează noul `latestSeq`.
4. Clientul salvează `lastServerSeq` în `SharedPreferences`.

Cu sincronizarea activată, mutarea în coș în bloc a bonurilor folosite declanșează sincronizarea în fundal. Dacă apar modificări locale în timpul unei runde pornite în fundal, clientul programează încă o rundă după finalizarea cu succes a celei curente.

---

## 4. Contractul HTTP API (`/v1`)

Toate endpoint-urile (cu excepția `/v1/health`) pot cere opțional și header-ul `X-Server-Key: <key>` dacă serverul self-hosted are configurat `SERVER_ACCESS_KEY`.

| Metodă & Rută | Auth | Scop |
| :--- | :---: | :--- |
| `GET /v1/health` | Nu | Verifică și conexiunea la Postgres (`SELECT 1`). Returnează `{ "status": "ok", "version": "1.0.0", "registrationOpen": true, "maxVaultMb": 50, "maxBlobKb": 2048 }`. |
| `POST /v1/vaults` | `Bearer` | Creează (idempotent, `ON CONFLICT DO NOTHING`) vault-ul pentru `vault_id` derivat din token. Returnează cota și spațiul folosit. |
| `GET /v1/vault/status` | `Bearer` | Returnează `usedBytes`, `maxBytes`, `voucherCount`, `blobCount`, `latestSeq` și, dacă serverul îl oferă, `deletedCount`. |
| `GET /v1/vault/changes?since=0&limit=200` | `Bearer` | Returnează lista de item-uri criptate cu `seq > since` ordonate `ASC`, plus `latestSeq` și `hasMore`. |
| `POST /v1/vault/changes` | `Bearer` | Upsert batch de bonuri criptate `{ items: [{ id, updatedAtMs, deleted, payloadB64 }] }`. Returnează `latestSeq` și eventualele conflicte respinse (când serverul are deja un `updatedAtMs` mai nou). |
| `PUT /v1/vault/blobs/{blobId}` | `Bearer` | Upload binar (`application/octet-stream`) al unei imagini criptate (max `MAX_BLOB_KB`, scriere atomică `.tmp` → rename + înregistrare în `blob_records` + actualizare `used_bytes`). |
| `GET /v1/vault/blobs/{blobId}` | `Bearer` | Download binar al imaginii criptate (streaming direct din fișier, cu verificare de apartenență în `blob_records`). |
| `DELETE /v1/vault/blobs/{blobId}` | `Bearer` | Șterge o imagine criptată (din DB și de pe disc) și scade `used_bytes`. |
| `DELETE /v1/vault` | `Bearer` | Șterge definitiv tot vault-ul (rândul din `vaults` cu `ON DELETE CASCADE` + ștergere recursivă a folderului de blobs de pe disc). Obligatoriu pentru Google Play / App Store. |

Când răspunsul conține `deletedCount`, `voucherCount` numără bonurile neșterse, iar `deletedCount` numără înregistrările marcate ca șterse, inclusiv cele șterse definitiv. Serverele vechi omit `deletedCount` și includ înregistrările șterse în `voucherCount`.

---

## 5. Baza de date PostgreSQL & Stocarea pe Filesystem (fără S3)

### 5.1 Schema PostgreSQL (`migrations/001_init.sql`)

```sql
CREATE TABLE IF NOT EXISTS vaults (
    vault_id       CHAR(64) PRIMARY KEY,                    -- SHA256(authToken) hex lowercase
    created_at     TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_seen_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),      -- Pentru TTL curățare inactivi
    latest_seq     BIGINT NOT NULL DEFAULT 0,               -- Secvență monotonă per vault
    used_bytes     BIGINT NOT NULL DEFAULT 0                -- Total payload + blobs (pentru cote)
);

CREATE TABLE IF NOT EXISTS voucher_records (
    vault_id       CHAR(64) NOT NULL REFERENCES vaults(vault_id) ON DELETE CASCADE,
    voucher_id     UUID NOT NULL,
    seq            BIGINT NOT NULL,
    updated_at_ms  BIGINT NOT NULL,                         -- Epoch ms UTC (rezolvare LWW)
    is_deleted     BOOLEAN NOT NULL DEFAULT FALSE,
    payload        BYTEA NOT NULL,                          -- JSON criptat AES-256-GCM
    payload_bytes  INTEGER NOT NULL,
    PRIMARY KEY (vault_id, voucher_id)
);

CREATE TABLE IF NOT EXISTS blob_records (
    vault_id       CHAR(64) NOT NULL REFERENCES vaults(vault_id) ON DELETE CASCADE,
    blob_id        UUID NOT NULL,
    size_bytes     BIGINT NOT NULL,
    sha256         CHAR(64) NOT NULL,                       -- Integritate verificabilă la restore
    created_at     TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (vault_id, blob_id)
);

-- Indecși esențiali
CREATE INDEX IF NOT EXISTS idx_voucher_records_vault_seq
    ON voucher_records (vault_id, seq ASC);

CREATE INDEX IF NOT EXISTS idx_vaults_last_seen
    ON vaults (last_seen_at ASC);

CREATE INDEX IF NOT EXISTS idx_blob_records_vault
    ON blob_records (vault_id);
```

**De ce tranzacții cu `SELECT ... FOR UPDATE` pe `vaults`:**
Când două telefoane ale aceluiași utilizator fac `POST /v1/vault/changes` sau `PUT /v1/vault/blobs` exact în aceeași milisecundă, PostgreSQL serializează automat operațiile pe același `vault_id` fără a bloca alți utilizatori — garantând că `latest_seq` nu are goluri/race-conditions și că `used_bytes` rămâne exact.

### 5.2 Structura directorului de blob-uri (`BLOBS_DIR`)

```text
/var/lib/bonuri-sync/blobs/
└── a3/                                 # Primele 2 caractere hex ale vault_id (max 256 subdirectoare)
    └── a3f8...64hex/
        ├── 550e8400-e29b-41d4-a716-446655440000.enc
        └── ...
```

### 5.3 Măsuri de securitate și anti-abuz

1. **Validare strictă ID-uri:** `vault_id` (`^[a-f0-9]{64}$`), `voucher_id` / `blob_id` (parsare strictă `uuid.Parse`) — elimină complet riscul de path traversal.
2. **Scriere atomică pe disc:** `io.LimitReader(r.Body, maxBlobBytes+1)` → scriere în `<blob>.enc.tmp` → calcul `sha256` în stream → `file.Sync()` → `os.Rename()` → commit în PostgreSQL (dacă tranzacția DB eșuează, se șterge fișierul nou creat).
3. **Cote & Rate Limiting (configurabile prin `.env`):**
   - Instanță publică: `MAX_BLOB_KB=2048`, `MAX_VAULT_MB=50`, `MAX_VOUCHERS_PER_VAULT=1000`, rate limit per IP & per `vault_id`, `INACTIVE_TTL_DAYS=540` (18 luni inactivitate → curățare automată prin goroutine zilnică).
   - Instanță self-hosted privată: `MAX_VAULT_MB=0` (nelimitat), `INACTIVE_TTL_DAYS=0` (fără expirare), `SERVER_ACCESS_KEY=<secret>` (doar proprietarul/familia se pot conecta).

### 5.4 Backup & Restore operațional pe VPS

- **`deploy/backup.sh`** (rulabil din `cron` / `systemd timer`, ex. zilnic la 03:00):
  1. Creează dump consistent comprimat al bazei Postgres: `pg_dump --format=custom --no-owner --file="$OUT/db.dump" "$DATABASE_URL"`.
  2. Arhivează / sincronizează incrementat folderul `blobs/` (`tar -cf "$OUT/blobs.tar" -C "$BLOBS_DIR" .` sau `rsync -a --delete`).
  3. Generează `SHA256SUMS` și aplică retenție automată (ex. păstrează ultimele 14 zile local + opțional `rclone` / `rsync` offsite).
- **`deploy/restore.sh`**:
  1. Oprește serviciul `bonuri-sync` (`systemctl stop bonuri-sync`).
  2. Verifică `SHA256SUMS`.
  3. Restaurează baza de date într-o bază curată (`pg_restore --clean --if-exists --no-owner --dbname="$DATABASE_URL" "$IN/db.dump"`).
  4. Restaurează folderul `blobs/` (`tar -xf "$IN/blobs.tar" -C "$BLOBS_DIR"`), setează permisiunile corecte (`chown -R bonuri:bonuri`).
  5. *(Opțional)* Rulează o comandă de audit `bonuri-sync --verify-blobs` care verifică că fiecare `blob_id` din `blob_records` există pe disc și are `sha256` valid.
  6. Repornește serviciul (`systemctl start bonuri-sync`).

---

## 6. Structura propusă pentru repo-ul separat (`bonuri-sgr-sync`)

```text
bonuri-sgr-sync/
├── cmd/server/main.go                  # Entrypoint, flags (--migrate, --verify-blobs), graceful shutdown, TTL cleanup
├── migrations/
│   └── 001_init.sql                    # Schema PostgreSQL + indecși (încorporată în binar cu //go:embed)
├── internal/
│   ├── config/config.go                # Config din variabile de mediu (.env)
│   ├── store/
│   │   ├── postgres.go                 # Pool pgx/v5, rulare migrări, tranzacții vaults/records/blobs
│   │   └── blobfs.go                   # Stocare atomică pe filesystem + verificare SHA-256 + ștergere vault
│   └── api/
│       ├── router.go                   # net/http ServeMux (Go 1.22+), middleware logging/CORS/rate-limit
│       ├── auth.go                     # Verificare X-Server-Key + derivare vault_id din Bearer token
│       ├── handlers_vault.go           # /v1/health, /v1/vaults, /v1/vault/status, /v1/vault/changes, DELETE
│       └── handlers_blobs.go           # PUT / GET / DELETE /v1/vault/blobs/{blobId}
├── deploy/
│   ├── bonuri-sync.service             # Unit file systemd (After=postgresql.service) pentru VPS fără Docker
│   ├── Caddyfile.example               # Reverse proxy HTTPS automat în 5 linii
│   ├── backup.sh                       # Script backup consistent (pg_dump custom + blobs + retenție)
│   └── restore.sh                      # Script restore complet (pg_restore + blobs + verificare integritate)
├── Dockerfile                          # Multi-stage build minimal (~20 MB) pentru self-hosteri Docker
├── docker-compose.yml                  # 2 servicii: bonuri-sync + postgres:17-alpine (volume ./pgdata & ./blobs)
├── .env.example                        # DATABASE_URL, BLOBS_DIR, MAX_VAULT_MB, INACTIVE_TTL_DAYS, SERVER_ACCESS_KEY
├── go.mod
└── README.md                           # Ghid instalare bare-metal (VPS + Postgres) + Docker + Backup/Restore
```

---

## 7. Integrarea în aplicația Flutter

1. Manifestul Android declară permisiunea `android.permission.INTERNET`.
2. Clientul folosește `flutter_secure_storage` pentru secretul de sincronizare, `cryptography` pentru derivarea cheilor și criptare și `http` pentru cererile către server.
3. Migrarea SQLite `v2 → v3` adaugă `updatedAt` și `imageBlobId` pe `SgrVoucher`.
4. Secțiunea de sincronizare din Setări deschide `SyncSettingsScreen`, unde utilizatorul poate alege serverul, configura cheia, porni sincronizarea manual și șterge datele de pe server.
5. Politica de confidențialitate descrie sincronizarea opțională și ștergerea datelor de pe server. Declarațiile Data Safety (Google Play) și App Privacy (App Store) se verifică la publicare.
