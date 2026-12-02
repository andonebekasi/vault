# HashiCorp Vault — Command-Line Cheatsheet & Troubleshooting Guide

🌐 **Bahasa / Language:** **🇮🇩 Bahasa Indonesia (Default)** | [🇬🇧 English](./TROUBLESHOOTING-CHEATSHEET.en.md)  
📖 **Dokumentasi Utama:** [README.md](./README.md) | [README.en.md](./README.en.md)  
📚 **Referensi Resmi:** [Vault CLI Docs](https://developer.hashicorp.com/vault/docs/commands) | [Vault HTTP API](https://developer.hashicorp.com/vault/api-docs)

Dokumen ini berisi **cheatsheet perintah command-line (Vault CLI, REST API, Docker Compose)** dan **panduan troubleshooting** untuk operasional **HashiCorp Vault** (Single Node maupun Multi Node 3-Node Raft HA + HAProxy).

---

## Daftar Isi

### Bagian 1 — Vault Command-Line Cheatsheet
1. [Environment Variables & Cara Menjalankan CLI](#1-environment-variables--cara-menjalankan-cli)
2. [Status, Health Check & Exit Code](#2-status-health-check--exit-code)
3. [Inisialisasi, Seal/Unseal, Rekey & Root Token](#3-inisialisasi-sealunseal-rekey--root-token)
4. [Raft Integrated Storage, HA Cluster & Snapshot Backup/Restore](#4-raft-integrated-storage-ha-cluster--snapshot-backuprestore)
5. [Auth Methods & Token Management](#5-auth-methods--token-management)
6. [ACL Policies (Hak Akses)](#6-acl-policies-hak-akses)
7. [Secrets Engines & KV v2](#7-secrets-engines--kv-v2)
8. [Dynamic Secrets, Leases, Database, Transit & PKI](#8-dynamic-secrets-leases-database-transit--pki)
9. [Audit Logging, Monitoring & Diagnostics](#9-audit-logging-monitoring--diagnostics)
10. [HTTP REST API (`curl`) Quick Reference](#10-http-rest-api-curl-quick-reference)
11. [Perintah Operasional Docker Compose & Script Repo](#11-perintah-operasional-docker-compose--script-repo)

### Bagian 2 — Vault Troubleshooting Guide
12. [Checklist Triage Cepat (5 Menit Pertama)](#12-checklist-triage-cepat-5-menit-pertama)
13. [Error Koneksi, HTTP/HTTPS, Firewall & Port](#13-error-koneksi-httphttps-firewall--port)
14. [Masalah Seal, Unseal & Inisialisasi](#14-masalah-seal-unseal--inisialisasi)
15. [Masalah Multi Node HA, Raft Cluster & Lost Quorum](#15-masalah-multi-node-ha-raft-cluster--lost-quorum)
16. [Masalah HAProxy Load Balancer](#16-masalah-haproxy-load-balancer)
17. [Error `403 permission denied`, Token & Policy](#17-error-403-permission-denied-token--policy)
18. [Masalah Storage, Volume Permission, `mlock` & Disk Penuh](#18-masalah-storage-volume-permission-mlock--disk-penuh)
19. [Masalah Dynamic Secrets & Lease Explosion](#19-masalah-dynamic-secrets--lease-explosion)
20. [Masalah Audit Device (Vault Memblokir Semua Request)](#20-masalah-audit-device-vault-memblokir-semua-request)
21. [Tabel Referensi Cepat HTTP Status Code Vault](#21-tabel-referensi-cepat-http-status-code-vault)

---

# Bagian 1 — Vault Command-Line Cheatsheet

## 1. Environment Variables & Cara Menjalankan CLI

### Environment Variables Penting

| Variable | Contoh Nilai | Fungsi |
| :--- | :--- | :--- |
| `VAULT_ADDR` | `http://127.0.0.1:8200` | Alamat server Vault (default CLI adalah `https://127.0.0.1:8200`). |
| `VAULT_TOKEN` | `hvs.xxxxxxxxxxxx` | Token autentikasi (menggantikan file `~/.vault-token`). |
| `VAULT_FORMAT` | `json` / `yaml` / `table` | Format output CLI (sangat berguna saat dipipe ke `jq`). |
| `VAULT_CACERT` | `/path/to/ca.crt` | Path CA certificate untuk verifikasi TLS (produksi). |
| `VAULT_SKIP_VERIFY` | `true` | Lewati verifikasi TLS (hanya untuk dev/lab, **jangan di produksi**). |
| `VAULT_NAMESPACE` | `admin/team-a` | Target namespace (khusus Vault Enterprise). |
| `VAULT_CLIENT_TIMEOUT` | `60s` | Timeout request CLI ke server Vault. |

```bash
# Setup sesi terminal (sesuaikan IP server Vault)
export VAULT_ADDR='http://127.0.0.1:8200'
export VAULT_TOKEN='<ROOT_ATAU_USER_TOKEN>'

# Contoh output JSON untuk scripting
vault status -format=json | jq .
```

### Menjalankan CLI dari Dalam Container Docker (Tanpa Install Vault CLI di Host)

```bash
# Single Node
docker exec -it vault-single vault status
docker exec -it -e VAULT_TOKEN=<TOKEN> vault-single vault secrets list

# Multi Node (masuk ke salah satu node: vault-1, vault-2, atau vault-3)
docker exec -it vault-1 vault status
docker exec -it -e VAULT_TOKEN=<TOKEN> vault-1 vault operator raft list-peers

# Tips: buat alias sementara di shell host agar mengetik lebih singkat
alias dvault='docker exec -it -e VAULT_TOKEN="$VAULT_TOKEN" vault-1 vault'
```

---

## 2. Status, Health Check & Exit Code

```bash
# Cek status server (Initialized, Sealed, HA Mode, Active Node, Cluster ID)
vault status

# Cek versi CLI & Server
vault version

# Cek info host & resource (butuh autentikasi)
vault read sys/host-info

# Health check via HTTP API (tidak butuh token)
curl -i -s http://127.0.0.1:8200/v1/sys/health
```

### Exit Code `vault status`
| Exit Code | Arti |
| :---: | :--- |
| **`0`** | Vault **Unsealed** dan siap digunakan. |
| **`1`** | Terjadi **Error** (gagal koneksi, timeout, TLS error, dsb.). |
| **`2`** | Vault dalam kondisi **Sealed** (atau belum di-init). |

---

## 3. Inisialisasi, Seal/Unseal, Rekey & Root Token

### Inisialisasi & Seal / Unseal
```bash
# Init default (5 key shares, threshold 3)
vault operator init

# Init custom (misal 3 key shares, threshold 2) & simpan output JSON
vault operator init -key-shares=3 -key-threshold=2 -format=json > init-keys.json

# Unseal (ulangi sesuai jumlah threshold dengan key yang berbeda)
vault operator unseal <UNSEAL_KEY_1>
vault operator unseal <UNSEAL_KEY_2>
vault operator unseal <UNSEAL_KEY_3>

# Reset progress unseal jika salah memasukkan key
vault operator unseal -reset

# Seal Vault secara manual (darurat keamanan — semua secret langsung terkunci)
vault operator seal

# Paksa Active Leader turun jabatan agar standby mengambil alih (HA)
vault operator step-down
```

### Rekey (Mengganti Unseal Keys Tanpa Downtime)
```bash
# 1. Mulai proses rekey (misal ganti ke 5 shares, threshold 3)
vault operator rekey -init -key-shares=5 -key-threshold=3

# 2. Cek status & nonce rekey
vault operator rekey -status

# 3. Masukkan unseal keys LAMA hingga mencapai threshold
vault operator rekey -nonce=<NONCE> <OLD_UNSEAL_KEY_1>
vault operator rekey -nonce=<NONCE> <OLD_UNSEAL_KEY_2>
vault operator rekey -nonce=<NONCE> <OLD_UNSEAL_KEY_3>

# Batalkan proses rekey jika salah
vault operator rekey -cancel
```

### Generate Root Token Baru (Jika Root Token Hilang/Direvoke)
```bash
# 1. Inisiasi generate-root (catat OTP dan Nonce yang muncul!)
vault operator generate-root -init

# 2. Masukkan unseal keys hingga threshold tercapai (output akhir berupa Encoded Token)
vault operator generate-root -nonce=<NONCE> <UNSEAL_KEY_1>
vault operator generate-root -nonce=<NONCE> <UNSEAL_KEY_2>
vault operator generate-root -nonce=<NONCE> <UNSEAL_KEY_3>

# 3. Decode menjadi Root Token asli menggunakan OTP dari langkah 1
vault operator generate-root -decode=<ENCODED_TOKEN> -otp=<OTP>

# Batalkan jika perlu
vault operator generate-root -cancel
```

---

## 4. Raft Integrated Storage, HA Cluster & Snapshot Backup/Restore

### Manajemen Raft Peers & Autopilot
```bash
# Melihat daftar node Raft, status leader/follower, dan voter
vault operator raft list-peers

# Join node baru/standby ke leader yang sudah aktif
vault operator raft join http://vault-1:8200

# Menghapus node mati/permanen dari daftar Raft cluster
vault operator raft remove-peer <NODE_ID>
# Contoh:
vault operator raft remove-peer vault-3

# Cek kesehatan Raft Autopilot (dead server cleanup, min quorum, server health)
vault operator raft autopilot state
vault operator raft autopilot get-config
```

### Backup & Restore Raft Snapshot (Wajib untuk Produksi)
```bash
# === BACKUP ===
# Simpan snapshot Raft dari Active Leader
vault operator raft snapshot save backup-$(date +%F-%H%M).snap

# Jika menjalankan via Docker (simpan ke host):
docker exec -e VAULT_TOKEN=<TOKEN> vault-1 \
  vault operator raft snapshot save /tmp/vault.snap
docker cp vault-1:/tmp/vault.snap ./vault-backup-$(date +%F).snap

# === RESTORE ===
# Restore snapshot ke cluster (mengembalikan seluruh secret, policy, auth, token)
vault operator raft snapshot restore ./vault-backup.snap

# Restore paksa (gunakan jika mengembalikan ke cluster baru / unseal key berbeda)
vault operator raft snapshot restore -force ./vault-backup.snap

# Jika via Docker:
docker cp ./vault-backup.snap vault-1:/tmp/vault-restore.snap
docker exec -e VAULT_TOKEN=<TOKEN> vault-1 \
  vault operator raft snapshot restore -force /tmp/vault-restore.snap
```

> **Penting:** Setelah `snapshot restore -force` dengan unseal key berbeda, seluruh node akan menggunakan unseal key dari snapshot sumber tersebut.

---

## 5. Auth Methods & Token Management

### Manajemen Auth Methods
```bash
# Lihat semua auth method yang aktif
vault auth list

# Aktifkan auth method
vault auth enable userpass
vault auth enable approle
vault auth enable kubernetes
vault auth enable oidc

# Nonaktifkan auth method (otomatis mencabut semua token dari method tersebut!)
vault auth disable userpass
```

### Login dengan Berbagai Method
```bash
# Login menggunakan Token
vault login <TOKEN>

# Login menggunakan Userpass
vault login -method=userpass username=admin

# Contoh setup & login AppRole (untuk aplikasi / CI-CD)
vault write auth/approle/role/my-app \
  token_policies="app-read" \
  token_ttl="1h" \
  token_max_ttl="4h"

vault read auth/approle/role/my-app/role-id
vault write -f auth/approle/role/my-app/secret-id

vault write auth/approle/login \
  role_id="<ROLE_ID>" \
  secret_id="<SECRET_ID>"
```

### Manajemen Token
```bash
# Cek detail token saat ini (policies, TTL, renewable, entity_id)
vault token lookup

# Cek detail token lain
vault token lookup <TARGET_TOKEN>

# Cek hak akses (capabilities) token saat ini terhadap suatu path
vault token capabilities secret/data/aplikasi/prod

# Cek hak akses token lain terhadap suatu path
vault token capabilities <TARGET_TOKEN> secret/data/aplikasi/prod

# Buat token baru dengan policy & TTL terbatas
vault token create -policy=app-read -ttl=2h -display-name="ci-deploy"

# Buat orphan token (tidak ikut ter-revoke saat parent token expired)
vault token create -orphan -policy=app-read -ttl=24h

# Perpanjang TTL token
vault token renew
vault token renew -increment=1h <TARGET_TOKEN>

# Cabut token (beserta child token-nya)
vault token revoke <TARGET_TOKEN>
vault token revoke -self
```

---

## 6. ACL Policies (Hak Akses)

```bash
# Lihat semua policy
vault policy list

# Baca isi policy
vault policy read app-read

# Buat atau update policy dari file HCL
vault policy write app-read ./app-read.hcl

# Buat policy langsung via stdin (heredoc)
vault policy write app-read - <<EOF
# Baca secret di KV v2 (WAJIB pakai prefix /data/)
path "secret/data/aplikasi/*" {
  capabilities = ["read"]
}

# List daftar secret di UI/CLI (WAJIB pakai prefix /metadata/)
path "secret/metadata/aplikasi/*" {
  capabilities = ["list", "read"]
}
EOF

# Format file HCL policy agar rapi
vault policy fmt ./app-read.hcl

# Hapus policy
vault policy delete app-read
```

### Ringkasan Capabilities Policy
| Capability | Arti |
| :--- | :--- |
| `create` | Membuat data baru pada path (`POST`/`PUT`). |
| `read` | Membaca data pada path (`GET`). |
| `update` | Mengubah data yang sudah ada (`POST`/`PUT`). |
| `patch` | Update parsial (misal `vault kv patch`). |
| `delete` | Menghapus data (`DELETE`). |
| `list` | Melihat daftar key/folder (`LIST`). |
| `sudo` | Akses ke path sensitif `sys/*` (root-protected endpoints). |
| `deny` | Menolak akses secara eksplisit (selalu menang atas rule lain). |

---

## 7. Secrets Engines & KV v2

### Manajemen Secrets Engines
```bash
# Lihat semua secrets engine yang aktif beserta path & versinya
vault secrets list -detailed

# Aktifkan secrets engine
vault secrets enable -path=secret kv-v2
vault secrets enable database
vault secrets enable transit
vault secrets enable pki

# Ubah konfigurasi TTL default/max pada suatu engine
vault secrets tune -default-lease-ttl=1h -max-lease-ttl=24h database/

# Nonaktifkan engine (MENGHAPUS semua data & lease di mount tersebut!)
vault secrets disable secret/
```

### Operasi KV Secrets Engine v2
```bash
# Tulis / timpa seluruh key-value pada secret (membuat versi baru)
vault kv put secret/aplikasi/prod db_user="app" db_pass="s3cr3t" port="5432"

# Tulis dari file JSON
vault kv put secret/aplikasi/prod @secrets.json

# Update sebagian field saja tanpa menimpa field lain (KV v2)
vault kv patch secret/aplikasi/prod db_pass="new-s3cr3t"

# Baca secret (versi terbaru)
vault kv get secret/aplikasi/prod

# Ambil 1 field saja (cocok untuk variable bash/CI-CD)
vault kv get -field=db_pass secret/aplikasi/prod

# Baca versi tertentu
vault kv get -version=1 secret/aplikasi/prod

# List semua secret dalam folder
vault kv list secret/aplikasi/

# Cek metadata & riwayat seluruh versi
vault kv metadata get secret/aplikasi/prod

# Soft-delete versi terbaru (bisa dikembalikan)
vault kv delete secret/aplikasi/prod

# Soft-delete versi spesifik
vault kv delete -versions=2 secret/aplikasi/prod

# Kembalikan versi yang di-soft-delete
vault kv undelete -versions=2 secret/aplikasi/prod

# Rollback ke versi sebelumnya (membuat versi baru dengan isi versi lama)
vault kv rollback -version=1 secret/aplikasi/prod

# Hapus PERMANEN versi spesifik (tidak bisa dikembalikan!)
vault kv destroy -versions=1,2 secret/aplikasi/prod

# Hapus PERMANEN seluruh versi dan metadata secret
vault kv metadata delete secret/aplikasi/prod
```

> **Perbedaan Path KV v1 vs KV v2:**
> - **KV v1:** `vault read secret/app` -> API `/v1/secret/app`
> - **KV v2:** `vault kv get secret/app` -> API `/v1/secret/data/app` (metadata di `/v1/secret/metadata/app`)

---

## 8. Dynamic Secrets, Leases, Database, Transit & PKI

### Manajemen Lease
```bash
# Lihat daftar prefix lease aktif
vault list sys/leases/lookup/database/creds/app-readonly

# Cek detail 1 lease
vault lease lookup <LEASE_ID>

# Perpanjang masa berlaku lease
vault lease renew -increment=1h <LEASE_ID>

# Cabut 1 lease spesifik (kredensial langsung dihapus di target, misal DB user)
vault lease revoke <LEASE_ID>

# Cabut SEMUA lease di bawah suatu prefix (darurat kebocoran!)
vault lease revoke -prefix database/creds/app-readonly

# Paksa cabut lease dari Vault meskipun target DB sedang tidak bisa dijangkau
vault lease revoke -prefix -force database/creds/app-readonly
```

### Database Secrets Engine (Ringkas)
```bash
# Minta kredensial dinamis baru
vault read database/creds/app-readonly

# Rotasi password root/admin database yang dipakai Vault
vault write -f database/rotate-root/my-postgres

# Reset koneksi plugin database jika sempat putus
vault write -f database/reset/my-postgres
```

### Transit Secrets Engine (Encryption as a Service)
```bash
vault secrets enable transit
# Buat kunci enkripsi
vault write -f transit/keys/app-key

# Enkripsi data (plaintext harus base64)
vault write transit/encrypt/app-key plaintext=$(echo -n "rahasia-nik-123" | base64)

# Dekripsi data
vault write transit/decrypt/app-key ciphertext="vault:v1:..."

# Rotasi kunci enkripsi ke versi baru
vault write -f transit/keys/app-key/rotate
```

### PKI Secrets Engine (Internal CA)
```bash
# Terbitkan sertifikat TLS dari role PKI
vault write pki_int/issue/internal-dot-local \
  common_name="api.internal.local" \
  ttl="72h"
```

---

## 9. Audit Logging, Monitoring & Diagnostics

```bash
# Cek daftar audit device yang aktif
vault audit list

# Aktifkan file audit log (pastikan path writable oleh user vault UID 100)
vault audit enable file file_path=/vault/logs/audit.log

# Aktifkan audit ke stdout (bagus untuk Docker logging driver)
vault audit enable file file_path=stdout

# Nonaktifkan audit device
vault audit disable file/

# Live streaming log server langsung dari Vault CLI (sangat berguna untuk debug!)
vault monitor -log-level=debug

# Ambil paket diagnostik lengkap (metrics, pprof, host-info, server-status, logs)
vault debug -duration=30s -interval=10s -output=./vault-debug.tar.gz

# Baca metrics Prometheus / JSON
vault read sys/metrics?format=prometheus
```

---

## 10. HTTP REST API (`curl`) Quick Reference

Semua perintah CLI dapat dijalankan melalui HTTP REST API menggunakan `curl`:

```bash
export VAULT_ADDR="http://127.0.0.1:8200"

# 1. Cek Health (tanpa token)
curl -s "$VAULT_ADDR/v1/sys/health" | jq .

# 2. Unseal via API
curl -s --request PUT \
  --data '{"key": "<UNSEAL_KEY>"}' \
  "$VAULT_ADDR/v1/sys/unseal" | jq .

# 3. Tulis Secret KV v2 (perhatikan wrapper {"data": {...}} dan path /data/)
curl -s \
  --header "X-Vault-Token: $VAULT_TOKEN" \
  --request POST \
  --data '{"data": {"username": "admin", "password": "secret"}}' \
  "$VAULT_ADDR/v1/secret/data/aplikasi/prod" | jq .

# 4. Baca Secret KV v2
curl -s \
  --header "X-Vault-Token: $VAULT_TOKEN" \
  "$VAULT_ADDR/v1/secret/data/aplikasi/prod" | jq '.data.data'

# 5. Login via AppRole
curl -s --request POST \
  --data '{"role_id":"<ROLE_ID>","secret_id":"<SECRET_ID>"}' \
  "$VAULT_ADDR/v1/auth/approle/login" | jq -r '.auth.client_token'

# 6. List Raft Peers via API
curl -s \
  --header "X-Vault-Token: $VAULT_TOKEN" \
  "$VAULT_ADDR/v1/sys/storage/raft/configuration" | jq .
```

---

## 11. Perintah Operasional Docker Compose & Script Repo

Khusus untuk environment simulasi pada repository ini:

```bash
# Jalankan Single Node / Multi Node (dengan auto-init & auto-unseal)
./start.sh single --auto-init
./start.sh multi --auto-init
./start.sh multi --host-ip 192.168.1.50 --auto-init

# Hentikan tanpa menghapus data volume
./stop.sh single
./stop.sh multi

# Reset TOTAL (hapus container, volume Raft, dan file keys/)
./stop.sh all --clean

# Cek status semua container Vault & HAProxy
docker ps -a --filter "name=vault"

# Lihat log real-time
docker logs -f vault-single
docker logs -f --tail=100 vault-1
docker logs -f --tail=100 vault-haproxy

# Cek file unseal keys & root token hasil --auto-init (simulasi lokal)
cat keys/vault-single-keys.txt
cat keys/vault-multi-keys.txt
```

---

# Bagian 2 — Vault Troubleshooting Guide

## 12. Checklist Triage Cepat (5 Menit Pertama)

Saat Vault bermasalah, jalankan rangkaian pengecekan ini terlebih dahulu untuk langsung mengisolasi sumber masalah (Container vs Network vs Seal vs Quorum vs HAProxy vs Policy):

```bash
# 1. Pastikan container hidup dan tidak restart-loop
docker ps -a --filter "name=vault"

# 2. Cek health setiap endpoint (Single: 8200 | Multi: 8200 HAProxy, 8201-8203 node langsung)
for port in 8200 8201 8202 8203; do
  echo "=== Port $port ==="
  curl -s -w "\nHTTP_CODE: %{http_code}\n" "http://127.0.0.1:${port}/v1/sys/health"
done

# 3. Cek status Vault langsung dari dalam container
docker exec vault-1 vault status 2>&1 || true
docker exec vault-2 vault status 2>&1 || true
docker exec vault-3 vault status 2>&1 || true

# 4. Cek log error terbaru pada Vault & HAProxy
docker logs --tail=50 vault-1 2>&1 | grep -iE "error|warn|seal|raft|quorum|leader"
docker logs --tail=30 vault-haproxy

# 5. Cek anggota Raft cluster (ganti dengan token valid)
docker exec -e VAULT_TOKEN=<TOKEN> vault-1 vault operator raft list-peers
```

---

## 13. Error Koneksi, HTTP/HTTPS, Firewall & Port

### A. `http: server gave HTTP response to HTTPS client`
- **Gejala:**
  ```text
  Error checking seal status: Get "https://127.0.0.1:8200/v1/sys/seal-status": http: server gave HTTP response to HTTPS client
  ```
- **Penyebab:** Secara default, Vault CLI selalu menggunakan protokol **HTTPS**, sedangkan server Vault ini dikonfigurasi dengan `tls_disable = true` (HTTP).
- **Solusi:**
  ```bash
  export VAULT_ADDR='http://127.0.0.1:8200'
  vault status
  ```

### B. `x509: certificate signed by unknown authority` (Lingkungan TLS/Produksi)
- **Penyebab:** Client tidak mempercayai CA sertifikat Vault (self-signed atau Internal CA).
- **Solusi:**
  ```bash
  # Cara yang benar (produksi): arahkan ke file CA certificate
  export VAULT_CACERT=/etc/ssl/certs/vault-ca.crt

  # Hanya untuk debug/lab sementara:
  export VAULT_SKIP_VERIFY=true
  ```

### C. `connection refused` atau Timeout dari Host Lain
- **Penyebab:**
  1. Container belum running atau crash.
  2. Firewall host memblokir port `8200` (atau `8201-8203`, `8404`).
  3. Listener di `vault.hcl` masih `127.0.0.1:8200` alih-alih `0.0.0.0:8200`.
  4. `VAULT_API_ADDR` masih mengarah ke `127.0.0.1` sehingga redirect dari Standby Node gagal diakses oleh klien remote.
- **Solusi:**
  ```bash
  # Cek port listening di host
  ss -tlnp | grep -E '8200|8201|8202|8203|8404'

  # Buka firewall (Ubuntu/Debian UFW)
  sudo ufw allow 8200/tcp
  sudo ufw allow 8201:8203/tcp
  sudo ufw allow 8404/tcp

  # Jalankan ulang dengan IP host LAN/Public yang benar
  ./start.sh multi --host-ip <IP_SERVER_ANDA> --auto-init
  ```

### D. `Bind for 0.0.0.0:8200 failed: port is already allocated`
- **Penyebab:** Mode Single Node dan Multi Node dijalankan bersamaan, atau ada proses lain memakai port `8200`.
- **Solusi:**
  ```bash
  # Cek siapa yang memakai port 8200
  sudo ss -tlnp | grep :8200
  docker ps --filter "publish=8200"

  # Hentikan mode yang konflik terlebih dahulu
  ./stop.sh all
  ```

---

## 14. Masalah Seal, Unseal & Inisialisasi

### A. `Vault is sealed` (HTTP `503`) Setelah Restart Container / Reboot Server
- **Penyebab:** Ini adalah **perilaku keamanan normal** Vault. Setiap kali proses Vault berhenti/restart, Master Key di memori hilang sehingga Vault otomatis kembali dalam status **Sealed** (kecuali dikonfigurasi Auto-Unseal dengan AWS KMS/GCP KMS/Azure Key Vault/Transit).
- **Solusi:**
  - **Cara cepat di repo ini:**
    ```bash
    ./start.sh single --auto-init   # atau multi
    ```
  - **Cara manual (3 unseal key berbeda):**
    ```bash
    vault operator unseal <KEY_1>
    vault operator unseal <KEY_2>
    vault operator unseal <KEY_3>
    ```
  - Pada Multi Node, **setiap node** (`vault-1`, `vault-2`, `vault-3`) yang restart harus di-unseal masing-masing.

### B. `Vault is not initialized` (HTTP `501`)
- **Penyebab:** Storage Raft masih kosong (baru pertama kali start, atau habis `./stop.sh --clean`).
- **Solusi:**
  - Jalankan `vault operator init` (pada Multi Node, **hanya init di 1 node saja**, misal `vault-1`, lalu node lain di-`raft join` dan unseal!).
  - **Jangan** menjalankan `vault operator init` di `vault-2` atau `vault-3` jika `vault-1` sudah di-init, karena akan membuat cluster terpisah (split-brain).

### C. Salah Memasukkan Unseal Key (`failed to unseal`)
- **Gejala:** Progress unseal tidak maju atau muncul error `invalid key`.
- **Solusi:**
  ```bash
  # Reset progress unseal, lalu mulai lagi dari key ke-1
  vault operator unseal -reset
  ```

### D. Kehilangan Root Token vs Kehilangan Unseal Keys
| Skenario | Apakah Bisa Dipulihkan? | Solusi |
| :--- | :---: | :--- |
| **Root Token hilang**, Unseal Keys ada | **Bisa** | Gunakan prosedur [`vault operator generate-root`](#generate-root-token-baru-jika-root-token-hilangdirevoke). |
| **Unseal Keys hilang** (< threshold) dan Vault sudah **Sealed** | **Tidak Bisa** | Data terenkripsi secara matematis tidak dapat dibuka. Harus restore dari backup/re-init (di lab: `./stop.sh all --clean`). |
| **Unseal Keys hilang**, tapi Vault masih **Unsealed** | **Bisa (Segera!)** | Backup data/secret terlebih dahulu sebelum restart; jika masih punya cukup key sesuai threshold, lakukan `vault operator rekey`. |

---

## 15. Masalah Multi Node HA, Raft Cluster & Lost Quorum

### A. Node Standby Gagal Join ke Leader (`failed to join raft cluster`)
- **Penyebab umum:**
  1. Leader (`vault-1`) belum selesai di-init atau masih dalam kondisi **Sealed**.
  2. Node standby (`vault-2`/`vault-3`) sudah terlanjur di-`init` secara terpisah sehingga punya Cluster ID berbeda.
  3. DNS/network antar container bermasalah atau port cluster `8201` terblokir.
- **Diagnosa & Solusi:**
  ```bash
  # 1. Pastikan vault-1 sudah Initialized=true dan Sealed=false
  docker exec vault-1 vault status

  # 2. Tes konektivitas dari vault-2 ke vault-1
  docker exec vault-2 wget -qO- http://vault-1:8200/v1/sys/health

  # 3. Join manual lalu unseal
  docker exec vault-2 vault operator raft join http://vault-1:8200
  docker exec vault-2 vault operator unseal <KEY_1>
  docker exec vault-2 vault operator unseal <KEY_2>
  docker exec vault-2 vault operator unseal <KEY_3>

  # 4. Jika vault-2 terlanjur punya data/cluster ID sendiri (salah init):
  # Hentikan vault-2, hapus volume data node2 saja, lalu nyalakan ulang & join
  docker stop vault-2 && docker rm vault-2
  docker volume rm vault_node2_data
  docker compose -f docker-compose.multi.yml up -d vault-2
  ```

### B. Lost Quorum (2 dari 3 Node Mati — Cluster Tidak Punya Leader)
- **Gejala:**
  - Log berisi: `failed to contact quorum of nodes`, `no cluster leader`, `election timeout`.
  - Cluster 3-node membutuhkan minimal **2 node hidup** (quorum = `(N / 2) + 1`, dibulatkan ke bawah). Jika 2 node mati permanen dan hanya tersisa 1 node (misal `vault-1`), cluster **tidak akan bisa memilih leader** dan menolak semua operasi write/login.
- **Solusi 1 (Jika node lain hanya mati sementara):**
  Nyalakan minimal 1 node lagi lalu unseal:
  ```bash
  docker start vault-2
  # Unseal vault-2 hingga quorum 2/3 tercapai
  ```
- **Solusi 2 (Pemulihan Darurat `peers.json` — Jika 2 node mati PERMANEN & data hilang):**
  > **Hati-hati:** Hanya lakukan jika 2 node lain benar-benar tidak dapat dipulihkan!
  1. Hentikan node yang tersisa (`vault-1`):
     ```bash
     docker stop vault-1
     ```
  2. Buat file `/vault/file/raft/peers.json` di volume `vault_node1_data` yang hanya berisi 1 node hidup tersebut (alamat harus memakai `cluster_address` port `8201`):
     ```bash
     docker run --rm -v vault_node1_data:/vault/file alpine sh -c '
       cat <<EOF > /vault/file/raft/peers.json
     [
       {
         "id": "vault-1",
         "address": "vault-1:8201",
         "non_voter": false
       }
     ]
     EOF
       chown 100:1000 /vault/file/raft/peers.json
     '
     ```
  3. Nyalakan kembali `vault-1` dan unseal. Vault otomatis membaca `peers.json`, memulihkan quorum menjadi 1 node, lalu menghapus `peers.json`.
  4. Setelah `vault-1` kembali menjadi Active Leader, jalankan ulang `vault-2` & `vault-3` dengan volume bersih agar join kembali ke cluster.

### C. Node Lama/Mati Masih Terdaftar di `raft list-peers`
- **Gejala:** `vault operator raft list-peers` masih menampilkan node lama yang sudah dihapus, sehingga perhitungan quorum terganggu.
- **Solusi:**
  ```bash
  vault operator raft remove-peer <NODE_ID_MATI>
  ```

### D. Active Leader Stuck / Perlu Maintenance Node Leader
- **Solusi:** Turunkan jabatan leader secara graceful sebelum melakukan maintenance:
  ```bash
  vault operator step-down
  # Verifikasi leader berpindah ke node lain
  vault operator raft list-peers
  ```

---

## 16. Masalah HAProxy Load Balancer

### A. `503 Service Unavailable` pada `http://<HOST_IP>:8200`
- **Gejala:** Akses ke port `8200` mengembalikan `503 Service Unavailable - No server is available to handle this request`.
- **Penyebab:** Sesuai konfigurasi [`config/multi/haproxy.cfg`](./config/multi/haproxy.cfg), HAProxy **hanya** menganggap backend `UP` jika `/v1/sys/health` merespons HTTP **`200`** (Active & Unsealed). Jika semua node sedang Sealed (`503`), Uninitialized (`501`), atau tidak ada Leader (`429`), maka semua backend di HAProxy berstatus `DOWN`.
- **Diagnosa & Solusi:**
  ```bash
  # 1. Buka dashboard HAProxy Stats di browser:
  #    http://<HOST_IP>:8404/stats

  # 2. Cek status health masing-masing node langsung lewat port 8201, 8202, 8203
  for p in 8201 8202 8203; do
    echo -n "Node port $p -> HTTP "
    curl -s -o /dev/null -w "%{http_code}\n" "http://127.0.0.1:$p/v1/sys/health"
  done

  # 3. Cek log HAProxy
  docker logs --tail=50 vault-haproxy

  # 4. Unseal node yang masih sealed (atau jalankan ./start.sh multi --auto-init)
  ```

### B. HAProxy Gagal Start / Crash Loop
- **Solusi:** Validasi sintaks konfigurasi `haproxy.cfg` langsung menggunakan image HAProxy:
  ```bash
  docker run --rm -v "$(pwd)/config/multi/haproxy.cfg:/usr/local/etc/haproxy/haproxy.cfg:ro" \
    haproxy:3.0-alpine haproxy -c -f /usr/local/etc/haproxy/haproxy.cfg
  ```

---

## 17. Error `403 permission denied`, Token & Policy

### A. `Error making API request. Code: 403. Errors: * permission denied`
- **Penyebab paling sering:**
  1. **Salah path KV v2 di ACL Policy** (paling klasik!):
     - Salah: `path "secret/aplikasi/*"`
     - Benar: `path "secret/data/aplikasi/*"` (untuk read/write/update) dan `path "secret/metadata/aplikasi/*"` (untuk list/metadata).
  2. Policy tidak memiliki capability `list` saat mengakses folder di Web UI.
  3. Token sudah expired atau di-revoke.
  4. Salah `VAULT_NAMESPACE` (khusus Enterprise).
- **Cara Debug Cepat:**
  ```bash
  # 1. Cek token valid & policy apa saja yang menempel pada token ini
  vault token lookup

  # 2. Cek apakah token punya izin pada path yang gagal
  vault token capabilities secret/data/aplikasi/prod
  # Jika output = "deny", berarti policy belum mengizinkan path tersebut!

  # 3. Inspeksi isi policy yang terpasang
  vault policy read <NAMA_POLICY>
  ```

### B. `missing client token` atau `bad token`
- **Solusi:**
  ```bash
  # Cek apakah VAULT_TOKEN terset atau ~/.vault-token masih ada
  env | grep VAULT
  ls -la ~/.vault-token

  # Login ulang untuk mendapatkan token baru
  vault login
  ```

---

## 18. Masalah Storage, Volume Permission, `mlock` & Disk Penuh

### A. `open /vault/file/vault.db: permission denied` atau Audit Log `permission denied`
- **Penyebab:** Proses Vault di dalam container official `hashicorp/vault` berjalan sebagai user non-root `vault` (**UID `100`**, **GID `1000`**). Bind mount folder dari host yang dimiliki `root:root` akan ditolak.
- **Solusi:**
  ```bash
  # Perbaiki kepemilikan folder bind mount di host (UID 100, GID 1000)
  sudo chown -R 100:1000 /path/ke/folder/data-atau-logs
  ```

### B. `Error initializing core: error locking memory` (`mlock`)
- **Penyebab:** Container tidak memiliki kapabilitas Linux `IPC_LOCK`, sementara `disable_mlock` bernilai `false`.
- **Solusi:**
  - Pastikan `disable_mlock = true` terpasang di file HCL (`config/*/vault*.hcl`).
  - Catatan: Untuk **Raft Integrated Storage** dan **Vault 2.x**, `disable_mlock = true` memang merupakan **rekomendasi resmi HashiCorp** (karena BoltDB/Raft menggunakan `mmap`). Pastikan saja swap dimatikan di level host produksi (`sudo swapoff -a`).

### C. Disk Penuh / File Raft (`vault.db`) Membengkak
- **Penyebab umum:**
  1. Audit log tidak dirotasi (tumbuh tanpa batas).
  2. Terlalu banyak token/lease aktif yang tidak direvoke (*lease explosion*).
  3. Banyak versi KV v2 lama yang menumpuk (`max_versions` tidak dibatasi).
- **Solusi:**
  ```bash
  # 1. Cek ukuran volume / disk di dalam container
  docker exec vault-1 df -h /vault/file
  docker exec vault-1 ls -lh /vault/file /vault/file/raft

  # 2. Batasi jumlah versi KV v2 agar tidak menumpuk tak terbatas
  vault write secret/config max_versions=10

  # 3. Jika disk penuh karena audit log, rotasi/truncate log lalu kirim SIGHUP ke Vault
  #    agar Vault membuka kembali file descriptor log baru:
  docker kill -s HUP vault-1
  ```

---

## 19. Masalah Dynamic Secrets & Lease Explosion

### A. Vault Melambat, CPU/RAM Tinggi, atau Error `lease count exceeds limit`
- **Penyebab:** Aplikasi/CI membuat token atau dynamic DB credential berulang kali dalam loop tanpa melakukan caching/renew, sehingga ratusan ribu lease menumpuk di storage.
- **Diagnosa & Solusi:**
  ```bash
  # 1. Cek total lease aktif melalui metrics
  vault read -format=json sys/metrics | jq '.Gauges[] | select(.Name | contains("lease") or contains("token"))'

  # 2. Cek prefix lease apa yang paling banyak
  vault list sys/leases/lookup/
  vault list sys/leases/lookup/database/creds/

  # 3. Cabut massal lease yang bermasalah berdasarkan prefix
  vault lease revoke -prefix database/creds/app-readonly

  # 4. Jika target database sudah kewalahan/down, gunakan -force
  vault lease revoke -prefix -force database/creds/app-readonly
  ```
- **Pencegahan:** Gunakan `default_ttl` singkat (misal `15m`–`1h`), gunakan **Vault Agent** untuk caching & auto-renew token/secret di sisi aplikasi, serta audit pemanggilan login di kode aplikasi.

### B. Database Secrets Engine Gagal Membuat/Menghapus User
- **Gejala:** `error creating database object` atau `connection refused` saat `vault read database/creds/...`.
- **Diagnosa & Solusi:**
  1. Pastikan container Vault bisa menjangkau host & port database target (cek network Docker & firewall).
  2. Pastikan user admin DB yang dikonfigurasi di Vault punya hak `CREATEROLE` / `CREATE USER` dan `GRANT`.
  3. Cek sintaks `creation_statements` & `revocation_statements` (pada PostgreSQL, user yang masih memiliki object/tabel atau koneksi aktif sering gagal di-`DROP ROLE`).
  4. Reset koneksi plugin jika DB baru saja restart:
     ```bash
     vault write -f database/reset/<NAMA_CONFIG_DB>
     ```

---

## 20. Masalah Audit Device (Vault Memblokir Semua Request)

### Gejala Kritis: `failed to audit request` / Semua Request Ditolak (`500`)
- **Penyebab:** Demi kepatuhan keamanan (*fail-closed*), **jika seluruh audit device yang aktif gagal menulis log** (misal disk penuh 100%, path tidak writable, atau syslog server down), **Vault sengaja memblokir SEMUA request** (kecuali endpoint health/seal).
- **Solusi Cepat:**
  1. Cek log container Vault (`docker logs --tail=50 vault-1`) untuk melihat error penulisan audit.
  2. Bebaskan ruang disk / perbaiki permission folder audit log (`chown 100:1000`), lalu kirim sinyal `SIGHUP` agar Vault membuka ulang file log:
     ```bash
     docker kill -s HUP vault-1
     ```
  3. **Best Practice Produksi:** Selalu aktifkan **minimal 2 audit device** (misal `file` + `syslog` atau `stdout`). Vault tetap melayani request selama **setidaknya 1** audit device berhasil menulis.

---

## 21. Tabel Referensi Cepat HTTP Status Code Vault

| HTTP Code | Arti di Vault | Langkah Pertama Troubleshooting |
| :---: | :--- | :--- |
| **`200`** | Sukses (atau pada `/v1/sys/health`: Initialized, Unsealed, **Active Leader**). | Normal — tidak ada error. |
| **`204`** | Sukses tanpa response body (misal operasi `write` / `delete`). | Normal. |
| **`400`** | Bad Request (parameter salah, JSON tidak valid, atau endpoint tidak menerima input tersebut). | Cek format payload JSON, nama field, dan dokumentasi path API. |
| **`403`** | Forbidden (`permission denied`). | Jalankan `vault token lookup` & `vault token capabilities <path>`; cek `/data/` pada KV v2. |
| **`404`** | Path tidak ditemukan atau secret belum ada/sudah dihapus. | Cek `vault secrets list`, pastikan mount path & versi KV benar. |
| **`429`** | Pada `/v1/sys/health`: node berstatus **Unsealed & Standby**. Pada API lain: rate limit tercapai. | Normal untuk Standby Node; arahkan traffic ke Active Leader / HAProxy (`:8200`). |
| **`472`** | Disaster Recovery (DR) replication secondary & active (Enterprise). | Normal untuk DR secondary. |
| **`473`** | Performance Standby node (Enterprise). | Normal untuk Performance Standby. |
| **`500`** | Internal Server Error (misal semua audit device gagal menulis, plugin crash, storage I/O error). | Segera cek `docker logs` untuk stack trace / error audit / storage. |
| **`501`** | Vault **Not Initialized** (atau endpoint tidak diimplementasikan). | Jalankan `vault operator init` (hanya di 1 node pada cluster baru). |
| **`502`** | Bad Gateway (error komunikasi dengan upstream/plugin eksternal atau proxy). | Cek koneksi Vault ke target eksternal (DB/Cloud KMS/LDAP) atau HAProxy ke backend. |
| **`503`** | Vault **Sealed** atau sedang maintenance / tidak ada backend aktif di HAProxy. | Cek `vault status` di tiap node; lakukan `vault operator unseal` dan cek quorum Raft. |
