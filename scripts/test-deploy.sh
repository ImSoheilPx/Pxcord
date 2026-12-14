#!/usr/bin/env bash
# Exercise installer routing without a Docker daemon, a network connection or root.
set -euo pipefail
cd "$(dirname "$0")/.."
export PXCORD_YES=1
unset GHCR_MIRROR PXCORD_IMAGE PXCORD_WEB_IMAGE PXCORD_ROLE PXCORD_PRIMARY_URL PXCORD_UPDATE LIVEKIT_DOMAIN PXCORD_MODE
unset PXCORD_NODE_NAME PXCORD_NODE_REGION PXCORD_NODE_COUNTRY PXCORD_DOMAIN PXCORD_ADMIN_USER PXCORD_ADMIN_PASS
bash -n install.sh
source <(sed '/^main "\$@"/d' install.sh)
trap - ERR
DEPLOY=$(mktemp -d)
trap 'rm -f "$DEPLOY/.env" "$DEPLOY/calls"; rmdir "$DEPLOY"' EXIT

# Exercise fresh installs and upgrades in an isolated checkout with no system writes.
(
  PXCORD_DIR="$DEPLOY"
  DEPLOY="$PXCORD_DIR/deploy"
  mkdir "$DEPLOY"
  preflight() { echo preflight >> "$DEPLOY/calls"; }
  install_base() { :; }
  ensure_swap() { echo swap >> "$DEPLOY/calls"; }
  install_docker() { :; }
  fetch_code() { :; }
  install_cli() { render_cli > "$DEPLOY/pxcord"; }
  check_ports() { EXTERNAL_PROXY=0; }
  open_firewall() { :; }
  public_ip() { echo 192.0.2.1; }
  resolve_ip() { echo 192.0.2.1; }
  docker() {
    echo "${COMPOSE_FILE:-default} $*" >> "$DEPLOY/calls"
    if [[ "$*" = "compose ps --status running --services" ]]; then echo livekit; fi
  }
  curl() { echo "curl $*" >> "$DEPLOY/calls"; }
  [[ $(main --plan) == *"Hybrid Node (planned)"* ]]
  for role in replica hybrid unknown; do
    if (PXCORD_ROLE=$role; main) >/dev/null 2>&1; then exit 1; fi
  done
  PXCORD_PRIMARY_URL=https://chat.example.com/
  LIVEKIT_DOMAIN=lk.example.com
  for bad in http://chat.example.com https://user@chat.example.com https://chat.example.com/path https://lk.example.com; do
    if (PXCORD_ROLE=edge; PXCORD_PRIMARY_URL=$bad; main) >/dev/null 2>&1; then exit 1; fi
  done
  [[ ! -e "$DEPLOY/calls" && ! -e "$DEPLOY/.env" ]]
  (ask() { echo 4; }; main) > "$DEPLOY/output"
  [[ $(env_get PXCORD_ROLE) = edge && $(env_get LIVEKIT_URL) = wss://lk.example.com ]]
  [[ $(stat -c %a "$DEPLOY/.env") = 600 && $(stat -c %a "$DEPLOY/livekit.generated.yaml") = 600 ]]
  grep -Fq 'https://chat.example.com/api/livekit/webhook' "$DEPLOY/livekit.generated.yaml"
  grep -Fxq 'docker-compose.edge.yml compose pull' "$DEPLOY/calls"
  grep -Fxq 'docker-compose.edge.yml compose up -d --no-build --force-recreate' "$DEPLOY/calls"
  if grep -Eq 'PXCORD_(ADMIN|JWT|IMAGE)|swap|8080|api/node/info|build (web|pxcord)' "$DEPLOY/.env" "$DEPLOY/calls"; then exit 1; fi
  secret="$(env_get LIVEKIT_API_SECRET)"
  [[ -n "$secret" ]]
  bash "$DEPLOY/pxcord" node >> "$DEPLOY/output"
  if grep -Fq "$secret" "$DEPLOY/output"; then exit 1; fi
  export -f docker
  export DEPLOY
  bash "$DEPLOY/pxcord" restart
  grep -Fxq 'docker-compose.edge.yml compose up -d --force-recreate' "$DEPLOY/calls"
  if bash "$DEPLOY/pxcord" backup 2>/dev/null; then exit 1; fi
  if bash "$DEPLOY/pxcord" update web 2>/dev/null; then exit 1; fi
  if (PXCORD_UPDATE=both; main) >/dev/null 2>&1; then exit 1; fi
  if (PXCORD_ROLE=primary; main) >/dev/null 2>&1; then exit 1; fi
  (unset LIVEKIT_DOMAIN PXCORD_PRIMARY_URL; main) >/dev/null
  [[ $(env_get LIVEKIT_API_SECRET) = "$secret" ]]
  rm "$DEPLOY/.env"
  if (main) >/dev/null 2>&1; then exit 1; fi
  if bash "$DEPLOY/pxcord" restart 2>/dev/null; then exit 1; fi
  [[ ! -e "$DEPLOY/.env" ]]
  rm "$DEPLOY/livekit.generated.yaml"
  PXCORD_DOMAIN=chat.example.com
  PXCORD_NODE_COUNTRY=DE
  PXCORD_NODE_REGION=Frankfurt
  PXCORD_NODE_NAME="Germany Server"
  (main) >/dev/null
  [[ $(env_get PXCORD_ROLE) = standalone && $(env_get PXCORD_NODE_NAME) = "Germany Server" ]]
  secret="$(env_get PXCORD_JWT_SECRET)"
  [[ -n "$secret" ]]
  sed -i '/^PXCORD_ROLE=/d' "$DEPLOY/.env"
  if (PXCORD_ROLE=edge; main) >/dev/null 2>&1; then exit 1; fi
  (main) >/dev/null
  [[ $(env_get PXCORD_ROLE) = standalone ]]
  (PXCORD_ROLE=primary; main) >/dev/null
  [[ $(env_get PXCORD_ROLE) = primary && $(env_get PXCORD_JWT_SECRET) = "$secret" ]]
  grep -Fq 'http://127.0.0.1:8080/api/livekit/webhook' "$DEPLOY/livekit.generated.yaml"
  rm "$DEPLOY/"{.env,output,calls,pxcord,livekit.generated.yaml,docker-compose.override.yml}
  rmdir "$DEPLOY"
  echo "Deployment roles passed"
)

# Test the command users actually run, without installing it or contacting GitHub.
(
  PXCORD_DIR="$DEPLOY"
  PXCORD_ROLE=standalone
  mkdir "$DEPLOY/deploy"
  # Simulate an older, shorter pxcord CLI replacing itself via install_cli.
  cat > "$DEPLOY/pxcord" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
case "${1:-help}" in
  update) install_cli "$0" >/dev/null ;;
esac
EOF
  old_inode="$(stat -c %i "$DEPLOY/pxcord")"
  ok() { :; }
  export PXCORD_DIR PXCORD_ROLE
  export -f install_cli render_cli ok die
  bash "$DEPLOY/pxcord" update
  new_inode="$(stat -c %i "$DEPLOY/pxcord")"
  [[ "$old_inode" != "$new_inode" ]]
  bash -n "$DEPLOY/pxcord"
  git() { echo main; }
  curl() { echo 'echo "$PXCORD_BRANCH/$PXCORD_UPDATE"'; }
  export -f git curl
  [[ $(bash "$DEPLOY/pxcord" update) == main/all ]]
  for scope in both server web all; do
    [[ $(bash "$DEPLOY/pxcord" update "$scope") == "main/$scope" ]]
  done
  rm "$DEPLOY/pxcord"
  rmdir "$DEPLOY/deploy"
)

PXCORD_BRANCH=main
PXCORD_BUILD_LOCAL=0
FRESH=0
printf 'PXCORD_IMAGE=mirror.example/ghcr.io/imsoheilpx/pxcord:dev\n' > "$DEPLOY/.env"
configure_images
[[ $(env_get PXCORD_IMAGE) == mirror.example/ghcr.io/imsoheilpx/pxcord:main ]]
[[ $(env_get PXCORD_WEB_IMAGE) == mirror.example/ghcr.io/imsoheilpx/pxcord-web:main ]]

docker() {
  echo "$*" >> "$DEPLOY/calls"
  [[ "$*" != "compose pull web" ]]
}
curl() {
  if [ "${CHECK_HEALTH:-0}" = 1 ]; then echo "check API" >> "$DEPLOY/calls"; fi
  return 0
}
PXCORD_UPDATE=web
(update_component)
[[ $(cat "$DEPLOY/calls") == $'compose pull web\ncompose build web\ncompose run --rm --no-deps web' ]]

: > "$DEPLOY/calls"
PXCORD_UPDATE=server
(update_component)
[[ $(cat "$DEPLOY/calls") == $'compose pull pxcord\ncompose up -d --no-build --no-deps pxcord' ]]

: > "$DEPLOY/calls"
PXCORD_UPDATE=both
(CHECK_HEALTH=1; update_component)
[[ $(head -n2 "$DEPLOY/calls" | sort) == $'compose pull pxcord\ncompose pull web' ]]
[[ $(tail -n+3 "$DEPLOY/calls") == $'compose build web\ncompose up -d --no-build --no-deps pxcord\ncheck API\ncompose run --rm --no-deps web' ]]

: > "$DEPLOY/calls"
if (curl() { return 1; }; sleep() { :; }; update_component) >/dev/null 2>&1; then exit 1; fi
if grep -q 'compose run' "$DEPLOY/calls"; then exit 1; fi

: > "$DEPLOY/calls"
(PXCORD_BUILD_LOCAL=1; update_component)
[[ $(cat "$DEPLOY/calls") == $'compose build pxcord\ncompose build web\ncompose up -d --no-build --no-deps pxcord\ncompose run --rm --no-deps web' ]]

: > "$DEPLOY/calls"
PXCORD_MODE=http
PXCORD_PORT=8080
(start_stack)
[[ $(grep 'compose build' "$DEPLOY/calls") == 'compose build web' ]]

unset PXCORD_IMAGE PXCORD_WEB_IMAGE
printf 'PXCORD_IMAGE=registry.example/private/api:stable\nPXCORD_WEB_IMAGE=ghcr.io/imsoheilpx/pxcord-web:0.3.8\n' > "$DEPLOY/.env"
configure_images
[[ $PXCORD_IMAGE == registry.example/private/api:stable ]]
[[ $PXCORD_WEB_IMAGE == ghcr.io/imsoheilpx/pxcord-web:0.3.8 ]]
: > "$DEPLOY/calls"
if (update_component) 2>/dev/null; then exit 1; fi
if grep -Eq 'compose (up|run|build)' "$DEPLOY/calls"; then exit 1; fi
echo "Deployment routing passed"

# Two consecutive publishes and a failed one must leave a complete, readable bundle.
mkdir "$DEPLOY/bundle" "$DEPLOY/web"
publish() { sh apps/ui/publish-web.sh "$DEPLOY/web" "$DEPLOY/bundle"; }
echo first > "$DEPLOY/bundle/index.html"
publish
[[ $(cat "$DEPLOY/web/current/index.html") == first ]]
echo second > "$DEPLOY/bundle/index.html"
publish
[[ $(cat "$DEPLOY/web/current/index.html") == second ]]
: > "$DEPLOY/bundle/index.html"
if publish; then exit 1; fi
[[ $(cat "$DEPLOY/web/current/index.html") == second ]]
echo third > "$DEPLOY/bundle/index.html"
publish
[[ $(cat "$DEPLOY/web/current/index.html") == third ]]
rm "$DEPLOY/web/current" "$DEPLOY/web/"{a,b}/index.html "$DEPLOY/bundle/index.html"
rmdir "$DEPLOY/web/"{a,b} "$DEPLOY/web" "$DEPLOY/bundle"
echo "Web bundle switch passed"
