# Phase 4 — Hermes AI services (Docker)

The final phase: the container stack that brings the AI assistant itself up — the agent gateway, the chat UI, the web search + web extract backends, the cache, and the reverse proxy.

**Status (2026-12-22):** in design. The deployment pathways are settled (below). The final service list is pending the owner's selection — SearXNG (search) and crawl4AI (web extract) are being replaced; the compose templates are written once that is locked. The live snapshot of record (current production pair) is in the Qwentron project's `docs/current-stack.md` (internal project context).

## Services (current production pair; search + extract pending re-selection)

| Service | Role |
|---|---|
| `hermes-agent` | The agent gateway (the assistant) — API server on :8642 |
| `hermes-webui` | The chat UI — :8787 |
| `searxng` (+ `valkey` cache) | Rate-limit-free metasearch (interim — being replaced) |
| `crawl4ai` | Web page extraction backend, token-gated on localhost (interim — being replaced) |
| reverse proxy | Public entry on the NetBird IP — caddy (pathway 1) or traefik (pathways 2–3) |

## The three deployment pathways

| | **1 — direct compose** | **2 — Coolify co-located** | **3 — external Coolify control plane** |
|---|---|---|---|
| Setup | `docker compose up -d` on the host | Coolify installed on the **same** host | Coolify on a **separate device** (Raspberry Pi / personal VPS) on the same NetBird |
| Monitoring | none (ssh + `docker ps`) | Coolify dashboard (containers, host stats, logs) | Coolify dashboard, reachable from any NetBird device |
| Deploys | manual (edit + `docker compose up`) | Coolify deploys on git push | Coolify deploys on git push |
| Env / secrets | on the host (`~/.hermes/.env`, systemd units) | centralized in Coolify's env UI | centralized in Coolify's env UI |
| Backups | manual | manual | Coolify → Atomize S3 (volumes + workspaces) |
| Reverse proxy | caddy container | Coolify's traefik | Coolify's traefik |
| Extra load on the AI host | ~none | ~2–4 GB RAM ⚠ | ~none (the Pi carries it) |
| If the AI host dies | stack down | stack down **and** Coolify down (blind) | stack down, Coolify stays up (status/logs still reachable) |
| If the Coolify device dies | n/a | stack down **and** Coolify down | stack keeps running; deploy/restart unavailable until the Pi is back |

**Pathway 1 — the baseline.** What the current production rig runs: compose directly on the host, caddy as reverse proxy, no monitoring. Simplest, zero extra moving parts — the guide documents this pathway first and in full.

**Pathway 2 — Coolify on the same machine.** All Coolify benefits with no extra device. ⚠ My flag: on an OOM-adjacent host (the profile rig: 64 GB − 56 GiB session cache ≈ zero headroom), co-locating Coolify's ~2–4 GB footprint worsens the known OOM problem — choose pathway 2 only on a machine with real RAM headroom.

**Pathway 3 — external Coolify control plane (the owner's target).**
- **Git-driven deploys:** push to `main` → Coolify pulls → compose + code redeploy automatically, from any device. Consequence for this repo: compose files carry **`${PLACEHOLDER}` env vars only** — every real value (most of them secrets) lives in Coolify's env-vars UI, generated and rotated there, not scattered across the host.
- **Dashboard:** all containers + host stats, one-click restart for a misbehaving container.
- **Reverse proxy:** Coolify's **traefik** replaces the caddy container (the caddy service is dropped on this pathway; TLS via Let's Encrypt or Cloudflare origin certs — details in the pathway 3 doc).
- **Backups:** Coolify → Atomize S3 for the important volumes + persistent workspaces.

**Considerations before committing to pathway 3:**
- Do not build pathway 3 before the final service list is locked — otherwise the compose work is written twice.
- The future GPIO → X99 power-button remote power toggle (remote recovery from a kernel panic — a real past incident) is a **separate project** with its own ADR; it is not part of any phase 4 pathway.

## Pending (blocked on the owner's final stack)
- Final search + extract service selection (replacing SearXNG + crawl4AI)
- Compose templates with env placeholders (caddy variant for pathway 1; traefik variant for pathways 2–3)
- Pathway 3 Coolify deployment doc: Pi prep, git app setup, env-var list, traefik route for the domain, S3 backup config
- (Future, separate project) GPIO power toggle

## Prerequisite
Phases 1–3 complete — host reachable over NetBird, llama-swap healthy on `:9931`, UFW rules in place (`02-os/2B-REMOTE_ACCESS.md` §4).
