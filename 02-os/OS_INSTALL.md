# Phase 2 — OS install: Ubuntu Server 24.04 LTS (headless)

**Why this OS:** it works on this stack and is the de-facto standard server-OS choice. No other OS has been tested or considered — this guide is Ubuntu-24.04-specific.

## You need in hand
- Bootable USB with Ubuntu Server 24.04 LTS
- HDMI display (temporary — removable after this phase)
- Keyboard with separate F2 + ESC keys (keep connected until Phase 3 is verified)
- Ethernet cable (internet for install, updates, and NetBird)

## Install
Follow the standard Ubuntu Server installer. Only two non-default choices:

| Step | Choice | Why |
|---|---|---|
| Storage layout | **Uncheck "Add to LVM group"** | Plain partitioning, no LVM layer on a single-disk server. ⚠ My inference on the reason (the original notes state the choice, not the reason) |
| Storage layout | **Check "Erase disk"** | Wipe everything; this is a dedicated server. |

Everything else: defaults. The installer offers to set up SSH during install — the original build did all SSH/VPN work by hand after first boot, which is what this phase documents.

## First boot (console)
1. `ip link show` → note the **MAC address**.
2. **(Optional but recommended)** Router settings: assign a **static local IP** for that MAC. Why: a stable address for `known_hosts`, the NetBird flow, and everything that points at this server later.
3. Continue to `REMOTE_ACCESS.md`.

## Verify
- `ip a` shows the static IP (if you reserved one).
- A LAN device can `ping` it.
- You can log in locally at the console.
