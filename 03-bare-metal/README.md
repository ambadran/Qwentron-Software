# Phase 3 — Bare-metal AI stack

What runs directly on the host (not in Docker), in install order:

| # | Component | Doc | Purpose |
|---|---|---|---|
| 1 | NVIDIA driver (580-open, profile) | `3A-GPU/3A-I-NVIDIA_DRIVERS.md` | Kernel driver for both GPUs + the 5070 Ti boot fix |
| 2 | CUDA toolkit (13.1, profile) | `3A-GPU/3A-II-CUDA.md` | GPU compute runtime for llama.cpp |
| 3 | llama.cpp (source build) | `3B-inference/3B-I-LLAMA_CPP.md` | The inference engine |
| 4 | llama-swap (systemd service) | `3B-inference/3B-II-LLAMA_SWAP.md` | Crash-proofing proxy in front of `llama-server` + model switching |

## Hardware gate
⚠ Steps marked `🎯 Profile` are verified **only** for X99 + RTX 3090 + RTX 5070 Ti (driver version, CUDA version, the WPR2 fix, the GPU weight split). Other GPU combinations: use the generic steps and do your own research for the rest — this guide will not cover them.

## Why llama-swap is not optional
Under heavy multi-session use a RAM-tight host exhausts its system RAM (the X99 hardware profile runs near its RAM ceiling — see its known-issues table) and the kernel OOM-killer kills `llama-server`. llama-swap restarts it automatically — without it, every OOM is a manual restart.
