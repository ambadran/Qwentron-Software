# Hardware profile — X99-E/WS + RTX 3090 + RTX 5070 Ti (the original Qwentron)

The machine all `🎯 Profile` callouts in this repo refer to. Everything here is field-verified on the production rig (2026-12).

## Machine

| Component | Spec |
|---|---|
| Motherboard | ASUS X99-E/WS (C612 chipset, PCIe 3.0) |
| CPU | Intel Xeon E5-1650 v4 |
| RAM | 4× 16 GB DDR4 ECC 2666 (64 GB) — upgrade to 4× 32 GB in progress (negotiated 2026-11-21) |
| Storage | 128 GB NVMe M.2 (installed); 2 TB Kioxia Exceria Plus G3 purchased 2026-12-22 (install pending) |
| GPU 1 | RTX 3090, 24 GB (Ampere) — WPR2-immune |
| GPU 2 | RTX 5070 Ti, 16 GB (Blackwell) — Gigabyte EAGLE OC SFF — PCI `0000:05:00.0` / `0000:05:00.1`, upstream root port `0000:00:03.0` |
| Combined VRAM | 40 GB |
| Host user | `mr-a-717` (home `/home/mr-a-717`) |

## Verified software (the only known-working combination)

| Component | Value | Note |
|---|---|---|
| NVIDIA driver | `nvidia-driver-580-open` | Only driver that works on this rig |
| Kernel | `linux-generic-hwe-24.04` (HWE) | Required — fixes the BAR0 allocation failure |
| CUDA | 13.1 (runfile, drivers unchecked) | Only version tested working |
| llama.cpp | master, built from source | Build dir `~/llama.cpp/llama.cpp-cuda/llama.cpp2/build-cuda` |
| llama-swap | v285 (2026-12-20) | Listens on `0.0.0.0:9931` |
| Model | Qwen3.8-27B UD-Q8_K_L (~29 GB) + mmproj-F16 | `~/local_models/` |
| Services | `nvidia-5070ti-init.service`, `llama-swap.service` | `llama-swap` gates on `/run/5070ti_state` = `READY` |

## Known issues & fixes

| Issue | Symptom | Fix | Status |
|---|---|---|---|
| BAR0 allocation | `dmesg`: `BAR0 failed to allocate memory`, 5070 Ti missing | HWE kernel (NOT `cpu=realloc` in GRUB — verified non-working) | Fixed |
| WPR2 (Blackwell GSP) | `dmesg`: `unexpected WPR2 already up`, 5070 Ti missing | Boot-time PCIe Secondary Bus Reset: `init-5070ti.sh` + `nvidia-5070ti-init.service` (`scripts/`) | Fixed — running 3+ months |
| Host-RAM OOM | kernel OOM-killer kills `llama-server` every few days of heavy use (64 GB − 56 GiB `--cache-ram` ≈ zero headroom) | llama-swap auto-restart (survivable); permanent fix = 128 GB RAM upgrade (in progress); free experiment = `--cache-ram 40960` | Managed / fix in progress |
| Zero VRAM headroom | boot log: `--fit` refuses to shrink (`-ngl 999` pinned); `cudaMalloc failed` retry during MTP draft-context creation (self-recovers) | Accept until third GPU; acceptance criterion = boot log with zero cudaMalloc failures | Accepted |

## Scripts
- `scripts/init-5070ti.sh` → install to `/usr/local/bin/init-5070ti.sh` (BDFs hardcoded for this rig — see `03-bare-metal/gpu/NVIDIA_DRIVERS.md`)
- `scripts/nvidia-5070ti-init.service` → install to `/etc/systemd/system/`
