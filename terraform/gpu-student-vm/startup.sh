#!/usr/bin/env bash
# Boot script for ONE student's GPU VM.
# On the pre-baked image (image/, family gpu-course-vm) the driver, Tailscale,
# jq and k3s are already there, so the slow steps are skipped.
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

# MIG mode (A100/H100 only). Turning it on needs a reboot on GCP
# (--gpu-reset is not allowed), so the boot does it once, before the student
# arrives. The student then only creates MIG slices.
ENABLE_MIG=$(curl -fs -H "$H" "$MD/instance/attributes/enable-mig" || echo false)
MIG_NOW=$(nvidia-smi --query-gpu=mig.mode.current --format=csv,noheader 2>/dev/null | head -1 || true)
if [ "$ENABLE_MIG" = "true" ] && [ "$MIG_NOW" = "Disabled" ] && [ ! -f /var/lib/gpu-mig-tried ]; then
  systemctl stop nvidia-persistenced || true
  nvidia-smi -i 0 -mig 1 || true
  touch /var/lib/gpu-mig-tried
  reboot
  exit 0
fi
echo "MIG mode: ${MIG_NOW:-n/a}"

# Student mode: "admin" (Tailscale SSH + sudo + k3s admin kubeconfig) or
# "restricted" (no shell, ServiceAccount token, policies in restricted.yaml).
STUDENT_MODE=$(curl -fs -H "$H" "$MD/instance/attributes/student-mode" || echo admin)
echo "Student mode: $STUDENT_MODE"

# Private tunnel: no open port to the internet.
command -v tailscale >/dev/null || curl -fsSL https://tailscale.com/install.sh | sh
systemctl enable --now tailscaled
KEY=$(curl -fs -H "$H" "$MD/instance/attributes/ts-key" || true)
if [ -n "$KEY" ]; then
  # A bad key must not stop the rest of the setup.
  timeout 60 tailscale up --auth-key "$KEY" --hostname "$(hostname)" $([ "$STUDENT_MODE" = admin ] && echo --ssh) --accept-dns=false \
    || echo "TAILSCALE FAILED: check the key (must start with tskey-auth-)"
fi

if [ "$STUDENT_MODE" = admin ]; then
  # The student logs in as "student" over Tailscale SSH and is admin of this VM.
  id student >/dev/null 2>&1 || useradd -m -s /bin/bash student
  echo 'student ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/student
  KCMODE="--write-kubeconfig-mode 644"
else
  # No student account at all, and the admin kubeconfig stays root-only.
  userdel -r student 2>/dev/null || true
  rm -f /etc/sudoers.d/student
  KCMODE=""
fi

# Single-node cluster, reachable on the Tailscale IP.
TSIP=$(tailscale ip -4 2>/dev/null | head -1 || true)
if [ -x /usr/local/bin/k3s-install.sh ] && [ -x /usr/local/bin/k3s ]; then
  # Pre-baked: binary and airgap images are already on disk.
  INSTALL_K3S_SKIP_DOWNLOAD=true INSTALL_K3S_EXEC="$KCMODE ${TSIP:+--tls-san $TSIP}" /usr/local/bin/k3s-install.sh
else
  curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC="$KCMODE ${TSIP:+--tls-san $TSIP}" sh -
fi

# Restricted mode: apply RBAC, Pod Security, NetworkPolicy and admission
# policies, then serve a ServiceAccount kubeconfig on the Tailscale IP only
# (port 8080; the Tailscale ACL lets only this student's lab reach it).
if [ "$STUDENT_MODE" = restricted ] && [ -n "$TSIP" ]; then
  export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
  for _ in $(seq 60); do k3s kubectl get node "$(hostname)" >/dev/null 2>&1 && break; sleep 5; done
  curl -fs -H "$H" "$MD/instance/attributes/student-k8s" > /root/restricted.yaml
  for _ in $(seq 12); do k3s kubectl apply -f /root/restricted.yaml && break; sleep 10; done
  TOKEN=$(k3s kubectl -n student create token student --duration=24h)
  CA=$(k3s kubectl config view --raw -o jsonpath='{.clusters[0].cluster.certificate-authority-data}')
  install -d -m 755 /srv/gpu-course
  cat > /srv/gpu-course/kubeconfig <<KC
apiVersion: v1
kind: Config
clusters:
- name: gpu
  cluster: {server: "https://$TSIP:6443", certificate-authority-data: $CA}
users:
- name: student
  user: {token: $TOKEN}
contexts:
- name: gpu
  context: {cluster: gpu, user: student, namespace: student}
current-context: gpu
KC
  chmod 644 /srv/gpu-course/kubeconfig
  cat > /etc/systemd/system/gpu-kubeconfig.service <<UNIT
[Unit]
Description=Serve the student kubeconfig on the Tailscale IP only
After=tailscaled.service
[Service]
ExecStart=/usr/bin/python3 -m http.server 8080 --bind $TSIP --directory /srv/gpu-course
Restart=always
DynamicUser=yes
[Install]
WantedBy=multi-user.target
UNIT
  systemctl daemon-reload
  systemctl enable --now gpu-kubeconfig.service

  # Model weights for the offline lesson (7.4). Student pods have no internet in
  # this mode, so the VM fetches the files as root, AFTER the kubeconfig is
  # served (gpu-join must not wait for 15 GB). If the image already has the
  # model, fetch-model sees the .complete marker and exits at once. Pods wait
  # for that marker (initContainer in vllm-qwen2-7b-local.yaml).
  if [ ! -x /usr/local/bin/fetch-model ]; then
    curl -fs -H "$H" "$MD/instance/attributes/fetch-model" > /usr/local/bin/fetch-model && chmod 755 /usr/local/bin/fetch-model
  fi
  systemd-run --unit=fetch-model --no-block /usr/local/bin/fetch-model
fi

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
# Busy = a process is using the GPU, or utilization > 0. With MIG on,
# utilization.gpu reads "[N/A]", which a plain awk test took as "> 0" and kept
# the VM awake forever (found 2026-12-26). Only numbers count now.
APPS=$(nvidia-smi --query-compute-apps=pid --format=csv,noheader 2>/dev/null | grep -c '[0-9]' || true)
UTIL=$(nvidia-smi --query-gpu=utilization.gpu --format=csv,noheader,nounits 2>/dev/null \
  | awk '$1 ~ /^[0-9]+$/ && $1+0 > 0 {b=1} END {print b+0}')
GPU_BUSY=$(( ${APPS:-0} + ${UTIL:-0} ))

if [ "${LAB_ONLINE:-0}" -gt 0 ] || [ "${GPU_BUSY:-0}" -gt 0 ]; then
  rm -f "$STATE"; exit 0
fi
[ -f "$STATE" ] || { date +%s > "$STATE"; exit 0; }
IDLE_FOR=$(( ( $(date +%s) - $(cat "$STATE") ) / 60 ))
logger -t gpu-idle "lab offline and GPU idle for ${IDLE_FOR} min (apps=${APPS:-0} util=${UTIL:-0})"
if [ "$IDLE_FOR" -ge "$IDLE_MIN" ]; then
  logger -t gpu-idle "powering off after ${IDLE_FOR} min idle"
  shutdown -h now
fi
IDLE
chmod +x /usr/local/bin/gpu-idle-check
command -v jq >/dev/null || apt-get install -y jq >/dev/null 2>&1 || true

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
