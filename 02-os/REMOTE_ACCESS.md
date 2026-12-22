# Phase 2 (cont.) — Secure remote access: key-only SSH + NetBird VPN

**Goal:** the server is reachable from anywhere in the world via key-only SSH over NetBird VPN, with **no inbound ports on the router**. After this phase, the display and keyboard come off.

## 1. From your local machine (Linux PC on the same LAN)
```bash
ssh-keygen -R <server's static IP>
```
⚠ Correction: the original build notes have `ssh-keygen -f "$HOME/.ssh/known_hosts -R <ip>` — that mashes together the syntax of two commands. The form above is correct: it removes any stale host key for that address from `~/.ssh/known_hosts` before the first connection (prevents a host-key-mismatch prompt).

Then, optionally (recommended):
```bash
ssh-copy-id <user>@<server's static IP>
```
Copies your public key into the server's `~/.ssh/authorized_keys`. Use an **ed25519** keypair (the modern `ssh-keygen` default). From here you can unplug the display and keyboard and work from your PC on your proper setup.

## 2. On the server — disable password authentication
```bash
sudo nano /etc/ssh/sshd_config
```
```
PasswordAuthentication no
KbdInteractiveAuthentication no
```
```bash
sudo systemctl restart ssh
```
⚠ Open a **second** SSH session (key-based, over the LAN) and confirm it works *before* closing the console session. Lockout risk.

Note: the file that matters is `~/.ssh/authorized_keys` (⚠ Correction: the original notes say `authorized_hosts` — that is not an SSH filename). It should hold only your trusted ed25519 public key.

## 3. NetBird VPN (self-hosted control plane)
Why: key-only SSH is solid, but only inside the LAN. NetBird (WireGuard-based) gives the server a stable `100.x` address reachable from anywhere — no inbound router ports at all.

1. **NetBird admin dashboard** → *Create new peer* (Linux server) → copy the **setup key** (the "setup key" row of the peer-creation flow shows it with an add button).
2. On the server (via LAN SSH):
   ```bash
   curl -fsSL https://pkgs.netbird.io/install.sh | sh
   netbird up --management-url <domain of your self-hosted netbird> --setup-key <setup key from step 1>
   ```
   > **Source of these commands:** the NetBird dashboard's own output — always copy them from the dashboard, because if NetBird changes its CLI syntax in a future update, the dashboard will reflect it. Reference: NetBird docs (doc.netbird.io), self-hosted Linux installation.
3. Confirm the connection:
   ```bash
   netbird status     # shows the assigned 100.x IP and a permanent connected state
   ```
4. `exit` the LAN SSH session. From your local machine:
   ```bash
   ssh <user>@<100.x netbird IP>
   ```
5. If that works, you have 100% key-only SSH access to the server from anywhere in the world — assuming your ed25519 public key is in the server's `~/.ssh/authorized_keys`.

**Security model:** no inbound router ports. All access = your ed25519 key + NetBird VPN membership.

## 4. (Optional, personal) Dotfiles
The original builder runs this on **any** machine he owns — it is not part of the AI stack; skip it if it isn't yours:
```bash
git clone https://github.com/ambadran/dotfiles
mv dotfiles .dotfiles
cd .dotfiles && git checkout linux
sudo .setup.sh
```
Installs tmux + vim (+ plugins) and the rest of the terminal comfort tooling in about two minutes.

## Verify (phase 2 gate)
From a device **outside** the LAN (phone on mobile data, another network — anything with NetBird installed):
```bash
ssh <user>@<100.x IP>
```
Must succeed with no password prompt. If it does: phase 2 is done — OS installed, secure remote access achieved, display and keyboard can come off.
