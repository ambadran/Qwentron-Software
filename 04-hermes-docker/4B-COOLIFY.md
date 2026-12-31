# 4B — Coolify deployment (pathways 2/3: Pi control plane + traefik edge)

Deploys `docker/compose.yml` (the 4-service stack, **no caddy**) from this
repo through Coolify. The Coolify host (a Raspberry Pi on the same LAN)
runs the **control plane only**; the AI host runs the containers **and**
the traefik TLS edge — Coolify auto-deploys its `coolify-proxy` (traefik)
on the AI host when the first domain-bearing service lands there. Push to
`main` → auto-deploy.

```
Pi (LAN + NetBird)                     AI host (LAN + NetBird)
├── Coolify control plane              ├── llama-swap :9931 (bare-metal, untouched)
│   coolify.<domain> → dashboard       └── docker (br-hermes 172.19.0.0/16)
│   (Pi's own traefik, 80/443 from          ├── hermes-agent  (API 8642, internal)
│    100.64.0.0/10)                       ├── coolify-proxy/traefik — TLS edge:
├── UFW: 80/443 from 100.64.0.0/10,        │   <domain>:443 → hermes-webui:8787
│   22 from LAN + NetBird                ├── hermes-webui  (8787, no external rule)
└── manages the AI host over the         ├── camofox :9377 (127.0.0.1, host checks)
    LAN IP (SSH — never NetBird)         ├── crawl4ai :11235 (127.0.0.1, host checks)
                                         ├── ~/.hermes + ~/hermes-workspace (host paths)
                                         └── UFW: existing rules already cover both
                                             (80/443 on NetBird = the edge;
                                             22 from LAN = the Pi)
```

The Pi reaches the AI host over its **LAN IP**, not NetBird — that keeps the
control plane alive when the VPN or the internet is down.

Request flow: you → NetBird → **AI host:443 (coolify-proxy/traefik, TLS)** →
webui container (same host, one internal hop). The Pi is management-only:
dashboard + deploy orchestration. (Pathway 1, by contrast, swaps
coolify-proxy for caddy — same shape: the TLS edge sits on the AI host.)

**Pathway 2** (Coolify on the AI host itself) uses this same doc — skip the Pi
steps, run steps 3–9 on the AI host. ⚠ On a RAM-tight host, co-locating
Coolify worsens OOM risk (the X99 hardware profile documents its OOM
situation in its known-issues table); pathway 2 is mainly for readers who
don't want to buy a Pi or rent a VPS.

## Step 1 — The Pi

- Ubuntu Server 24.04 LTS (headless), SSH reachable from your LAN + NetBird.
- Docker Engine + Compose v2 (Coolify's installer brings its own — see below).
- Join NetBird as a **fresh peer** (new identity; no restore needed):
  create the peer in your NetBird control plane, then run the dashboard's
  install + `netbird up` commands on the Pi (same procedure as
  `02-os/2B-REMOTE_ACCESS.md`).
- Install Coolify (their documented installer — check the current docs at
  coolify.io for the current one-liner; the long-standing command is):
  ```bash
  curl -fsSL https://cdn.coollabs.io/coolify/install.sh | bash
  ```
- Pi UFW (defense in depth — pattern from `02-os/2B-REMOTE_ACCESS.md` §4):
  ```bash
  sudo ufw default deny incoming && sudo ufw default allow outgoing
  sudo ufw allow from 192.168.1.0/24 to any port 22 proto tcp    # LAN
  sudo ufw allow in on wt0 to any port 22 proto tcp              # NetBird
  sudo ufw allow in on wt0 to any port 80 proto tcp              # NetBird → Coolify dashboard (Pi's traefik)
  sudo ufw allow in on wt0 to any port 443 proto tcp             # NetBird → Coolify dashboard (Pi's traefik)
  sudo ufw enable
  ```

## Step 2 — DNS (Cloudflare, both records DNS-only/grey cloud)

| Record | Points at | Serves |
|---|---|---|
| `A coolify.<domain> → <Pi NetBird IP>` | the Pi | the Coolify dashboard (Pi's own traefik) |
| `A <domain> → <AI host NetBird IP>` | the AI host | the webui (its own traefik = TLS edge) |

Grey cloud is mandatory: the origins are reserved 100.x addresses —
Cloudflare's proxy can never reach them.

## Step 3 — Coolify: host, repo, resource

0. **AI host prerequisites (over SSH, before anything else):** install the
   gh CLI (the exact commands from `4A-FROM_SCRATCH.md` step 0) and set the
   global git identity:
   ```bash
   git config --global user.name "<your name>"
   git config --global user.email "<your email>"
   ```
   Why: the compose bind-mounts `/usr/bin/gh` and `~/.gitconfig` — if either
   is missing, Docker silently creates an empty **directory** at that path on
   first start, breaking gh and git on both host and container (and a stray
   `/usr/bin/gh` directory also breaks later `apt` installs).
1. **Add the AI host as a server** (Settings ▸ Servers): address = its
   **LAN** IP (the Pi manages it directly over the home LAN — this
   management link never crosses NetBird), auth = an SSH key you add to the
   AI host. Coolify *validates* the server — this may install Docker and
   **restart the Docker service** (all containers blip briefly; bare-metal
   llama-swap is unaffected). On a fresh machine this happens before anything
   is running — zero impact. After validation, make sure your AI-host user
   can use the docker socket (Coolify's Docker install doesn't add you):
   `sudo usermod -aG docker <user>`, then re-login — the bootstrap's camofox
   build and the step 8 gate commands need it.
2. **Add this GitHub repo** with a **fine-grained read-only PAT** (no write
   tokens — pushes stay human-only).
3. **New application:** this repo (branch `main`),
   build strategy **Compose**, base directory `/04-hermes-docker/docker`,
   compose location `/compose.yml`.
   Branch-based deploys are on by default: push to `main` → deploy.

## Step 4 — Environment variables (11, in Coolify's UI)

Coolify auto-creates one editable slot per `${VAR}` in the compose file; the
`${VAR:?}` ones block deployment until filled.

| Variable | Secret? | Value |
|---|---|---|
| `LLAMA_API_KEY` | 🔒 | the key llama-swap expects |
| `API_SERVER_KEY` | 🔒 | `openssl rand -hex 32` |
| `HERMES_WEBUI_PASSWORD` | 🔒 | strong password |
| `CAMOFOX_API_KEY` | 🔒 | `openssl rand -hex 16` |
| `CRAWL4AI_API_TOKEN` | 🔒 | `openssl rand -hex 32` |
| `GH_TOKEN` / `GITHUB_TOKEN` (same) | 🔒 | fine-grained **read-only** PAT |
| `HOST_HOME` | | the AI host user's home, e.g. `/home/<host-user>` (bind-mount source) |
| `WANTED_UID` / `WANTED_GID` | | `id -u` / `id -g` of that user (volume ownership) |
| `CAMOFOX_TIMEZONE` | | your IANA timezone (defaults to `Africa/Cairo` — set it for your location) |

There is **no** `CLOUDFLARE_API_TOKEN` or `NETBIRD_IP` in this variant — caddy
is gone; TLS is configured in Coolify (step 5).

## Step 5 — Domain + TLS

Add domain: `<domain>` → service **hermes-webui**, internal port **8787**.
(That port suffix is Coolify's UI syntax — "route this domain to container
port 8787"; the browser URL stays `https://<domain>`.)

TLS — the AI host's traefik (`coolify-proxy`, auto-deployed there in
step 3) must obtain a certificate for your domain. HTTP-01 is
impossible (no public IP), so two options:

- **Option A — DNS-01 via your Cloudflare token (recommended).** Enter your
  CF API token in Coolify's TLS/provider settings. Same mechanism your caddy
  uses today (Caddyfile `tls { dns cloudflare ... }`): a TXT record in your
  zone, signed by Let's Encrypt, auto-renewed. Clean https on every device.
- **Option B — self-signed (zero extra setup).** Turn Let's Encrypt off for
  the domain in Coolify; traefik serves a self-signed cert. Fine for a
  single-user NetBird-only setup — each device/browser warns until you trust
  the cert.

## Step 6 — AI host UFW (usually nothing new)

In the common case the existing rules from `02-os/2B-REMOTE_ACCESS.md` §4
already cover everything:

- **Pi → AI host management (SSH)**: covered by the existing
  `22 from <LAN subnet>` rule, as long as the Pi sits on your home-LAN
  subnet. Different subnet/VLAN? Add
  `sudo ufw allow from <pi-ip> to any port 22 && sudo ufw reload`.
- **Your devices → webui (443)**: covered by the existing `80/443 on wt0`
  (NetBird) rule — it now serves `coolify-proxy` instead of caddy.
- **8787** needs no UFW rule — but know the mechanism: Docker-published
  ports are handled in Docker's own iptables chains and never reach UFW's
  INPUT chain, so **UFW cannot close a published port**. That is why the
  compose binds webui to `127.0.0.1:8787` (loopback only): remote sources
  genuinely cannot reach it, and the TLS edge on the same host reaches webui
  on the container network (`reverse_proxy hermes-webui:8787`), not via the
  host interface. If you ever need remote API access, add it through the
  TLS edge (443) — or a scoped `DOCKER-USER` iptables rule, never by
  publishing the port on 0.0.0.0.

## Step 7 — Bootstrap on the AI host

`04-hermes-docker/bootstrap/hermes-bootstrap.sh` (full mode) — idempotent,
adds missing pieces only: hermes CLI, both `.env` files, all config, the three
plugins, gh-config, git identity, workspace skeleton, and the pinned camofox
image (built once, ~3–5 min). For a **restored** agent (4C): run
`hermes import` first, then the script with `--verify`.

## Step 8 — Deploy + verification gates

0. On the AI host — pre-deploy gate (the compose bind-mounts these host
   files AND directories; see step 3.0). Docker creates any missing bind
   source as **root:root** — so the directories must exist, user-owned,
   before the first deploy:
   ```bash
   test -f /usr/bin/gh && git config --global user.name >/dev/null \
     || echo "MISSING prerequisites: install gh + set git identity (step 3.0)"
   mkdir -p ~/hermes-workspace ~/.hermes/uv-cache   # bind sources, user-owned
   docker images camofox-browser --format '{{.Repository}}:{{.Tag}}' \
     | grep -q camofox-browser:31376c27 \
     || echo "MISSING camofox image — build it first (4A Step 3; a --verify bootstrap does not build it)"
   ```
1. Deploy in Coolify → all 4 services green.
2. On the AI host:
   ```bash
   # shell vars for the gates below — compose .env if present (fresh flow),
   # hermes .env otherwise (the --verify/restore flow may only have that one)
   for f in "$HOME/docker/hermes/.env" "$HOME/.hermes/.env"; do
     [ -f "$f" ] && set -a && . "$f" && set +a
   done
   # LLM — from INSIDE the container (this exercises the docker bridge + UFW path)
   docker exec hermes-agent curl -sf http://172.17.0.1:9931/health
   # If that fails on a fresh install: point model.base_url at
   # http://172.19.0.1:9931/v1 — the container's own bridge gateway.
   # llama-swap listens on 0.0.0.0:9931, so either address works.
   # camofox: no auth header — core API is open in this stack (4A Step 2 note)
   curl -s http://127.0.0.1:9377/health
   curl -s -H "Authorization: Bearer ***" http://127.0.0.1:11235/health | head -5
   ```
3. Test the domain **before** moving DNS**: point `<domain>` at the AI
   host's NetBird IP in your laptop's hosts file, open `https://<domain>`,
   log in.
4. Functional tests in the WebUI (same as 4A step 11): web_search returns real
   results, web_extract returns clean text, browser tools drive camofox.
5. Move the real DNS record to the AI host's NetBird IP. Done.
   - If web_search says "no registered web search provider": restart BOTH
     hermes-agent and hermes-webui (dashboard or `docker compose restart`) —
     the per-process plugin gotcha (4A step 7).

## Step 9 — S3 backup (end state)

Coolify ▸ the application ▸ **Persistent Storage / Backups**: add scheduled
file-level backups of the two host paths that hold everything:

- `${HOST_HOME}/.hermes` (agent brain)
- `${HOST_HOME}/hermes-workspace` (project state)

Target: your personal S3; pick a schedule + retention. This is the same two
targets as the one-time backup (4C) — one mechanism, two jobs. On-demand
portable zips: `hermes backup` (4C).

## Steady-state operations

- **Image upgrade (pinned digests):** pull the candidate image, verify, update
  the `sha256:` digest in `docker/compose.yml` (and `compose-edge.yml` for
  parity), commit + push → Coolify auto-deploys → run step 8 gates. Rollback =
  `git revert` + push. One commit = one pinned version.
- **Camofox upgrade:** re-run the pinned build (bootstrap step, new SHA +
  tag), bump the `image:` line, push.
- **Secret rotation:** edit the value in Coolify's env UI → redeploy.
- **New container service:** add it to `docker/compose.yml`, push. Coolify
  auto-creates env slots from its `${VAR}` references (fill in the UI); if it
  needs a domain, add it in the UI (+ DNS record); if it needs a new exposed
  host port, add the UFW rule (step 6 pattern).
- **New provider plugin (not a container):** install + enable on the AI host,
  then restart BOTH hermes-agent and hermes-webui (4A step 7 gotcha).
- **Bot walls:** camofox `PROXY_*` env vars in the compose (residential
  proxy) if this IP gets persistently flagged.
- **Coolify itself:** use its built-in updater; a restart blips the dashboard
  only — the AI host's containers keep running (that's the point of pathway 3).

## Troubleshooting

- **Domain dead, containers green:** check the AI host's UFW (step 6), the
  Pi→AI-host LAN link (`ping`/`ssh` from the Pi to the AI host's LAN IP),
  the AI host's NetBird status (your devices reach it over 100.x), and
  Coolify's server status + deployment logs.
- **Service red on first deploy:** `docker logs <container>` on the AI host;
  most common = an unfilled `${VAR:?}` (Coolify highlights it) or the camofox
  image not built yet (step 7).
- **WebUI loads but no search/extract:** the per-process plugin gotcha —
  restart both containers.
- **`gh` in-container auth broken after a token rotation:** edit
  `~/.hermes/gh-config/hosts.yml`, verify with
  `docker exec hermes-agent gh auth status` (the container reads the mounted
  file, not the host's `~/.config/gh`).
