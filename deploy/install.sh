#!/usr/bin/env bash
# TOI-Server einrichten (Ubuntu 22.04/24.04). Idempotent – kann jederzeit erneut ausgeführt werden.
#   curl -fsSL https://raw.githubusercontent.com/431LM/ETOt/claude/toi-pine-script-indicator-my1f1t/deploy/install.sh | sudo bash
# Installiert: Node.js 22, Caddy (HTTPS über <IP>.sslip.io), den TOI-Worker als systemd-Dienst und ein Auto-Update aus GitHub.
# Nur Paper-Trading. Es werden KEINE Broker-Zugangsdaten benötigt oder gespeichert.
set -euo pipefail
REPO="https://github.com/431LM/ETOt.git"
BRANCH="claude/toi-pine-script-indicator-my1f1t"
APP=/opt/toi; DATA=/var/lib/toi; ETC=/etc/toi

[ "$(id -u)" -eq 0 ] || { echo "Bitte mit sudo bzw. als root ausführen."; exit 1; }
export DEBIAN_FRONTEND=noninteractive
echo "==> Pakete"
apt-get update -y
apt-get install -y git curl ca-certificates gnupg debian-keyring debian-archive-keyring apt-transport-https ufw openssl

echo "==> Auslagerungsspeicher (nur bei < 2 GB RAM ohne Swap)"
MEM_MB=$(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo)
if [ "$MEM_MB" -lt 1900 ] && ! swapon --show | grep -q .; then
  fallocate -l 2G /swapfile || dd if=/dev/zero of=/swapfile bs=1M count=2048
  chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile
  grep -q '^/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi

echo "==> Node.js 22"
if ! command -v node >/dev/null || [ "$(node -p 'process.versions.node.split(".")[0]')" -lt 20 ]; then
  curl -fsSL https://deb.nodesource.com/setup_22.x | bash -
  apt-get install -y nodejs
fi
node -v

echo "==> Caddy (automatisches HTTPS)"
if ! command -v caddy >/dev/null; then
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | gpg --dearmor --yes -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' > /etc/apt/sources.list.d/caddy-stable.list
  apt-get update -y && apt-get install -y caddy
fi

echo "==> Benutzer, Verzeichnisse, Code"
id toi >/dev/null 2>&1 || useradd --system --home "$DATA" --shell /usr/sbin/nologin toi
mkdir -p "$DATA" "$ETC"; chown toi:toi "$DATA"; chmod 750 "$DATA"
if [ ! -d "$APP/.git" ]; then git clone --branch "$BRANCH" --depth 50 "$REPO" "$APP"; fi
git -C "$APP" fetch --depth 50 origin "$BRANCH" && git -C "$APP" reset --hard "origin/$BRANCH"

echo "==> Zugangstoken (nur auf diesem Server, nie im Repository)"
if [ ! -f "$ETC/env" ]; then
  TOKEN="$(openssl rand -hex 24)"
  printf 'TOI_TOKEN=%s\nTOI_DATA=%s\nTOI_PORT=8787\nTOI_ORIGINS=https://431lm.github.io\n' "$TOKEN" "$DATA" > "$ETC/env"
fi
chmod 640 "$ETC/env"; chown root:toi "$ETC/env"

echo "==> Dienste"
cp "$APP/deploy/toi-worker.service" "$APP/deploy/toi-update.service" "$APP/deploy/toi-update.timer" /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now toi-worker.service toi-update.timer
systemctl restart toi-worker.service

echo "==> HTTPS-Adresse"
IP="$(hostname -I | tr ' ' '\n' | grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' | grep -vE '^(10|127|172\.(1[6-9]|2[0-9]|3[01])|192\.168)\.' | head -1)"
[ -n "$IP" ] || IP="$(curl -fsS https://ifconfig.me)"
HOST="${IP//./-}.sslip.io"
printf '%s {\n\tencode gzip\n\treverse_proxy 127.0.0.1:8787\n}\n' "$HOST" > /etc/caddy/Caddyfile
systemctl reload caddy || systemctl restart caddy

echo "==> Firewall"
ufw allow OpenSSH >/dev/null; ufw allow 80/tcp >/dev/null; ufw allow 443/tcp >/dev/null; ufw --force enable >/dev/null

sleep 6
TOKEN="$(grep '^TOI_TOKEN=' "$ETC/env" | cut -d= -f2)"
echo
echo "=============================================================="
echo " TOI-Server läuft."
echo " Server-Adresse (in der App unter Einstellungen → Server):"
echo "   https://$HOST"
echo " Steuer-Token (geheim halten, NICHT in Chats oder GitHub posten):"
echo "   $TOKEN"
echo " Test im Browser: https://$HOST/api/health"
echo " Logs: journalctl -u toi-worker -f"
echo "=============================================================="
