# Hardware profile — X99-E/WS + RTX 3090 + RTX 5070 Ti (the original Qwentron)

The machine all `🎯 Profile` callouts in this repo refer to. Everything here is field-verified on the production rig (2026-12).

## Why X99 with modern NVIDIA GPUs (the "weird" choice, justified)
The platform is deliberately old and the GPUs deliberately new. The trade:

- **Price:** X99 motherboards (and their Xeon CPUs) cost a fraction of the newer AMD workstation platform — Threadripper boards + CPUs can run up to **7× more expensive**.
- **GPU ceiling:** the X99's PLX multiplexer supports **up to 7 GPUs at full Gen3 speed** — plenty of headroom for scaling.
- **The cost — no tensor parallelism:** without TP, maximum speed is bounded by the **slowest** card's memory bandwidth. On this rig both cards sit at ≈ 900 GB/s (nearly identical), so the penalty is small.
- **Why that is fine here:** the extra tokens/s that tensor parallelism would buy only matters if you are loading much bigger (smarter) models at very low context windows (barely one slot). This build targets the opposite: running **many** 27B dense-tier models in parallel at a comfortable **40–57 T/s** — especially as GPUs are added over time. If your use case is one huge model at a low context window in a single slot, this hardware is not optimized for it.

## Machine

| Component | Spec |
|---|---|
| Motherboard | ASUS X99-E/WS (C612 chipset, PCIe 3.0) |
| CPU | Intel Xeon E5-1650 v4 |
| RAM | 4× 16 GB DDR4 ECC 2666 (64 GB) |
| Storage | 128 GB NVMe M.2 |
| GPU 1 | RTX 3090, 24 GB (Ampere) — WPR2-immune |
| GPU 2 | RTX 5070 Ti, 16 GB (Blackwell) — Gigabyte EAGLE OC SFF — PCI `0000:05:00.0` / `0000:05:00.1`, upstream root port `0000:00:03.0` |
| Combined VRAM | 40 GB |
| Host user | `<host-user>` (home `/home/<host-user>`) — the user who owns `~/.hermes` |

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
| WPR2 (Blackwell GSP) | `dmesg`: `unexpected WPR2 already up`, 5070 Ti missing | Boot-time PCIe Secondary Bus Reset: `5070ti-init.sh` + `nvidia-5070ti-init.service` (`scripts/`) | Fixed — running 3+ months |
| Host-RAM OOM | kernel OOM-killer kills `llama-server` every few days of heavy use (64 GB − 56 GiB `--cache-ram` ≈ zero headroom) | llama-swap auto-restart (survivable) | Managed |
| Zero VRAM headroom | boot log: `--fit` refuses to shrink (`-ngl 999` pinned); `cudaMalloc failed` retry during MTP draft-context creation (self-recovers) | Accepted characteristic of the 40 GB budget | Accepted |

## Scripts
- `scripts/5070ti-init.sh` → install to `/usr/local/bin/5070ti-init.sh` (BDFs hardcoded for this rig — see `03-bare-metal/3A-GPU/3A-I-NVIDIA_DRIVERS.md`)
- `scripts/nvidia-5070ti-init.service` → install to `/etc/systemd/system/`
