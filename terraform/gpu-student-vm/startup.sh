#!/usr/bin/env bash
# Boot script for ONE student's A100 VM. Slow when the image is not pre-baked.
set -euo pipefail
MD=http://metadata.google.internal/computeMetadata/v1
H='Metadata-Flavor: Google'
exec > >(tee /var/log/gpu-startup.log) 2>&1

# Driver. The --gpgpu server driver ships WITHOUT nvidia-smi, and it is built
# for the newest kernel, so one reboot is needed (tested 2026-12-26).
if [ ! -f /var/lib/gpu-driver-done ]; then
  apt-get update -y
  apt-get install -y ubuntu-drivers-common
  ubuntu-drivers install --gpgpu
  VER=$(dpkg -l | awk '/^ii  nvidia-headless-no-dkms-[0-9]+-server/{print $2}' | grep -oE '[0-9]+' | head -1)
  apt-get install -y "nvidia-utils-${VER}-server"
  touch /var/lib/gpu-driver-done
  reboot
  exit 0
fi

# Private tunnel: no open port to the internet.
curl -fsSL https://tailscale.com/install.sh | sh
KEY=$(curl -s -H "$H" "$MD/instance/attributes/ts-key" || true)
if [ -n "$KEY" ]; then
  # A bad key must not stop the rest of the setup.
  timeout 60 tailscale up --auth-key "$KEY" --hostname "$(hostname)" --ssh --accept-dns=false \
    || echo "TAILSCALE FAILED: check the key (must start with tskey-auth-)"
fi

# The student logs in as "student" over Tailscale SSH and is admin of this VM
# (needed to turn MIG on). The VM is theirs alone and short-lived.
id student >/dev/null 2>&1 || useradd -m -s /bin/bash student
echo 'student ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/student

# Single-node cluster, reachable on the Tailscale IP.
TSIP=$(tailscale ip -4 2>/dev/null | head -1 || true)
curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC="--write-kubeconfig-mode 644 ${TSIP:+--tls-san $TSIP}" sh -

# Idle shutdown. Every 5 min: if the student's lab is offline in Tailscale AND
# the GPU is at 0 %, for IDLE_MIN minutes in a row, the VM powers off.
# A grace period after boot gives the student time to run gpu-join.
# Power-off stops GPU and CPU charges at once; the small disk charge stays
# until remove-student.sh deletes the VM.
cat > /usr/local/bin/gpu-idle-check <<'IDLE'
#!/usr/bin/env bash
set -uo pipefail
IDLE_MIN=20
GRACE_MIN=30
STATE=/var/lib/gpu-idle-since
UP_MIN=$(( $(cut -d. -f1 /proc/uptime) / 60 ))
[ "$UP_MIN" -lt "$GRACE_MIN" ] && { rm -f "$STATE"; exit 0; }

LAB_ONLINE=$(tailscale status --json 2>/dev/null \
  | jq -r '[.Peer[]? | select(.Online == true) | select((.Tags // []) | any(endswith("-lab")))] | length' 2>/dev/null || echo 0)
GPU_BUSY=$(nvidia-smi --query-gpu=utilization.gpu --format=csv,noheader,nounits 2>/dev/null | awk '$1>0{b=1} END{print b+0}')

if [ "${LAB_ONLINE:-0}" -gt 0 ] || [ "${GPU_BUSY:-0}" -gt 0 ]; then
  rm -f "$STATE"; exit 0
fi
[ -f "$STATE" ] || { date +%s > "$STATE"; exit 0; }
IDLE_FOR=$(( ( $(date +%s) - $(cat "$STATE") ) / 60 ))
logger -t gpu-idle "lab offline and GPU idle for ${IDLE_FOR} min"
if [ "$IDLE_FOR" -ge "$IDLE_MIN" ]; then
  logger -t gpu-idle "powering off after ${IDLE_FOR} min idle"
  shutdown -h now
fi
IDLE
chmod +x /usr/local/bin/gpu-idle-check
apt-get install -y jq >/dev/null 2>&1 || true

cat > /etc/systemd/system/gpu-idle.service <<'UNIT'
[Unit]
Description=Power off the course GPU VM when idle
[Service]
Type=oneshot
ExecStart=/usr/local/bin/gpu-idle-check
UNIT
cat > /etc/systemd/system/gpu-idle.timer <<'UNIT'
[Unit]
Description=Check every 5 minutes if the course GPU VM is idle
[Timer]
OnBootSec=5min
OnUnitActiveSec=5min
[Install]
WantedBy=timers.target
UNIT
systemctl daemon-reload
systemctl enable --now gpu-idle.timer

echo "READY" > /var/log/gpu-ready
