#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# HashiCorp Vault Docker Compose Stop Script
# Mendukung penghentian mode: Single Node, Multi Node (3 node), atau Semua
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

KEYS_DIR="$SCRIPT_DIR/keys"
MODE=""
CLEAN_DATA="no"

usage() {
  cat <<EOF
${BOLD}Penggunaan:${NC}
  ./stop.sh [mode] [opsi]

${BOLD}Mode:${NC}
  single              Hentikan Vault Single Node
  multi               Hentikan Vault Multi Node (3 Node + HAProxy)
  all                 Hentikan semua container Vault (Single & Multi)
  (tanpa argumen)     Buka menu interaktif untuk memilih mode

${BOLD}Opsi:${NC}
  --clean, -v         Hapus juga Docker volumes (data Vault) & file keys simulasi
                      (Reset total ke kondisi awal!)
  -h, --help          Tampilkan bantuan ini

${BOLD}Contoh:${NC}
  ./stop.sh
  ./stop.sh single
  ./stop.sh multi --clean
  ./stop.sh all --clean
EOF
}

log_info()  { echo -e "${BLUE}[INFO]${NC}  $*"; }
log_ok()    { echo -e "${GREEN}[OK]${NC}    $*"; }
log_warn()  { echo -e "${YELLOW}[WARN]${NC}  $*"; }
log_error() { echo -e "${RED}[ERROR]${NC} $*"; }

# Parse argumen CLI
while [[ $# -gt 0 ]]; do
  case "$1" in
    single|multi|all)
      MODE="$1"
      shift
      ;;
    --clean|-v)
      CLEAN_DATA="yes"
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

show_running_status() {
  local single_up="Tidak aktif"
  local multi_up="Tidak aktif"

  if docker ps --format '{{.Names}}' 2>/dev/null | grep -qE '^vault-single$'; then
    single_up="${GREEN}Aktif${NC}"
  fi
  if docker ps --format '{{.Names}}' 2>/dev/null | grep -qE '^vault-(1|2|3|haproxy)$'; then
    local running_count
    running_count="$(docker ps --format '{{.Names}}' | grep -cE '^vault-(1|2|3|haproxy)$' || true)"
    multi_up="${GREEN}Aktif (${running_count}/4 container)${NC}"
  fi

  echo -e "Status saat ini:"
  echo -e "  • Single Node : ${single_up}"
  echo -e "  • Multi Node  : ${multi_up}"
}

stop_single() {
  local clean="$1"
  if [[ "$clean" == "yes" ]]; then
    log_warn "Menghentikan Vault Single Node dan MENGHAPUS semua volume data & keys..."
    docker compose -f docker-compose.single.yml down -v --remove-orphans
    rm -f "$KEYS_DIR/vault-single-keys.txt"
    log_ok "Vault Single Node berhasil dihentikan dan di-reset bersih."
  else
    log_info "Menghentikan Vault Single Node (data volume dipertahankan)..."
    docker compose -f docker-compose.single.yml down --remove-orphans
    log_ok "Vault Single Node berhasil dihentikan."
  fi
}

stop_multi() {
  local clean="$1"
  if [[ "$clean" == "yes" ]]; then
    log_warn "Menghentikan Vault Multi Node (3 Node + HAProxy) dan MENGHAPUS semua volume data & keys..."
    docker compose -f docker-compose.multi.yml down -v --remove-orphans
    rm -f "$KEYS_DIR/vault-multi-keys.txt"
    log_ok "Vault Multi Node berhasil dihentikan dan di-reset bersih."
  else
    log_info "Menghentikan Vault Multi Node (data volume dipertahankan)..."
    docker compose -f docker-compose.multi.yml down --remove-orphans
    log_ok "Vault Multi Node berhasil dihentikan."
  fi
}

# Menu interaktif jika MODE belum diberikan
if [[ -z "$MODE" ]]; then
  echo -e "${CYAN}==================================================${NC}"
  echo -e "${BOLD}   Stop HashiCorp Vault Docker Compose${NC}"
  echo -e "${CYAN}==================================================${NC}"
  show_running_status
  echo ""
  echo "Pilih mode Vault yang ingin dihentikan:"
  echo ""
  echo -e "  ${BOLD}1)${NC} Stop Vault Single Node"
  echo -e "  ${BOLD}2)${NC} Stop Vault Multi Node (3 Node + HAProxy)"
  echo -e "  ${BOLD}3)${NC} Stop Semua (Single & Multi)"
  echo -e "  ${BOLD}4)${NC} Keluar"
  echo ""
  read -rp "Masukkan pilihan [1-4]: " choice
  case "$choice" in
    1) MODE="single" ;;
    2) MODE="multi" ;;
    3) MODE="all" ;;
    4) echo "Dibatalkan."; exit 0 ;;
    *) log_error "Pilihan tidak valid."; exit 1 ;;
  esac

  if [[ "$CLEAN_DATA" == "no" && -t 0 ]]; then
    echo ""
    read -rp "Hapus juga data volume & keys (reset total)? [y/N]: " clean_ans
    case "${clean_ans:-N}" in
      [Yy]*) CLEAN_DATA="yes" ;;
      *)     CLEAN_DATA="no" ;;
    esac
  fi
fi

echo ""
case "$MODE" in
  single)
    stop_single "$CLEAN_DATA"
    ;;
  multi)
    stop_multi "$CLEAN_DATA"
    ;;
  all)
    stop_single "$CLEAN_DATA"
    stop_multi "$CLEAN_DATA"
    ;;
esac

if [[ "$CLEAN_DATA" == "yes" && -d "$KEYS_DIR" ]] && [[ -z "$(ls -A "$KEYS_DIR" 2>/dev/null)" ]]; then
  rmdir "$KEYS_DIR" 2>/dev/null || true
fi
