#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# HashiCorp Vault Docker Compose Starter Script
# Mendukung mode: Single Node (1 node) dan Multi Node HA (3 node + HAProxy)
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# Warna output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

# Load .env jika ada
if [[ -f "$SCRIPT_DIR/.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "$SCRIPT_DIR/.env"
  set +a
fi

VAULT_VERSION="${VAULT_VERSION:-2.2.2}"
HAPROXY_VERSION="${HAPROXY_VERSION:-3.0-alpine}"
VAULT_API_PORT="${VAULT_API_PORT:-8200}"
VAULT_NODE1_PORT="${VAULT_NODE1_PORT:-8201}"
VAULT_NODE2_PORT="${VAULT_NODE2_PORT:-8202}"
VAULT_NODE3_PORT="${VAULT_NODE3_PORT:-8203}"
HAPROXY_STATS_PORT="${HAPROXY_STATS_PORT:-8404}"
KEYS_DIR="$SCRIPT_DIR/keys"

MODE=""
AUTO_INIT=""
CLI_HOST_IP=""

usage() {
  cat <<EOF
${BOLD}Penggunaan:${NC}
  ./start.sh [mode] [opsi]

${BOLD}Mode:${NC}
  single              Jalankan Vault Single Node (1 node + Integrated Raft Storage)
  multi               Jalankan Vault Multi Node HA Cluster (3 node Raft + HAProxy)
  (tanpa argumen)     Buka menu interaktif untuk memilih mode

${BOLD}Opsi:${NC}
  --host-ip <IP>      Tentukan IP/hostname server untuk akses dari host lain
                      (default: deteksi otomatis IP LAN host)
  --auto-init         Otomatis init, join Raft (multi), dan unseal semua node
  --no-init           Lewati pertanyaan auto-init (inisialisasi manual via UI/CLI)
  -h, --help          Tampilkan bantuan ini

${BOLD}Contoh:${NC}
  ./start.sh
  ./start.sh single --auto-init
  ./start.sh multi --host-ip 192.168.1.50 --auto-init
EOF
}

log_info()  { echo -e "${BLUE}[INFO]${NC}  $*"; }
log_ok()    { echo -e "${GREEN}[OK]${NC}    $*"; }
log_warn()  { echo -e "${YELLOW}[WARN]${NC}  $*"; }
log_error() { echo -e "${RED}[ERROR]${NC} $*"; }

# Parse argumen CLI
while [[ $# -gt 0 ]]; do
  case "$1" in
    single|multi)
      MODE="$1"
      shift
      ;;
    --host-ip)
      [[ $# -lt 2 ]] && { log_error "Opsi --host-ip membutuhkan nilai IP/hostname."; exit 1; }
      CLI_HOST_IP="$2"
      shift 2
      ;;
    --auto-init)
      AUTO_INIT="yes"
      shift
      ;;
    --no-init)
      AUTO_INIT="no"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      log_error "Argumen tidak dikenal: $1"
      usage
      exit 1
      ;;
  esac
done

# Pastikan Docker & Docker Compose tersedia
check_dependencies() {
  if ! command -v docker >/dev/null 2>&1; then
    log_error "Docker tidak ditemukan. Silakan install Docker terlebih dahulu."
    exit 1
  fi
  if ! docker compose version >/dev/null 2>&1; then
    log_error "Docker Compose plugin ('docker compose') tidak ditemukan."
    exit 1
  fi
  if ! docker info >/dev/null 2>&1; then
    log_error "Docker daemon tidak berjalan atau user tidak memiliki izin akses Docker."
    exit 1
  fi
}

# Deteksi IP host secara otomatis agar bisa diakses dari host lain
detect_host_ip() {
  local ip=""
  if [[ -n "$CLI_HOST_IP" ]]; then
    ip="$CLI_HOST_IP"
  elif [[ -n "${VAULT_HOST_IP:-}" ]]; then
    ip="$VAULT_HOST_IP"
  else
    # Coba ambil IP outbound utama (LAN)
    if command -v ip >/dev/null 2>&1; then
      ip="$(ip route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src") {print $(i+1); exit}}')"
    fi
    if [[ -z "$ip" ]] && command -v hostname >/dev/null 2>&1; then
      ip="$(hostname -I 2>/dev/null | awk '{print $1}')"
    fi
    if [[ -z "$ip" ]]; then
      ip="127.0.0.1"
    fi
  fi
  echo "$ip"
}

# Cek apakah mode lain sedang aktif (menghindari bentrok port 8200)
check_and_stop_other_mode() {
  local target_mode="$1"
  if [[ "$target_mode" == "single" ]]; then
    if docker ps --format '{{.Names}}' | grep -qE '^vault-(1|2|3|haproxy)$'; then
      log_warn "Mode Multi Node sedang berjalan dan menggunakan port ${VAULT_API_PORT}."
      log_info "Menghentikan mode Multi Node terlebih dahulu (data volume tetap aman)..."
      docker compose -f docker-compose.multi.yml down
    fi
  elif [[ "$target_mode" == "multi" ]]; then
    if docker ps --format '{{.Names}}' | grep -qE '^vault-single$'; then
      log_warn "Mode Single Node sedang berjalan dan menggunakan port ${VAULT_API_PORT}."
      log_info "Menghentikan mode Single Node terlebih dahulu (data volume tetap aman)..."
      docker compose -f docker-compose.single.yml down
    fi
  fi
}

# Tunggu sampai HTTP listener Vault siap merespons
wait_for_vault() {
  local container="$1"
  local max_wait=30
  local count=0
  log_info "Menunggu container ${BOLD}${container}${NC} siap merespons..."
  while [[ $count -lt $max_wait ]]; do
    # `vault status` mengembalikan exit code 0 (unsealed), 2 (sealed/uninit), atau 1 (connection error)
    local rc=0
    docker exec "$container" vault status >/dev/null 2>&1 || rc=$?
    if [[ $rc -eq 0 || $rc -eq 2 ]]; then
      log_ok "Container ${container} siap."
      return 0
    fi
    sleep 1
    count=$((count + 1))
  done
  log_error "Timeout menunggu container ${container}. Cek log: docker logs ${container}"
  return 1
}

# Cek status initialized/sealed container
get_vault_field() {
  local container="$1"
  local field="$2"
  docker exec "$container" vault status 2>/dev/null | awk -v f="$field" '$1 == f {print $2; exit}' || true
}

# Parse unseal keys dari file init (format teks default Vault)
extract_unseal_keys() {
  local key_file="$1"
  grep -E '^Unseal Key [0-9]+:' "$key_file" | awk '{print $NF}'
}

extract_root_token() {
  local key_file="$1"
  grep -E '^Initial Root Token:' "$key_file" | awk '{print $NF}'
}

# Unseal 1 container dengan unseal keys (mendukung transisi asinkron Raft retry_join)
unseal_node() {
  local container="$1"
  local key_file="$2"
  local sealed
  sealed="$(get_vault_field "$container" "Sealed")"

  if [[ "$sealed" == "false" ]]; then
    log_ok "${container} sudah dalam kondisi unsealed."
    return 0
  fi

  if [[ ! -f "$key_file" ]]; then
    log_warn "File key ${key_file} tidak ditemukan. Silakan unseal ${container} secara manual."
    return 1
  fi

  log_info "Melakukan unseal pada ${BOLD}${container}${NC}..."
  local applied=0
  local threshold=3
  while IFS= read -r key; do
    [[ -z "$key" ]] && continue
    docker exec "$container" vault operator unseal "$key" >/dev/null
    applied=$((applied + 1))

    sealed="$(get_vault_field "$container" "Sealed")"
    if [[ "$sealed" == "false" ]]; then
      log_ok "${container} berhasil di-unseal (${applied} key digunakan)."
      return 0
    fi

    # Setelah mencapai threshold (3 key), tunggu sinkronisasi Raft retry_join selesai
    if [[ $applied -ge $threshold ]]; then
      local wait_unseal=0
      while [[ $wait_unseal -lt 15 ]]; do
        sleep 1
        sealed="$(get_vault_field "$container" "Sealed")"
        if [[ "$sealed" == "false" ]]; then
          log_ok "${container} berhasil di-unseal (${applied} key digunakan)."
          return 0
        fi
        wait_unseal=$((wait_unseal + 1))
      done
    fi
  done < <(extract_unseal_keys "$key_file")

  log_error "Gagal unseal ${container}. Pastikan unseal keys sesuai."
  return 1
}

# Auto-init dan unseal untuk Single Node
bootstrap_single() {
  local key_file="$KEYS_DIR/vault-single-keys.txt"
  mkdir -p "$KEYS_DIR"

  wait_for_vault "vault-single"
  local initialized
  initialized="$(get_vault_field "vault-single" "Initialized")"

  if [[ "$initialized" == "false" ]]; then
    log_info "Menginisialisasi Vault Single Node (5 key shares, 3 key threshold)..."
    docker exec vault-single vault operator init -key-shares=5 -key-threshold=3 > "$key_file"
    chmod 600 "$key_file"
    log_ok "Inisialisasi selesai! Kunci & Root Token disimpan di: ${CYAN}${key_file}${NC}"
  else
    log_info "Vault Single Node sudah pernah diinisialisasi sebelumnya."
  fi

  unseal_node "vault-single" "$key_file"
}

# Auto-init, Raft join, dan unseal untuk Multi Node (3 Node)
bootstrap_multi() {
  local key_file="$KEYS_DIR/vault-multi-keys.txt"
  mkdir -p "$KEYS_DIR"

  wait_for_vault "vault-1"
  wait_for_vault "vault-2"
  wait_for_vault "vault-3"

  local init1
  init1="$(get_vault_field "vault-1" "Initialized")"

  if [[ "$init1" == "false" ]]; then
    log_info "Menginisialisasi cluster Raft pada ${BOLD}vault-1${NC} (5 key shares, 3 key threshold)..."
    docker exec vault-1 vault operator init -key-shares=5 -key-threshold=3 > "$key_file"
    chmod 600 "$key_file"
    log_ok "Inisialisasi cluster selesai! Kunci & Root Token disimpan di: ${CYAN}${key_file}${NC}"
  else
    log_info "Cluster Vault Multi Node sudah pernah diinisialisasi sebelumnya."
  fi

  # Unseal vault-1 dulu agar menjadi Active Leader
  unseal_node "vault-1" "$key_file"

  log_info "Menunggu vault-1 menjadi Active Leader..."
  local wait_leader=0
  while [[ $wait_leader -lt 20 ]]; do
    local ha_mode
    ha_mode="$(get_vault_field "vault-1" "HA")"
    local status_out
    status_out="$(docker exec vault-1 vault status 2>/dev/null || true)"
    if echo "$status_out" | grep -qE 'HA Mode[[:space:]]+active'; then
      log_ok "vault-1 aktif sebagai Raft Leader."
      break
    fi
    sleep 1
    wait_leader=$((wait_leader + 1))
  done

  # Join & unseal vault-2 dan vault-3
  for node in vault-2 vault-3; do
    local node_init
    node_init="$(get_vault_field "$node" "Initialized")"
    if [[ "$node_init" == "false" ]]; then
      log_info "Menggabungkan ${BOLD}${node}${NC} ke Raft cluster (leader: http://vault-1:8200)..."
      docker exec "$node" vault operator raft join "http://vault-1:8200" >/dev/null 2>&1 || true
      sleep 2
    fi
    unseal_node "$node" "$key_file"
  done

  # Tunggu sebentar agar Raft peers & HAProxy health check sinkron
  sleep 3

  if [[ -f "$key_file" ]]; then
    local root_token
    root_token="$(extract_root_token "$key_file")"
    if [[ -n "$root_token" ]]; then
      echo ""
      log_info "Daftar Raft Cluster Peers:"
      docker exec -e "VAULT_TOKEN=${root_token}" vault-1 vault operator raft list-peers || true
    fi
  fi
}

print_summary() {
  local mode="$1"
  local host_ip="$2"
  local key_file=""
  [[ "$mode" == "single" ]] && key_file="$KEYS_DIR/vault-single-keys.txt"
  [[ "$mode" == "multi" ]]  && key_file="$KEYS_DIR/vault-multi-keys.txt"

  echo ""
  echo -e "${GREEN}=========================================================================${NC}"
  if [[ "$mode" == "single" ]]; then
    echo -e "${BOLD}  HashiCorp Vault v${VAULT_VERSION} (SINGLE NODE) Berhasil Dijalankan!${NC}"
  else
    echo -e "${BOLD}  HashiCorp Vault v${VAULT_VERSION} (MULTI NODE - 3 NODE HA) Berhasil Dijalankan!${NC}"
  fi
  echo -e "${GREEN}=========================================================================${NC}"
  echo ""
  echo -e "${BOLD}Akses Web UI (GUI) & API:${NC}"
  echo -e "  • Lokal       : ${CYAN}http://127.0.0.1:${VAULT_API_PORT}/ui${NC}"
  echo -e "  • Host Lain   : ${CYAN}http://${host_ip}:${VAULT_API_PORT}/ui${NC}"

  if [[ "$mode" == "multi" ]]; then
    echo ""
    echo -e "${BOLD}Akses Langsung Per Node & Load Balancer (Multi Node):${NC}"
    echo -e "  • Entrypoint HAProxy : ${CYAN}http://${host_ip}:${VAULT_API_PORT}${NC}  (otomatis ke Active Leader)"
    echo -e "  • HAProxy Stats UI   : ${CYAN}http://${host_ip}:${HAPROXY_STATS_PORT}/stats${NC}"
    echo -e "  • Vault Node 1       : ${CYAN}http://${host_ip}:${VAULT_NODE1_PORT}/ui${NC}"
    echo -e "  • Vault Node 2       : ${CYAN}http://${host_ip}:${VAULT_NODE2_PORT}/ui${NC}"
    echo -e "  • Vault Node 3       : ${CYAN}http://${host_ip}:${VAULT_NODE3_PORT}/ui${NC}"
  fi

  echo ""
  echo -e "${BOLD}Akses via Vault CLI dari Host Lain:${NC}"
  echo -e "  export VAULT_ADDR='http://${host_ip}:${VAULT_API_PORT}'"
  echo -e "  vault status"

  if [[ -f "$key_file" ]]; then
    local root_token
    root_token="$(extract_root_token "$key_file")"
    echo ""
    echo -e "${BOLD}Informasi Kredensial Simulasi:${NC}"
    echo -e "  • File Keys   : ${YELLOW}${key_file}${NC}"
    echo -e "  • Root Token  : ${YELLOW}${root_token}${NC}"
    echo -e "  ${RED}PERINGATAN: Jangan simpan file keys di server produksi!${NC}"
  else
    echo ""
    echo -e "${YELLOW}Catatan:${NC} Vault belum di-init/unseal otomatis."
    if [[ "$mode" == "single" ]]; then
      echo -e "  Buka ${CYAN}http://${host_ip}:${VAULT_API_PORT}/ui${NC} untuk inisialisasi via GUI,"
      echo -e "  atau jalankan: ${BOLD}./start.sh single --auto-init${NC}"
    else
      echo -e "  Buka ${CYAN}http://${host_ip}:${VAULT_NODE1_PORT}/ui${NC} untuk inisialisasi vault-1,"
      echo -e "  atau jalankan: ${BOLD}./start.sh multi --auto-init${NC}"
    fi
  fi
  echo -e "${GREEN}=========================================================================${NC}"
}

# =============================================================================
# Main Execution
# =============================================================================
check_dependencies

# Menu interaktif jika MODE belum dipilih lewat argumen
if [[ -z "$MODE" ]]; then
  echo -e "${CYAN}==================================================${NC}"
  echo -e "${BOLD}   HashiCorp Vault Docker Compose Simulator${NC}"
  echo -e "${CYAN}==================================================${NC}"
  echo "Pilih arsitektur Vault yang ingin dijalankan:"
  echo ""
  echo -e "  ${BOLD}1)${NC} Vault Single Node  (1 Node - Raft Storage)"
  echo -e "  ${BOLD}2)${NC} Vault Multi Node   (3 Node HA Raft Cluster + HAProxy)"
  echo -e "  ${BOLD}3)${NC} Keluar"
  echo ""
  read -rp "Masukkan pilihan [1-3]: " choice
  case "$choice" in
    1) MODE="single" ;;
    2) MODE="multi" ;;
    3) echo "Dibatalkan."; exit 0 ;;
    *) log_error "Pilihan tidak valid."; exit 1 ;;
  esac
fi

DETECTED_IP="$(detect_host_ip)"
export VAULT_HOST_IP="$DETECTED_IP"
export VAULT_VERSION HAPROXY_VERSION VAULT_API_PORT VAULT_NODE1_PORT VAULT_NODE2_PORT VAULT_NODE3_PORT HAPROXY_STATS_PORT

# Tanya opsi auto-init jika belum ditentukan via flag & berjalan di terminal interaktif
if [[ -z "$AUTO_INIT" && -t 0 ]]; then
  echo ""
  read -rp "Apakah ingin auto-init & auto-unseal Vault sekarang? [Y/n]: " init_ans
  case "${init_ans:-Y}" in
    [Yy]*) AUTO_INIT="yes" ;;
    *)     AUTO_INIT="no" ;;
  esac
fi

echo ""
log_info "Mode dipilih      : ${BOLD}${MODE}${NC}"
log_info "Versi Vault       : ${BOLD}${VAULT_VERSION}${NC}"
log_info "Host IP (remote)  : ${BOLD}${VAULT_HOST_IP}${NC}"

check_and_stop_other_mode "$MODE"

if [[ "$MODE" == "single" ]]; then
  log_info "Menjalankan Docker Compose (Single Node)..."
  docker compose -f docker-compose.single.yml up -d
  if [[ "$AUTO_INIT" == "yes" ]]; then
    bootstrap_single
  fi
elif [[ "$MODE" == "multi" ]]; then
  log_info "Menjalankan Docker Compose (Multi Node: 3 Vault + HAProxy)..."
  docker compose -f docker-compose.multi.yml up -d
  if [[ "$AUTO_INIT" == "yes" ]]; then
    bootstrap_multi
  fi
fi

print_summary "$MODE" "$VAULT_HOST_IP"
