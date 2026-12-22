# llama-swap — the model-server service

llama-swap (<https://github.com/mostlygeek/llama-swap>) is a reverse proxy in front of `llama-server`.

## What it does (and why it is mandatory)
1. **Crash-proofing — the big one.** It re-runs `llama-server` automatically whenever the OS kills the process for whatever reason. This host exhausts its system RAM under heavy multi-session use and the kernel OOM-killer kills `llama-server` — without llama-swap, every crash is a manual restart. With it, you just notice one unusually long prefill afterwards.
2. **Model switching (the next use case).** When an HTTP request arrives for a different registered model, it kills the current `llama-server` instance and spins up the requested one. Example: register an abliterated variant, pick it in Hermes' model dropdown, and the next prompt triggers the swap — zero manual work.
3. **Warm boot.** `hooks.on_startup.preload` launches and loads the model's weights into VRAM at service start, so the first request is not a cold load.

## Install
Latest release at time of writing: **v285** (2026-12-20) — always grab the newest from the [releases page](https://github.com/mostlygeek/llama-swap/releases):
```bash
curl -LO https://github.com/mostlygeek/llama-swap/releases/download/v285/llama-swap_285_linux_amd64.tar.gz
tar -xzf llama-swap_285_linux_amd64.tar.gz
sudo mv llama-swap /usr/local/bin
```
⚠ Correction: the original notes say `tar -xvf` — `-z` is required for `.tar.gz`.
(The tarball extracts a single `llama-swap` binary plus docs/changelog — the `mv` above works as-is.)

## Config
`$HOME/llama-swap/config.yaml` — copy `templates/llama-swap-config.yaml` and fill every `<PLACEHOLDER>`. The `llama-server` command itself is documented flag-by-flag in `LLAMA_SERVER_FLAGS.md`.

Config facts (verified against llama-swap's official config schema, 2026-12):

| Key | Value here | Meaning |
|---|---|---|
| `healthCheckTimeout` | `600` | Seconds to wait for a model to be ready to serve (the countdown restarts whenever load progress is reported). Default is 120 — a ~29 GB model load legitimately takes minutes, so it must be raised or llama-swap kills a healthy-but-slow boot. |
| `hooks.on_startup.preload` | model ID | Warm boot: load weights into VRAM at service start. |
| `models.<id>.ttl` | `0` | `0` = **never** auto-unload (single-model rig). A positive N unloads the model after N s of inactivity. |
| `${PORT}` in `cmd` | — | llama-swap auto-assigns the upstream port (from `startPort`, default 5800) and substitutes the macro. llama-swap itself owns the stable address (`:9931` here) that Hermes hits. |
| `${env.VAR}` in `cmd` | — | Env-var macro: reads the process environment (substituted before other macros). The systemd unit's `Environment=` line provides the API key, so the real key never appears in the config file or in git. |

## systemd unit
`/etc/systemd/system/llama-swap.service` — copy `templates/llama-swap.service` and fill the placeholders (`<USER>`, `<API_KEY>`).

> ⚠⚠ **The ordering trap.** llama-swap must not start `llama-server` before the 5070 Ti init has finished — otherwise the instance starts against a half-initialized GPU and everything fails. The unit enforces this:
> 1. `ExecStartPre` blocks until `/run/5070ti_state` reads `READY` (written by the 5070 Ti init script).
> 2. `TimeoutStartSec=180` — systemd must be given time for the wait: the 5070 Ti sequence (PCIe detach + SBR + 60 s GSP lock) takes ~100 s. The default 90 s start timeout would fail the service.
>
> The template also adds `After=nvidia-5070ti-init.service` — explicit unit ordering on top of the state-file gate (the original unit carried a comment inviting exactly this line; it was simply never filled in).

```bash
sudo cp 03-bare-metal/inference/templates/llama-swap.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable llama-swap.service
sudo reboot
```

## Verify
```bash
systemctl status llama-swap.service     # active (running)
nvidia-smi                              # llama-server process, VRAM populated
curl -s http://localhost:9931/health    # through the llama-swap port
journalctl -u llama-swap -f             # watch it manage the upstream
```
After this, **everything that runs on bare metal is set up** — phase 3 done.
