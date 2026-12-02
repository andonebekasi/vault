#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# HashiCorp Vault One-Line Installer (Single Node & Multi Node 3-Node HA)
# =============================================================================
# Mengunduh file konfigurasi & script dari repository GitHub, memastikan Docker
# & Docker Compose terpasang, lalu menjalankan Vault (Single atau Multi Node).
#
# Jalankan langsung via curl dari repository (tanpa clone):
#   Single Node :
#     curl -fsSL https://raw.githubusercontent.com/andonebekasi/vault/main/install.sh | bash -s -- single
#
#   Multi Node (3 Node HA + HAProxy) :
#     curl -fsSL https://raw.githubusercontent.com/andonebekasi/vault/main/install.sh | bash -s -- multi
# =============================================================================

# Warna output (nonaktifkan jika bukan terminal)
if [[ -t 1 ]]; then
  RED=$'\033[0;31m'
  GREEN=$'\033[0;32m'
  YELLOW=$'\033[1;33m'
  BLUE=$'\033[0;34m'
  CYAN=$'\033[0;36m'
  BOLD=$'\033[1m'
  NC=$'\033[0m'
else
  RED='' GREEN='' YELLOW='' BLUE='' CYAN='' BOLD='' NC=''
fi

REPO="${VAULT_REPO:-andonebekasi/vault}"
REF="${VAULT_REPO_BRANCH:-main}"
INSTALL_DIR="${VAULT_INSTALL_DIR:-}"
INSTALL_DIR_EXPLICIT="false"

MODE=""
AUTO_INIT=""
HOST_IP=""
SKIP_DOCKER="false"
DOWNLOAD_ONLY="false"
SUDO=""

# Daftar file yang diunduh dari repository
REPO_FILES=(
  ".env.example"
  ".gitignore"
  "docker-compose.single.yml"
  "docker-compose.multi.yml"
  "config/single/vault.hcl"
  "config/multi/vault-1.hcl"
  "config/multi/vault-2.hcl"
  "config/multi/vault-3.hcl"
  "config/multi/haproxy.cfg"
  "install-docker.sh"
  "start.sh"
  "stop.sh"
)

log_info()  { echo -e "${BLUE}[INFO]${NC}  $*"; }
log_ok()    { echo -e "${GREEN}[OK]${NC}    $*"; }
log_warn()  { echo -e "${YELLOW}[WARN]${NC}  $*"; }
log_error() { echo -e "${RED}[ERROR]${NC} $*" >&2; }

usage() {
  cat <<EOF
${BOLD}Penggunaan:${NC}
  curl -fsSL https://raw.githubusercontent.com/${REPO}/${REF}/install.sh | bash -s -- <mode> [opsi]
  ./install.sh [mode] [opsi]

${BOLD}Mode:${NC}
  single              Install & jalankan Vault Single Node (1 Node - Raft Storage)
  multi               Install & jalankan Vault Multi Node HA (3 Node Raft + HAProxy)
  (tanpa argumen)     Buka menu interaktif (hanya jika dijalankan di terminal interaktif)

${BOLD}Opsi:${NC}
  -d, --dir <DIR>     Direktori instalasi tujuan (default: ./vault)
      --host-ip <IP>  Tentukan IP/hostname server untuk akses dari host lain
      --auto-init     Otomatis init, join Raft (multi), & unseal (default via curl)
      --no-init       Jalankan tanpa auto-init (untuk init & unseal manual via UI/CLI)
      --skip-docker   Lewati pengecekan & instalasi otomatis Docker
      --download-only Hanya unduh file konfigurasi & script tanpa menjalankan Vault
      --branch <REF>  Branch/tag GitHub repo (default: ${REF})
      --repo <O/R>    Override GitHub repository (default: ${REPO})
  -h, --help          Tampilkan bantuan ini

${BOLD}Contoh via curl (Single Node & Multi Node):${NC}
  # Install & jalankan Vault Single Node (otomatis init + unseal)
  curl -fsSL https://raw.githubusercontent.com/${REPO}/${REF}/install.sh | bash -s -- single

  # Install & jalankan Vault Multi Node 3-Node HA (otomatis init + join + unseal)
  curl -fsSL https://raw.githubusercontent.com/${REPO}/${REF}/install.sh | bash -s -- multi

  # Tentukan direktori instalasi & IP server tertentu
  curl -fsSL https://raw.githubusercontent.com/${REPO}/${REF}/install.sh | bash -s -- multi --dir /opt/vault --host-ip 192.168.1.50

  # Install tanpa auto-init (latihan init & unseal manual)
  curl -fsSL https://raw.githubusercontent.com/${REPO}/${REF}/install.sh | bash -s -- single --no-init
EOF
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      single|multi)
        MODE="$1"
        shift
        ;;
      -d|--dir)
        [[ $# -lt 2 ]] && { log_error "Opsi $1 membutuhkan path direktori."; exit 1; }
        INSTALL_DIR="$2"
        INSTALL_DIR_EXPLICIT="true"
        shift 2
        ;;
      --host-ip)
        [[ $# -lt 2 ]] && { log_error "Opsi --host-ip membutuhkan nilai IP/hostname."; exit 1; }
        HOST_IP="$2"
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
      --skip-docker)
        SKIP_DOCKER="true"
        shift
        ;;
      --download-only)
        DOWNLOAD_ONLY="true"
        shift
        ;;
      --branch|--ref)
        [[ $# -lt 2 ]] && { log_error "Opsi $1 membutuhkan nama branch/tag."; exit 1; }
        REF="$2"
        shift 2
        ;;
      --repo)
        [[ $# -lt 2 ]] && { log_error "Opsi --repo membutuhkan format owner/repo."; exit 1; }
        REPO="$2"
        shift 2
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        log_error "Argumen tidak dikenal: $1"
        echo ""
        usage
        exit 1
        ;;
    esac
  done
}

detect_sudo() {
  if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
    SUDO=""
  elif command -v sudo >/dev/null 2>&1; then
    SUDO="sudo"
  elif command -v doas >/dev/null 2>&1; then
    SUDO="doas"
  else
    SUDO=""
  fi
}

select_mode_if_needed() {
  if [[ -n "$MODE" || "$DOWNLOAD_ONLY" == "true" ]]; then
    return 0
  fi

  if [[ -t 0 ]]; then
    echo -e "${CYAN}========================================================${NC}"
    echo -e "${BOLD}   HashiCorp Vault Installer (Single / Multi Node HA)${NC}"
    echo -e "${CYAN}========================================================${NC}"
    echo "Pilih arsitektur Vault yang ingin diinstall & dijalankan:"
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
  else
    log_error "Mode belum ditentukan. Pilih 'single' atau 'multi'."
    echo ""
    echo -e "${BOLD}Contoh:${NC}"
    echo "  curl -fsSL https://raw.githubusercontent.com/${REPO}/${REF}/install.sh | bash -s -- single"
    echo "  curl -fsSL https://raw.githubusercontent.com/${REPO}/${REF}/install.sh | bash -s -- multi"
    exit 1
  fi
}

is_running_from_local_repo() {
  local src="${BASH_SOURCE[0]:-}"
  if [[ -n "$src" && -f "$src" ]]; then
    local dir
    dir="$(cd "$(dirname "$src")" && pwd)"
    if [[ -f "$dir/start.sh" && -f "$dir/docker-compose.single.yml" && -f "$dir/docker-compose.multi.yml" ]]; then
      return 0
    fi
  fi
  return 1
}

resolve_install_dir() {
  if [[ "$INSTALL_DIR_EXPLICIT" == "false" && -z "$INSTALL_DIR" ]]; then
    if is_running_from_local_repo; then
      INSTALL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
      return 0
    fi
    INSTALL_DIR="./vault"
  fi

  if [[ ! -d "$INSTALL_DIR" ]]; then
    if ! mkdir -p "$INSTALL_DIR" 2>/dev/null; then
      if [[ -n "$SUDO" ]]; then
        log_info "Membuat direktori ${INSTALL_DIR} menggunakan ${SUDO}..."
        $SUDO mkdir -p "$INSTALL_DIR"
        $SUDO chown "$(id -u):$(id -g)" "$INSTALL_DIR"
      else
        log_error "Gagal membuat direktori instalasi: ${INSTALL_DIR} (izin ditolak)."
        exit 1
      fi
    fi
  elif [[ ! -w "$INSTALL_DIR" ]]; then
    if [[ -n "$SUDO" ]]; then
      log_warn "Direktori ${INSTALL_DIR} tidak dapat ditulis oleh user saat ini. Menyesuaikan kepemilikan..."
      $SUDO chown "$(id -u):$(id -g)" "$INSTALL_DIR"
    else
      log_error "Tidak memiliki izin tulis ke direktori: ${INSTALL_DIR}"
      exit 1
    fi
  fi

  INSTALL_DIR="$(cd "$INSTALL_DIR" && pwd)"
}

download_repo_files() {
  if [[ "$INSTALL_DIR_EXPLICIT" == "false" ]] && is_running_from_local_repo; then
    local local_dir
    local_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    if [[ "$INSTALL_DIR" == "$local_dir" ]]; then
      log_info "Menjalankan dari repository lokal: ${CYAN}${INSTALL_DIR}${NC}"
      return 0
    fi
  fi

  if ! command -v curl >/dev/null 2>&1; then
    log_error "'curl' tidak ditemukan. Install 'curl' terlebih dahulu."
    exit 1
  fi

  local base_url="https://raw.githubusercontent.com/${REPO}/${REF}"
  log_info "Mengunduh konfigurasi & script Vault dari ${CYAN}https://github.com/${REPO}${NC} (branch: ${BOLD}${REF}${NC})"
  log_info "Direktori instalasi: ${CYAN}${INSTALL_DIR}${NC}"

  mkdir -p "$INSTALL_DIR/config/single" "$INSTALL_DIR/config/multi"

  local rel_path target_path tmp_file
  for rel_path in "${REPO_FILES[@]}"; do
    target_path="${INSTALL_DIR}/${rel_path}"
    tmp_file="${target_path}.tmp.$$"
    if ! curl -fsSL "${base_url}/${rel_path}" -o "$tmp_file"; then
      rm -f "$tmp_file"
      log_error "Gagal mengunduh file: ${base_url}/${rel_path}"
      exit 1
    fi
    mv -f "$tmp_file" "$target_path"
  done

  chmod +x \
    "${INSTALL_DIR}/install-docker.sh" \
    "${INSTALL_DIR}/start.sh" \
    "${INSTALL_DIR}/stop.sh"

  log_ok "Semua file berhasil diunduh ke ${CYAN}${INSTALL_DIR}${NC}."
}

ensure_docker_ready() {
  if [[ "$SKIP_DOCKER" == "true" ]]; then
    log_info "Melewati pengecekan otomatis Docker (--skip-docker)."
    return 0
  fi

  local docker_ok="true"
  if ! command -v docker >/dev/null 2>&1; then
    docker_ok="false"
  elif ! docker compose version >/dev/null 2>&1; then
    docker_ok="false"
  elif ! docker info >/dev/null 2>&1 && { [[ -z "$SUDO" ]] || ! $SUDO docker info >/dev/null 2>&1; }; then
    docker_ok="false"
  fi

  if [[ "$docker_ok" == "true" ]]; then
    log_ok "Docker & Docker Compose sudah tersedia dan aktif."
    return 0
  fi

  log_warn "Docker / Docker Compose belum terpasang atau daemon belum aktif."
  log_info "Menjalankan installer Docker (install-docker.sh --yes)..."
  bash "${INSTALL_DIR}/install-docker.sh" --yes
}

run_vault() {
  local start_args=("$MODE")

  # Default auto-init = yes saat dijalankan via curl (non-interaktif) agar langsung siap pakai
  if [[ -n "$AUTO_INIT" ]]; then
    if [[ "$AUTO_INIT" == "yes" ]]; then
      start_args+=("--auto-init")
    else
      start_args+=("--no-init")
    fi
  elif [[ ! -t 0 ]]; then
    start_args+=("--auto-init")
  fi

  if [[ -n "$HOST_IP" ]]; then
    start_args+=("--host-ip" "$HOST_IP")
  fi

  echo ""
  log_info "Menjalankan Vault mode ${BOLD}${MODE}${NC}..."

  local used_sudo="false"
  if docker info >/dev/null 2>&1; then
    bash "${INSTALL_DIR}/start.sh" "${start_args[@]}"
  elif [[ -n "$SUDO" ]] && $SUDO docker info >/dev/null 2>&1; then
    used_sudo="true"
    log_warn "Sesi terminal saat ini belum memuat grup 'docker'. Menjalankan start.sh dengan ${SUDO}..."
    $SUDO bash "${INSTALL_DIR}/start.sh" "${start_args[@]}"
    # Pastikan direktori keys tetap dimiliki oleh user saat ini
    if [[ -d "${INSTALL_DIR}/keys" ]]; then
      $SUDO chown -R "$(id -u):$(id -g)" "${INSTALL_DIR}/keys"
    fi
  else
    log_error "Tidak dapat terhubung ke Docker daemon. Pastikan Docker berjalan dan user memiliki izin akses."
    exit 1
  fi

  echo ""
  echo -e "${CYAN}-------------------------------------------------------------------------${NC}"
  echo -e "${BOLD}Direktori Proyek Vault:${NC} ${CYAN}${INSTALL_DIR}${NC}"
  echo -e "${BOLD}Perintah Pengelolaan:${NC}"
  echo -e "  cd ${INSTALL_DIR}"
  echo -e "  ./stop.sh ${MODE}            # Hentikan container (data tetap tersimpan)"
  echo -e "  ./stop.sh ${MODE} --clean    # Hentikan & hapus volume data + keys"
  echo -e "  ./start.sh single --auto-init  # Beralih ke Single Node"
  echo -e "  ./start.sh multi --auto-init   # Beralih ke Multi Node (3 Node HA)"
  if [[ "$used_sudo" == "true" ]]; then
    echo ""
    log_warn "Agar perintah 'docker', './start.sh', dan './stop.sh' bisa dijalankan tanpa sudo pada sesi ini, jalankan: newgrp docker"
  fi
  echo -e "${CYAN}-------------------------------------------------------------------------${NC}"
}

main() {
  parse_args "$@"
  detect_sudo
  select_mode_if_needed
  resolve_install_dir
  download_repo_files

  if [[ "$DOWNLOAD_ONLY" == "true" ]]; then
    echo ""
    log_ok "Mode --download-only selesai. Untuk menjalankan Vault:"
    echo "  cd ${INSTALL_DIR}"
    echo "  ./start.sh single --auto-init   # Single Node"
    echo "  ./start.sh multi --auto-init    # Multi Node (3 Node HA)"
    exit 0
  fi

  ensure_docker_ready
  run_vault
}

main "$@"
