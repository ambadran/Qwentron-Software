# Phase 1 — BIOS setup (manual, prerequisite)

Nothing in this repo automates this. It is manual work, done once, before the OS install, at the board.

**Applies to:** X99-class motherboards. Verified on the ASUS X99-E/WS (C612 chipset, PCIe 3.0) with an RTX 3090 + RTX 5070 Ti.

## Why BIOS matters
Two things cannot be fixed in software:

1. **PCIe address space** — the GPUs' BARs (Base Address Registers) need address space above the 4 GB boundary. Without it, the OS cannot map the cards (`BAR0 failed to allocate memory` in dmesg — the Phase 3 fix needs this BIOS setting in place first).
2. **Blackwell GSP initialization** — X99-class BIOS leaves the GPU's WPR2 write-protect region set at cold boot, so the NVIDIA driver cannot bring up 50-series (Blackwell) cards at all (the boot-time reset fix is in `03-bare-metal/gpu/NVIDIA_DRIVERS.md`).

## Settings

| Setting | Value | Typical location (X99 BIOS) | Why |
|---|---|---|---|
| CSM (legacy/CSM support) | **Disable** | Boot tab | Pure UEFI boot; CSM (legacy compatibility) interferes with modern GPU init and above-4G address space. ⚠ My inference |
| Above 4G Decoding | **Enable** | Advanced → PCI/PCIe configuration | GPU BARs (≥ 256 MB; the 5070 Ti's BAR1 is much larger) need address space above the 4 GB boundary. |
| UEFI OS Type / boot target | **"Other OS"** (NOT "Windows UEFI") | Boot tab | The board's UEFI boot-mode selector; "Windows UEFI" tunes boot behavior for Windows, "Other OS" is the correct choice for Linux. Exact label varies by board. ⚠ My inference on the mechanism |
| PCIe link speed, all lanes | **Force Gen3** (or the max the specific board supports) | Advanced → PCIe configuration | X99 is a PCIe 3.0 platform (≈ 15.75 GB/s per x16). Gen4-capable cards may attempt Gen4 negotiation this platform cannot train reliably; pinning to the board's max gives stable link training. Gen3 x16 is more than enough for inference workloads. ⚠ My inference |

## Open items
- **TBD — confirm:** the original builder's notes say there are *more* BIOS settings beyond these four. Append board-specific extras here as they are documented.
- **Keyboard:** keep a USB keyboard with **separate F2 and ESC keys** connected until Phase 3 is verified. (Original notes: "important later" — exact reason: TBD — confirm.)

## Verify
Boot from the installer USB. In the live environment:

```bash
lspci | grep -iE 'vga|3d|display'   # both GPUs should be listed as PCI devices
```

(WRP2 / NVRM errors in dmesg at this point are **expected** for the 5070 Ti — that is what the Phase 3 boot-time reset fixes.)
