# Hardware profile — <TEMPLATE>

Copy this file to `hardware/<your-board>-<gpu1>-<gpu2>/PROFILE.md` and fill everything in. A profile is the single source of truth for one board + GPU combination.

## Machine

| Component | Spec |
|---|---|
| Motherboard | |
| Chipset / PCIe generation | |
| CPU | |
| RAM | |
| Storage | |
| GPU 1 (VRAM, architecture) | |
| GPU 2 (VRAM, architecture) | |
| Combined VRAM | |
| PCI addresses (from `lspci -tv`) | |
| Host user | |

## Verified software (the only known-working combination)

| Component | Value | Note |
|---|---|---|
| NVIDIA driver | | |
| Kernel (HWE if required) | | |
| CUDA | | |
| llama.cpp | | |
| llama-swap | | |
| Model | | |
| Services | | |

## Known issues & fixes

| Issue | Symptom | Fix | Status |
|---|---|---|---|
| | | | |

## BIOS notes (deltas vs `01-bios/1A-BIOS_SETUP.md`)
-

## Scripts (machine-specific, if any)
-
