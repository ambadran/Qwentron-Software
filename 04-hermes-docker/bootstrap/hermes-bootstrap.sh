#!/usr/bin/env bash
# ============================================================================
# hermes-bootstrap.sh — one-time host preparation for the Qwentron Hermes stack.
#
# All steps are IDEMPOTENT — safe to re-run. Existing values are NEVER
# overwritten; the script only adds what is missing and verifies the rest.
#
# What it does:
#   1.  Installs the host hermes CLI (skipped if present)
#   2.  Writes ~/.hermes/.env (Hermes runtime env) — adds missing keys only
#   3.  Removes a stale SEARXNG_URL key if present (agents restored from a pre-camofox backup)
#   4.  Writes ~/docker/hermes/.env (compose interpolation) + copies the
#       compose file and Caddyfile from this repo (only if missing)
#   5.  Sets hermes config (model, web backends, agent behavior, telemetry,
#       plugin on/off)
#   6.  Installs + enables the three web-provider plugins (skipped if present)
#   7.  Writes ~/.hermes/gh-config/hosts.yml (only if missing)
#   8.  Sets the global git identity (only if unset)
#   9.  Creates the ~/hermes-workspace + ~/.hermes/uv-cache skeletons (only if missing)
#  10.  Builds the pinned camofox image (only if missing)
#
# Usage (on the AI host, as the host user who owns ~/.hermes):
#   cd <repo>/04-hermes-docker/bootstrap
#   cp .env.bootstrap.example .env && $EDITOR .env && chmod 600 .env
#   ./hermes-bootstrap.sh              # full bootstrap
#   ./hermes-bootstrap.sh --verify     # check-only: report, write nothing
#   ./hermes-bootstrap.sh --skip-camofox   # skip the camofox image build
#
# RESTORING AN EXISTING AGENT? Run `hermes import <zip>` FIRST (4C), then run
# this script with --verify — it confirms the restore is complete.
# ============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HERMES_HOME="${HERMES_HOME:-$HOME/.hermes}"
COMPOSE_DIR="$HOME/docker/hermes"
WORKSPACE="$HOME/hermes-workspace"

# Pinned versions (2026-12-27). Bump here + in ../docker/compose*.yml together.
CAMOFOX_IMAGE="camofox-browser:31376c27"
CAMOFOX_REPO="https://github.com/jo-inc/camofox-browser"
CAMOFOX_SHA="31376c27db94204ffdc635ae71a7f61328e91a5e"
CRAWL4AI_PLUGIN_REPO="https://github.com/SolerSoft/hermes-crawl4ai"

VERIFY_ONLY=0
SKIP_CAMOFOX=0
for arg in "$@"; do
  case "$arg" in
    --verify) VERIFY_ONLY=1 ;;
    --skip-camofox) SKIP_CAMOFOX=1 ;;
    *) echo "ERROR: unknown argument: $arg (use --verify / --skip-camofox)" >&2; exit 2 ;;
  esac
done

ENV_FILE="$SCRIPT_DIR/.env"
if [[ ! -f "$ENV_FILE" ]]; then
  echo "ERROR: $ENV_FILE not found." >&2
  echo "Copy .env.bootstrap.example to .env, fill it in, then: chmod 600 .env" >&2
  exit 1
fi
set -a; source "$ENV_FILE"; set +a

missing=()
for v in HOST_USER LLAMA_API_KEY CAMOFOX_API_KEY CRAWL4AI_API_TOKEN \
         GH_TOKEN GITHUB_TOKEN GH_USER API_SERVER_KEY HERMES_WEBUI_PASSWORD MODEL_NAME; do
  [[ -n "${!v:-}" ]] || missing+=("$v")
done
if ((${#missing[@]})); then
  echo "ERROR: empty/missing values in $ENV_FILE: ${missing[*]}" >&2
  exit 1
fi

pass() { echo "  [ok]   $1"; }
skip() { echo "  [skip] $1 (already present)"; }
warn() { echo "  [WARN] $1"; }

say() { echo; echo "==> $1"; }

# add_missing_key FILE KEY VALUE — appends only if KEY= is not already in FILE.
add_missing_key() {
  local file="$1" key="$2" value="$3"
  if [[ -f "$file" ]] && grep -qE "^${key}=" "$file"; then
    skip "$key in ${file}"
  elif [[ $VERIFY_ONLY -eq 1 ]]; then
    warn "$key missing from ${file} (full mode will add it)"
  else
    printf "%s='%s'\n" "$key" "$value" >> "$file"   # quoted: survives source/dotenv with special chars
    pass "$key added to ${file}"
  fi
}

[[ "$(id -un)" == "$HOST_USER" ]] || \
  warn "running as '$(id -un)', not HOST_USER='$HOST_USER' — data will be owned by '$(id -un)'"

say "1. hermes CLI (host)"
if command -v hermes >/dev/null 2>&1; then
  skip "hermes CLI"
elif [[ $VERIFY_ONLY -eq 1 ]]; then
  warn "hermes CLI not installed"
else
  curl -fsSL https://hermes-agent.nousresearch.com/install.sh | bash
  export PATH="$HOME/.local/bin:$PATH"   # may not be in PATH in this shell yet
  pass "hermes CLI installed (a cosmetic 'pnpm out of sync' warning is normal)"
fi

say "2. ${HERMES_HOME}/.env (Hermes runtime)"
[[ $VERIFY_ONLY -eq 0 ]] && mkdir -p "$HERMES_HOME"
add_missing_key "$HERMES_HOME/.env" LLAMA_API_KEY "$LLAMA_API_KEY"
add_missing_key "$HERMES_HOME/.env" CAMOFOX_URL "http://camofox:9377"
add_missing_key "$HERMES_HOME/.env" CRAWL4AI_URL "http://crawl4ai:11235"
add_missing_key "$HERMES_HOME/.env" CRAWL4AI_API_TOKEN "$CRAWL4AI_API_TOKEN"
add_missing_key "$HERMES_HOME/.env" GH_TOKEN "$GH_TOKEN"
add_missing_key "$HERMES_HOME/.env" GITHUB_TOKEN "$GITHUB_TOKEN"
if [[ $VERIFY_ONLY -eq 0 && -f "$HERMES_HOME/.env" ]]; then
  if grep -q '^SEARXNG_URL=' "$HERMES_HOME/.env"; then
    grep -v '^SEARXNG_URL=' "$HERMES_HOME/.env" > "$HERMES_HOME/.env.tmp" \
      && mv "$HERMES_HOME/.env.tmp" "$HERMES_HOME/.env"
    pass "removed stale SEARXNG_URL (pre-camofox restore)"
  fi
  chmod 600 "$HERMES_HOME/.env"
fi

say "3. ${COMPOSE_DIR}/.env (compose interpolation) + compose files"
if [[ $VERIFY_ONLY -eq 0 ]]; then
  mkdir -p "$COMPOSE_DIR"
  # cp -n exits 0 even when it skips, so check first to report truthfully
  if [[ -f "$COMPOSE_DIR/docker-compose.yml" ]]; then
    skip "docker-compose.yml"
  else
    cp "$SCRIPT_DIR/../docker/compose-edge.yml" "$COMPOSE_DIR/docker-compose.yml" \
      && pass "copied compose-edge.yml -> docker-compose.yml" || warn "compose-edge.yml copy failed"
  fi
  if [[ -f "$COMPOSE_DIR/Caddyfile" ]]; then
    skip "Caddyfile"
  else
    cp "$SCRIPT_DIR/../docker/Caddyfile" "$COMPOSE_DIR/Caddyfile" \
      && pass "copied Caddyfile (replace <your-domain>)" || warn "Caddyfile copy failed"
  fi
fi
add_missing_key "$COMPOSE_DIR/.env" WANTED_UID "$(id -u)"
add_missing_key "$COMPOSE_DIR/.env" WANTED_GID "$(id -g)"
add_missing_key "$COMPOSE_DIR/.env" NETBIRD_IP "${NETBIRD_IP:-}"
add_missing_key "$COMPOSE_DIR/.env" CLOUDFLARE_API_TOKEN "${CLOUDFLARE_API_TOKEN:-}"
add_missing_key "$COMPOSE_DIR/.env" CAMOFOX_API_KEY "$CAMOFOX_API_KEY"
add_missing_key "$COMPOSE_DIR/.env" CRAWL4AI_API_TOKEN "$CRAWL4AI_API_TOKEN"
add_missing_key "$COMPOSE_DIR/.env" GH_TOKEN "$GH_TOKEN"
add_missing_key "$COMPOSE_DIR/.env" GITHUB_TOKEN "$GITHUB_TOKEN"
add_missing_key "$COMPOSE_DIR/.env" API_SERVER_KEY "$API_SERVER_KEY"
add_missing_key "$COMPOSE_DIR/.env" HERMES_WEBUI_PASSWORD "$HERMES_WEBUI_PASSWORD"
if [[ $VERIFY_ONLY -eq 0 && -f "$COMPOSE_DIR/.env" ]]; then
  chmod 600 "$COMPOSE_DIR/.env"
fi

say "4. hermes config"
if [[ $VERIFY_ONLY -eq 1 ]]; then
  cfg="$HERMES_HOME/config.yaml"
  grep -q 'search_backend: camofox_search'  "$cfg" 2>/dev/null && pass "web.search_backend=camofox_search"  || warn "web.search_backend is not camofox_search"
  grep -q 'extract_backend: crawl4ai'       "$cfg" 2>/dev/null && pass "web.extract_backend=crawl4ai"       || warn "web.extract_backend is not crawl4ai"
  grep -q 'keyless_fallback: false'         "$cfg" 2>/dev/null && pass "web.keyless_fallback=false"         || warn "web.keyless_fallback is not false"
  grep -q 'context_length: 240128'          "$cfg" 2>/dev/null && pass "model.context_length=240128"        || warn "model.context_length is not 240128"
else
  hermes config set model.provider custom
  hermes config set model.base_url "${MODEL_BASE_URL:-http://172.17.0.1:9931/v1}"
  hermes config set model.default "$MODEL_NAME"
  hermes config set model.key_env LLAMA_API_KEY   # key stays in env — never in config.yaml
  hermes config set model.context_length "${CONTEXT_LENGTH:-240128}"

  hermes config set auxiliary.vision.provider custom
  hermes config set auxiliary.compression.provider custom
  hermes config set auxiliary.web_extract.provider custom

  hermes config set agent.image_input_mode native
  hermes config set agent.max_turns 150
  hermes config set agent.reasoning_effort xhigh
  hermes config set terminal.backend local
  hermes config set terminal.cwd /workspace
  hermes config set compression.threshold 0.9

  hermes config set web.search_backend camofox_search
  hermes config set web.extract_backend crawl4ai
  hermes config set web.extract_char_limit 30000
  hermes config set web.keyless_fallback false

  hermes config set telemetry.shared_metrics.enabled false
  hermes config set telemetry.shared_metrics.send false

  # camofox is the browser — the stock headless-chromium plugin is disabled
  hermes plugins disable browser/browser_use
  pass "hermes config applied"
fi

say "5. web-provider plugins (install BEFORE first container start)"
if [[ -d "$HERMES_HOME/plugins/camofox" ]]; then
  skip "plugin camofox (official catalog; verified v1.2.3)"
elif [[ $VERIFY_ONLY -eq 1 ]]; then warn "plugin camofox not installed"
else hermes plugins install camofox; pass "plugin camofox installed"; fi

if [[ -d "$HERMES_HOME/plugins/web-camofox-search" ]]; then
  skip "plugin web-camofox-search"
elif [[ $VERIFY_ONLY -eq 1 ]]; then warn "plugin web-camofox-search not installed"
else hermes plugins install ambadran/hermes-web-camofox-search; \
     pass "plugin web-camofox-search installed (verified v1.2 / commit 96663bb)"; fi

if [[ -d "$HERMES_HOME/plugins/web-crawl4ai" ]]; then
  skip "plugin web-crawl4ai (SolerSoft, unmodified upstream)"
elif [[ $VERIFY_ONLY -eq 1 ]]; then warn "plugin web-crawl4ai not installed"
else git clone --depth 1 "$CRAWL4AI_PLUGIN_REPO" "$HERMES_HOME/plugins/web-crawl4ai"; \
     pass "plugin web-crawl4ai installed"; fi

if [[ $VERIFY_ONLY -eq 0 ]]; then
  hermes plugins enable camofox
  hermes plugins enable web-camofox-search
  hermes plugins enable web-crawl4ai
  pass "plugins enabled"
fi
echo "  NOTE (hard-won): web-provider plugins register PER PROCESS. If you ever"
echo "  install/enable one while the stack is running, restart BOTH hermes-agent"
echo "  AND hermes-webui — the CLI's 'Gateway reloaded plugins' covers neither."

say "6. GitHub auth (in-container gh) + git identity"
if [[ -f "$HERMES_HOME/gh-config/hosts.yml" ]]; then
  skip "gh-config/hosts.yml"
elif [[ $VERIFY_ONLY -eq 1 ]]; then
  warn "gh-config/hosts.yml missing"
else
  mkdir -p "$HERMES_HOME/gh-config"
  cat > "$HERMES_HOME/gh-config/hosts.yml" <<EOF
github.com:
    oauth_token: ${GH_TOKEN}
    user: ${GH_USER}
EOF
  chmod 600 "$HERMES_HOME/gh-config/hosts.yml"
  pass "gh-config/hosts.yml written (read-only PAT)"
fi
if [[ $VERIFY_ONLY -eq 0 ]]; then
  git config --global user.name  >/dev/null 2>&1 || git config --global user.name  "$GH_USER"
  git config --global user.email >/dev/null 2>&1 || git config --global user.email "${GH_EMAIL:-$GH_USER@users.noreply.github.com}"
  pass "git identity checked/set"
fi

say "7. workspace ($WORKSPACE)"
[[ $VERIFY_ONLY -eq 0 ]] && mkdir -p "$WORKSPACE/projects" "$HERMES_HOME/uv-cache"  # both are compose bind sources — Docker would root:root them
if [[ -f "$HERMES_HOME/SOUL.md" && -f "$HERMES_HOME/memories/USER.md" && -f "$WORKSPACE/.hermes.md" ]]; then
  pass "identity files present (SOUL.md, memories/USER.md, workspace .hermes.md)"
else
  warn "identity files missing — a RESTORED agent should have them (run hermes import first);"
  warn "a FRESH agent must have them authored deliberately (see 4A step 9)"
fi

say "8. camofox image ($CAMOFOX_IMAGE)"
if docker image inspect "$CAMOFOX_IMAGE" >/dev/null 2>&1; then
  skip "image $CAMOFOX_IMAGE"
elif [[ $SKIP_CAMOFOX -eq 1 ]]; then
  warn "camofox build skipped (--skip-camofox); image $CAMOFOX_IMAGE not present"
elif [[ $VERIFY_ONLY -eq 1 ]]; then
  warn "image $CAMOFOX_IMAGE not built yet"
else
  tmp="$(mktemp -d)"
  git init -q "$tmp/camofox"
  git -C "$tmp/camofox" remote add origin "$CAMOFOX_REPO"
  git -C "$tmp/camofox" fetch -q --depth 1 origin "$CAMOFOX_SHA"
  git -C "$tmp/camofox" checkout -q "$CAMOFOX_SHA"
  docker build -q -f Dockerfile.ci -t "$CAMOFOX_IMAGE" "$tmp/camofox"
  rm -rf "$tmp"
  pass "image $CAMOFOX_IMAGE built (pinned commit ${CAMOFOX_SHA:0:8}, ~3-5 min)"
fi

say "Done"
if [[ $VERIFY_ONLY -eq 1 ]]; then
  echo "Verify mode — no changes were made."
else
  echo
  echo "Next steps:"
  echo "  Pathway 1:   cd ~/docker/hermes && docker compose up -d   (then 4A step 11 gates)"
  echo "  Pathways 2/3: deploy docker/compose.yml via Coolify         (then 4B step 8 gates)"
fi
