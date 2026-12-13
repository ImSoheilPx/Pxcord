#!/usr/bin/env bash
# =============================================================================
#  Pxcord — ez-mode installer (Linux + Docker)
#
#  One command, fresh server, working Pxcord with HTTPS + voice:
#
#    curl -fsSL https://raw.githubusercontent.com/ImSoheilPx/Pxcord/main/install.sh | sudo bash
#
#  Re-running the same command later UPDATES an existing install (your .env,
#  database and uploads are kept).
#
#  Every prompt can be pre-answered with an environment variable, e.g.:
#
#    curl -fsSL .../install.sh | sudo PXCORD_DOMAIN=chat.example.com PXCORD_YES=1 bash
#
#  Variables:
#    PXCORD_BRANCH        git branch to deploy                (default: main)
#    PXCORD_REPO          git repository                      (default: GitHub repo)
#    PXCORD_DIR           install directory                   (default: /opt/pxcord)
#    PXCORD_MODE          tls | http                          (default: tls)
#    PXCORD_PORT          Pxcord HTTP/WS port                 (default: 8080)
#    PXCORD_DOMAIN        your domain; empty = free <ip>.sslip.io domain
#    LIVEKIT_DOMAIN        voice domain                        (default: lk.<PXCORD_DOMAIN>)
#    PXCORD_ADMIN_USER    first owner account                 (default: admin)
#    PXCORD_ADMIN_PASS    owner password                      (default: random)
#    PXCORD_IMAGE         prebuilt Docker image               (default: <GHCR_MIRROR>/imsoheilpx/pxcord:<branch>)
#    GHCR_MIRROR           GitHub registry host or mirror      (default: ghcr.io; Iran: ghcr-mirror.liara.ir or focker.ir/ghcr.io)
#    PXCORD_BUILD_LOCAL=1 force building from source instead of pulling the prebuilt image
#    DOCKER_MIRROR         Docker Hub mirror, e.g. https://docker.arvancloud.ir
#    PXCORD_SKIP_SWAP=1   don't create a swap file on low-RAM machines
#    PXCORD_YES=1         never ask, use defaults
# =============================================================================
set -Eeuo pipefail

PXCORD_REPO="${PXCORD_REPO:-https://github.com/ImSoheilPx/Pxcord.git}"
PXCORD_BRANCH="${PXCORD_BRANCH:-main}"
PXCORD_DIR="${PXCORD_DIR:-/opt/pxcord}"
PXCORD_MODE="${PXCORD_MODE:-}"
PXCORD_PORT="${PXCORD_PORT:-}"
PXCORD_DOMAIN="${PXCORD_DOMAIN:-}"
LIVEKIT_DOMAIN="${LIVEKIT_DOMAIN:-}"
PXCORD_ADMIN_USER="${PXCORD_ADMIN_USER:-}"
PXCORD_ADMIN_PASS="${PXCORD_ADMIN_PASS:-}"
GHCR_MIRROR="${GHCR_MIRROR:-}"; GHCR_MIRROR="${GHCR_MIRROR#https://}"; GHCR_MIRROR="${GHCR_MIRROR#http://}"; GHCR_MIRROR="${GHCR_MIRROR%/}"
PXCORD_IMAGE_EXPLICIT=0; [ -n "${PXCORD_IMAGE:-}" ] && PXCORD_IMAGE_EXPLICIT=1
PXCORD_IMAGE="${PXCORD_IMAGE:-${GHCR_MIRROR:-ghcr.io}/imsoheilpx/pxcord:${PXCORD_BRANCH}}"
PXCORD_BUILD_LOCAL="${PXCORD_BUILD_LOCAL:-0}"
DOCKER_MIRROR="${DOCKER_MIRROR:-}"
PXCORD_SKIP_SWAP="${PXCORD_SKIP_SWAP:-0}"
PXCORD_YES="${PXCORD_YES:-0}"

# ----------------------------------------------------------------------------- ui
if [ -t 1 ]; then
  C_R=$'\033[31m'; C_G=$'\033[32m'; C_Y=$'\033[33m'; C_B=$'\033[34m'; C_C=$'\033[36m'; C_BOLD=$'\033[1m'; C_0=$'\033[0m'
else
  C_R=; C_G=; C_Y=; C_B=; C_C=; C_BOLD=; C_0=
fi
step()  { printf '\n%s==>%s %s%s%s\n' "$C_B" "$C_0" "$C_BOLD" "$*" "$C_0"; }
info()  { printf '    %s\n' "$*"; }
ok()    { printf '    %s✔%s %s\n' "$C_G" "$C_0" "$*"; }
warn()  { printf '    %s!%s %s\n' "$C_Y" "$C_0" "$*" >&2; }
die()   { printf '\n%s✖ %s%s\n' "$C_R" "$*" "$C_0" >&2; exit 1; }
trap 'die "Installer failed on line $LINENO. Fix the error above and re-run the same command (it is safe to re-run)."' ERR

HAS_TTY=0
if [ "$PXCORD_YES" != "1" ] && { : </dev/tty; } 2>/dev/null; then HAS_TTY=1; fi

# ask "Question" "default" -> echoes answer (reads from the terminal even under curl | bash)
ask() {
  local q="$1" def="${2:-}" ans=""
  if [ "$HAS_TTY" = "1" ]; then
    if [ -n "$def" ]; then printf '    %s?%s %s [%s]: ' "$C_C" "$C_0" "$q" "$def" >/dev/tty
    else printf '    %s?%s %s: ' "$C_C" "$C_0" "$q" >/dev/tty; fi
    IFS= read -r ans </dev/tty || true
  fi
  printf '%s' "${ans:-$def}"
}
# confirm "Question" y|n -> exit status
confirm() {
  local def="${2:-n}" ans
  ans="$(ask "$1 (y/n)" "$def")"
  case "$ans" in [Yy]*) return 0 ;; *) return 1 ;; esac
}

have() { command -v "$1" >/dev/null 2>&1; }
rand_hex() { openssl rand -hex "$1"; }
rand_pass() { local s; s="$(openssl rand -base64 32 | tr -dc 'A-Za-z0-9')"; printf '%s' "${s:0:20}"; }

# ------------------------------------------------------------------- preflight
preflight() {
  step "Checking your system"
  [ "$(id -u)" -eq 0 ] || die "Please run as root, e.g.:  curl -fsSL <url>/install.sh | sudo bash"
  [ "$(uname -s)" = "Linux" ] || die "This installer supports Linux only (on Windows use WSL2 or a Linux VPS)."

  case "$(uname -m)" in
    x86_64|amd64|aarch64|arm64) ok "Architecture: $(uname -m)" ;;
    *) die "Unsupported CPU architecture: $(uname -m) (need x86_64 or arm64)" ;;
  esac

  OS_ID=unknown; OS_NAME="Linux"
  if [ -r /etc/os-release ]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    OS_ID="${ID:-unknown}"; OS_NAME="${PRETTY_NAME:-$OS_ID}"
  fi
  ok "OS: $OS_NAME"

  if have apt-get; then PKG=apt
  elif have dnf; then PKG=dnf
  elif have yum; then PKG=yum
  elif have pacman; then PKG=pacman
  elif have zypper; then PKG=zypper
  elif have apk; then PKG=apk
  else PKG=none; warn "No known package manager found; make sure git, curl, openssl and Docker are installed."
  fi

  local mem_mb swap_mb disk_gb
  mem_mb=$(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo)
  swap_mb=$(awk '/SwapTotal/ {print int($2/1024)}' /proc/meminfo)
  mkdir -p "$(dirname "$PXCORD_DIR")"
  disk_gb=$(df -Pk "$(dirname "$PXCORD_DIR")" | awk 'NR==2 {print int($4/1024/1024)}')
  ok "RAM: ${mem_mb} MB, swap: ${swap_mb} MB, free disk: ${disk_gb} GB"
  [ "$disk_gb" -ge 6 ] || warn "Less than 6 GB free disk. The first build needs ~5 GB (Rust + Node images)."
  MEM_MB=$mem_mb; SWAP_MB=$swap_mb
}

# ----------------------------------------------------------------- packages
pkg_install() {
  case "$PKG" in
    apt)    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$@" >/dev/null ;;
    dnf)    dnf install -y -q "$@" >/dev/null ;;
    yum)    yum install -y -q "$@" >/dev/null ;;
    pacman) pacman -Sy --noconfirm --needed "$@" >/dev/null ;;
    zypper) zypper -n -q install "$@" >/dev/null ;;
    apk)    apk add -q "$@" >/dev/null ;;
    *)      return 1 ;;
  esac
}

install_base() {
  step "Installing prerequisites (git, curl, openssl)"
  local need=()
  for b in git curl openssl; do have "$b" || need+=("$b"); done
  if [ "${#need[@]}" -gt 0 ]; then
    [ "$PKG" = apt ] && DEBIAN_FRONTEND=noninteractive apt-get update -qq >/dev/null
    pkg_install "${need[@]}" ca-certificates || die "Could not install: ${need[*]}"
  fi
  ok "git, curl and openssl are ready"
}

ensure_swap() {
  # The Rust release build is memory hungry; tiny VPSes get OOM-killed without swap.
  [ "$PXCORD_SKIP_SWAP" = "1" ] && return 0
  local total=$((MEM_MB + SWAP_MB))
  [ "$total" -ge 3500 ] && return 0
  [ -e /swapfile ] && return 0
  step "Low memory (${total} MB) — creating a 4 GB swap file so the build doesn't crash"
  if fallocate -l 4G /swapfile 2>/dev/null || dd if=/dev/zero of=/swapfile bs=1M count=4096 status=none; then
    chmod 600 /swapfile
    mkswap /swapfile >/dev/null && swapon /swapfile
    grep -q '^/swapfile ' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
    ok "Swap enabled (/swapfile)"
  else
    warn "Could not create swap; the build may fail on machines with < 2 GB RAM."
  fi
}

# ------------------------------------------------------------------- docker
configure_docker_mirror() {
  [ -n "$DOCKER_MIRROR" ] || return 0
  step "Configuring Docker registry mirror: $DOCKER_MIRROR"
  mkdir -p /etc/docker
  if [ -s /etc/docker/daemon.json ] && ! grep -q registry-mirrors /etc/docker/daemon.json; then
    if have python3; then
      cp /etc/docker/daemon.json /etc/docker/daemon.json.bak
      python3 - "$DOCKER_MIRROR" <<'PY'
import json, sys
p = "/etc/docker/daemon.json"
d = json.load(open(p))
d["registry-mirrors"] = [sys.argv[1]]
json.dump(d, open(p, "w"), indent=2)
PY
    else
      warn "/etc/docker/daemon.json already exists; add \"registry-mirrors\": [\"$DOCKER_MIRROR\"] manually."
      return 0
    fi
  elif [ ! -s /etc/docker/daemon.json ]; then
    printf '{\n  "registry-mirrors": ["%s"]\n}\n' "$DOCKER_MIRROR" > /etc/docker/daemon.json
  fi
  if have systemctl; then systemctl restart docker 2>/dev/null || true; fi
  ok "Mirror configured"
}

install_docker() {
  step "Installing Docker"
  if have docker && docker compose version >/dev/null 2>&1; then
    ok "Docker $(docker --version | awk '{print $3}' | tr -d ,) with Compose is already installed"
  else
    if ! have docker; then
      info "Trying the official Docker install script (get.docker.com)…"
      if curl -fsSL --max-time 60 https://get.docker.com -o /tmp/get-docker.sh && sh /tmp/get-docker.sh >/tmp/get-docker.log 2>&1; then
        ok "Docker installed from download.docker.com"
      else
        warn "Official Docker repo unreachable (common on restricted networks). Falling back to distro packages…"
        case "$PKG" in
          apt)    apt-get update -qq >/dev/null
                  pkg_install docker.io || die "Could not install docker.io"
                  pkg_install docker-compose-v2 || pkg_install docker-compose-plugin || true ;;
          dnf|yum) pkg_install moby-engine docker-compose || pkg_install docker docker-compose-plugin || die "Could not install Docker" ;;
          pacman) pkg_install docker docker-compose || die "Could not install Docker" ;;
          zypper) pkg_install docker docker-compose || die "Could not install Docker" ;;
          apk)    pkg_install docker docker-cli-compose || die "Could not install Docker" ;;
          *)      die "Install Docker manually (https://docs.docker.com/engine/install/) and re-run." ;;
        esac
      fi
    fi
    if ! docker compose version >/dev/null 2>&1; then
      info "Installing the Docker Compose plugin from GitHub…"
      local arch; arch="$(uname -m)"; [ "$arch" = arm64 ] && arch=aarch64; [ "$arch" = amd64 ] && arch=x86_64
      mkdir -p /usr/local/lib/docker/cli-plugins
      curl -fsSL --max-time 120 "https://github.com/docker/compose/releases/latest/download/docker-compose-linux-${arch}" \
        -o /usr/local/lib/docker/cli-plugins/docker-compose || die "Could not download Docker Compose"
      chmod +x /usr/local/lib/docker/cli-plugins/docker-compose
    fi
  fi
  if have systemctl; then systemctl enable --now docker >/dev/null 2>&1 || true
  elif have rc-service; then rc-update add docker default >/dev/null 2>&1 || true; rc-service docker start >/dev/null 2>&1 || true
  fi
  configure_docker_mirror
  docker info >/dev/null 2>&1 || die "Docker is installed but the daemon is not running (try: systemctl status docker)"
  ok "Docker Compose $(docker compose version --short 2>/dev/null || echo ready)"
}

# --------------------------------------------------------------------- code
fetch_code() {
  step "Getting Pxcord ($PXCORD_BRANCH branch) into $PXCORD_DIR"
  if [ -d "$PXCORD_DIR/.git" ]; then
    git -C "$PXCORD_DIR" fetch --depth 1 origin "$PXCORD_BRANCH" -q
    git -C "$PXCORD_DIR" checkout -q -B "$PXCORD_BRANCH" FETCH_HEAD
    git -C "$PXCORD_DIR" reset -q --hard FETCH_HEAD
    ok "Updated to $(git -C "$PXCORD_DIR" rev-parse --short HEAD)"
  else
    [ -e "$PXCORD_DIR" ] && [ -n "$(ls -A "$PXCORD_DIR" 2>/dev/null)" ] && die "$PXCORD_DIR exists and is not a Pxcord checkout"
    git clone -q --depth 1 --branch "$PXCORD_BRANCH" "$PXCORD_REPO" "$PXCORD_DIR"
    ok "Cloned $(git -C "$PXCORD_DIR" rev-parse --short HEAD)"
  fi
  DEPLOY="$PXCORD_DIR/deploy"
}

# ------------------------------------------------------------------- config
public_ip() {
  local ip=""
  for u in https://api.ipify.org https://ifconfig.me/ip https://icanhazip.com https://ipv4.icanhazip.com; do
    ip="$(curl -4 -fsS --max-time 6 "$u" 2>/dev/null | tr -d '[:space:]')" || true
    [[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] && { printf '%s' "$ip"; return 0; }
  done
  (hostname -I 2>/dev/null || true) | awk '{print $1}'
}

resolve_ip() { (getent ahostsv4 "$1" 2>/dev/null || true) | awk 'NR==1 {print $1}'; }

env_get() { grep -E "^$1=" "$DEPLOY/.env" 2>/dev/null | tail -n1 | cut -d= -f2- || true; }

configure_port() {
  local saved_port="${1:-8080}"
  PXCORD_PORT="${PXCORD_PORT:-$saved_port}"
  if ! [[ "$PXCORD_PORT" =~ ^[1-9][0-9]{0,4}$ ]] || (( PXCORD_PORT > 65535 )); then
    die "PXCORD_PORT must be a number from 1 to 65535."
  fi
  export PXCORD_PORT
}

configure() {
  step "Configuring"
  if [ -f "$DEPLOY/.env" ] && grep -q '^LIVEKIT_API_KEY=' "$DEPLOY/.env"; then
    ok "Existing configuration found ($DEPLOY/.env) — keeping it"
    PXCORD_MODE="$(env_get PXCORD_MODE)"; PXCORD_MODE="${PXCORD_MODE:-tls}"
    PXCORD_DOMAIN="$(env_get PXCORD_DOMAIN)"
    LIVEKIT_DOMAIN="$(env_get LIVEKIT_DOMAIN)"
    PXCORD_ADMIN_USER="$(env_get PXCORD_ADMIN_USER)"
    PXCORD_ADMIN_PASS="$(env_get PXCORD_ADMIN_PASS)"
    PUBLIC_IP="$(env_get PXCORD_SERVER_IP)"
    # Keep the prebuilt image tag in sync with the branch being deployed (e.g. dev -> main),
    # preserving a previously chosen GHCR mirror unless a new one / an explicit image is given.
    local saved_image
    saved_image="$(env_get PXCORD_IMAGE)"
    if [ "$PXCORD_IMAGE_EXPLICIT" != 1 ] && [ -z "$GHCR_MIRROR" ] &&
      [[ "$saved_image" =~ ^(.+)/imsoheilpx/pxcord:[^:/]+$ ]]; then
      PXCORD_IMAGE="${BASH_REMATCH[1]}/imsoheilpx/pxcord:${PXCORD_BRANCH}"
    fi
    if [ -z "$saved_image" ]; then
      printf '\nPXCORD_IMAGE=%s\n' "$PXCORD_IMAGE" >> "$DEPLOY/.env"
      ok "Image set to ${PXCORD_IMAGE}"
    elif [ "$saved_image" != "$PXCORD_IMAGE" ]; then
      if [[ "$saved_image" =~ /imsoheilpx/pxcord:[^:/]+$ ]] || [ "$PXCORD_IMAGE_EXPLICIT" = 1 ] || [ -n "$GHCR_MIRROR" ]; then
        sed -i "s|^PXCORD_IMAGE=.*|PXCORD_IMAGE=${PXCORD_IMAGE}|" "$DEPLOY/.env"
        ok "Switched image ${saved_image} → ${PXCORD_IMAGE}"
      else
        PXCORD_IMAGE="$saved_image"
        ok "Keeping custom image ${PXCORD_IMAGE}"
      fi
    fi
    local saved_port
    saved_port="$(env_get PXCORD_PORT)"
    configure_port "$saved_port"
    if [ "$PXCORD_PORT" != "$saved_port" ]; then
      if grep -q '^PXCORD_PORT=' "$DEPLOY/.env"; then
        sed -i "s/^PXCORD_PORT=.*/PXCORD_PORT=${PXCORD_PORT}/" "$DEPLOY/.env"
      else
        printf '\nPXCORD_PORT=%s\n' "$PXCORD_PORT" >> "$DEPLOY/.env"
      fi
      if [ "$PXCORD_MODE" = http ] && [ -n "$PUBLIC_IP" ] &&
        [ "$(env_get PXCORD_PUBLIC_URL)" = "http://${PUBLIC_IP}:${saved_port:-8080}" ]; then
        sed -i "s|^PXCORD_PUBLIC_URL=.*|PXCORD_PUBLIC_URL=http://${PUBLIC_IP}:${PXCORD_PORT}|" "$DEPLOY/.env"
      fi
    fi
    FRESH=0
    return 0
  fi
  FRESH=1
  configure_port

  PUBLIC_IP="$(public_ip)"
  [ -n "$PUBLIC_IP" ] || die "Could not detect this server's IP address"
  ok "Server IP: $PUBLIC_IP"

  if [ -z "$PXCORD_MODE" ]; then
    info ""
    info "Voice & screen share need HTTPS. Choose how people will reach your server:"
    info "  1) HTTPS with a free automatic domain ($(echo "$PUBLIC_IP" | tr . -).sslip.io) — easiest"
    info "  2) HTTPS with my own domain (needs 2 DNS records)"
    info "  3) Plain HTTP on the IP (LAN/testing only — browsers block the mic over HTTP)"
    case "$(ask "Pick 1, 2 or 3" "$([ -n "$PXCORD_DOMAIN" ] && echo 2 || echo 1)")" in
      2) PXCORD_MODE=tls; [ -n "$PXCORD_DOMAIN" ] || PXCORD_DOMAIN="$(ask "Your domain for Pxcord (e.g. chat.example.com)")" ;;
      3) PXCORD_MODE=http ;;
      *) PXCORD_MODE=tls; PXCORD_DOMAIN="" ;;
    esac
  fi

  if [ "$PXCORD_MODE" = tls ]; then
    if [ -z "$PXCORD_DOMAIN" ]; then
      local dashed; dashed="$(echo "$PUBLIC_IP" | tr . -)"
      PXCORD_DOMAIN="${dashed}.sslip.io"
      LIVEKIT_DOMAIN="${LIVEKIT_DOMAIN:-lk.${dashed}.sslip.io}"
      ok "Using free domains $PXCORD_DOMAIN + $LIVEKIT_DOMAIN"
    else
      PXCORD_DOMAIN="${PXCORD_DOMAIN#http://}"; PXCORD_DOMAIN="${PXCORD_DOMAIN#https://}"; PXCORD_DOMAIN="${PXCORD_DOMAIN%%/*}"
      [ -n "$LIVEKIT_DOMAIN" ] || LIVEKIT_DOMAIN="$(ask "Domain for voice (LiveKit)" "lk.${PXCORD_DOMAIN}")"
      info "Both names need a DNS A record pointing to $PUBLIC_IP (if using Cloudflare: DNS only, grey cloud)."
      local d r
      for d in "$PXCORD_DOMAIN" "$LIVEKIT_DOMAIN"; do
        r="$(resolve_ip "$d")"
        if [ "$r" = "$PUBLIC_IP" ]; then ok "$d → $r"
        else warn "$d resolves to '${r:-nothing}', expected $PUBLIC_IP. HTTPS certificates will fail until DNS is fixed."
        fi
      done
    fi
  fi

  if [ -z "$PXCORD_ADMIN_USER" ]; then PXCORD_ADMIN_USER="$(ask "Owner (admin) username" "admin")"; fi
  [[ "$PXCORD_ADMIN_USER" =~ ^[A-Za-z0-9_.-]{2,32}$ ]] || die "Username must be 2-32 chars: letters, digits, _ . -"
  if [ -z "$PXCORD_ADMIN_PASS" ]; then
    PXCORD_ADMIN_PASS="$(ask "Owner password (leave empty to generate a strong one)" "")"
    [ -n "$PXCORD_ADMIN_PASS" ] || PXCORD_ADMIN_PASS="$(rand_pass)"
  fi
  [ "${#PXCORD_ADMIN_PASS}" -ge 8 ] || die "Password must be at least 8 characters"
  case "$PXCORD_ADMIN_PASS" in *[[:space:]\"\'\$\`\\]*) die "Password must not contain spaces, quotes, \$, \` or \\" ;; esac

  local lk_key lk_secret livekit_url public_url profiles
  lk_key="pxcord$(rand_hex 4)"
  lk_secret="$(rand_hex 32)"
  if [ "$PXCORD_MODE" = tls ]; then
    livekit_url="wss://${LIVEKIT_DOMAIN}"; public_url="https://${PXCORD_DOMAIN}"; profiles="tls"
  else
    livekit_url="ws://${PUBLIC_IP}:7880"; public_url="http://${PUBLIC_IP}:${PXCORD_PORT}"; profiles=""
  fi

  umask 077
  cat > "$DEPLOY/.env" <<EOF
# Generated by install.sh on $(date -u +%Y-%m-%dT%H:%M:%SZ). Keep this file secret.
# After editing, apply with:  pxcord restart
# To change PXCORD_PORT, run:  PXCORD_PORT=8090 pxcord update
PXCORD_MODE=${PXCORD_MODE}
PXCORD_PORT=${PXCORD_PORT}
COMPOSE_PROFILES=${profiles}
PXCORD_IMAGE=${PXCORD_IMAGE}
PXCORD_SERVER_IP=${PUBLIC_IP}

PXCORD_JWT_SECRET=$(rand_hex 32)
LIVEKIT_API_KEY=${lk_key}
LIVEKIT_API_SECRET=${lk_secret}
LIVEKIT_URL=${livekit_url}
LIVEKIT_HTTP_URL=http://127.0.0.1:7880

PXCORD_DOMAIN=${PXCORD_DOMAIN}
LIVEKIT_DOMAIN=${LIVEKIT_DOMAIN}
PXCORD_PUBLIC_URL=${public_url}

PXCORD_NODE_NAME=
PXCORD_NODE_REGION=
PXCORD_NODE_COUNTRY=
PXCORD_SEED_DEFAULT_GUILD=true

# Only used on the very first boot (empty database) to create the owner account.
PXCORD_ADMIN_USER=${PXCORD_ADMIN_USER}
PXCORD_ADMIN_PASS=${PXCORD_ADMIN_PASS}
EOF
  umask 022
  ok "Wrote $DEPLOY/.env (secrets generated)"
}

# Regenerated on every run from .env so LiveKit's key always matches pxcord-server.
write_livekit_config() {
  local key secret
  key="$(env_get LIVEKIT_API_KEY)"; secret="$(env_get LIVEKIT_API_SECRET)"
  [ -n "$key" ] && [ -n "$secret" ] || die "LIVEKIT_API_KEY / LIVEKIT_API_SECRET missing in $DEPLOY/.env"
  umask 077
  cat > "$DEPLOY/livekit.generated.yaml" <<EOF
# Generated by install.sh from deploy/.env — do not edit (edit deploy/livekit.yaml for reference only).
port: 7880
rtc:
  tcp_port: 7881
  port_range_start: 50000
  port_range_end: 50100
  use_external_ip: true
keys:
  ${key}: ${secret}
webhook:
  api_key: ${key}
  urls:
    - http://127.0.0.1:${PXCORD_PORT}/api/livekit/webhook
EOF
  umask 022
  chmod 644 "$DEPLOY/livekit.generated.yaml"   # read by the livekit container user
  cat > "$DEPLOY/docker-compose.override.yml" <<'EOF'
# Generated by install.sh — uses the LiveKit config generated from deploy/.env.
services:
  livekit:
    volumes:
      - ./livekit.generated.yaml:/etc/livekit.yaml:ro
EOF
  ok "LiveKit config generated"
}

# ------------------------------------------------------------------ network
check_ports() {
  EXTERNAL_PROXY=0
  [ "$PXCORD_MODE" = tls ] || return 0
  if [ -z "$(env_get COMPOSE_PROFILES)" ]; then
    EXTERNAL_PROXY=1
    return 0
  fi
  have ss || return 0
  local p owner
  for p in 80 443; do
    owner="$(ss -ltnpH "sport = :$p" 2>/dev/null | grep -o 'users:(("[^"]*' | head -n1 | cut -d'"' -f2 || true)"
    if [ -n "$owner" ] && [ "$owner" != caddy ] && [ "$owner" != docker-proxy ]; then
      warn "Port $p is already used by '$owner'. Caddy needs ports 80 and 443 for HTTPS."
      if confirm "Stop and disable '$owner' now?" n; then
        systemctl disable --now "$owner" >/dev/null 2>&1 || warn "Could not stop $owner — stop it manually."
      else
        warn "Keeping '$owner'. Disabling bundled Caddy — point '$owner' to 127.0.0.1:${PXCORD_PORT} ($PXCORD_DOMAIN) and 127.0.0.1:7880 ($LIVEKIT_DOMAIN)."
        sed -i 's/^COMPOSE_PROFILES=.*/COMPOSE_PROFILES=/' "$DEPLOY/.env"
        EXTERNAL_PROXY=1
        return 0
      fi
    fi
  done
}

open_firewall() {
  step "Opening firewall ports"
  local tcp=(7881) udp="50000:50100"
  if [ "$PXCORD_MODE" = tls ]; then tcp+=(80 443); else tcp+=("$PXCORD_PORT" 7880); fi
  if have ufw && [[ "$(ufw status 2>/dev/null || true)" == *"Status: active"* ]]; then
    local p; for p in "${tcp[@]}"; do ufw allow "$p/tcp" >/dev/null; done
    ufw allow "$udp/udp" >/dev/null
    ok "ufw: allowed tcp ${tcp[*]} and udp 50000-50100"
  elif have firewall-cmd && firewall-cmd --state >/dev/null 2>&1; then
    local p; for p in "${tcp[@]}"; do firewall-cmd -q --permanent --add-port="$p/tcp"; done
    firewall-cmd -q --permanent --add-port=50000-50100/udp
    firewall-cmd -q --reload
    ok "firewalld: allowed tcp ${tcp[*]} and udp 50000-50100"
  else
    ok "No active host firewall detected"
  fi
  info "If your provider has a cloud firewall / security group, allow: tcp ${tcp[*]} and udp 50000-50100"
}

# ---------------------------------------------------------------- management
install_cli() {
  cat > /usr/local/bin/pxcord <<EOF
#!/usr/bin/env bash
# Pxcord management helper (installed by install.sh)
set -euo pipefail
DIR="${PXCORD_DIR}"
cd "\$DIR/deploy"
case "\${1:-help}" in
  status)   docker compose ps ;;
  logs)     shift; docker compose logs -f --tail=200 "\$@" ;;
  restart)  docker compose up -d --force-recreate ;;
  stop)     docker compose stop ;;
  start)    docker compose up -d ;;
  update)   curl -fsSL "https://raw.githubusercontent.com/ImSoheilPx/Pxcord/\$(git -C "\$DIR" rev-parse --abbrev-ref HEAD)/install.sh" \\
              | PXCORD_DIR="\$DIR" PXCORD_BRANCH="\$(git -C "\$DIR" rev-parse --abbrev-ref HEAD)" PXCORD_YES=1 bash ;;
  backup)   out="\$DIR/backup-\$(date +%Y%m%d-%H%M%S).tar.gz"
            docker compose stop pxcord
            docker run --rm -v deploy_pxcord-data:/data -v "\$DIR:/out" alpine tar czf "/out/\$(basename "\$out")" -C /data .
            docker compose start pxcord
            echo "Backup written to \$out" ;;
  info)     grep -E '^(PXCORD_DOMAIN|LIVEKIT_DOMAIN|PXCORD_PUBLIC_URL|PXCORD_ADMIN_USER|PXCORD_ADMIN_PASS)=' .env ;;
  uninstall) read -r -p "Delete Pxcord, its database and uploads permanently? Type 'yes': " a </dev/tty
            [ "\$a" = yes ] || exit 1
            docker compose --profile tls down -v --rmi local
            rm -rf "\$DIR" /usr/local/bin/pxcord
            echo "Pxcord removed." ;;
  *) cat <<'H'
Usage: pxcord <command>
  status      show containers
  logs [svc]  follow logs (svc: pxcord | livekit | caddy)
  restart     apply .env changes / restart everything
  start|stop  start or stop the stack
  update      pull the latest code from the same branch and rebuild
  backup      archive the database + uploads
  info        print URL and owner login
  uninstall   remove everything (asks first)
H
  ;;
esac
EOF
  chmod 755 /usr/local/bin/pxcord
  ok "Installed the 'pxcord' command (try: pxcord help)"
}

# --------------------------------------------------------------------- start
start_stack() {
  cd "$DEPLOY"
  if [ "$PXCORD_BUILD_LOCAL" != "1" ]; then
    step "Pulling prebuilt images (${PXCORD_IMAGE})"
    if docker compose pull 2>/dev/null; then
      ok "Prebuilt images downloaded"
      docker compose up -d --no-build --remove-orphans \
        || die "docker compose failed to start."
    else
      warn "Prebuilt image not available yet — falling back to building from source (~5-15 minutes)."
      docker compose pull --quiet --ignore-buildable 2>/dev/null || true
      docker compose up -d --build --remove-orphans \
        || die "docker compose failed. If image downloads are blocked, re-run with DOCKER_MIRROR=https://docker.arvancloud.ir (or another mirror)."
    fi
  else
    step "Building and starting Pxcord from source (~5-15 minutes)"
    docker compose pull --quiet --ignore-buildable 2>/dev/null || true
    docker compose up -d --build --remove-orphans \
      || die "docker compose failed. If image downloads are blocked, re-run with DOCKER_MIRROR=https://docker.arvancloud.ir (or another mirror)."
  fi

  info "Waiting for the server to come up…"
  local attempt
  for ((attempt = 1; attempt <= 90; attempt++)); do
    if curl -fsS -o /dev/null --max-time 3 "http://127.0.0.1:${PXCORD_PORT}/api/node/info" 2>/dev/null; then
      break
    fi
    sleep 2
  done
  (( attempt <= 90 )) || die "Pxcord did not start on :${PXCORD_PORT}. Check:  pxcord logs pxcord"
  ok "Pxcord is responding on :${PXCORD_PORT}"

  if [ "$PXCORD_MODE" = tls ] && [ "${EXTERNAL_PROXY:-0}" = "0" ]; then
    info "Waiting for the HTTPS certificate for $PXCORD_DOMAIN…"
    for ((attempt = 1; attempt <= 30; attempt++)); do
      curl -fsS -o /dev/null --max-time 5 "https://$PXCORD_DOMAIN/" 2>/dev/null && { ok "HTTPS is live"; return 0; }
      sleep 4
    done
    warn "HTTPS isn't ready yet. Check DNS, ports 80/443, then:  pxcord logs caddy"
  fi
}

summary() {
  local url
  if [ "$PXCORD_MODE" = tls ]; then url="https://${PXCORD_DOMAIN}"; else url="http://${PUBLIC_IP}:${PXCORD_PORT}"; fi
  printf '\n%s' "$C_G"
  printf '  ┌────────────────────────────────────────────────────────────┐\n'
  printf '  │  Pxcord is up!                                            │\n'
  printf '  └────────────────────────────────────────────────────────────┘%s\n' "$C_0"
  printf '    Open:        %s%s%s\n' "$C_BOLD" "$url" "$C_0"
  if [ "$FRESH" = 1 ]; then
    printf '    Owner login: %s / %s\n' "$PXCORD_ADMIN_USER" "$PXCORD_ADMIN_PASS"
    printf '    %s(saved in %s/.env — run "pxcord info" to see it again)%s\n' "$C_Y" "$DEPLOY" "$C_0"
  else
    printf '    Owner login: run "pxcord info"\n'
  fi
  printf '    Desktop app: enter %s as the server URL on the login screen\n' "$url"
  [ "$PXCORD_MODE" = http ] && warn "HTTP mode: voice/screen-share only work from http://localhost. Re-run with PXCORD_MODE=tls for real use."
  printf '\n    Manage:  pxcord status | logs | update | backup | restart | uninstall\n\n'
}

main() {
  printf '%s%s  Pxcord ez-mode installer  %s(branch: %s)\n' "$C_BOLD" "$C_C" "$C_0" "$PXCORD_BRANCH"
  preflight
  install_base
  ensure_swap
  install_docker
  fetch_code
  configure
  write_livekit_config
  check_ports
  open_firewall
  install_cli
  start_stack
  summary
}

main "$@"
