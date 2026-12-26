# Phase 4 — Hermes AI services (Docker)

The final phase: the container stack that brings the AI assistant itself up — the agent gateway, the chat UI, the web search + web extract backends, the cache, and the reverse proxy.

The deployment pathways below are settled; the compose templates and per-pathway deployment steps will be added to this directory. The live snapshot of record for the current working stack is in the Qwentron project's `docs/current-stack.md` (internal project context).

## Services (current working pair)

| Service | Role |
|---|---|
| `hermes-agent` | The agent gateway (the assistant) — API server on :8642 |
| `hermes-webui` | The chat UI — :8787 |
| `searxng` (+ `valkey` cache) | Rate-limit-free metasearch (web search backend) |
| `crawl4ai` | Web page extraction backend, token-gated on localhost |
| reverse proxy | Public entry on the NetBird IP — caddy (pathway 1) or traefik (pathways 2–3) |

## The three deployment pathways

| | **1 — direct compose** | **2 — Coolify co-located** | **3 — external Coolify control plane** |
|---|---|---|---|
| Setup | `docker compose up -d` on the host | Coolify installed on the **same** host | Coolify on a **separate device** (Raspberry Pi / personal VPS) on the same NetBird |
| Monitoring | none (ssh + `docker ps`) | Coolify dashboard (containers, host stats, logs) | Coolify dashboard, reachable from any NetBird device |
| Deploys | manual (edit + `docker compose up`) | Coolify deploys on git push | Coolify deploys on git push |
| Env / secrets | on the host (`~/.hermes/.env`, systemd units) | centralized in Coolify's env UI | centralized in Coolify's env UI |
| Backups | manual | manual | Coolify → personal S3 (volumes + workspaces) |
| Reverse proxy | caddy container | Coolify's traefik | Coolify's traefik |
| Extra load on the AI host | ~none | ~2–4 GB RAM ⚠ | ~none (the Pi carries it) |
| If the AI host dies | stack down | stack down **and** Coolify down (blind) | stack down, Coolify stays up (status/logs still reachable) |
| If the Coolify device dies | n/a | stack down **and** Coolify down | stack keeps running; deploy/restart unavailable until the Pi is back |

**Pathway 1 — the baseline.** Compose runs directly on the host, caddy is the reverse proxy, no monitoring. Simplest, zero extra moving parts — the guide documents this pathway first and in full.

**Pathway 2 — Coolify on the same machine.** All Coolify benefits with no extra device — the option for readers who don't want to buy a Pi or rent a VPS for pathway 3. ⚠ My flag: on a host running near its RAM ceiling (the profile rig does — see its known-issues table), co-locating Coolify's footprint worsens the known OOM problem — choose pathway 2 only on a machine with real RAM headroom.

**Pathway 3 — external Coolify control plane.**
- **Git-driven deploys:** push to `main` → Coolify pulls → compose + code redeploy automatically, from any device. Consequence for this repo: compose files carry **`${PLACEHOLDER}` env vars only** — every real value (most of them secrets) lives in Coolify's env-vars UI, generated and rotated there, not scattered across the host.
- **Dashboard:** all containers + host stats, one-click restart for a misbehaving container.
- **Reverse proxy:** Coolify's **traefik** replaces the caddy container (the caddy service is dropped on this pathway; TLS via Let's Encrypt or Cloudflare origin certs — details in the pathway 3 doc).
- **Backups:** Coolify → personal S3 for the important volumes + persistent workspaces.

**Out of scope for all pathways:** remote power control (e.g., GPIO → power button, for remote recovery from a kernel panic) is a **separate project** with its own ADR — not part of any phase 4 pathway.

## Prerequisite
Phases 1–3 complete — host reachable over NetBird, llama-swap healthy on `:9931`, UFW rules in place (`02-os/2B-REMOTE_ACCESS.md` §4).
