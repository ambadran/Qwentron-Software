# Qwentron-Software

The complete software stack to bring a Qwentron-class machine up and running — from BIOS to a fully operational local AI assistant. Written for humans, in four phases, each ending with a verification gate.

**Status:** Phases 1–3 are written from a machine running in production (the original Qwentron). Phase 4 (Hermes AI services) is fully documented: `04-hermes-docker/` holds both deployment pathways (direct compose / Coolify), backup & restore, pinned compose files, and the bootstrap script.

## Phases

| Phase | Delivers | Docs |
|---|---|---|
| 1. BIOS setup | Manual prerequisite: GPU address space + UEFI boot settings | `01-bios/1A-BIOS_SETUP.md` |
| 2. OS + secure remote access | Ubuntu Server 24.04 LTS (headless), key-only SSH, NetBird VPN | `02-os/` |
| 3. Bare-metal AI stack | NVIDIA driver, CUDA, llama.cpp source build, llama-swap service | `03-bare-metal/` |
| 4. Hermes AI services (Docker) | Agent gateway, web UI, search + extract backends, cache, reverse proxy — three deployment pathways (direct compose / co-located Coolify / external Coolify control plane) | `04-hermes-docker/` |

## How to use
1. Read this file, then `hardware/<your-profile>/PROFILE.md`.
2. Follow the phases **in order**. Do not skip the **Verify** gate at the end of each doc.
3. Docs are written generic-first. Machine-specific steps are marked `🎯 Profile: ...` — if your hardware differs, substitute your own.

## Hardware profiles
A profile = one board + GPU combination with its verified settings (driver version, CUDA version, GPU weight split, quirks, fixes).

- `hardware/x99-rtx3090-rtx5070ti/` — the original Qwentron. The only tested profile so far.
- **New hardware:** copy `hardware/_template/PROFILE.md`, fill it in, and add `🎯 Profile` callouts to the phase docs wherever behavior diverges.

## Conventions
- **No secrets in this repo.** Templates use `<PLACEHOLDER>`s; real keys live on the host (systemd unit environment / `~/.hermes/.env`).
- **Verified claims are dated.** Inferences are marked `⚠ My inference`.
- **The live stack wins.** If a doc and a running system disagree, re-derive from the live system and update the doc.
