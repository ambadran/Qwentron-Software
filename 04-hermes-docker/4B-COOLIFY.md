# 4B — Coolify deployment (pathways 2/3: Pi control plane + traefik edge)

Deploys `docker/compose.yml` (the 4-service stack, **no caddy**) from this
repo through Coolify. The Coolify host (a Raspberry Pi on the same NetBird)
runs the control plane **and** the traefik TLS edge; the AI host runs the
containers. Push to `main` → auto-deploy.

```
Pi (NetBird 100.x)                    AI host (NetBird 100.x)
├── Coolify control plane             ├── llama-swap :9931 (bare-metal, untouched)
├── Coolify traefik (TLS edge)        └── docker (br-hermes 172.19.0.0/16)
│   coolify.<domain> → dashboard          ├── hermes-agent  (API 8642, internal)
│   <domain>:8787  → webui                ├── hermes-webui  (8787, UFW-restricted)
└── UFW: 80/443 from 100.64.0.0/10       ├── camofox :9377 (127.0.0.1, host checks)
                                         ├── crawl4ai :11235 (127.0.0.1, host checks)
                                         ├── ~/.hermes + ~/hermes-workspace (host paths)
                                         └── UFW add: 8787/tcp from 100.64.0.0/10
```

Request flow: you → NetBird → **Pi:443 (traefik, TLS)** → Coolify-internal
network over NetBird → **AI host:8787** → webui container. (Pathway 1, by
contrast, has no second hop: caddy sits on the AI host.)

**Pathway 2** (Coolify on the AI host itself) uses this same doc — skip the Pi
steps, run steps 3–9 on the AI host. ⚠ On a host running near its RAM ceiling
(the profile rig does — see its known-issues table), co-locating Coolify
worsens the known OOM problem; pathway 2 is mainly for readers who don't want
to buy a Pi or rent a VPS.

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
  sudo ufw allow from 192.168.1.0/24 to any port 22        # LAN
  sudo ufw allow 22 on wt0                                  # NetBird
  sudo ufw allow 80,443 from 100.64.0.0/10                 # NetBird → traefik
  sudo ufw enable
  ```

## Step 2 — DNS (Cloudflare, both records DNS-only/grey cloud)

| Record | Points at | Serves |
|---|---|---|
| `A coolify.<domain> → <Pi NetBird IP>` | the Pi | the Coolify dashboard |
| `A <domain> → <Pi NetBird IP>` | the Pi | the webui (moved off the AI host) |

Grey cloud is mandatory: the origin is a reserved 100.x address —
Cloudflare's proxy can never reach it.

## Step 3 — Coolify: host, repo, resource

1. **Add the AI host as a server** (Settings ▸ Servers): address = its
   **NetBird** IP, auth = an SSH key you add to the AI host. Coolify
   *validates* the server — this may install Docker and **restart the Docker
   service** (all containers blip briefly; bare-metal llama-swap is
   unaffected). On the migration to a fresh rig this happens before anything
   is running — zero impact.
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

There is **no** `CLOUDFLARE_API_TOKEN` or `NETBIRD_IP` in this variant — caddy
is gone; TLS is configured in Coolify (step 5).

## Step 5 — Domain + TLS

Add domain: `<domain>` → service **hermes-webui**, internal port **8787**.
(That port suffix is Coolify's UI syntax — "route this domain to container
port 8787"; the browser URL stays `https://<domain>`.)

TLS — the Pi's traefik must obtain a certificate for your domain. HTTP-01 is
impossible (no public IP), so two options:

- **Option A — DNS-01 via your Cloudflare token (recommended).** Enter your
  CF API token in Coolify's TLS/provider settings. Same mechanism your caddy
  uses today (Caddyfile `tls { dns cloudflare ... }`): a TXT record in your
  zone, signed by Let's Encrypt, auto-renewed. Clean https on every device.
- **Option B — self-signed (zero extra setup).** Turn Let's Encrypt off for
  the domain in Coolify; traefik serves a self-signed cert. Fine for a
  single-user NetBird-only setup — each device/browser warns until you trust
  the cert.

## Step 6 — AI host UFW (one new rule)

The Pi→AI-host leg (step diagram) crosses NetBird, so allow it:
```bash
sudo ufw allow 8787/tcp from 100.64.0.0/10   # Coolify host (Pi) → webui
sudo ufw reload
```
Everything else (9931 from the docker bridge, 9931/22 on wt0, …) is already
in place from `02-os/2B-REMOTE_ACCESS.md` §4. The old caddy rules
(80/443 on wt0) become vestigial — harmless to keep.

## Step 7 — Bootstrap on the AI host

`04-hermes-docker/bootstrap/hermes-bootstrap.sh` (full mode) — idempotent,
adds missing pieces only: hermes CLI, both `.env` files, all config, the three
plugins, gh-config, git identity, workspace skeleton, and the pinned camofox
image (built once, ~3–5 min). For a **restored** agent (4C): run
`hermes import` first, then the script with `--verify`.

## Step 8 — Deploy + verification gates

1. Deploy in Coolify → all 4 services green.
2. On the AI host:
   ```bash
   curl -s http://172.17.0.1:9931/v1/models | head -5
   curl -s -H "Authorization: Bearer $CAMOFOX_API_KEY" http://127.0.0.1:9377/health
   curl -s -H "Authorization: Bearer $CRAWL4AI_API_TOKEN" http://127.0.0.1:11235/health | head -5
   ```
3. Test the domain **before** moving DNS**: point `<domain>` at the Pi's
   NetBird IP in your laptop's hosts file, open `https://<domain>`, log in.
4. Functional tests in the WebUI (same as 4A step 11): web_search returns real
   results, web_extract returns clean text, browser tools drive camofox.
5. Move the real DNS record to the Pi's NetBird IP. Done.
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

- **Domain dead, containers green:** the Pi→AI-host leg. Check the AI host's
  UFW (step 6), both hosts' NetBird status, and Coolify's deployment logs.
- **Service red on first deploy:** `docker logs <container>` on the AI host;
  most common = an unfilled `${VAR:?}` (Coolify highlights it) or the camofox
  image not built yet (step 7).
- **WebUI loads but no search/extract:** the per-process plugin gotcha —
  restart both containers.
- **`gh` in-container auth broken after a token rotation:** edit
  `~/.hermes/gh-config/hosts.yml`, verify with
  `docker exec hermes-agent gh auth status` (the container reads the mounted
  file, not the host's `~/.config/gh`).
