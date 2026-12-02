# HashiCorp Vault — Simulasi Docker Compose (Single Node & Multi Node 3-Node HA)

🌐 **Bahasa / Language:** **🇮🇩 Bahasa Indonesia (Default)** | [🇬🇧 English](./README.en.md)  
🛠️ **Cheatsheet CLI & Troubleshooting:** [TROUBLESHOOTING-CHEATSHEET.md](./TROUBLESHOOTING-CHEATSHEET.md) | [English](./TROUBLESHOOTING-CHEATSHEET.en.md)  
📚 **Dokumentasi Resmi HashiCorp Vault:** [https://developer.hashicorp.com/vault](https://developer.hashicorp.com/vault)

Proyek ini menyediakan simulasi [**HashiCorp Vault**](https://developer.hashicorp.com/vault) berbasis Docker Compose yang siap dipakai, dilengkapi bash script `install.sh`, `install-docker.sh`, `start.sh`, dan `stop.sh` untuk instalasi satu baris (`curl`), pengecekan/instalasi otomatis Docker & Docker Compose, serta pemilihan arsitektur **Single Node (1 Node)** maupun **Multi Node High Availability (3 Node Raft + HAProxy Load Balancer)** yang sudah dikonfigurasi agar **dapat diakses dari host lain di jaringan (LAN/VPN/Remote)**.

---

## Daftar Isi

1. [Versi & Komponen](#1-versi--komponen)
2. [Arsitektur & Struktur Direktori](#2-arsitektur--struktur-direktori)
3. [Cara Instalasi & Penggunaan (Install, Start & Stop)](#3-cara-instalasi--penggunaan-install-start--stop)
4. [Akses dari Host Lain (Remote Access)](#4-akses-dari-host-lain-remote-access)
5. [Cara Akses Vault: GUI (Web UI), CLI, dan API](#5-cara-akses-vault-gui-web-ui-cli-dan-api)
6. [Inisialisasi & Unseal Manual + Simulasi Failover](#6-inisialisasi--unseal-manual--simulasi-failover)
7. [Apa Itu HashiCorp Vault & Fungsinya?](#7-apa-itu-hashicorp-vault--fungsinya)
8. [Use Case & Dukungan Database Secret Management](#8-use-case--dukungan-database-secret-management)
9. [Referensi Resmi (Official HashiCorp Vault Documentation)](#9-referensi-resmi-official-hashicorp-vault-documentation)

---

## 1. Versi & Komponen

| Komponen | Image & Versi | Keterangan |
| :--- | :--- | :--- |
| **HashiCorp Vault** | `hashicorp/vault:2.2.2` | Versi stabil terbaru lini Vault 2.x (Community Edition) dengan **Integrated Storage (Raft)** dan **Web UI aktif**. |
| **HAProxy** | `haproxy:3.0-alpine` | Load balancer untuk mode Multi Node; otomatis mengarahkan traffic ke node **Active Leader** via health check `/v1/sys/health`. |
| **Storage Backend** | Raft Integrated Storage | Penyimpanan terintegrasi tanpa butuh Consul eksternal; mendukung snapshot backup & replikasi HA native. |

> **Catatan Konfigurasi Vault 2.x:**
> - Sejak Vault 2.x, container official tidak lagi membutuhkan kapabilitas kernel `IPC_LOCK`, sehingga `disable_mlock = true` dikonfigurasi secara eksplisit pada seluruh file HCL (juga merupakan rekomendasi resmi untuk Raft Integrated Storage).
> - Versi image dapat diubah kapan saja melalui file `.env` (`VAULT_VERSION` & `HAPROXY_VERSION`).

---

## 2. Arsitektur & Struktur Direktori

### Mode 1: Single Node (`docker-compose.single.yml`)
Cocok untuk pengembangan lokal, belajar Vault, atau pengujian fitur cepat.
- **1 Container Vault** (`vault-single`) dengan Raft storage persisten (`vault_single_data`).
- Listen pada `0.0.0.0:8200` (API & Web UI).

### Mode 2: Multi Node HA — 3 Node (`docker-compose.multi.yml`)
Mensimulasikan arsitektur produksi High Availability (HA) dengan toleransi kegagalan **1 dari 3 node** (quorum Raft = 2 node).
- **3 Container Vault** (`vault-1`, `vault-2`, `vault-3`) yang terhubung dalam satu Raft cluster (`retry_join`).
  - 1 node bertindak sebagai **Active Leader** (menerima read/write).
  - 2 node bertindak sebagai **Standby Follower** (siap mengambil alih otomatis jika Leader down).
- **1 Container HAProxy** (`vault-haproxy`) pada port `8200` yang hanya meneruskan traffic ke Active Leader (HTTP `200` pada `/v1/sys/health`), ditambah dashboard monitoring di port `8404/stats`.

```text
                        [ Client / App / CLI / Browser (Host Lain) ]
                                             |
                                  http://<HOST_IP>:8200
                                             |
                                    +-----------------+
                                    |  HAProxy (:8200)|  <-- Stats UI: :8404/stats
                                    +-----------------+
                                      /      |      \
                     (Active: 200)   /  (Standby:429) \  (Standby: 429)
                                    v        v        v
                            +---------+  +---------+  +---------+
                            | vault-1 |==| vault-2 |==| vault-3 |  <-- Raft Cluster (:8201 internal)
                            | (:8201) |  | (:8202) |  | (:8203) |  <-- Direct UI/API port di host
                            +---------+  +---------+  +---------+
```

### Pemetaan Port

| Port Host | Mode | Fungsi |
| :--- | :--- | :--- |
| **`8200`** | Single & Multi | Endpoint utama Vault API & Web UI (pada Multi Node masuk melalui HAProxy ke Active Leader). |
| **`8201`** | Multi | Akses langsung ke `vault-1` (untuk init/unseal manual atau observasi node). |
| **`8202`** | Multi | Akses langsung ke `vault-2`. |
| **`8203`** | Multi | Akses langsung ke `vault-3`. |
| **`8404`** | Multi | Dashboard statistik HAProxy (`http://<HOST_IP>:8404/stats`). |

### Struktur Direktori

```text
.
├── .env.example                     # Template konfigurasi environment
├── .gitignore                       # Mencegah file .env & folder keys/ masuk ke git
├── docker-compose.single.yml        # Compose untuk Vault Single Node
├── docker-compose.multi.yml         # Compose untuk Vault Multi Node (3 Node + HAProxy)
├── install.sh                       # Script one-line installer Vault (Single / Multi Node) via curl
├── install-docker.sh                # Script universal cek & install Docker + Docker Compose (semua OS Linux)
├── start.sh                         # Script bash untuk menjalankan Vault (Single / Multi)
├── stop.sh                          # Script bash untuk menghentikan / reset Vault
├── config/
│   ├── single/
│   │   └── vault.hcl                # Konfigurasi Vault Single Node
│   └── multi/
│       ├── vault-1.hcl              # Konfigurasi Node 1 (Raft + retry_join)
│       ├── vault-2.hcl              # Konfigurasi Node 2 (Raft + retry_join)
│       ├── vault-3.hcl              # Konfigurasi Node 3 (Raft + retry_join)
│       └── haproxy.cfg              # Konfigurasi Load Balancer HAProxy
├── keys/                            # (Otomatis dibuat saat --auto-init) Menyimpan unseal keys & root token
├── README.md                        # Dokumentasi Bahasa Indonesia (Default)
├── README.en.md                     # Dokumentasi Bahasa Inggris (English)
├── TROUBLESHOOTING-CHEATSHEET.md    # Cheatsheet CLI & Panduan Troubleshooting (Bahasa Indonesia)
└── TROUBLESHOOTING-CHEATSHEET.en.md # CLI Cheatsheet & Troubleshooting Guide (English)
```

---

## 3. Cara Instalasi & Penggunaan (Install, Start & Stop)

### Instalasi Cepat via `curl` dari Repository (Single Node & Multi Node)

Anda dapat langsung menginstall dan menjalankan Vault dari repository tanpa perlu `git clone` secara manual menggunakan `install.sh`. Script ini otomatis mengunduh seluruh konfigurasi & script ke direktori `./vault` (bisa diubah via `--dir`), memeriksa/menginstall **Docker & Docker Compose** bila belum terpasang, lalu menjalankan Vault sekaligus melakukan **auto-init & auto-unseal**.

#### Single Node (1 Node + Raft Storage)
```bash
curl -fsSL https://raw.githubusercontent.com/andonebekasi/vault/main/install.sh | bash -s -- single
```

#### Multi Node HA (3 Node Raft Cluster + HAProxy Load Balancer)
```bash
curl -fsSL https://raw.githubusercontent.com/andonebekasi/vault/main/install.sh | bash -s -- multi
```

#### Opsi Tambahan saat Install via `curl`
```bash
# Tentukan direktori instalasi tujuan & IP server manual (misal IP LAN/VPN/Public)
curl -fsSL https://raw.githubusercontent.com/andonebekasi/vault/main/install.sh | bash -s -- multi --dir /opt/vault --host-ip 192.168.1.50

# Jalankan tanpa auto-init (untuk latihan init & unseal manual via Web UI/CLI)
curl -fsSL https://raw.githubusercontent.com/andonebekasi/vault/main/install.sh | bash -s -- single --no-init
curl -fsSL https://raw.githubusercontent.com/andonebekasi/vault/main/install.sh | bash -s -- multi --no-init

# Lewati pengecekan/instalasi otomatis Docker (jika Docker sudah pasti terpasang)
curl -fsSL https://raw.githubusercontent.com/andonebekasi/vault/main/install.sh | bash -s -- single --skip-docker

# Hanya unduh file konfigurasi & script tanpa langsung menjalankan container
curl -fsSL https://raw.githubusercontent.com/andonebekasi/vault/main/install.sh | bash -s -- --download-only --dir ./vault
```

### Prasyarat
- **Docker** dan **Docker Compose v2+** (`docker compose version`) terpasang dan berjalan.
  - Jika belum terpasang, gunakan script `install-docker.sh` (lihat panduan di bawah).
- (Opsional) Salin `.env.example` menjadi `.env` jika ingin mengubah port default, versi Vault, atau IP host tetap:
  ```bash
  cp .env.example .env
  ```

### Cek & Install Docker / Docker Compose (`./install-docker.sh`)

Script `install-docker.sh` secara otomatis mengecek ketersediaan `curl`, **Docker Engine**, **Docker Compose v2 plugin**, serta status Docker daemon. Jika belum terpasang, script akan menginstall `curl` (bila diperlukan) dan memasang Docker + Docker Compose dari **repository resmi** sesuai distro Linux yang digunakan (**Debian/Ubuntu/Mint/Pop!_OS/Kali/Raspbian, Fedora, RHEL/CentOS/Rocky/AlmaLinux/Oracle Linux, Amazon Linux 2/2023, openSUSE/SLES, Arch/Manjaro, Alpine Linux**, serta fallback resmi `get.docker.com` untuk distro lainnya).

#### A. Jalankan Langsung via `curl` dari Repository (Tanpa Clone)
```bash
# Cek dan otomatis install Docker + Docker Compose jika belum terpasang
curl -fsSL https://raw.githubusercontent.com/andonebekasi/vault/main/install-docker.sh | bash

# Hanya cek status instalasi tanpa menginstall apapun
curl -fsSL https://raw.githubusercontent.com/andonebekasi/vault/main/install-docker.sh | bash -s -- --check-only

# Install tanpa menambahkan user ke grup docker
curl -fsSL https://raw.githubusercontent.com/andonebekasi/vault/main/install-docker.sh | bash -s -- --yes --skip-group
```

#### B. Jalankan dari Lokal (Setelah Clone Repo)
```bash
# Cek status dan install secara interaktif (minta konfirmasi)
./install-docker.sh

# Hanya cek status curl, Docker, Docker Compose, dan daemon
./install-docker.sh --check-only

# Cek dan langsung install otomatis tanpa konfirmasi
./install-docker.sh --yes

# Lihat daftar opsi lengkap
./install-docker.sh --help
```

> **Catatan setelah instalasi baru:**
> Script otomatis mengaktifkan service Docker dan menambahkan user Anda ke grup `docker`. Agar perintah `docker` dan `./start.sh` bisa langsung dijalankan tanpa `sudo` di sesi terminal saat ini, jalankan:
> ```bash
> newgrp docker
> ```
> (atau logout lalu login ulang).

### Menjalankan Vault (`./start.sh`)

#### A. Mode Interaktif (Menu Pilihan)
Jalankan tanpa argumen untuk memilih Single Node atau Multi Node melalui menu:
```bash
./start.sh
```
Script akan menanyakan:
1. Pilihan mode: **1) Vault Single Node** atau **2) Vault Multi Node (3 Node HA)**.
2. Apakah ingin melakukan **auto-init & auto-unseal** secara otomatis.

> Jika mode lain sedang berjalan, `start.sh` akan otomatis menghentikan mode sebelumnya terlebih dahulu (tanpa menghapus data volume) agar port `8200` tidak bentrok.

#### B. Mode Non-Interaktif (Langsung via Argumen CLI)
```bash
# Jalankan Single Node dan otomatis init + unseal
./start.sh single --auto-init

# Jalankan Multi Node (3 Node HA + HAProxy) dan otomatis init + join Raft + unseal semua node
./start.sh multi --auto-init

# Tentukan IP server secara manual (misal IP VPN / Public IP) untuk akses dari host lain
./start.sh multi --host-ip 192.168.1.50 --auto-init

# Jalankan tanpa auto-init (untuk latihan init & unseal manual lewat GUI/CLI)
./start.sh multi --no-init

# Lihat semua opsi bantuan
./start.sh --help
```

> **Catatan tentang `--auto-init`:**
> - Script melakukan inisialisasi standar **5 key shares** dengan **threshold 3**, lalu menyimpan hasilnya ke `keys/vault-single-keys.txt` atau `keys/vault-multi-keys.txt` (`chmod 600`).
> - Jika container pernah di-stop (tanpa `--clean`) lalu dijalankan ulang dengan `--auto-init`, script akan mendeteksi bahwa Vault sudah ter-init dan otomatis melakukan **unseal** kembali.
> - **Keamanan:** Penyimpanan key di file teks lokal ini **hanya untuk simulasi/lab**. Di produksi, gunakan Auto-Unseal (AWS KMS, GCP KMS, Azure Key Vault, Transit) atau simpan Shamir key secara terpisah oleh masing-masing key custodian.

### Menghentikan Vault (`./stop.sh`)

#### A. Mode Interaktif
```bash
./stop.sh
```
Menampilkan status container aktif, pilihan mode yang ingin dihentikan (`Single`, `Multi`, atau `Semua`), serta konfirmasi apakah ingin menghapus data volume & keys.

#### B. Mode Non-Interaktif
```bash
# Hentikan Single Node (data secret & volume tetap tersimpan)
./stop.sh single

# Hentikan Multi Node (data secret & volume tetap tersimpan)
./stop.sh multi

# Hentikan semua container Vault
./stop.sh all

# Hentikan & RESET TOTAL (hapus Docker volumes + file keys simulasi)
./stop.sh single --clean
./stop.sh multi --clean
./stop.sh all --clean
```

---

## 4. Akses dari Host Lain (Remote Access)

Simulasi ini dirancang agar bisa diakses bukan hanya dari `localhost`, tetapi juga dari **komputer, server, atau aplikasi di host lain**:

1. **Listener & Port Binding `0.0.0.0`:**
   Seluruh listener Vault (`0.0.0.0:8200`) dan port mapping Docker Compose (`0.0.0.0:8200:8200`) terikat ke semua network interface host.
2. **Konfigurasi `VAULT_API_ADDR` Otomatis:**
   `start.sh` secara otomatis mendeteksi IP LAN utama server Anda dan menginjeksikannya ke `VAULT_API_ADDR`. Anda juga dapat menentukannya secara eksplisit:
   - Melalui argumen: `./start.sh multi --host-ip <IP_SERVER_ANDA> --auto-init`
   - Atau melalui file `.env`: `VAULT_HOST_IP=<IP_SERVER_ANDA>`
3. **Pengaturan Firewall pada Host Docker:**
   Pastikan port diizinkan pada firewall host (jika aktif):
   ```bash
   # Contoh Ubuntu / Debian (UFW)
   sudo ufw allow 8200/tcp
   # Opsional untuk akses langsung node & HAProxy Stats pada mode Multi Node:
   sudo ufw allow 8201:8203/tcp
   sudo ufw allow 8404/tcp

   # Contoh RHEL / Rocky / CentOS (firewalld)
   sudo firewall-cmd --permanent --add-port=8200/tcp
   sudo firewall-cmd --permanent --add-port=8201-8203/tcp
   sudo firewall-cmd --permanent --add-port=8404/tcp
   sudo firewall-cmd --reload
   ```
4. **Verifikasi Koneksi dari Host Lain:**
   Dari komputer/server lain di jaringan yang sama, jalankan:
   ```bash
   curl http://<IP_SERVER_VAULT>:8200/v1/sys/health
   ```
   Jika berhasil dan Vault sudah unsealed, akan muncul respons JSON dengan HTTP `200`.

> **Catatan Produksi (TLS/HTTPS):**
> Simulasi ini menggunakan HTTP (`tls_disable = true`) demi kemudahan pengujian tanpa sertifikat SSL. Untuk lingkungan staging/produksi yang diakses lintas jaringan, **wajib aktifkan TLS** (baik langsung pada [`listener "tcp"` Vault](https://developer.hashicorp.com/vault/docs/configuration/listener/tcp) maupun terminasi HTTPS di Reverse Proxy/Load Balancer).

---

## 5. Cara Akses Vault: GUI (Web UI), CLI, dan API

### A. Akses via GUI (Web UI)

1. Buka browser (dari host lokal maupun host lain) ke:
   - **URL Utama:** `http://<IP_SERVER_VAULT>:8200/ui`
   - *(Khusus Multi Node)* **HAProxy Stats Dashboard:** `http://<IP_SERVER_VAULT>:8404/stats` (untuk melihat node mana yang berstatus `UP`/Active vs `DOWN`/Standby).
   - *(Khusus Multi Node)* **Akses Langsung per Node:**
     - Node 1: `http://<IP_SERVER_VAULT>:8201/ui`
     - Node 2: `http://<IP_SERVER_VAULT>:8202/ui`
     - Node 3: `http://<IP_SERVER_VAULT>:8203/ui`
2. Pada halaman login Vault UI:
   - Pilih Method: **Token**
   - Masukkan **Initial Root Token** yang ditampilkan saat `./start.sh ... --auto-init` (atau cek di file `keys/vault-*-keys.txt`).
   - Klik **Sign In**.
3. Dari Web UI Anda dapat:
   - Mengaktifkan & mengelola **Secrets Engines** (KV, Database, PKI, Transit, dll).
   - Mengatur **Access / Auth Methods** (Userpass, AppRole, OIDC, LDAP, Kubernetes).
   - Membuat **ACL Policies** (termasuk menggunakan **Visual Policy Generator** di Vault 2.x).
   - Memantau **Raft Storage Peers** (pada menu *Cluster / Raft Storage*).

---

### B. Akses via CLI (Vault CLI)

#### Opsi 1: Menggunakan Vault CLI dari Host Lain (Remote)
Install HashiCorp Vault CLI di mesin klien (Linux/macOS/Windows) sesuai [panduan instalasi resmi HashiCorp Vault](https://developer.hashicorp.com/vault/install), lalu arahkan `VAULT_ADDR` ke server Vault:

```bash
# 1. Set alamat server Vault (ganti dengan IP server Docker Anda)
export VAULT_ADDR='http://192.168.1.50:8200'

# 2. Cek status Vault
vault status

# 3. Login menggunakan Root Token (atau token user lain)
vault login <ROOT_TOKEN>

# 4. Contoh: Aktifkan KV Secrets Engine v2 dan simpan/baca secret
vault secrets enable -path=secret kv-v2
vault kv put secret/aplikasi/prod api_key="rahasia-123" env="production"
vault kv get secret/aplikasi/prod

# 5. (Khusus Multi Node) Cek daftar anggota Raft cluster
vault operator raft list-peers
```

#### Opsi 2: Menggunakan Vault CLI di Dalam Container (Tanpa Install CLI di Host)
```bash
# Untuk Single Node:
docker exec -it vault-single vault status
docker exec -it -e VAULT_TOKEN=<ROOT_TOKEN> vault-single vault secrets list

# Untuk Multi Node (contoh via vault-1):
docker exec -it vault-1 vault status
docker exec -it -e VAULT_TOKEN=<ROOT_TOKEN> vault-1 vault operator raft list-peers
```

---

### C. Akses via HTTP REST API (`curl`)

Semua operasi di Vault dapat diakses melalui [HTTP REST API resmi Vault](https://developer.hashicorp.com/vault/api-docs) (cocok untuk integrasi CI/CD dan aplikasi):

```bash
# Cek status health (tanpa token)
curl -s http://<IP_SERVER_VAULT>:8200/v1/sys/health | jq .

# Membaca KV v2 secret via API
curl -s \
  --header "X-Vault-Token: <ROOT_TOKEN>" \
  http://<IP_SERVER_VAULT>:8200/v1/secret/data/aplikasi/prod | jq .
```

---

## 6. Inisialisasi & Unseal Manual + Simulasi Failover

### Inisialisasi & Unseal Manual (Jika memakai `--no-init`)

#### Pada Single Node:
```bash
docker exec -it vault-single vault operator init
# Catat 5 Unseal Keys dan Initial Root Token, lalu jalankan 3 kali dengan key berbeda:
docker exec -it vault-single vault operator unseal <KEY_1>
docker exec -it vault-single vault operator unseal <KEY_2>
docker exec -it vault-single vault operator unseal <KEY_3>
```

#### Pada Multi Node (3 Node):
```bash
# 1. Init pada vault-1 saja
docker exec -it vault-1 vault operator init

# 2. Unseal vault-1 (3 key berbeda) agar menjadi Active Leader
docker exec -it vault-1 vault operator unseal <KEY_1>
docker exec -it vault-1 vault operator unseal <KEY_2>
docker exec -it vault-1 vault operator unseal <KEY_3>

# 3. Join & Unseal vault-2 dan vault-3 dengan unseal key yang SAMA
for node in vault-2 vault-3; do
  docker exec -it "$node" vault operator raft join http://vault-1:8200
  docker exec -it "$node" vault operator unseal <KEY_1>
  docker exec -it "$node" vault operator unseal <KEY_2>
  docker exec -it "$node" vault operator unseal <KEY_3>
done
```

### Simulasi High Availability & Automatic Failover (Mode Multi Node)

Anda dapat menguji ketahanan cluster 3-node dengan mematikan Active Leader:

```bash
# 1. Cek siapa leader saat ini (biasanya vault-1)
docker exec -e VAULT_TOKEN=<ROOT_TOKEN> vault-1 vault operator raft list-peers

# 2. Matikan leader (vault-1) secara paksa
docker stop vault-1

# 3. Tunggu beberapa detik, lalu akses endpoint HAProxy (:8200) — TETAP BISA DIAKSES!
curl -s http://<IP_SERVER_VAULT>:8200/v1/sys/health

# 4. Cek leader baru melalui vault-2 (salah satu dari vault-2 atau vault-3 otomatis menjadi leader)
docker exec -e VAULT_TOKEN=<ROOT_TOKEN> vault-2 vault operator raft list-peers

# 5. Nyalakan kembali vault-1 dan unseal agar bergabung lagi sebagai follower
docker start vault-1
./start.sh multi --auto-init
```

---

## 7. Apa Itu HashiCorp Vault & Fungsinya?

**HashiCorp Vault** adalah platform **Identity-Based Secrets & Encryption Management** yang digunakan untuk menyimpan, mengakses, mendistribusikan, dan melindungi data sensitif (seperti password database, API key, token, sertifikat TLS, dan kunci enkripsi) secara terpusat dan aman di infrastruktur modern.

### Masalah yang Diselesaikan Vault
Tanpa Vault, kredensial sering kali tersebar (*secret sprawl*) di dalam file `.env`, source code Git, konfigurasi CI/CD, atau dibagikan lewat chat tanpa audit dan tanpa kadaluarsa.

### Fungsi Utama HashiCorp Vault

1. **Centralized Secrets Management (Static & Dynamic Secrets)**
   - **Static Secrets (KV v2):** Menyimpan konfigurasi rahasia dengan versioning, soft-delete, dan enkripsi at-rest (AES-256-GCM).
   - **Dynamic Secrets:** Membuat kredensial unik secara otomatis saat dibutuhkan (untuk database, cloud IAM AWS/GCP/Azure, RabbitMQ, dll) dan menghancurkannya otomatis ketika masa berlakunya (*TTL / Lease*) habis.
2. **Identity-Based Authentication & Fine-Grained Authorization (ACL Policies)**
   - Mendukung berbagai metode login untuk manusia maupun mesin/aplikasi: **AppRole**, **Kubernetes**, **AWS/GCP/Azure IAM**, **OIDC/SSO (Keycloak, Okta, Entra ID)**, **LDAP/AD**, **JWT**, dan **Userpass**.
   - Akses dibatasi berdasarkan prinsip *least privilege* menggunakan kebijakan HCL (ACL Policy).
3. **Encryption as a Service (Transit Secrets Engine)**
   - Aplikasi dapat mengenkripsi dan mendekripsi data sensitif (misal NIK, kartu kredit, PII) melalui API Vault tanpa menyimpan kunci enkripsi di aplikasi atau database, lengkap dengan rotasi kunci otomatis.
4. **PKI & Certificate Management (PKI Secrets Engine)**
   - Bertindak sebagai Internal Certificate Authority (CA) yang menerbitkan sertifikat TLS berumur pendek secara otomatis untuk microservices, mTLS, dan server internal.
5. **Leasing, Renewal, & Instant Revocation**
   - Setiap dynamic secret dan token memiliki masa berlaku (TTL). Jika terjadi kebocoran atau insiden keamanan, admin dapat mencabut (*revoke*) seluruh kredensial terkait hanya dengan satu perintah.
6. **Audit Logging & Compliance**
   - Mencatat seluruh request dan response ke Vault (identitas peminta, path yang diakses, waktu, status) untuk kebutuhan audit keamanan (ISO 27001, SOC 2, PCI-DSS, HIPAA).

---

## 8. Use Case & Dukungan Database Secret Management

Salah satu fitur unggulan HashiCorp Vault adalah **Database Secrets Engine**, yang mengubah cara aplikasi dan tim engineering mengakses database secara fundamental.

### A. 5 Use Case Utama Secret Management Database

#### 1. Dynamic Database Credentials (Zero Static Passwords)
- **Cara Kerja:** Saat aplikasi startup atau membutuhkan koneksi database, aplikasi mengautentikasi dirinya ke Vault (misal via AppRole/Kubernetes), lalu meminta kredensial ke role tertentu. Vault langsung mengeksekusi perintah `CREATE USER ...` di database target, membuat akun unik sementara (contoh: `v-approle-readonly-a8f3k2`) dengan hak akses sesuai role dan TTL singkat (misal `1h`).
- **Keuntungan:**
  - Setiap instance aplikasi memiliki username & password yang berbeda (memudahkan pelacakan di audit log database jika terjadi anomali).
  - Saat TTL habis, Vault otomatis menghapus user tersebut (`DROP USER`) dari database — tidak ada kredensial "zombie" yang tertinggal.

#### 2. Static Roles & Automated Password Rotation (Untuk Aplikasi Legacy)
- **Cara Kerja:** Untuk aplikasi lama yang hanya bisa menggunakan 1 akun database tetap (tidak mendukung pembuatan user dinamis), Vault mendaftarkan akun tersebut sebagai **Static Role** dan merotasi password-nya secara otomatis sesuai jadwal (misal setiap 24 jam atau 7 hari).
- **Keuntungan:** Password selalu berubah berkala tanpa intervensi manual DBA, dan aplikasi tinggal mengambil password terbaru dari Vault API/Vault Agent.

#### 3. Root Credential Rotation (Zero Human Knowledge)
- **Cara Kerja:** Setelah Vault diberi akun admin database untuk mengelola user, administrator menjalankan `vault write -f database/rotate-root/<nama-db>`. Vault langsung mengganti password akun admin tersebut dengan password acak kompleks yang hanya tersimpan terenkripsi di dalam Vault.
- **Keuntungan:** Tidak ada satu pun manusia (termasuk DBA atau DevOps) yang mengetahui password root/admin database tersebut.

#### 4. Just-in-Time (JIT) Access untuk Developer & DBA
- **Cara Kerja:** Developer/DBA yang butuh troubleshooting database produksi login ke Vault (via SSO/OIDC/LDAP), lalu meminta kredensial read-only sementara berdurasi 30 menit melalui CLI atau Web UI.
- **Keuntungan:** Tidak ada lagi password database produksi yang dibagikan secara permanen; akses otomatis dicabut begitu pekerjaan selesai.

#### 5. Incident Response & Instant Revocation (Kill-Switch)
- **Cara Kerja:** Jika satu microservice atau laptop developer terindikasi bocor/diretas, tim security cukup menjalankan `vault lease revoke -prefix database/creds/<role>` atau me-revoke lease spesifik tersebut.
- **Keuntungan:** Hanya kredensial yang terkompromi yang dicabut seketika tanpa mengganggu aplikasi lain dan tanpa downtime rotasi password massal.

---

### B. Daftar Database yang Didukung HashiCorp Vault

Vault mendukung berbagai database SQL maupun NoSQL melalui **Built-in Database Plugins** resmi maupun plugin ekosistem:

| Kategori | Database yang Didukung | Dukungan Fitur Utama |
| :--- | :--- | :--- |
| **Relational / SQL** | **PostgreSQL** *(termasuk AWS RDS/Aurora, GCP Cloud SQL, CockroachDB)* | Dynamic Roles, Static Roles, Root Rotation |
| **Relational / SQL** | **MySQL & MariaDB** *(termasuk AWS RDS/Aurora)* | Dynamic Roles, Static Roles, Root Rotation |
| **Relational / SQL** | **Microsoft SQL Server (MSSQL)** | Dynamic Roles, Static Roles, Root Rotation |
| **Relational / SQL** | **Oracle Database** | Dynamic Roles, Static Roles, Root Rotation |
| **Relational / SQL** | **SAP HANA (HanaDB)** | Dynamic Roles, Static Roles, Root Rotation |
| **Data Warehouse** | **Snowflake** | Dynamic Roles, Static Roles, Root Rotation |
| **Data Warehouse** | **Amazon Redshift** | Dynamic Roles, Static Roles, Root Rotation |
| **NoSQL / Document** | **MongoDB** & **MongoDB Atlas** | Dynamic Roles, Static Roles, Root Rotation |
| **NoSQL / Document** | **Couchbase** | Dynamic Roles, Static Roles, Root Rotation |
| **In-Memory / Cache** | **Redis** & **Redis Enterprise** *(ACL-based)* | Dynamic Roles, Static Roles, Root Rotation |
| **Wide-Column** | **Apache Cassandra** | Dynamic Roles, Static Roles, Root Rotation |
| **Search / Analytics** | **Elasticsearch / OpenSearch** | Dynamic Roles, Static Roles, Root Rotation |
| **Time-Series** | **InfluxDB** | Dynamic Roles, Static Roles, Root Rotation |
| **Cloud Managed DB** | **AWS DynamoDB / RDS IAM**, **GCP Cloud SQL / Spanner**, **Azure SQL** | Dynamic Credentials via Database Engine atau Cloud Secrets Engine |
| **Custom Database** | **Custom Database Plugin (Go gRPC)** | Dapat diperluas untuk database proprietary/internal lainnya |

---

### C. Contoh Singkat Konfigurasi Dynamic Database Secret (PostgreSQL)

Berikut gambaran alur konfigurasi Database Secrets Engine di Vault untuk PostgreSQL:

```bash
# 1. Aktifkan Database Secrets Engine
vault secrets enable database

# 2. Daftarkan koneksi PostgreSQL ke Vault
vault write database/config/my-postgres \
    plugin_name=postgresql-database-plugin \
    allowed_roles="app-readonly" \
    connection_url="postgresql://{{username}}:{{password}}@<DB_HOST>:5432/mydb?sslmode=disable" \
    username="vault_admin" \
    password="password_awal_admin"

# 3. (Direkomendasikan) Rotasi password root agar hanya Vault yang tahu
vault write -f database/rotate-root/my-postgres

# 4. Buat Dynamic Role (membuat user read-only sementara dengan TTL 1 jam, maks 24 jam)
vault write database/roles/app-readonly \
    db_name=my-postgres \
    creation_statements="CREATE ROLE \"{{name}}\" WITH LOGIN PASSWORD '{{password}}' VALID UNTIL '{{expiration}}'; \
        GRANT SELECT ON ALL TABLES IN SCHEMA public TO \"{{name}}\";" \
    revocation_statements="REVOKE ALL PRIVILEGES ON ALL TABLES IN SCHEMA public FROM \"{{name}}\"; \
        DROP ROLE IF EXISTS \"{{name}}\";" \
    default_ttl="1h" \
    max_ttl="24h"

# 5. Aplikasi atau user meminta kredensial dinamis (setiap pemanggilan menghasilkan user & password baru!)
vault read database/creds/app-readonly
```

Contoh output:
```text
Key                Value
---                -----
lease_id           database/creds/app-readonly/f3a9c1...
lease_duration     1h
lease_renewable    true
password           A1b2C3d4-E5f6-G7h8
username           v-token-app-read-k9x2m1-1796102500
```

Setelah `1h` berlalu (atau ketika lease di-revoke), Vault secara otomatis menjalankan `revocation_statements` dan menghapus user tersebut dari PostgreSQL.

---

## 9. Referensi Resmi (Official HashiCorp Vault Documentation)

Seluruh konsep, konfigurasi, CLI, dan API dalam simulasi ini merujuk pada portal resmi **HashiCorp Developer — Vault**:

| Topik | URL Resmi |
| :--- | :--- |
| **Portal Utama HashiCorp Vault** | https://developer.hashicorp.com/vault |
| **Dokumentasi Resmi Vault** | https://developer.hashicorp.com/vault/docs |
| **Instalasi Resmi Vault (CLI & Server)** | https://developer.hashicorp.com/vault/install |
| **Tutorial Resmi HashiCorp Vault** | https://developer.hashicorp.com/vault/tutorials |
| **Referensi HTTP API** | https://developer.hashicorp.com/vault/api-docs |
| **Health Check API (`/v1/sys/health`)** | https://developer.hashicorp.com/vault/api-docs/system/health |
| **Referensi Perintah Vault CLI** | https://developer.hashicorp.com/vault/docs/commands |
| **Integrated Storage (Raft)** | https://developer.hashicorp.com/vault/docs/configuration/storage/raft |
| **High Availability (HA) Concepts** | https://developer.hashicorp.com/vault/docs/concepts/ha |
| **Seal / Unseal & Auto-Unseal** | https://developer.hashicorp.com/vault/docs/concepts/seal |
| **TCP Listener & Konfigurasi TLS** | https://developer.hashicorp.com/vault/docs/configuration/listener/tcp |
| **Secrets Engines Overview** | https://developer.hashicorp.com/vault/docs/secrets |
| **KV Secrets Engine (Version 2)** | https://developer.hashicorp.com/vault/docs/secrets/kv/kv-v2 |
| **Database Secrets Engine** | https://developer.hashicorp.com/vault/docs/secrets/databases |
| **PostgreSQL Database Secrets Engine** | https://developer.hashicorp.com/vault/docs/secrets/databases/postgresql |
| **Transit Secrets Engine (Encryption as a Service)** | https://developer.hashicorp.com/vault/docs/secrets/transit |
| **PKI Secrets Engine (Internal CA / TLS)** | https://developer.hashicorp.com/vault/docs/secrets/pki |
| **Auth Methods** | https://developer.hashicorp.com/vault/docs/auth |
| **ACL Policies** | https://developer.hashicorp.com/vault/docs/concepts/policies |
| **Audit Devices & Logging** | https://developer.hashicorp.com/vault/docs/audit |
