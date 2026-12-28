# LXC-RDP — Debian 12 LXC build

Single-command installer for **Debian 12 (Bookworm)** LXC containers. It uses QEMU TCG software emulation (no `/dev/kvm`), creates a QCOW2 Windows 10 disk, installs noVNC/websockify behind Nginx Basic Authentication on `127.0.0.1:7979`, and installs `cloudflared` without logging in or creating a tunnel.

## Run

Run as root:

```bash
bash install.sh
```

Or, after uploading this folder to GitHub at `debian/`, run:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/OWNER/REPOSITORY/main/debian/install.sh)
```

## Windows ISO

During installation, open Microsoft's [Windows 10 ISO page](https://www.microsoft.com/en-in/software-download/windows10ISO), select Windows 10 22H2, choose a language and 64-bit download, then paste the generated direct URL when prompted. The installer accepts Microsoft's `software-download.microsoft.com`, `download.microsoft.com`, and `software.download.prss.microsoft.com` download hosts. Links expire; generate a fresh one if needed.

## Requirements and limitations

- Debian 12 Bookworm, x86_64, root access, working APT repositories and outbound internet.
- systemd must be PID 1. LXC must permit QEMU TCG and the required process/socket operations. `/dev/kvm` is not required.
- At least 2 GB guest RAM and 32 GB guest disk are enforced; 4 GB RAM and 50 GB disk are more practical for testing.
- Leave host RAM and disk available for Debian, QEMU and the ISO. The installer checks currently available memory and free disk space.
- TCG is software emulation and can be very slow, especially with only 2 vCores.
- Windows setup is interactive through noVNC. This installer does not silently install Windows or bypass licensing.
- Nginx binds to `127.0.0.1:7979`; do not expose that port publicly. Cloudflare Tunnel is the intended remote-access path.
- `cloudflared` is installed only. The installer does not log in, create a tunnel, or use a token. Create a remotely-managed tunnel in Cloudflare, set its Public Hostname service to `http://localhost:7979`, then run `/opt/wrdp/connect-cloudflare.sh` and paste the tunnel token.
- Windows 10 reached end of support on 14 October 2025. Consider ESU or a supported operating system.

## Files and services

- `/opt/wrdp/vm/windows10.qcow2` — virtual disk
- `/opt/wrdp/vm/windows10_22h2_x64.iso` — installation ISO
- `/opt/wrdp/ACCESS.txt` — noVNC URL and generated login
- `/var/log/wrdp-install.log` — installer log
- Services: `wrdp-qemu.service`, `wrdp-novnc.service`, `nginx.service`
