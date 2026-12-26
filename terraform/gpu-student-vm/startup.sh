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
echo "READY" > /var/log/gpu-ready
