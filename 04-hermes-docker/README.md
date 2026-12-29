# Phase 4 — Hermes AI services (Docker)

The final phase: the container stack that brings the AI assistant itself up —
the agent gateway, the chat UI, the stealth search/browser backend, the web
extract backend, and the TLS edge.

## Files

| File | What |
|---|---|
| `4A-FROM_SCRATCH.md` | Manual pathway (pathway 1): direct compose on the host, caddy edge |
| `4B-COOLIFY.md` | Coolify pathways (2/3): Pi control plane + traefik edge, git-push deploys |
| `4C-BACKUP_RESTORE.md` | `hermes backup`/`import`, the complete backup list, new-machine flow, S3 end state |
| `docker/compose.yml` | Coolify variant — 4 services, no edge, `${VAR}` env (11 vars in Coolify's UI) |
| `docker/compose-edge.yml` | Pathway 1 variant — + caddy, `.env` interpolation, pinned digests |
| `docker/Caddyfile` | Pathway 1 TLS edge (DNS-01 via Cloudflare; replace `<your-domain>`) |
| `docker/.env.example` | Pathway 1 compose interpolation template (File A) |
| `bootstrap/hermes-bootstrap.sh` | Idempotent one-time host prep (config, plugins, gh, camofox image) — `--verify` mode |
| `bootstrap/.env.bootstrap.example` | Bootstrap input template (local only, never committed) |

All images are **pinned by digest** (2026-12-27) — the upgrade SOP is in 4A
step 12 / 4B steady-state.

## Services

| Service | Role |
|---|---|
| `hermes-agent` | The agent gateway (the assistant) — API server on :8642 |
| `hermes-webui` | The chat UI — :8787 |
| `camofox` | Stealth browser: web_search backend + `browser_*` tools — :9377, keepalive (stable fingerprint) |
| `crawl4ai` | Web page extraction backend — :11235, token-gated on localhost |
| reverse proxy | Public entry on the NetBird IP — caddy (pathway 1) or Coolify's traefik (pathways 2–3) |

## The three deployment pathways

| | **1 — direct compose** | **2 — Coolify co-located** | **3 — external Coolify control plane** |
|---|---|---|---|
| Setup | `docker compose up -d` on the host | Coolify installed on the **same** host | Coolify on a **separate device** (Raspberry Pi / personal VPS) on the same LAN (plus NetBird for your own device access) |
| Monitoring | none (ssh + `docker ps`) | Coolify dashboard (containers, host stats, logs) | Coolify dashboard, reachable from any NetBird device |
| Deploys | manual (edit + `docker compose up`) | Coolify deploys on git push | Coolify deploys on git push |
| Env / secrets | on the host (`.env` files) | centralized in Coolify's env UI | centralized in Coolify's env UI |
| Backups | manual (4C) | manual (4C) | Coolify → personal S3 (`~/.hermes` + workspace, 4B step 9) |
| Reverse proxy | caddy container | Coolify's traefik | Coolify's traefik |
| Extra load on the AI host | ~none | Coolify's footprint ⚠ | ~none (the Pi carries it) |
| If the AI host dies | stack down | stack down **and** Coolify down (blind) | stack down, Coolify stays up (status/logs still reachable) |
| If the Coolify device dies | n/a | stack down **and** Coolify down | stack keeps running; deploy/restart unavailable until the Pi is back |

**Pathway 1 — the baseline.** Compose runs directly on the host, caddy is the
reverse proxy, no monitoring. Simplest, zero extra moving parts — `4A`.

**Pathway 2 — Coolify on the same machine.** All Coolify benefits with no
extra device — the option for readers who don't want to buy a Pi or rent a VPS
for pathway 3. ⚠ On a RAM-tight host, co-locating Coolify's footprint worsens
OOM risk (the X99 hardware profile documents its OOM situation in its
known-issues table) — choose pathway 2 only on a machine with real RAM headroom.

**Pathway 3 — external Coolify control plane.**
- **Git-driven deploys:** push to `main` → Coolify pulls → compose redeploy
  automatically, from any device. The compose file carries **`${PLACEHOLDER}`
  env vars only** — every real value (most of them secrets) lives in
  Coolify's env-vars UI, generated and rotated there.
- **Dashboard:** all containers + host stats, one-click restart for a
  misbehaving container.
- **Reverse proxy:** Coolify's **traefik** replaces the caddy container (the
  caddy service is dropped on this pathway; TLS = self-signed or
  Let's Encrypt DNS-01 via your Cloudflare token — 4B step 5).
- **Backups:** Coolify → personal S3 for the two host paths that hold
  everything (4B step 9).

**Out of scope for all pathways:** remote power control (e.g., GPIO → power
button, for remote recovery from a kernel panic) is a **separate project**
with its own ADR — not part of any phase 4 pathway.

## Prerequisite
Phases 1–3 complete — host reachable over NetBird, llama-swap healthy on
`:9931`, UFW rules in place (`02-os/2B-REMOTE_ACCESS.md` §4).
