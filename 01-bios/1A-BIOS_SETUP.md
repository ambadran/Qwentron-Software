# Phase 1 — BIOS setup (manual, prerequisite)

Nothing in this repo automates this. It is manual work, done once, at the board, before the OS install.

**Applies to:** X99-class motherboards. Verified on the ASUS X99-E/WS (C612 chipset, PCIe 3.0) with an RTX 3090 + RTX 5070 Ti.

## What you need in hand
- Bootable USB with Ubuntu Server 24.04 LTS (used in phase 2)
- HDMI display — temporary; **not required again by the end of phase 2**
- Keyboard with an **F2 key** (or equivalent) — on X99 boards, F2 enters the BIOS setup (other boards may use Del / F12 / ESC — check the board manual). The display and keyboard are **not required by the end of phase 2** — remote access is established there and the console comes off.
- Ethernet cable (internet for phase 2: install, updates, NetBird)

## Why BIOS matters
Two things cannot be fixed in software:

1. **PCIe address space** — the GPUs' BARs (Base Address Registers) need address space above the 4 GB boundary. Without it, the OS cannot map the cards (`BAR0 failed to allocate memory` in dmesg — the Phase 3 fix needs this BIOS setting in place first).
2. **Blackwell GSP initialization** — X99-class BIOS leaves the GPU's WPR2 write-protect region set at cold boot, so the NVIDIA driver cannot bring up 50-series (Blackwell) cards at all (the boot-time reset fix is in `03-bare-metal/3A-GPU/3A-I-NVIDIA_DRIVERS.md`).

## Settings

| Setting | Value | Typical location (X99 BIOS) | Why |
|---|---|---|---|
| CSM (legacy/CSM support) | **Disable** | Boot tab | Pure UEFI boot; CSM (legacy compatibility) interferes with modern GPU init and above-4G address space. ⚠ My inference |
| Above 4G Decoding | **Enable** | Advanced → PCI/PCIe configuration | GPU BARs (≥ 256 MB; the 5070 Ti's BAR1 is much larger) need address space above the 4 GB boundary. |
| UEFI OS Type / boot target | **"Other OS"** (NOT "Windows UEFI") | Boot tab | The board's UEFI boot-mode selector; "Windows UEFI" tunes boot behavior for Windows, "Other OS" is the correct choice for Linux. Exact label varies by board. ⚠ My inference on the mechanism |
| PCIe link speed, all lanes | **Force Gen3** (or the max the specific board supports) | Advanced → PCIe configuration | X99 is a PCIe 3.0 platform (≈ 15.75 GB/s per x16). Gen4-capable cards may attempt Gen4 negotiation this platform cannot train reliably; pinning to the board's max gives stable link training. Gen3 x16 is more than enough for inference workloads. ⚠ My inference |

## Notes
- **Entering the BIOS:** on X99 boards, press **F2** repeatedly at power-on.
- **Other settings:** no further important BIOS settings are known (confirmed by the original builder, 2026-12-22). If a setting on your board proves necessary, document it in your hardware profile.

## Verify
> ⚠ There is no OS at this stage — run this check **after phase 2 (OS install) is complete**, from the installed system (the installer's live environment also works).

```bash
lspci | grep -iE 'vga|3d|display'   # BOTH GPUs should be listed as PCI devices
```

(The 5070 Ti appears here from its PCI configuration space even though the driver cannot init it yet — the driver-level WRP2 failure only becomes visible in phase 3, where it is fixed.)
