# LXC-RDP — Ubuntu LXC build

Single-command installer for Ubuntu 22.04/24.04 LXC containers. It uses QEMU TCG software emulation (no `/dev/kvm`), creates a QCOW2 Windows 10 disk, installs noVNC/websockify behind Nginx Basic Authentication on TCP 7979, and installs `cloudflared` without logging in or creating a tunnel.

## Run

```bash
bash install.sh
```

Or host `install.sh` in your GitHub repository and run it using the raw GitHub URL.

## Important Windows ISO step

Microsoft creates expiring, language-specific ISO download URLs. During installation, open the official [Windows 10 ISO page](https://www.microsoft.com/en-in/software-download/windows10ISO), select Windows 10 22H2, choose a language and 64-bit download, then paste the resulting direct `software-download.microsoft.com` URL into the installer. The script downloads the ISO itself.

## Requirements / limitations

- Ubuntu 22.04 or 24.04, root access, apt, outbound internet.
- LXC must allow QEMU TCG and permit the required networking/listening socket operations. No `/dev/kvm` is required.
- At least 2 GB guest RAM and 32 GB guest disk are enforced; more is recommended.
- TCG is slow. Performance depends heavily on host CPU and LXC limits.
- Windows installation is interactive through noVNC; this does not silently install Windows or bypass licensing.
- Port 7979/TCP must be allowed by the VPS provider/firewall.
- systemd must be PID 1 for automatic service startup. If systemd is unavailable inside the LXC, the installer writes service units but cannot enable them.
- `cloudflared` is installed only. No `cloudflared tunnel login`, token, tunnel creation, or tunnel connection is performed.
- Windows 10 reached end of support on 14 October 2025. Consider Extended Security Updates or a supported operating system.

## Files

- `/opt/wrdp/vm/windows10.qcow2` — virtual disk
- `/opt/wrdp/vm/windows10_22h2_x64.iso` — installation ISO
- `/opt/wrdp/ACCESS.txt` — noVNC URL and generated login
- `/var/log/wrdp-install.log` — installer log

## Services

- `wrdp-qemu.service`
- `wrdp-novnc.service`
- `nginx.service`

## Security

noVNC is not exposed directly. Nginx listens on 7979 and requires the generated Basic Auth credentials. QEMU's VNC server listens only on localhost.
