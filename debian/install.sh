#!/usr/bin/env bash
set -Eeuo pipefail

# LXC-RDP - Debian 12 LXC Windows 10 + noVNC installer
# Installs cloudflared only. It never logs in or creates a tunnel.

RED='\033[1;31m'; BLUE='\033[1;34m'; YELLOW='\033[1;33m'
GREEN='\033[1;32m'; WHITE='\033[1;37m'; CYAN='\033[1;36m'; RESET='\033[0m'

ROOT_DIR="/opt/wrdp"
VM_DIR="$ROOT_DIR/vm"
CONF="$ROOT_DIR/wrdp.conf"
LOG="/var/log/wrdp-install.log"

mkdir -p "$ROOT_DIR"
exec > >(tee -a "$LOG") 2>&1

clear 2>/dev/null || true
printf "${RED}╔══════════════════════════════════════════════════════╗${RESET}\n"
printf "${RED}║${WHITE}                       LXC-RDP                        ${RED}║${RESET}\n"
printf "${RED}║${BLUE}              AUTOMATIC RDP INSTALLER                 ${RED}║${RESET}\n"
printf "${RED}╚══════════════════════════════════════════════════════╝${RESET}\n"
printf "${BLUE}                 Made by MrWarrior779${RESET}\n\n"

fail(){ echo -e "${RED}[ERROR] $*${RESET}" >&2; exit 1; }
trap 'fail "Installation failed near line $LINENO. See $LOG"' ERR

[[ $EUID -eq 0 ]] || fail "Run as root: sudo bash install.sh"
[[ "$(ps -p 1 -o comm= | tr -d ' ')" == "systemd" ]] || fail "systemd must be running as PID 1 inside this LXC."
command -v apt-get >/dev/null || fail "Ubuntu/Debian apt-based system required."
. /etc/os-release
[[ "${ID:-}" == "debian" ]] || fail "This build supports Debian only."
[[ "${VERSION_ID:-}" == "12" ]] || fail "Supported version: Debian 12 (Bookworm)."

ARCH="$(dpkg --print-architecture 2>/dev/null || uname -m)"
RAM_TOTAL_MB="$(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo)"
CPU_MODEL="$(awk -F: '/model name/ {sub(/^[ \\t]+/, "", $2); print $2; exit}' /proc/cpuinfo)"
[[ -n "$CPU_MODEL" ]] || CPU_MODEL="$(uname -p)"
PHYSICAL_CORES="$(lscpu 2>/dev/null | awk -F: '/^Core\\(s\\) per socket:/ {gsub(/ /,"",$2); c=$2} /^Socket\\(s\\):/ {gsub(/ /,"",$2); s=$2} END {if (c*s>0) print c*s; else print "unknown"}')"
VCORES="$(nproc)"
DISK_TOTAL_GB="$(df -BG --output=size /opt | awk 'NR==2 {gsub(/G/,""); print $1}')"

echo -e "${CYAN}SYSTEM STATUS${RESET}"
echo "OS:       $PRETTY_NAME"
echo "ARCH:     $ARCH"
echo "RAM:      ${RAM_TOTAL_MB} MB"
echo "CPU:      ${CPU_MODEL} (${PHYSICAL_CORES}), ${VCORES} vCores"
echo "DISK:     ${DISK_TOTAL_GB} GB"
echo
read -rp "Enter RAM (MB): " RAM_MB
read -rp "Enter CPU cores: " CPU_CORES
read -rp "Enter Disk storage (GB): " DISK_GB

[[ "$RAM_MB" =~ ^[0-9]+$ && "$CPU_CORES" =~ ^[0-9]+$ && "$DISK_GB" =~ ^[0-9]+$ ]] || fail "Specs must be whole numbers."
(( RAM_MB >= 2048 )) || fail "Use at least 2048 MB RAM."
(( CPU_CORES >= 1 && CPU_CORES <= $(nproc) )) || fail "CPU cores must be between 1 and $(nproc)."
(( DISK_GB >= 32 )) || fail "Use at least 32 GB storage for Windows 10."
HOST_RAM_MB=$(awk '/MemAvailable/ {print int($2/1024)}' /proc/meminfo)
(( RAM_MB + 512 <= HOST_RAM_MB )) || fail "Not enough currently available RAM. Requested ${RAM_MB} MB; available ${HOST_RAM_MB} MB."
FREE_GB=$(df -BG --output=avail "$ROOT_DIR" | tail -1 | tr -dc '0-9')
(( FREE_GB >= 8 )) || fail "At least 8 GB free disk space is needed for the ISO and installation."
(( DISK_GB <= FREE_GB - 6 )) || fail "Requested disk exceeds safe free space. Free: ${FREE_GB} GB; leave 6 GB for ISO/host."

echo
echo -e "${YELLOW}Windows 10 ISO download${RESET}"
echo "WHERE TO PUT THE ISO LINK:"
echo "1. Open https://www.microsoft.com/en-in/software-download/windows10ISO"
echo "2. Select Windows 10 (22H2), choose your language, then 64-bit Download."
echo "3. Copy the generated direct URL (usually starts with"
echo "   https://software-download.microsoft.com/ or https://software.download.prss.microsoft.com/)."
echo "4. PASTE THAT URL BELOW when prompted. Do not paste a local file path."
echo
read -rp "Paste Microsoft Windows 10 64-bit ISO URL here: " ISO_URL
[[ "$ISO_URL" =~ ^https://(software-download\.microsoft\.com|download\.microsoft\.com|software\.download\.prss\.microsoft\.com)/ ]] || fail "Use a direct HTTPS ISO URL from Microsoft's download domain."
echo

echo -e "${GREEN}[1/7] Installing QEMU, noVNC, websockify and utilities...${RESET}"
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y qemu-system-x86 qemu-utils novnc websockify nginx apache2-utils curl ca-certificates wget openssl python3 file

echo -e "${GREEN}[2/7] Installing cloudflared (installation only)...${RESET}"
install -d -m 0755 /usr/share/keyrings
curl -fsSL https://pkg.cloudflare.com/cloudflare-main.gpg -o /usr/share/keyrings/cloudflare-main.gpg
echo "deb [signed-by=/usr/share/keyrings/cloudflare-main.gpg] https://pkg.cloudflare.com/cloudflared any main" > /etc/apt/sources.list.d/cloudflared.list
apt-get update
apt-get install -y cloudflared
# Deliberately do not run cloudflared tunnel login/create/run.

echo -e "${GREEN}[3/7] Downloading Windows 10 ISO from Microsoft...${RESET}"
mkdir -p "$VM_DIR"
ISO_FILE="$VM_DIR/windows10_22h2_x64.iso"
curl -fL --retry 3 --connect-timeout 30 "$ISO_URL" -o "$ISO_FILE"
file "$ISO_FILE" | grep -qi 'ISO 9660\|DOS/MBR boot sector\|boot sector' || {
  # ISO detection by file(1) varies; reject only obvious HTML responses.
  if head -c 512 "$ISO_FILE" | grep -qiE '<!doctype html|<html'; then
    fail "The URL returned a web page, not an ISO. Generate a fresh Microsoft direct download URL."
  fi
}
[[ $(stat -c%s "$ISO_FILE") -gt 3000000000 ]] || fail "Downloaded file is unexpectedly small; obtain a fresh 64-bit ISO link."

echo -e "${GREEN}[4/7] Creating virtual disk and QEMU configuration...${RESET}"
qemu-img create -f qcow2 "$VM_DIR/windows10.qcow2" "${DISK_GB}G"
cat > "$CONF" <<EOF
RAM_MB=$RAM_MB
CPU_CORES=$CPU_CORES
DISK_GB=$DISK_GB
VM_DIR=$VM_DIR
ISO_FILE=$ISO_FILE
EOF
chmod 600 "$CONF"

cat > /usr/local/sbin/wrdp-qemu <<'QEMU'
#!/usr/bin/env bash
set -Eeuo pipefail
source /opt/wrdp/wrdp.conf
exec /usr/bin/qemu-system-x86_64 \
  -name LXC-RDP-Windows10 \
  -machine pc \
  -accel tcg,thread=multi \
  -cpu max \
  -smp "${CPU_CORES},cores=${CPU_CORES},threads=1,sockets=1" \
  -m "${RAM_MB}" \
  -drive file="${VM_DIR}/windows10.qcow2",format=qcow2,if=ide,index=0 \
  -drive file="${ISO_FILE}",media=cdrom,readonly=on \
  -boot order=dc \
  -vga std \
  -display none \
  -vnc 127.0.0.1:1 \
  -netdev user,id=net0 \
  -device e1000,netdev=net0 \
  -monitor unix:/run/wrdp/monitor.sock,server,nowait \
  -no-reboot
QEMU
chmod 755 /usr/local/sbin/wrdp-qemu

echo -e "${GREEN}[5/7] Configuring authenticated noVNC on port 7979...${RESET}"
NOVNC_DIR="/usr/share/novnc"
[[ -d "$NOVNC_DIR" ]] || fail "noVNC web directory not found at $NOVNC_DIR."
WEB_USER="wrdp"
WEB_PASS="$(openssl rand -base64 18 | tr -d '/+=' | cut -c1-20)"
htpasswd -bc /etc/nginx/.htpasswd "$WEB_USER" "$WEB_PASS" >/dev/null
chmod 640 /etc/nginx/.htpasswd
chown root:www-data /etc/nginx/.htpasswd

cat > /etc/systemd/system/wrdp-novnc.service <<'UNIT'
[Unit]
Description=LXC-RDP noVNC WebSocket proxy
After=network.target wrdp-qemu.service
Requires=wrdp-qemu.service

[Service]
Type=simple
ExecStart=/usr/bin/websockify --web=/usr/share/novnc 127.0.0.1:6080 127.0.0.1:5901
Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
UNIT

cat > /etc/nginx/sites-available/wrdp <<'NGINX'
server {
    # Local-only origin: Cloudflare Tunnel connects to this address.
    # Do not bind to 0.0.0.0; no public inbound port is needed.
    listen 127.0.0.1:7979;
    server_name _;
    location / {
        auth_basic "LXC-RDP";
        auth_basic_user_file /etc/nginx/.htpasswd;
        proxy_pass http://127.0.0.1:6080;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host $host;
        proxy_read_timeout 86400;
    }
}
NGINX
rm -f /etc/nginx/sites-enabled/default
ln -sfn /etc/nginx/sites-available/wrdp /etc/nginx/sites-enabled/wrdp

echo -e "${GREEN}[6/7] Preparing dedicated Cloudflare Tunnel integration...${RESET}"
# Template only. No token is collected, stored, or used by this installer.
cat > "$ROOT_DIR/connect-cloudflare.sh" <<'CF'
#!/usr/bin/env bash
set -euo pipefail
if [[ $EUID -ne 0 ]]; then
  echo "Run as root: sudo bash /opt/wrdp/connect-cloudflare.sh"
  exit 1
fi
read -rsp "Paste your Cloudflare Tunnel token: " CF_TOKEN
echo
[[ -n "$CF_TOKEN" ]] || { echo "Token cannot be empty."; exit 1; }
install -d -m 0755 /etc/cloudflared
printf 'TUNNEL_TOKEN=%s\\n' "$CF_TOKEN" > /etc/cloudflared/wrdp.env
chmod 600 /etc/cloudflared/wrdp.env
cat > /etc/systemd/system/wrdp-cloudflared.service <<'UNIT'
[Unit]
Description=LXC-RDP Cloudflare Tunnel
After=network-online.target nginx.service
Wants=network-online.target

[Service]
Type=simple
EnvironmentFile=/etc/cloudflared/wrdp.env
ExecStart=/usr/bin/cloudflared tunnel run --no-autoupdate --token \${TUNNEL_TOKEN}
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
UNIT
chmod 600 /etc/systemd/system/wrdp-cloudflared.service
systemctl daemon-reload
systemctl enable --now wrdp-cloudflared.service
unset CF_TOKEN
echo "Cloudflare Tunnel service enabled. Check: systemctl status wrdp-cloudflared"
CF
chmod 700 "$ROOT_DIR/connect-cloudflare.sh"

mkdir -p /run/wrdp
cat > /etc/systemd/system/wrdp-qemu.service <<'UNIT'
[Unit]
Description=LXC-RDP Windows 10 QEMU virtual machine
After=network.target

[Service]
Type=simple
RuntimeDirectory=wrdp
RuntimeDirectoryMode=0755
ExecStart=/usr/local/sbin/wrdp-qemu
Restart=on-failure
RestartSec=5
LimitNOFILE=65536

[Install]
WantedBy=multi-user.target
UNIT

if command -v systemctl >/dev/null && [[ "$(ps -p 1 -o comm= | tr -d ' ')" == "systemd" ]]; then
  nginx -t
  systemctl daemon-reload
  systemctl enable wrdp-qemu.service wrdp-novnc.service nginx.service
  systemctl restart nginx
  systemctl start wrdp-qemu.service
  systemctl start wrdp-novnc.service
else
  echo "WARNING: systemd is not running as PID 1 in this LXC."
  echo "Services were created but cannot be enabled here."
  echo "Ask the LXC provider to enable systemd, or start the services manually."
fi

echo -e "${GREEN}[7/7] Installation complete.${RESET}"
PUBLIC_IP="$(curl -4fsS --max-time 5 https://api.ipify.org 2>/dev/null || true)"
cat > "$ROOT_DIR/ACCESS.txt" <<EOF
Local noVNC origin: http://127.0.0.1:7979/vnc.html
Username: ${WEB_USER}
Password: ${WEB_PASS}

QEMU uses TCG software emulation (no /dev/kvm required).
Cloudflared is installed but NOT connected. No tunnel token was requested.
After creating a tunnel and configuring its Public Hostname to
http://localhost:7979 in Cloudflare, run:
  sudo bash /opt/wrdp/connect-cloudflare.sh
This prompts for your token and creates/enables the tunnel service.
Do not open inbound TCP 7979; it is bound to localhost only.
Windows setup must be completed in noVNC.
EOF
chmod 600 "$ROOT_DIR/ACCESS.txt"

printf "\n${GREEN}╔══════════════════════════════════════════════════════╗${RESET}\n"
printf "${GREEN}║               LXC-RDP INSTALLED                     ║${RESET}\n"
printf "${GREEN}╚══════════════════════════════════════════════════════╝${RESET}\n"
echo -e "${WHITE}noVNC origin: http://127.0.0.1:7979/vnc.html${RESET}"
echo -e "${WHITE}Public access: configure your Cloudflare Tunnel hostname to http://localhost:7979${RESET}"
echo -e "${WHITE}Username: ${WEB_USER}${RESET}"
echo -e "${WHITE}Password: ${WEB_PASS}${RESET}"
echo -e "${CYAN}Credentials saved in: $ROOT_DIR/ACCESS.txt${RESET}"
echo -e "${YELLOW}Next: create a Cloudflare Tunnel in the Cloudflare dashboard.${RESET}"
echo -e "${YELLOW}Set its Public Hostname service to http://localhost:7979.${RESET}"
echo -e "${YELLOW}Then run: sudo bash /opt/wrdp/connect-cloudflare.sh${RESET}"
echo -e "${YELLOW}No inbound firewall port is required.${RESET}"
echo -e "${YELLOW}Windows 10 reached end of support on 14 October 2025; use ESU or another supported OS where possible.${RESET}"
