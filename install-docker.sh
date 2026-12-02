#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# Universal Linux Docker & Docker Compose Checker + Installer
# =============================================================================
# Mendukung semua distro Linux utama:
#   - Debian / Ubuntu / Linux Mint / Pop!_OS / Kali / Raspbian (APT + Official Docker Repo)
#   - RHEL / CentOS / Rocky / AlmaLinux / Oracle Linux (DNF/YUM + Official Docker Repo)
#   - Fedora (DNF + Official Docker Repo)
#   - Amazon Linux 2 / 2023 (DNF/YUM + Official Compose Plugin)
#   - openSUSE / SLES (Zypper)
#   - Arch Linux / Manjaro / EndeavourOS (Pacman)
#   - Alpine Linux (APK + OpenRC)
#   - Distro Linux lainnya (Fallback official https://get.docker.com)
#
# Dapat dijalankan langsung dari lokal maupun via curl dari repo:
#   curl -fsSL https://raw.githubusercontent.com/andonebekasi/vault/main/install-docker.sh | bash
#   curl -fsSL https://raw.githubusercontent.com/andonebekasi/vault/main/install-docker.sh | bash -s -- --yes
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

CHECK_ONLY="false"
AUTO_YES="false"
SKIP_GROUP="false"
SUDO=""

OS_ID=""
OS_ID_LIKE=""
OS_VERSION_ID=""
OS_VERSION_CODENAME=""
UBUNTU_CODENAME=""
DEBIAN_CODENAME=""
OS_PRETTY_NAME="Unknown Linux"
PKG_MGR=""
ARCH_RAW=""
ARCH_COMPOSE=""

log_info()  { echo -e "${BLUE}[INFO]${NC}  $*"; }
log_ok()    { echo -e "${GREEN}[OK]${NC}    $*"; }
log_warn()  { echo -e "${YELLOW}[WARN]${NC}  $*"; }
log_error() { echo -e "${RED}[ERROR]${NC} $*" >&2; }

usage() {
  cat <<EOF
${BOLD}Penggunaan:${NC}
  ./install-docker.sh [opsi]
  curl -fsSL <RAW_URL>/install-docker.sh | bash -s -- [opsi]

${BOLD}Opsi:${NC}
  -c, --check-only    Hanya cek status curl, Docker, dan Docker Compose tanpa install
  -y, --yes           Otomatis setuju install tanpa konfirmasi interaktif
      --skip-group    Lewati penambahan user saat ini ke grup 'docker'
  -h, --help          Tampilkan bantuan ini

${BOLD}Contoh:${NC}
  ./install-docker.sh
  ./install-docker.sh --check-only
  ./install-docker.sh --yes
  curl -fsSL https://raw.githubusercontent.com/andonebekasi/vault/main/install-docker.sh | bash
EOF
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -c|--check-only)
        CHECK_ONLY="true"
        shift
        ;;
      -y|--yes)
        AUTO_YES="true"
        shift
        ;;
      --skip-group)
        SKIP_GROUP="true"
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

  # Jika dijalankan lewat pipe (mis. curl ... | bash), aktifkan mode non-interaktif
  if [[ ! -t 0 ]]; then
    AUTO_YES="true"
  fi
}

setup_privilege() {
  if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
    SUDO=""
  elif command -v sudo >/dev/null 2>&1; then
    SUDO="sudo"
  elif command -v doas >/dev/null 2>&1; then
    SUDO="doas"
  else
    log_error "Script ini memerlukan akses root (jalankan sebagai root atau install 'sudo')."
    exit 1
  fi
}

detect_system() {
  local kernel
  kernel="$(uname -s)"
  if [[ "$kernel" != "Linux" ]]; then
    log_error "OS terdeteksi: ${kernel}. Script ini hanya mendukung sistem operasi Linux."
    exit 1
  fi

  ARCH_RAW="$(uname -m)"
  case "$ARCH_RAW" in
    x86_64|amd64)   ARCH_COMPOSE="x86_64" ;;
    aarch64|arm64)  ARCH_COMPOSE="aarch64" ;;
    armv7l|armhf)   ARCH_COMPOSE="armv7" ;;
    armv6l)         ARCH_COMPOSE="armv6" ;;
    ppc64le)        ARCH_COMPOSE="ppc64le" ;;
    s390x)          ARCH_COMPOSE="s390x" ;;
    riscv64)        ARCH_COMPOSE="riscv64" ;;
    *)              ARCH_COMPOSE="$ARCH_RAW" ;;
  esac

  if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    source /etc/os-release
    OS_ID="${ID:-unknown}"
    OS_ID="${OS_ID,,}"
    OS_ID_LIKE="${ID_LIKE:-}"
    OS_ID_LIKE="${OS_ID_LIKE,,}"
    OS_VERSION_ID="${VERSION_ID:-}"
    OS_VERSION_CODENAME="${VERSION_CODENAME:-}"
    UBUNTU_CODENAME="${UBUNTU_CODENAME:-}"
    DEBIAN_CODENAME="${DEBIAN_CODENAME:-}"
    OS_PRETTY_NAME="${PRETTY_NAME:-$OS_ID}"
  else
    OS_ID="unknown"
    OS_PRETTY_NAME="Linux (tanpa /etc/os-release)"
  fi

  if command -v apt-get >/dev/null 2>&1; then
    PKG_MGR="apt"
  elif command -v dnf >/dev/null 2>&1; then
    PKG_MGR="dnf"
  elif command -v yum >/dev/null 2>&1; then
    PKG_MGR="yum"
  elif command -v zypper >/dev/null 2>&1; then
    PKG_MGR="zypper"
  elif command -v pacman >/dev/null 2>&1; then
    PKG_MGR="pacman"
  elif command -v apk >/dev/null 2>&1; then
    PKG_MGR="apk"
  else
    PKG_MGR="unknown"
  fi
}

has_curl() {
  command -v curl >/dev/null 2>&1
}

has_docker() {
  command -v docker >/dev/null 2>&1
}

has_docker_compose() {
  has_docker && docker compose version >/dev/null 2>&1
}

has_legacy_compose() {
  command -v docker-compose >/dev/null 2>&1
}

is_daemon_running() {
  if ! has_docker; then
    return 1
  fi
  if docker info >/dev/null 2>&1; then
    return 0
  fi
  if [[ -n "$SUDO" ]] && $SUDO docker info >/dev/null 2>&1; then
    return 0
  fi
  return 1
}

print_status() {
  echo -e "\n${CYAN}${BOLD}=== Pemeriksaan Lingkungan Linux & Docker ===${NC}"
  log_info "OS            : ${OS_PRETTY_NAME} (id=${OS_ID}, arch=${ARCH_RAW}, pkg=${PKG_MGR})"

  if has_curl; then
    log_ok   "curl          : Terpasang ($(curl --version | head -n 1 | awk '{print $1, $2}'))"
  else
    log_warn "curl          : Belum terpasang"
  fi

  if has_docker; then
    log_ok   "Docker Engine : Terpasang ($(docker --version))"
  else
    log_warn "Docker Engine : Belum terpasang"
  fi

  if has_docker_compose; then
    log_ok   "Docker Compose: Terpasang ($(docker compose version))"
  elif has_legacy_compose; then
    log_warn "Docker Compose: Hanya versi lama 'docker-compose' ($(docker-compose --version)); plugin v2 'docker compose' belum terpasang"
  else
    log_warn "Docker Compose: Belum terpasang"
  fi

  if has_docker; then
    if is_daemon_running; then
      log_ok   "Docker Daemon : Berjalan"
    else
      log_warn "Docker Daemon : Tidak berjalan / belum aktif"
    fi
  fi
  echo ""
}

ensure_curl() {
  if has_curl; then
    return 0
  fi

  log_info "Menginstall 'curl' dan 'ca-certificates' dari repository OS (${PKG_MGR})..."
  case "$PKG_MGR" in
    apt)
      $SUDO env DEBIAN_FRONTEND=noninteractive apt-get update -y
      $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y ca-certificates curl
      ;;
    dnf)
      $SUDO dnf install -y ca-certificates curl
      ;;
    yum)
      $SUDO yum install -y ca-certificates curl
      ;;
    zypper)
      $SUDO zypper --non-interactive refresh
      $SUDO zypper --non-interactive install ca-certificates curl
      ;;
    pacman)
      $SUDO pacman -Sy --noconfirm --needed ca-certificates curl
      ;;
    apk)
      $SUDO apk update
      $SUDO apk add --no-cache ca-certificates curl
      ;;
    *)
      log_error "Package manager tidak dikenali. Silakan install 'curl' secara manual terlebih dahulu."
      exit 1
      ;;
  esac
  log_ok "curl berhasil diinstall."
}

install_docker_apt() {
  local repo_distro=""
  local codename=""

  case "$OS_ID" in
    ubuntu)
      repo_distro="ubuntu"
      codename="${UBUNTU_CODENAME:-$OS_VERSION_CODENAME}"
      ;;
    raspbian)
      repo_distro="raspbian"
      codename="$OS_VERSION_CODENAME"
      ;;
    debian)
      repo_distro="debian"
      codename="${DEBIAN_CODENAME:-$OS_VERSION_CODENAME}"
      ;;
    kali)
      repo_distro="debian"
      codename="bookworm"
      ;;
    *)
      if [[ -n "$UBUNTU_CODENAME" ]] || [[ "$OS_ID_LIKE" == *"ubuntu"* ]]; then
        repo_distro="ubuntu"
        codename="${UBUNTU_CODENAME:-$OS_VERSION_CODENAME}"
      else
        repo_distro="debian"
        codename="${DEBIAN_CODENAME:-$OS_VERSION_CODENAME}"
      fi
      ;;
  esac

  if [[ -z "$codename" ]] && command -v lsb_release >/dev/null 2>&1; then
    codename="$(lsb_release -cs)"
  fi

  log_info "Memeriksa ketersediaan official Docker APT repo (${repo_distro}/${codename})..."
  if [[ -z "$codename" ]] || ! curl -fsI "https://download.docker.com/linux/${repo_distro}/dists/${codename}/Release" >/dev/null 2>&1; then
    log_warn "Codename '${codename:-kosong}' tidak tersedia di repo APT resmi Docker. Beralih ke installer resmi get.docker.com..."
    install_docker_convenience_script
    return 0
  fi

  log_info "Membersihkan paket Docker lama yang berpotensi bentrok (jika ada)..."
  for pkg in docker.io docker-doc docker-compose docker-compose-v2 podman-docker containerd runc; do
    if dpkg -s "$pkg" >/dev/null 2>&1; then
      $SUDO env DEBIAN_FRONTEND=noninteractive apt-get remove -y "$pkg" || true
    fi
  done

  log_info "Menambahkan GPG key & repository resmi Docker (${repo_distro} ${codename}) via curl..."
  $SUDO env DEBIAN_FRONTEND=noninteractive apt-get update -y
  $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y ca-certificates curl gnupg
  $SUDO install -m 0755 -d /etc/apt/keyrings
  $SUDO curl -fsSL "https://download.docker.com/linux/${repo_distro}/gpg" -o /etc/apt/keyrings/docker.asc
  $SUDO chmod a+r /etc/apt/keyrings/docker.asc

  local dpkg_arch
  dpkg_arch="$(dpkg --print-architecture)"
  echo "deb [arch=${dpkg_arch} signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/${repo_distro} ${codename} stable" \
    | $SUDO tee /etc/apt/sources.list.d/docker.list >/dev/null

  log_info "Menginstall Docker Engine & Docker Compose plugin dari repo resmi..."
  $SUDO env DEBIAN_FRONTEND=noninteractive apt-get update -y
  $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y \
    docker-ce \
    docker-ce-cli \
    containerd.io \
    docker-buildx-plugin \
    docker-compose-plugin
}

install_docker_rpm() {
  local repo_url=""
  local rpm_mgr="$PKG_MGR"

  if [[ "$OS_ID" == "amzn" ]]; then
    log_info "Terdeteksi Amazon Linux (${OS_VERSION_ID}). Menginstall Docker dari repo Amazon Linux..."
    if [[ "$rpm_mgr" == "dnf" ]]; then
      $SUDO dnf install -y docker
    elif command -v amazon-linux-extras >/dev/null 2>&1; then
      $SUDO amazon-linux-extras install -y docker
    else
      $SUDO yum install -y docker
    fi
    return 0
  fi

  case "$OS_ID" in
    fedora)
      repo_url="https://download.docker.com/linux/fedora/docker-ce.repo"
      ;;
    rhel)
      repo_url="https://download.docker.com/linux/rhel/docker-ce.repo"
      ;;
    *)
      # CentOS, Rocky Linux, AlmaLinux, Oracle Linux, CentOS Stream, dll.
      repo_url="https://download.docker.com/linux/centos/docker-ce.repo"
      ;;
  esac

  log_info "Menambahkan repository resmi Docker (${repo_url}) via curl..."
  $SUDO curl -fsSL "$repo_url" -o /etc/yum.repos.d/docker-ce.repo

  log_info "Menginstall Docker Engine & Docker Compose plugin via ${rpm_mgr}..."
  if [[ "$rpm_mgr" == "dnf" ]]; then
    if ! $SUDO dnf install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin; then
      log_warn "Mencoba ulang dengan --allowerasing (mengatasi konflik paket seperti podman/runc)..."
      $SUDO dnf install -y --allowerasing docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
    fi
  else
    $SUDO yum install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  fi
}

install_docker_suse() {
  log_info "Menginstall Docker & Docker Compose dari repository openSUSE/SLES..."
  $SUDO zypper --non-interactive refresh
  $SUDO zypper --non-interactive install docker docker-compose || \
    $SUDO zypper --non-interactive install docker
}

install_docker_arch() {
  log_info "Menginstall Docker & Docker Compose dari repository Arch Linux..."
  $SUDO pacman -Sy --noconfirm --needed docker docker-compose docker-buildx
}

install_docker_alpine() {
  log_info "Menginstall Docker & Docker Compose dari repository Alpine Linux..."
  $SUDO apk update
  $SUDO apk add --no-cache docker docker-cli-compose docker-cli-buildx
}

install_docker_convenience_script() {
  log_info "Menjalankan official Docker convenience script (https://get.docker.com) via curl..."
  curl -fsSL https://get.docker.com | $SUDO sh
}

install_docker_engine() {
  case "$PKG_MGR" in
    apt)
      install_docker_apt
      ;;
    dnf|yum)
      install_docker_rpm
      ;;
    zypper)
      install_docker_suse
      ;;
    pacman)
      install_docker_arch
      ;;
    apk)
      install_docker_alpine
      ;;
    *)
      log_warn "Distro '${OS_ID}' tidak memiliki handler spesifik. Menggunakan official script get.docker.com..."
      install_docker_convenience_script
      ;;
  esac
}

install_compose_plugin_fallback() {
  if has_docker_compose; then
    return 0
  fi

  log_info "Plugin 'docker compose' belum tersedia. Menginstall Docker Compose v2 dari repo/release resmi via curl..."

  # Coba install via package manager jika repo sudah mendukung
  case "$PKG_MGR" in
    apt)
      $SUDO env DEBIAN_FRONTEND=noninteractive apt-get update -y >/dev/null 2>&1 || true
      $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y docker-compose-plugin >/dev/null 2>&1 || true
      ;;
    dnf)
      $SUDO dnf install -y docker-compose-plugin >/dev/null 2>&1 || true
      ;;
    yum)
      $SUDO yum install -y docker-compose-plugin >/dev/null 2>&1 || true
      ;;
    pacman)
      $SUDO pacman -Sy --noconfirm --needed docker-compose >/dev/null 2>&1 || true
      ;;
    apk)
      $SUDO apk add --no-cache docker-cli-compose >/dev/null 2>&1 || true
      ;;
  esac

  if has_docker_compose; then
    log_ok "Docker Compose plugin berhasil dipasang dari package manager."
    return 0
  fi

  # Fallback universal: unduh binary resmi Docker Compose v2 dari GitHub Releases
  local plugin_dir="/usr/local/lib/docker/cli-plugins"
  local plugin_bin="${plugin_dir}/docker-compose"
  local download_url="https://github.com/docker/compose/releases/latest/download/docker-compose-linux-${ARCH_COMPOSE}"

  log_info "Mengunduh Docker Compose v2 plugin untuk arsitektur ${ARCH_COMPOSE}..."
  $SUDO mkdir -p "$plugin_dir"
  $SUDO curl -fsSL "$download_url" -o "$plugin_bin"
  $SUDO chmod +x "$plugin_bin"

  if has_docker_compose; then
    log_ok "Docker Compose plugin berhasil dipasang di ${plugin_bin}."
  else
    log_error "Gagal memverifikasi Docker Compose plugin setelah instalasi."
    exit 1
  fi
}

enable_and_start_docker() {
  if is_daemon_running; then
    log_ok "Docker daemon sudah berjalan."
    return 0
  fi

  log_info "Mengaktifkan dan menjalankan layanan Docker..."
  if command -v systemctl >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
    $SUDO systemctl enable containerd >/dev/null 2>&1 || true
    $SUDO systemctl enable --now docker
  elif command -v rc-service >/dev/null 2>&1; then
    $SUDO rc-update add docker default >/dev/null 2>&1 || true
    $SUDO rc-service docker start
  elif command -v service >/dev/null 2>&1; then
    $SUDO service docker start
  else
    log_warn "Init system tidak terdeteksi (mis. container/WSL tanpa systemd). Jalankan 'dockerd' secara manual jika diperlukan."
    return 0
  fi

  if is_daemon_running; then
    log_ok "Docker daemon berhasil dijalankan."
  else
    log_warn "Docker daemon belum merespons. Cek status service dengan 'systemctl status docker'."
  fi
}

configure_docker_group() {
  if [[ "$SKIP_GROUP" == "true" ]]; then
    return 0
  fi

  local target_user="${SUDO_USER:-${USER:-}}"
  if [[ -z "$target_user" || "$target_user" == "root" ]]; then
    return 0
  fi
  if ! id "$target_user" >/dev/null 2>&1; then
    return 0
  fi

  if ! getent group docker >/dev/null 2>&1; then
    if command -v groupadd >/dev/null 2>&1; then
      $SUDO groupadd docker || true
    elif command -v addgroup >/dev/null 2>&1; then
      $SUDO addgroup docker || true
    fi
  fi

  if id -nG "$target_user" | grep -qw docker; then
    log_ok "User '${target_user}' sudah tergabung dalam grup 'docker'."
    return 0
  fi

  log_info "Menambahkan user '${target_user}' ke grup 'docker' agar bisa menjalankan Docker tanpa sudo..."
  if command -v usermod >/dev/null 2>&1; then
    $SUDO usermod -aG docker "$target_user"
  elif command -v addgroup >/dev/null 2>&1; then
    $SUDO addgroup "$target_user" docker
  fi
  log_warn "User '${target_user}' ditambahkan ke grup 'docker'. Jalankan 'newgrp docker' atau login ulang agar izin langsung aktif."
}

main() {
  parse_args "$@"
  detect_system
  print_status

  local need_docker="false"
  local need_compose="false"

  has_docker || need_docker="true"
  has_docker_compose || need_compose="true"

  if [[ "$CHECK_ONLY" == "true" ]]; then
    if [[ "$need_docker" == "false" && "$need_compose" == "false" ]]; then
      log_ok "Docker dan Docker Compose sudah terpasang lengkap."
      exit 0
    else
      log_error "Docker dan/atau Docker Compose belum lengkap."
      exit 1
    fi
  fi

  if [[ "$need_docker" == "false" && "$need_compose" == "false" ]]; then
    log_ok "Docker dan Docker Compose sudah terpasang. Tidak perlu instalasi ulang."
    if ! is_daemon_running; then
      setup_privilege
      enable_and_start_docker
      configure_docker_group
    fi
    exit 0
  fi

  if [[ "$AUTO_YES" != "true" ]]; then
    echo -e "${YELLOW}Komponen yang akan diinstall:${NC}"
    has_curl || echo "  - curl (dari repo OS)"
    [[ "$need_docker" == "true" ]] && echo "  - Docker Engine (dari repo resmi)"
    [[ "$need_compose" == "true" ]] && echo "  - Docker Compose v2 Plugin"
    echo ""
    read -r -p "Lanjutkan instalasi? [Y/n]: " confirm
    confirm="${confirm:-Y}"
    if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
      log_info "Instalasi dibatalkan oleh pengguna."
      exit 0
    fi
  fi

  setup_privilege
  ensure_curl

  if [[ "$need_docker" == "true" ]]; then
    install_docker_engine
  fi

  if ! has_docker_compose; then
    install_compose_plugin_fallback
  fi

  enable_and_start_docker
  configure_docker_group

  echo -e "\n${GREEN}${BOLD}=== Verifikasi Akhir ===${NC}"
  log_ok "Docker Engine : $(docker --version)"
  log_ok "Docker Compose: $(docker compose version)"
  if is_daemon_running; then
    log_ok "Docker Daemon : Aktif dan siap digunakan."
  else
    log_warn "Docker Daemon : Belum berjalan / butuh login ulang untuk akses tanpa sudo."
  fi
}

main "$@"
