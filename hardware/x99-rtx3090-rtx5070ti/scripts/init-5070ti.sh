#!/bin/bash
# Qwentron — 5070 Ti (Blackwell) boot-time initialization
# Installs as: /usr/local/bin/init-5070ti.sh (run by nvidia-5070ti-init.service)
#
# WHY: X99-class BIOS leaves the GPU's WPR2 write-protect region set at cold
# boot, so the NVIDIA driver's first probe of a Blackwell GPU fails with
# "unexpected WPR2 already up, cannot proceed with booting GSP". The only
# working recovery is a PCIe Secondary Bus Reset (SBR) on the upstream root
# port — during SBR the GPU's own FMC tears WPR2 down and a re-probe succeeds.
#
# Sequence: 30 s OS settle -> remove the 5070 Ti's PCI functions -> 3 s ->
# SBR pulse on the root port -> 60 s (GSP cold-boot lock on this platform)
# -> PCI rescan -> READY.
#
# State file: /run/5070ti_state (WAITING / INITIALIZING / READY)
#   llama-swap blocks on this file reading READY before starting llama-server.
#
# BDFs are HARDCODED for the original Qwentron (Gigabyte EAGLE OC SFF):
#   GPU functions: 0000:05:00.0 / 0000:05:00.1
#   root port:     0000:00:03.0
# On another machine, find yours with `lspci -tv` and edit the lines below
# (no auto-detect by design — decision 2026-11-21). If multiple Blackwell
# cards share the same root port, list all their functions in the remove
# section; the SBR + rescan then runs once for the whole secondary bus.

STATE_FILE="/run/5070ti_state"

echo "WAITING (Letting OS settle for 30s...)" > "$STATE_FILE"
sleep 30

echo "INITIALIZING (Waiting 60s for Blackwell GSP...)" > "$STATE_FILE"
echo 1 > /sys/bus/pci/devices/0000:05:00.0/remove
echo 1 > /sys/bus/pci/devices/0000:05:00.1/remove
sleep 3
# SBR pulse: set the Secondary Bus Reset bit on the root port, then clear it
setpci -s 00:03.0 BRIDGE_CONTROL.w=0040:0040
sleep 2
setpci -s 00:03.0 BRIDGE_CONTROL.w=0000:0040
sleep 60
echo 1 > /sys/bus/pci/rescan
sleep 10
echo "READY" > "$STATE_FILE"
