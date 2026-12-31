# 4C — Backup & restore (agent state, workspace, new machine)

Hermes ships a first-class backup/restore pair — this doc is the tested
procedure around it.

## The official tool (verified live on the reference X99 machine, 2026-12-27)

```bash
hermes backup -o ~/qw-backup-$(date +%F).zip     # whole Hermes home → one zip
hermes import ~/qw-backup-<date>.zip --force     # restore on the target rig
```

- `hermes backup` = "a zip archive of the entire Hermes configuration, skills,
  sessions, and data (excludes the hermes-agent codebase)". Measured on the
  reference machine: **~700 MB zip, ~90 s** (the home dir is ~10 GB raw — caches,
  uv-cache and tool binaries are excluded).
- The zip holds **every agent, memory, persona (SOUL.md), skills,
  conversations, scheduled jobs, settings, and keys/logins** (`.env`,
  `auth.json`, `gh-config/`). **It is a secrets bundle — private S3 or local
  drive only, never git.**
- `hermes import` restores into the target's Hermes home. `--force`
  overwrites without prompts; it writes an undo point first.
- Docs: Hermes "Backup & Transfer" page (Settings ▸ Backup & Transfer in the
  Desktop/Webapp UI runs the same `hermes backup`).

## The complete backup list

| # | What | How | Size (measured 2026-12-27) |
|---|---|---|---|
| 1 | **Agent brain** — config.yaml (every setting: model, web backends, plugin/skill on/off, compression, browser, telemetry), SOUL.md, `memories/` (USER + MEMORY), skills/ (all custom + bundled), plugins/ (the 3 providers), webui/ (full session history + UI settings), cron, kanban, state.db (session store), `.env`, auth.json, Google tokens, gh-config (PAT), skins | `hermes backup -o <zip>` | ~700 MB |
| 2 | **Project context** — the workspace (`~/hermes-workspace`: `projects/`, `.hermes.md`, analysis folders) | its git repos (below) | ~150 MB |
| 3 | **Host identity** — `~/.gitconfig` (in-container git identity) + `~/.ssh` (your PC's keys in authorized_keys, known_hosts) | `tar czf host-identity.tar.gz -C ~ .gitconfig .ssh` | KB |
| 4 | **Model weights** (~29 GB GGUF + mmproj) | from your model backup drive (or re-download from the source) | ~29 GB |

**Not backed up — rebuilt from this repo:** the hermes install (4A step 6),
the llama.cpp build (phase 3), the camofox image (bootstrap), the llama-swap
config + 5070 Ti init service (phase 3, they're in this repo), docker named
volumes (auto-seeded), UFW rules (2B §4), dotfiles (your own repo).

### Workspace repos (item 2)
The workspace is versioned as one or more git repos (each with its own
remote — check each directory's `git remote -v` on the machine you're moving from).

Restore = clone them back into the workspace location.

## One-time backup (on the old machine)

```bash
# 1. agent brain (secrets — handle privately)
hermes backup -o ~/qw-backup-$(date +%F).zip

# 2. host identity
tar czf ~/host-identity-$(date +%F).tar.gz -C ~ .gitconfig .ssh

# 3. workspace — push/clone its repos
cd ~/hermes-workspace/projects && git add -A && git commit -m "..." && git push
# (repeat for each workspace repo)

# 4. models — from your backup drive (or they're already there)

# move the zip + tar to your S3 / backup drive. Done.
```

## New machine — the full flow (restore from backup)

This flow also exercises the entire repo end-to-end.

1. **Phases 1–3, strictly from this repo.** BIOS → OS + remote access → GPU /
   CUDA / llama.cpp / llama-swap. During 3B-II, copy the GGUF + mmproj from
   your backup drive to `~/local_models/` (same paths as phase 3's llama-swap
   config) BEFORE `sudo systemctl enable llama-swap && sudo reboot` — the
   boot-time `hooks.on_startup.preload` wants the weights to be there (a
   missing model only fails the preload and cold-loads the first request,
   but the ordering costs nothing). The new machine is now a verified AI host
   with no agent state.
2. **Restore the agent:**
   ```bash
   # as the host user — install the host hermes CLI first (4A step 6):
   curl -fsSL https://hermes-agent.nousresearch.com/install.sh | bash
   export PATH="$HOME/.local/bin:$PATH"   # this shell may not see it yet
   hermes import ~/qw-backup-<date>.zip --force
   # workspace: clone its repos back into ~/hermes-workspace/
   # host identity:
   tar xzf host-identity-<date>.tar.gz -C ~
   chown -R $(id -un):$(id -gn) ~/.hermes ~/hermes-workspace ~/.gitconfig ~/.ssh
   # bind-mount sources must exist, user-owned (Docker creates missing ones as root:root)
   mkdir -p ~/hermes-workspace ~/.hermes/uv-cache
   # camofox image — the --verify step below does NOT build it:
   docker images camofox-browser --format '{{.Repository}}:{{.Tag}}' \
     | grep -q camofox-browser:31376c27 || echo "build it per 4A Step 3 first"
   ```
3. **Bootstrap verify:**
   `04-hermes-docker/bootstrap/hermes-bootstrap.sh --verify`
   — after a clean restore this is a no-op; it reports anything the zip didn't
   cover and full mode fills gaps.
4. **Deploy the stack:** pathway 1 (`docker compose up -d`, 4A step 10) or
   Coolify (4B steps 3–8 — add the new machine as the Coolify host, same env
   values, same compose).
5. **Verification gates** (4A step 11 / 4B step 8) — the new machine should be
   indistinguishable from the old one: same memory, same skills, same
   sessions, same web behavior.

## Ongoing protection (end state)

- **Coolify → personal S3** (pathways 2/3): scheduled file-level backups of
  the two host paths that hold everything — `~/.hermes` and
  `~/hermes-workspace` (4B step 9). The same two targets the one-time backup
  covers: one mechanism, two jobs.
- **Point-in-time zips:** `hermes backup` on demand (the zip is portable and
  self-describing; the S3 archives are the continuous safety net).
- **Workspace:** git — the repos *are* the backup.
