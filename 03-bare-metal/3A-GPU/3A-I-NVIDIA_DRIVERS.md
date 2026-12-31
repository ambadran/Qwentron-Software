# GPU drivers (NVIDIA)

## Generic (any NVIDIA GPU)
```bash
ubuntu-drivers list --gpgpu                 # list available drivers
sudo apt install nvidia-driver-<ver>-open   # open kernel-module flavor
sudo reboot
nvidia-smi                                  # every expected GPU must appear
```
If a GPU is missing: `sudo dmesg | grep -iE 'nvrm|bar|pci'` and triage from the **first** error.

## 🎯 Profile: X99 + RTX 3090 + RTX 5070 Ti (mixed 30/50-series)
⚠ Only follow this if your situation is extremely similar to this rig (mixing 30- and 50-series NVIDIA GPUs). Otherwise: do your own research.

The only combination that works here (real-world tested): **`nvidia-driver-580-open`**.
```bash
ubuntu-drivers list --gpgpu                 # confirm the 580-open option is listed
sudo apt install nvidia-driver-580-open
sudo reboot
```

**Expected state after this step (do not panic):**
- `nvidia-smi` shows **only the RTX 3090**.
- The 5070 Ti is missing, and `dmesg` shows — in sequence — **two separate problems**:
  1. `BAR0 failed to allocate memory` — the GPU's memory-mapped BAR does not fit the address space.
  2. *(appears only after #1 is fixed)* `NVRM: ... unexpected WPR2 already up, cannot proceed with booting GSP` — Blackwell's GSP firmware will not init because the X99 BIOS left the WPR2 write-protect region set at cold boot.

Fix them in that order.

### Fix 1 — `BAR0 failed to allocate` → HWE kernel
```bash
sudo apt install --install-recommends linux-generic-hwe-24.04
sudo reboot
```
The HWE (hardware-enablement) kernel carries the newer PCI/BIOS resource allocation the board needs. After reboot the BAR0 error is gone and the WPR2 error now appears in dmesg — problem 1 dead, problem 2 next.

> ⚠ **Anti-pattern (verified on this rig):** adding `pci=realloc` to the GRUB command line (`/etc/default/grub`) — the fix half the internet recommends for BAR allocation errors — **does NOT work** on this platform. It does not fix `BAR0 failed to allocate memory`. Only the HWE kernel update does. Do not waste time on it.

### Fix 2 — `WPR2 already up` → boot-time PCIe reset (the big boss)
**Background:** Blackwell's GSP secure-boot flow requires the WPR2 region to be torn down before GSP init. X99-class BIOS leaves WPR2 set at cold boot, so the driver's first probe fails and the card never appears. The only working recovery without a full reboot is a **PCIe Secondary Bus Reset (SBR)** on the upstream root port — during SBR the GPU's own FMC tears WPR2 down, and the driver's re-probe then succeeds. (Sources: NVIDIA open-gpu-kernel-modules [#1080](https://github.com/NVIDIA/open-gpu-kernel-modules/issues/1080), [#1442](https://github.com/NVIDIA/open-gpu-kernel-modules/issues/1442). This is a platform × architecture property, not a board-model property — any 50-series card in an X99-class machine needs this.)

**The solution** (field-verified, in service 3+ months at time of writing): a boot script + systemd unit that:
1. waits 30 s for the OS to settle (`WAITING`),
2. removes the 5070 Ti's PCI functions (`pci remove`),
3. pulses SBR on the upstream root port (`setpci BRIDGE_CONTROL`),
4. waits 60 s (GSP cold-boot lock on this platform),
5. rescans the PCI bus and writes `READY` to `/run/5070ti_state`.

Install:
```bash
cd ~ && [ -d Qwentron-Software ] || git clone https://github.com/ambadran/Qwentron-Software
cd Qwentron-Software
sudo apt install -y pciutils                     # setpci — used by the init script
sudo install -m 755 hardware/x99-rtx3090-rtx5070ti/scripts/5070ti-init.sh /usr/local/bin/5070ti-init.sh
sudo cp hardware/x99-rtx3090-rtx5070ti/scripts/nvidia-5070ti-init.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable nvidia-5070ti-init.service
sudo reboot
```

⚠ **BDFs are hardcoded.** The script targets this rig's addresses: GPU functions `0000:05:00.0` / `0000:05:00.1` behind root port `0000:00:03.0`. On another machine, find yours with `lspci -tv` and edit the script (no auto-detect by design). If multiple cards sit behind the same root port (same secondary bus), one SBR pulse + one rescan covers all of them — only the `remove` lines must list every card's functions.

Notes:
- The RTX 3090 (Ampere) is immune to WPR2 — the script exists for the 5070 Ti and deliberately leaves the 3090 alone.
- The state file `/run/5070ti_state` (`WAITING` → `INITIALIZING` → `READY`) is a **synchronization point**: the llama-swap service blocks on it (see `3B-inference/3B-II-LLAMA_SWAP.md`).

### Verify
```bash
tail -f /run/5070ti_state                # watch it walk WAITING → INITIALIZING → READY
nvidia-smi                               # BOTH GPUs, correct VRAM (24 GB + 16 GB)
```
Debug: `sudo journalctl -u nvidia-5070ti-init.service`, `sudo dmesg | tail -n 50`.
