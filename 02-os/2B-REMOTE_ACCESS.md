# Phase 2 (cont.) — Secure remote access: key-only SSH + NetBird VPN

**Goal:** the server is reachable from anywhere in the world via key-only SSH over NetBird VPN, with **no inbound ports on the router**. After this phase, the display and keyboard come off.

**Assumption:** you connect from your own Unix/Linux machine on the same network as the server — your daily-driver PC, a laptop (including a MacBook running Linux), or another server. This guide does not cover Windows clients.

## 1. From your machine
```bash
ssh-keygen -R <server's static IP>
```
Removes any stale host key for that address from `~/.ssh/known_hosts` before the first connection — prevents a host-key-mismatch prompt.

Then (mandatory — do this BEFORE disabling password auth; it is your escape
hatch if the key setup is wrong):
```bash
ssh-copy-id <user>@<server's static IP>
```
Copies your public key into the server's `~/.ssh/authorized_keys`. Use an **ed25519** keypair (the modern `ssh-keygen` default). From here you can unplug the display and keyboard and work from your own machine.

## 2. On the server — disable password authentication

sshd reads `/etc/ssh/sshd_config.d/*.conf` at the **top** of `sshd_config`,
and the **first** matching directive wins. A fresh Ubuntu Server install ships
`50-cloud-init.conf` with `PasswordAuthentication yes` — lines appended below
the `Include` line are silently ignored. Harden in a drop-in that sorts first:
```bash
sudo tee /etc/ssh/sshd_config.d/00-hardening.conf <<'EOF'
PasswordAuthentication no
KbdInteractiveAuthentication no
EOF
sudo sshd -t && sudo systemctl reload ssh
```
Verify the **effective** config (not the file):
```bash
sudo sshd -T | grep -iE '^(passwordauthentication|kbdinteractiveauthentication)'
# must print: passwordauthentication no / kbdinteractiveauthentication no
```
⚠ Open a **second** SSH session (key-based, over the LAN) and confirm it works *before* closing the console session. Lockout risk.

Note: the file that matters is `~/.ssh/authorized_keys` — it should hold only your trusted ed25519 public key.

## 3. NetBird VPN
Why: key-only SSH is solid, but only inside the LAN. NetBird (WireGuard-based) gives the server a stable `100.x` address reachable from anywhere — no inbound router ports at all.

**Control plane — pick one before starting:**
- **Self-hosted (the X99 hardware profile's setup):** you deploy your own NetBird control plane (a VPS) and attach **your own domain** to it — the `--management-url` below is that domain. Peers, keys, and policy live entirely on your infrastructure.
- **NetBird's official cloud (app.netbird.io):** no infrastructure to run — accept that the control plane (peer registry, setup keys, management) runs on NetBird's cloud instead of your own. The peer-side flow below is identical; the dashboard just shows the cloud URL instead of your domain.

1. **NetBird admin dashboard** → *Create new peer* (Linux server) → copy the **setup key** (the "setup key" row of the peer-creation flow shows it with an add button).
2. On the server (via LAN SSH):
   ```bash
   curl -fsSL https://pkgs.netbird.io/install.sh | sh
   sudo netbird up --management-url <domain of your self-hosted netbird> --setup-key <setup key from step 1>
   ```
   > **Source of these commands:** the NetBird dashboard's own output — always copy them from the dashboard, because if NetBird changes its CLI syntax in a future update, the dashboard will reflect it. Reference: NetBird docs (doc.netbird.io), self-hosted Linux installation.
3. Confirm the connection:
   ```bash
   netbird status     # shows the assigned 100.x IP and a permanent connected state
   ```
4. `exit` the LAN SSH session. From your machine:
   ```bash
   ssh <user>@<100.x netbird IP>
   ```
5. If that works, you have 100% key-only SSH access to the server from anywhere in the world — assuming your ed25519 public key is in the server's `~/.ssh/authorized_keys`.

**Security model:** no inbound router ports. All access = your ed25519 key + NetBird VPN membership.

## 4. Defense in depth — UFW firewall
Key-only SSH over a VPN is the first layer; a host firewall is the second. Even if a later service binds a port it shouldn't, only the rules below are reachable. (The 80/443 rules are for the phase 4 reverse proxy — they sit dormant until that service exists.)

```bash
sudo ufw default deny incoming
sudo ufw default allow outgoing

# SSH — from the LAN, and from anywhere over NetBird (wt0)
sudo ufw allow from 192.168.1.0/24 to any port 22 proto tcp
sudo ufw allow in on wt0 to any port 22 proto tcp

# llama-swap — LAN, NetBird, and the Hermes docker bridge (phase 4)
sudo ufw allow from 192.168.1.0/24 to any port 9931 proto tcp
sudo ufw allow in on wt0 to any port 9931 proto tcp
sudo ufw allow from 172.19.0.0/16 to any port 9931 proto tcp   # Hermes containers to llama-swap

# Reverse proxy (phase 4) — HTTP/HTTPS on the NetBird interface
sudo ufw allow in on wt0 to any port 80 proto tcp
sudo ufw allow in on wt0 to any port 443 proto tcp

sudo ufw enable
sudo ufw status numbered
```

- Run this **after** the NetBird steps: `wt0` only exists once NetBird is up, and the SSH allows are in place before `ufw enable`, so you cannot lock yourself out (you are already in via LAN SSH). If `ufw` is missing: `sudo apt install -y ufw` first.
- `192.168.1.0/24` = the LAN subnet (X99 profile) — substitute your own. `172.19.0.0/16` = the Hermes docker bridge network (set in the phase 4 compose).
- "Anywhere on `wt0`" = any device on your NetBird network. NetBird membership is already key-gated, so that is your own fleet only.
- ufw applies each rule to both IPv4 and IPv6 by default — no separate v6 rules needed. Rules whose source is a v4 CIDR (the LAN and docker-bridge rules) have no v6 counterpart, which is why `status numbered` shows 11 rows for these 7 rules (the four `on wt0` rules each appear twice).

## 5. (Optional, personal) Dotfiles
If you keep a personal dotfiles repo (tmux/vim/terminal tooling), install it here — it is not part of the AI stack:
```bash
git clone <your-dotfiles-repo-url> dotfiles
mv dotfiles .dotfiles
cd .dotfiles && git checkout linux
sudo .setup.sh
```
Adjust branch name + setup command to your dotfiles repo's layout.

## Verify (phase 2 gate)
From a device **outside** the LAN (phone on mobile data, another network — anything with NetBird installed):
```bash
ssh <user>@<100.x IP>
```
Must succeed with no password prompt — through the UFW firewall from section 4. If it does: phase 2 is done — OS installed, secure remote access achieved, display and keyboard can come off.
