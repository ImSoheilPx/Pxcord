<div align="center">
  <img src="apps/ui/public/icon-512.png?v=0.1.21" alt="Pxcord Logo" width="88" height="88" />
  <h1>Pxcord — <code>dev</code> branch</h1>
  <p><strong>Preview builds for testers.</strong> Newest features first, rough edges included.</p>
</div>

> [!WARNING]
> `dev` is **unstable**. Features may change or break between updates, and database migrations are not
> guaranteed to be reversible. Don't run your main community on it. Use a throwaway VPS or a test machine,
> and take a backup before you update (`pxcord backup`).
>
> For the stable version, use the [`main` branch](https://github.com/ImSoheilPx/Pxcord/tree/main) and its [README](README.md).

---

## Contents

- [What's new on dev](#whats-new-on-dev)
- [Ez-mode install (one command)](#ez-mode-install-one-command)
- [Installer options](#installer-options)
- [Managing your test server](#managing-your-test-server)
- [Restricted networks (Iran, etc.)](#restricted-networks-iran-etc)
- [Manual install & local development](#manual-install--local-development)
- [What to test](#what-to-test)
- [Reporting bugs](#reporting-bugs)
- [Troubleshooting](#troubleshooting)

---

## What's new on dev

Compared to `main`, the `dev` branch currently adds:

| Area | What to look at |
|---|---|
| **Post-Quantum E2EE servers** | Tick *Enable Post-Quantum E2EE* when creating a server. Messages, attachments, threads, Text-in-Voice and voice/video (SFrame) are end-to-end encrypted with X-Wing (ML-KEM-768 + X25519). |
| **Sovereign multi-node** | Connect several independent Pxcord nodes in one client, with country pills, latency probes, fallback URLs and cross-node invites (`CODE@host`). |
| **One identity across nodes** | Ed25519 key sign-in, an encrypted identity backup and a recovery vault. |
| **Group DMs & Saved Messages** | Up to 25 friends per group, with group calls. |
| **Bots & webhooks** | `Authorization: Bot <token>` accounts, Discord- and GitHub-compatible incoming webhooks, and masquerade. |
| **Hardened gateway** | MessagePack WebSocket framing, priority shedding, cross-device unread sync, idempotent retries. |
| **Media engine** | Up to 10 attachments per message, spoilers, metadata stripping, WebP previews, ThumbHash placeholders, range streaming. |
| **Game activity** | Official Steam icons for detected games. |

The full feature list is in the main [README](README.md#key-features).

---

## Ez-mode install (one command)

**You need:** a Linux VPS (Ubuntu 22.04+/Debian 12 recommended, x86_64 or arm64) with **1 vCPU, 2 GB RAM and 10 GB disk**, plus root access.
You don't need a domain: the installer can give you a free HTTPS domain automatically.

For the [stable installation](README.md#install-the-stable-release), use `main`. For a preview, connect over SSH and set `PXCORD_BRANCH=dev` explicitly. The installer defaults to `main` even when downloaded from a different branch.

```sh
curl -fsSL https://raw.githubusercontent.com/ImSoheilPx/Pxcord/dev/install.sh | sudo PXCORD_BRANCH=dev bash
```

Choose **Standalone Server** for the steps below. See [deployment roles](README.md#deployment-roles) for the other choices. To inspect the roles implemented by a particular branch, run `bash install.sh --plan` from that checkout.

1. Check your OS, RAM and disk, and add a swap file on small VPSes so the build doesn't run out of memory.
2. Install **git, curl, openssl and Docker + Compose**. If `get.docker.com` is unreachable, it uses your distro's packages instead.
3. Clone the `dev` branch into `/opt/pxcord`.
4. Ask you a few questions (Enter accepts the default):
   - **How to reach the server.** Options:
     - Free automatic HTTPS domain `<your-ip>.sslip.io` (default)
     - Your own domain
     - Plain HTTP (LAN testing only)
   - **Owner username and password.** If you leave the password empty, a strong one is generated for you.
5. Generate all secrets (JWT, LiveKit key/secret) and write `deploy/.env`.
6. Open the firewall ports (ufw or firewalld), then build and start **Pxcord + LiveKit + Caddy**. Caddy gets a Let's Encrypt certificate automatically.
7. Print your URL and owner login, and install a `pxcord` management command.

The installer pulls separate multi-arch images for the server and web client. If a branch image is unavailable, the installer builds only that component from source. Use `PXCORD_BUILD_LOCAL=1` to force a local build of the selected components.

### Using your own domain

Create **two DNS A records** that point to your server's IP:

| Name | Purpose |
|---|---|
| `chat.example.com` | Web app and API |
| `lk.chat.example.com` | Voice and video (LiveKit) |

If you use Cloudflare, set both records to **DNS only** (grey cloud). Then pick option 2 in the installer, or run:

```sh
curl -fsSL https://raw.githubusercontent.com/ImSoheilPx/Pxcord/dev/install.sh \
  | sudo PXCORD_BRANCH=dev PXCORD_DOMAIN=chat.example.com LIVEKIT_DOMAIN=lk.chat.example.com bash
```

### Ports

| Port | Protocol | Used for |
|---|---|---|
| 80, 443 | TCP | HTTPS and certificates (Caddy) |
| 7881 | TCP | WebRTC over TCP (fallback) |
| 50000–50100 | UDP | Voice, video and screen-share media |

The installer opens these on the host firewall. If your provider also has a **cloud firewall or security group** (Hetzner, AWS, Oracle, …), allow them there too.

---

## Installer options

Every question can be answered in advance with an environment variable. This is useful for scripts and unattended installs:

```sh
curl -fsSL https://raw.githubusercontent.com/ImSoheilPx/Pxcord/dev/install.sh \
  | sudo PXCORD_BRANCH=dev PXCORD_ADMIN_USER=matin PXCORD_YES=1 bash
```

| Variable | Default | Meaning |
|---|---|---|
| `PXCORD_BRANCH` | `main` | Set to `dev` for preview builds |
| `PXCORD_ROLE` | `standalone` | `standalone`, `primary` or `edge`. The `replica` and `hybrid` previews exit before installation. |
| `PXCORD_PRIMARY_URL` | required for edge | HTTPS origin receiving LiveKit webhooks, e.g. `https://chat.example.com` |
| `PXCORD_NODE_NAME`, `PXCORD_NODE_REGION`, `PXCORD_NODE_COUNTRY` | empty | Fresh full server labels, e.g. `Germany`, `Frankfurt`, `DE` |
| `PXCORD_DIR` | `/opt/pxcord` | Install directory |
| `PXCORD_MODE` | `tls` | `tls` (HTTPS via Caddy) or `http` (direct IP and port, testing only) |
| `PXCORD_PORT` | `8080` | HTTP/WebSocket port on the host, saved in `deploy/.env` |
| `PXCORD_DOMAIN` | *(empty → `<ip>.sslip.io`)* | Domain for the web app |
| `LIVEKIT_DOMAIN` | `lk.<PXCORD_DOMAIN>` | Domain for voice. Supply a separate DNS name explicitly on an edge. |
| `PXCORD_ADMIN_USER` | `admin` | Owner account created on first boot |
| `PXCORD_ADMIN_PASS` | *(random)* | Owner password (8+ characters) |
| `PXCORD_IMAGE` | `ghcr.io/imsoheilpx/pxcord:<branch>` | Prebuilt server Docker image to pull |
| `PXCORD_WEB_IMAGE` | `ghcr.io/imsoheilpx/pxcord-web:<branch>` | Prebuilt web client image to pull |
| `PXCORD_BUILD_LOCAL` | `0` | Set to `1` to build from source instead of pulling |
| `DOCKER_MIRROR` | *(none)* | Docker Hub mirror, for example `https://docker.arvancloud.ir` |
| `PXCORD_SKIP_SWAP` | `0` | Set to `1` to skip creating a swap file |
| `PXCORD_YES` | `0` | Set to `1` to never ask and always use defaults |

> [!NOTE]
> Run `sudo pxcord backup` and then `sudo pxcord update` once when migrating from the combined image. This mounts the web volume and installs the component update commands.
> Your `deploy/.env`, database and uploads are kept.

If the default port is occupied, run `sudo PXCORD_PORT=8090 pxcord update` on an existing installer-managed server. Future updates reuse the saved port. If you run your own reverse proxy, point its Pxcord upstream at `127.0.0.1:8090`.

---

## Managing your test server

The installer adds a `pxcord` command. Run these commands as root or prefix them with `sudo`.

```sh
pxcord status        # container status
pxcord node          # saved role and endpoints
pxcord logs          # follow all logs   (pxcord logs pxcord | livekit | caddy)
pxcord update        # refresh the full stack on the current branch (same as update all)
pxcord update both   # update the server and web client together, leaving LiveKit and Caddy running
pxcord update web    # replace the web client without restarting the server
pxcord update server # update just the Rust server
pxcord backup        # archive the database + uploads to /opt/pxcord/backup-*.tar.gz
pxcord restart       # apply edits to /opt/pxcord/deploy/.env
pxcord info          # show the URL and owner login again
pxcord uninstall     # remove everything (asks first)
```

**Desktop app:** download the latest prebuilt installer (Windows `.exe`/`.msi`, macOS Apple Silicon & Intel `.dmg`, Linux `.AppImage`/`.deb`/`.rpm`) from [GitHub Releases](https://github.com/ImSoheilPx/Pxcord/releases), or build from source [below](#desktop-app), and enter your server URL (`https://…`) on the login screen.
**Mobile and web:** just open the URL in a browser.

> [!TIP]
> **Independent releases** — use `client-vX.Y.Z` for the desktop installers and web image, or `server-vX.Y.Z` for the Rust server image. See [the release guide](CONTRIBUTING.md#independent-releases).

---

## Restricted networks (Iran, etc.)

If Docker Hub or `get.docker.com` is blocked or rate-limited where your server is:

- The installer automatically falls back to the distro's `docker.io` package.
- Pass a registry mirror so base images (`rust`, `node`, `livekit`, `caddy`) can be pulled:

  ```sh
  curl -fsSL https://raw.githubusercontent.com/ImSoheilPx/Pxcord/dev/install.sh \
    | sudo PXCORD_BRANCH=dev DOCKER_MIRROR=https://docker.arvancloud.ir bash
  ```

- If UDP is throttled, voice falls back to TCP port 7881. For very restrictive networks, enable LiveKit's TURN/TLS server. See the comments in [`deploy/livekit.yaml`](deploy/livekit.yaml).
- A second full installation gives you a separate community with its own data. A dedicated media edge still needs a reachable Pxcord server. See the [regional outage design and test plan](docs/NODE_ARCHITECTURE.md) before deploying a second host. On an edge use `pxcord update all` and `pxcord logs livekit`. There is no owner account or database to back up.

---

## Manual install & local development

### Docker Compose (without the installer)

```sh
git clone -b dev https://github.com/ImSoheilPx/Pxcord.git
cd Pxcord/deploy
cp .env.example .env      # set PXCORD_JWT_SECRET and LIVEKIT_API_SECRET
# also put the same LiveKit key/secret into deploy/livekit.yaml
printf '\nPXCORD_IMAGE=ghcr.io/imsoheilpx/pxcord:dev\nPXCORD_WEB_IMAGE=ghcr.io/imsoheilpx/pxcord-web:dev\n' >> .env
docker compose up -d --build                  # http://localhost:8080
docker compose --profile tls up -d --build    # with HTTPS (set PXCORD_DOMAIN / LIVEKIT_DOMAIN)
```

### From source (hacking on dev)

Prerequisites: **Rust (stable)**, **Node.js 22**, and [`livekit-server`](https://docs.livekit.io/home/self-hosting/local/).

```sh
git clone -b dev https://github.com/ImSoheilPx/Pxcord.git && cd Pxcord

livekit-server --dev                                   # terminal 1 (key: devkey, secret: secret)
cd apps/ui && npm ci && npm run build && cd ../..      # build the web UI once
LIVEKIT_API_SECRET=secret cargo run -p pxcord-server  # terminal 2 → http://localhost:8080
cd apps/ui && npm run dev                              # optional: hot-reload UI on :5173
```

The UI ships a prebuilt Sonora WebAssembly module. To regenerate it after changing the Rust wrapper or its dependencies, run these commands from the repository root.

```sh
rustup target add wasm32-unknown-unknown
cargo build --locked --release --target wasm32-unknown-unknown --target-dir target/sonora-wasm --manifest-path apps/ui/sonora-wasm/Cargo.toml
node -e "require('node:fs').copyFileSync('target/sonora-wasm/wasm32-unknown-unknown/release/pxcord_sonora.wasm', 'apps/ui/sonora-wasm/sonora.wasm')"
```

Update the [Sonora license notices](apps/ui/public/sonora-licenses.txt) when changing its bundled dependencies.

### Desktop app

```sh
# Linux only:
sudo apt install libwebkit2gtk-4.1-dev libgtk-3-dev libxdo-dev libayatana-appindicator3-dev librsvg2-dev
cd apps/desktop && npm i && npx tauri dev
```

On Windows you also need the Visual Studio **C++ Build Tools** (MSVC linker).

### Tests

```sh
cargo test --locked --workspace
cargo clippy --locked --workspace --all-targets -- -D warnings
cargo test --locked --manifest-path apps/desktop/Cargo.toml --workspace
cargo clippy --locked --manifest-path apps/desktop/Cargo.toml -p pxcord-remote --all-targets -- -D warnings
cargo build --locked -p pxcord-server
cd apps/ui && npm run build && npm run test:voice && npm run test:protocol
```

---

## What to test

These are the areas where feedback helps most:

- [ ] **Sign-up and owner bootstrap.** Is the owner account created, and does the default *Squad* server appear?
- [ ] **E2EE server.** Create one, then try messages, edits, replies, threads, attachments, and voice with E2EE on, across 2+ accounts and devices.
- [ ] **Key identity.** Download an encrypted identity backup, sign in on a new device with it, and complete device admission.
- [ ] **Multi-node.** Add a second node in the Node Manager, use a cross-node invite (`CODE@host`), and take one node offline.
- [ ] **Voice.** Push-to-talk, noise suppression, per-user volume, moving users by drag and drop, screen share, AFK move.
- [ ] **Voice preferences.** Mute, deafen, restart and join another server or a direct call. Undeafening should preserve the earlier mute. Click the signal icon to inspect connection quality.
- [ ] **Screen sharing.** Start a 5 FPS share with audio. Check that another participant hears one chime and sees LIVE beside the name. Picture and shared audio should start only after LIVE → Watch and stop together when viewing ends.
- [ ] **Desktop settings.** Check Settings → Startup on an installed build. In Notifications, send a test alert and verify background DMs with the window hidden.
- [ ] **Password recovery.** On a test account, save a code from Settings → Password. Log out and use Forgot password. Confirm the old password and used code no longer work.
- [ ] **Group DMs and calls.** Create a group, add and remove members, start a group call.
- [ ] **Bots and webhooks.** Post with a Discord-style webhook and with a GitHub webhook; use a bot token over REST and the gateway.
- [ ] **Uploads.** 10 files at once, spoilers, large videos (seeking), and checking that EXIF/GPS metadata is stripped.
- [ ] **Desktop.** Game detection, rich presence, *Ask to Remote Desktop* between Close Friends.

---

## Reporting bugs

Open an issue with the title prefixed `[dev]` and include:

1. **The commit you're running:** `git -C /opt/pxcord rev-parse --short HEAD`
2. **Client:** browser + version, or desktop OS.
3. **Steps to reproduce**, what you expected, and what happened instead.
4. **Logs:** `pxcord logs pxcord` (and `livekit` for voice issues), plus the browser console (F12).

> [!CAUTION]
> Logs and `.env` can contain secrets and usernames. Remove `PXCORD_JWT_SECRET`, `LIVEKIT_API_SECRET`,
> passwords and tokens before posting. Report security vulnerabilities **privately**, as described in [SECURITY.md](SECURITY.md).

---

## Troubleshooting

| Symptom | Fix |
|---|---|
| Build killed / `exit code 137` | Out of memory. Make sure swap exists (`swapon --show`) or use a 2 GB+ VPS, then re-run the installer. |
| `HTTPS isn't ready` / certificate errors | DNS must point to the server and ports 80/443 must be open (check the cloud firewall too). See `pxcord logs caddy`. |
| Page loads but **voice doesn't connect** | Allow UDP 50000–50100 and TCP 7881. Check that `lk.` resolves to the server. See `pxcord logs livekit`. |
| Mic or screen share unavailable | Browsers only allow them on `https://` or `localhost`. Use TLS mode, not HTTP mode. |
| `unconfigured key origin` on key sign-in | `PXCORD_PUBLIC_URL` in `deploy/.env` must exactly match the URL you open (scheme + host + port). Then run `pxcord restart`. |
| Image pulls fail / `toomanyrequests` | Re-run with `DOCKER_MIRROR=…` (see [Restricted networks](#restricted-networks-iran-etc)). |
| Want a clean slate | `pxcord uninstall`, then run the installer again. |

---

Licensed under [AGPL-3.0-or-later](LICENSE).
