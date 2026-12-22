# Phase 4 — Hermes AI services (Docker compose) — PENDING

The final phase: the 6-container `docker-compose` stack that brings the AI assistant itself up:

| Container | Role |
|---|---|
| `searxng` | Rate-limit-free metasearch (web-search backend) |
| `valkey` | searxng cache |
| `crawl4ai` | Web page extraction backend (token-gated, localhost) |
| `hermes-agent` | The agent gateway (the assistant) — API server on :8642 |
| `hermes-webui` | The chat UI — :8787 |
| `caddy` | Reverse proxy bound to the NetBird IP (Cloudflare-TLS-capable for remote access) |

**Status:** not yet written in this repo. The field-verified compose file, Caddyfile, and per-service notes land in the next working session. The live snapshot of record is in the Qwentron project's `docs/current-stack.md` (internal project context).

**Prerequisite:** phases 1–3 complete — host reachable over NetBird, llama-swap healthy on `:9931`.
