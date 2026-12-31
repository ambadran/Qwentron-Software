# 4A — Build from scratch (pathway 1: direct compose on the host)

**Scope:** the complete Hermes software stack on a fresh Ubuntu host — end state:
all five services running (agent gateway, web UI, camofox, crawl4ai, caddy).
**Assumed already up:** phases 1–3 of this repo — llama-swap serving the model at
`172.17.0.1:9931` (OpenAI-compatible `/v1`). Docker is installed in step 0.

Verified against the live system 2026-12-26; version pins 2026-12-27.
Zero patches to Hermes core code — every deviation from stock is a named,
documented component (Appendix A).

**Choosing a pathway?** This doc is the manual, no-monitoring pathway (caddy is
the TLS edge). For the Coolify deployment (dashboard, git-push deploys, S3
backup), see `4B-COOLIFY.md`. For backing up / restoring the agent itself, see
`4C-BACKUP_RESTORE.md`.

```
host
├── llama-swap :9931            (LLM — assumed running)
└── docker (bridge br-hermes 172.19.0.0/16)
    ├── hermes-agent  :8642/api (gateway + agent runtime; official image)
    ├── hermes-webui  :8787     (Web UI; custom ghcr build — Appendix A)
    ├── camofox       :9377     (camofox-browser; built from official repo, pinned)
    ├── crawl4ai      :11235    (extract engine; official image)
    └── caddy         :80/443   (TLS edge on the NetBird IP; custom ghcr build)
```

## Version pins (2026-12-27 — upgrade SOP at the end of this doc)

| Component | Pin |
|---|---|
| `nousresearch/hermes-agent` | `sha256:ef0650d523ee1b5ab32c779acabc446d9936869a9932591553688a62bcf0c42f` |
| `ghcr.io/nesquena/hermes-webui` | `sha256:4126a85d86340558716775251242a32de964929173b55e2f374c446badb66c91` |
| `unclecode/crawl4ai` | `sha256:4603d7c4d69769673dfa1214fa9abbcac2a874d4d9af07d784782af528b65c68` |
| `serfriz/caddy-cloudflare` | `sha256:351cf3af97a7e6be951b110d231b3ce1d97e77a7accbbc005ec0ee495436c929` |
| `camofox-browser` | commit `31376c27db94204ffdc635ae71a7f61328e91a5e` → image tag `camofox-browser:31376c27` |

## Step 0 — Accounts & prerequisites

| Item | Used for |
|---|---|
| Docker + Compose v2 | everything |
| NetBird node on this host | caddy binds to `${NETBIRD_IP}` for remote access |
| Cloudflare account + API token (DNS zone edit) | caddy-cloudflare image: DNS-01 TLS for your domain |
| A domain with DNS in Cloudflare, **DNS-only (grey cloud) A record** pointing at this host's NetBird IP | TLS cert issuance + reachability |
| GitHub account + **fine-grained PAT (read-only)** | in-container `gh`; **no write tokens for the agent — pushes are human-only** |
| Host user | owns `~/.hermes`, `~/docker/hermes`, `~/hermes-workspace` |

> Docker + Compose v2: installed in this step (below) — phases 1–3 don't need
> it, and no earlier doc installs it.

Host packages:

> The A record is DNS-only on purpose: the host is reachable only over NetBird,
> so Cloudflare's proxy (orange cloud) could never reach it.

Host packages:
```bash
sudo apt update && sudo apt install -y git curl ca-certificates
# gh CLI (adjust to your package manager of choice)
curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
  | sudo tee /etc/apt/keyrings/githubcli-archive.gpg
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive.gpg] https://cli.github.com/packages stable main" \
  | sudo tee /etc/apt/sources.list.d/github-cli.list
sudo apt update && sudo apt install -y gh

# Docker Engine + Compose v2 (official convenience script: docker-ce + compose plugin)
curl -fsSL https://get.docker.com | sh
sudo usermod -aG docker "$USER"   # then open a NEW shell / re-SSH (group change)
```

## Step 1 — Directory skeleton

```bash
mkdir -p ~/docker/hermes
mkdir -p ~/hermes-workspace
mkdir -p ~/.hermes/plugins ~/.hermes/gh-config ~/.hermes/uv-cache
```
(`~/.hermes/uv-cache` is a compose bind source — like `~/hermes-workspace`,
Docker would create it as root:root on first start if it doesn't exist.)

## Step 2 — Secrets (generate, never commit)

**File A: `~/docker/hermes/.env`** (compose interpolation only) — template:
this repo's `docker/.env.example`. Copy, fill, `chmod 600`.

**File B: `~/.hermes/.env`** (Hermes runtime — read by the containers):
```bash
LLAMA_API_KEY=<key expected by llama-swap>
CAMOFOX_URL=http://camofox:9377
CRAWL4AI_URL=http://crawl4ai:11235
CRAWL4AI_API_TOKEN=<same value as File A>
GH_TOKEN=<same PAT>
GITHUB_TOKEN=<same PAT>
```
```bash
chmod 600 ~/.hermes/.env
```
> Rule: secrets live only in these two `.env` files — never in the workspace,
> never in config.yaml, never in git. (`bootstrap/hermes-bootstrap.sh` writes
> both files for you, adding missing keys only.) Single-quote values that
> contain special characters (`#`, spaces, `&`, `$`).
>
> **Note:** `CAMOFOX_API_KEY` is deliberately NOT in File B. In this stack the
> Hermes process never receives it: camofox's core API is open, and the
> Bearer key only gates camofox's cookie-import routes, which we leave
> disabled. (The key still lives in File A, where the camofox service itself
> uses it.)

## Step 3 — Build the pinned camofox image (one-time)

No official registry image exists; the official repo's CI Dockerfile is the
supported build path (SHA256-pinned browser download, Xvfb, no source
compilation). Pin the clone to the verified commit:
```bash
tmp=$(mktemp -d)
git init -q "$tmp/camofox"
git -C "$tmp/camofox" remote add origin https://github.com/jo-inc/camofox-browser
git -C "$tmp/camofox" fetch -q --depth 1 origin 31376c27db94204ffdc635ae71a7f61328e91a5e
git -C "$tmp/camofox" checkout -q 31376c27db94204ffdc635ae71a7f61328e91a5e
docker build -f Dockerfile.ci -t camofox-browser:31376c27 "$tmp/camofox"
rm -rf "$tmp"
```
(~3–5 min. `bootstrap/hermes-bootstrap.sh` does exactly this, only when the
image is missing.)

## Step 4 — `~/docker/hermes/docker-compose.yml`

Use this repo's **`docker/compose-edge.yml`** — copy it to
`~/docker/hermes/docker-compose.yml`. It is pinned (Version pins above) and
carries the camofox keepalive settings (one browser 24/7, stable fingerprint —
prevents repeated queries being bot-walled). Service map:

| Service | Role | Notes |
|---|---|---|
| `crawl4ai` | web extract backend | token-gated, `127.0.0.1:11235`, 1 GB shm |
| `camofox` | stealth browser (search + `browser_*` tools) | pinned image; `127.0.0.1:9377`; keepalive env |
| `hermes-agent` | the agent gateway | `gateway run`; API on 8642; env from File B |
| `hermes-webui` | the chat UI | `127.0.0.1:8787`; entrypoint override clears a stale install lock |
| `caddy` | TLS edge | binds `${NETBIRD_IP}:80/443`; DNS-01 via Cloudflare token |

Network: fixed bridge `br-hermes` on `172.19.0.0/16` (your UFW rule allowing
9931 from `172.19.0.0/16` — Hermes → llama-swap, 2B §4 — depends on this subnet).

## Step 5 — `~/docker/hermes/Caddyfile`

Use this repo's `docker/Caddyfile` — copy it next to the compose file and
replace `<your-domain>`. It is standard Caddy + Cloudflare DNS-01 TLS,
proxying to the webui:
```
<your-domain> {
	tls {
		dns cloudflare {env.CLOUDFLARE_API_TOKEN}
	}
	reverse_proxy hermes-webui:8787
}
```
> DNS-01 is required, not optional, here: the host has no public IP, so
> Let's Encrypt's HTTP check can never reach it. The token comes from the
> caddy container's environment (`CLOUDFLARE_API_TOKEN`), never from this file.

## Step 6 — Hermes configuration (host CLI, before first start)

Install the host-side CLI (used for config + plugin management; the pnpm
"install out of sync" warning it may print is cosmetic — `hermes pm repair`
silences it):
```bash
curl -fsSL https://hermes-agent.nousresearch.com/install.sh | bash
```

All settings via `hermes config set` (never hand-edit config.yaml):
```bash
# --- model (local llama-swap) ---
hermes config set model.provider custom
hermes config set model.base_url http://172.17.0.1:9931/v1
hermes config set model.default <MODEL_NAME>            # e.g. Qwen3.8-27B-Q8-MTP; check /v1/models
hermes config set model.key_env LLAMA_API_KEY   # key stays in env — never in config.yaml
hermes config set model.context_length 240128           # must match llama-swap context size

# --- auxiliary models ride the same local endpoint ---
hermes config set auxiliary.vision.provider custom
hermes config set auxiliary.compression.provider custom
hermes config set auxiliary.web_extract.provider custom

# --- agent behavior ---
hermes config set agent.image_input_mode native
hermes config set agent.max_turns 150
hermes config set agent.reasoning_effort xhigh
hermes config set terminal.backend local
hermes config set terminal.cwd /workspace
hermes config set compression.threshold 0.9

# --- web layer (the point of this stack) ---
hermes config set web.search_backend camofox_search
hermes config set web.extract_backend crawl4ai
hermes config set web.extract_char_limit 30000
hermes config set web.keyless_fallback false            # no anonymous vendor fallback — local only

# --- privacy / hygiene ---
hermes config set telemetry.shared_metrics.enabled false
hermes config set telemetry.shared_metrics.send false
hermes plugins disable browser/browser_use              # camofox is the browser
```
(Optionally disable unused bundled skills to slim every session's context.)

> `bootstrap/hermes-bootstrap.sh` runs all of Steps 3–8 idempotently if you
> prefer one script to copy-paste.

## Step 7 — Plugins (install BEFORE first container start)

Installing before `up -d` means the first boot registers everything and the
restart gotcha below never triggers:
```bash
# official catalog — camofox browser tools (browser_*) — verified v1.2.3
hermes plugins install camofox

# web_search provider (the guide author's repo — pure Python stdlib, no extra deps) — verified v1.2 / 96663bb
hermes plugins install ambadran/hermes-web-camofox-search

# web_extract provider (third-party, unmodified upstream).
# NOTE: this is NOT the catalog entry "hermes-web-crawl4ai" (different author,
# different tool) — the extract provider is SolerSoft's plugin:
git clone https://github.com/SolerSoft/hermes-crawl4ai ~/.hermes/plugins/web-crawl4ai

hermes plugins enable camofox
hermes plugins enable web-camofox-search
hermes plugins enable web-crawl4ai
```

> **Hard-won gotcha:** web-provider plugins register **per process**. If you
> install/enable a provider plugin *after* the stack is running, restart BOTH
> `hermes-agent` AND `hermes-webui` (`docker compose restart hermes-agent
> hermes-webui`) — the webui serves WebUI sessions with its own in-process
> agent registry, and the CLI's "Gateway reloaded plugins" message covers
> neither for provider registration.

## Step 8 — GitHub auth (in-container `gh`)

```bash
# host gh (interactive login with your read-only PAT, or: gh auth login)
gh auth status

# token file the containers read (GH_CONFIG_DIR):
cat > ~/.hermes/gh-config/hosts.yml <<'EOF'
github.com:
    oauth_token: ***
    user: <github-username>
EOF
chmod 600 ~/.hermes/gh-config/hosts.yml

# commit identity for the in-container git:
git config --global user.name "<Name>"
git config --global user.email "<email>"
```
Rules: read-only PAT for the agent; **git push is human-only** (agent commits
locally, you review and push). After rotating a token: edit `hosts.yml`, then
verify in-container (`docker exec hermes-agent gh auth status`) — the
container reads the mounted file, not the host's `~/.config/gh`.

## Step 9 — Workspace (agent identity + project state)

`~/hermes-workspace` is the agent's project context folder, mounted at
`/workspace`. It carries the workspace charter (`.hermes.md`) plus
`projects/` for all project state:
```bash
mkdir -p ~/hermes-workspace/projects
cp /path/to/existing/.hermes.md ~/hermes-workspace/
cd ~/hermes-workspace && git init -b main
```
The agent's identity files live in the Hermes home, not the workspace:
`SOUL.md` (persona) at `~/.hermes/SOUL.md`, `USER.md` + `MEMORY.md` under
`~/.hermes/memories/`. For a genuinely fresh deployment, author these
deliberately: SOUL.md = assistant identity + working style, USER.md = who you
are, `.hermes.md` = workspace rules incl. "state lives in projects/, never in
identity files".

> **Restoring an existing agent instead of authoring one?** Skip Steps 6–9 —
> `hermes import <zip>` brings all of it back at once. See `4C-BACKUP_RESTORE.md`.

## Step 10 — Start the stack

> Pre-flight: the compose bind-mounts `/usr/bin/gh` and `~/.gitconfig`
> (steps 0 and 8). If either is missing, Docker silently creates an empty
> **directory** at that path on first start, breaking gh and git on both host
> and container. Verify:
> `test -f /usr/bin/gh && git config --global user.name >/dev/null`

```bash
cd ~/docker/hermes
docker compose up -d
docker compose ps        # all 5: running
docker compose logs -f hermes-agent   # watch first boot; Ctrl-C when settled
```

## Step 11 — Verification gates (each must pass before you trust the layer)

```bash
# shell vars for the gates below — compose .env if present (fresh flow),
# hermes .env otherwise (the --verify/restore flow may only have that one)
for f in "$HOME/docker/hermes/.env" "$HOME/.hermes/.env"; do
  [ -f "$f" ] && set -a && . "$f" && set +a
done

# 1. LLM — from INSIDE the container (this exercises the docker bridge + UFW path)
docker compose exec hermes-agent curl -sf http://172.17.0.1:9931/health
# If that fails on a fresh install: point model.base_url at
# http://172.19.0.1:9931/v1 — the container's own bridge gateway.
# llama-swap listens on 0.0.0.0:9931, so either address works.

# 2. camofox (health + browser connected) — no auth header: the core API is
#    open in this stack (see Step 2 note on CAMOFOX_API_KEY)
curl -s http://127.0.0.1:9377/health
# expect: {"ok":true,"engine":"camoufox","browserConnected":true,...}

# 3. crawl4ai
curl -s -H "Authorization: Bearer $CRAWL4AI_API_TOKEN" http://127.0.0.1:11235/health | head -5

# 4. Hermes itself
hermes doctor
```
Then in the WebUI (`https://<your-domain>`, password = `HERMES_WEBUI_PASSWORD`):
- **web_search:** "Search the web for: stm32f407 spi datasheet" → expect 5
  real results with resolved URLs (st.com PDF should appear). ~10 s/call.
- **web_extract:** "Extract the content of https://example.com" → clean text.
- **browser:** ask it to open a page with the browser tools → camofox drives.
- If web_search returns "no registered web search provider": restart both
  containers (Step 7 gotcha) and re-check
  `docker compose logs hermes-agent | grep "registered web provider"`.

## Step 12 — Day-to-day operations

- **Update official images (pinned):** pull the candidate, verify it, then
  update the digest in `docker-compose.yml` and re-up:
  ```bash
  docker pull <image>:<candidate-tag>        # inspect release notes first
  docker run --rm <image>:<candidate-tag> <smoke test>   # optional
  # edit the sha256 digest in docker-compose.yml
  docker compose up -d
  # re-run the Step 11 gates; rollback = restore the old digest + up -d
  ```
- **Update camofox:** re-run Step 3 with the new pinned commit + tag, bump the
  `image:` line, `docker compose up -d`.
- **Bot walls:** the search provider fails loudly ("Google bot wall") — back
  off, retry later. Escape hatch if this IP ever gets persistently flagged:
  camofox `PROXY_*` env vars (residential proxy, auto session rotation) in the
  compose service.
- **Secrets rotation:** edit the two `.env` files, then
  `docker compose up -d` (recreates containers with new env).
- **New provider plugin:** restart BOTH agent + webui (Step 7 gotcha).

---

## Appendix A — The only non-official components

| Component | Source | Custom? |
|---|---|---|
| hermes-agent image | `nousresearch/hermes-agent` (Docker Hub) | ✅ official |
| crawl4ai image | `unclecode/crawl4ai` (Docker Hub) | ✅ official |
| camofox image | built from `jo-inc/camofox-browser` `Dockerfile.ci` | official repo, one documented build step |
| camofox plugin | Hermes official catalog | ✅ official |
| web-camofox-search plugin | `ambadran/hermes-web-camofox-search` | built for this guide — one ~150-line stdlib Python file |
| web-crawl4ai plugin | `SolerSoft/hermes-crawl4ai` | third-party, unmodified upstream |
| hermes-webui image | `ghcr.io/nesquena/hermes-webui` | **custom build** (source: nesquena/hermes-webui; compose entrypoint override handles .install.lock/chmod) |
| caddy image | `serfriz/caddy-cloudflare` (Docker Hub) | **custom build** (caddy + Cloudflare DNS TLS module) |

Zero patches to Hermes core code. `/opt/hermes` in both containers comes
untouched from the official image (the `hermes-agent-src` named volume just
persists it).

## Appendix B — Reference: the resulting config.yaml (after step 6)

```yaml
model:
  provider: custom
  base_url: http://172.17.0.1:9931/v1
  default: Qwen3.8-27B-Q8-MTP
  key_env: LLAMA_API_KEY
  context_length: 240128
auxiliary:
  vision: {provider: custom}
  compression: {provider: custom}
  web_extract: {provider: custom}
agent:
  image_input_mode: native
  max_turns: 150
  reasoning_effort: xhigh
terminal:
  backend: local
  cwd: /workspace
  env_passthrough: [GH_CONFIG_DIR]
web:
  search_backend: camofox_search
  extract_backend: crawl4ai
  extract_char_limit: 30000
  keyless_fallback: false
plugins:
  enabled: [camofox, web-camofox-search, web-crawl4ai]
  disabled: [browser/browser_use]
telemetry:
  shared_metrics: {enabled: false, send: false}
compression:
  threshold: 0.9
```
