#!/usr/bin/env bash
# Runs as root on the Packer builder VM (no GPU). Bakes everything the student
# VM needs so first boot only joins Tailscale, starts k3s and (A100) turns MIG on.
set -euo pipefail
trap 'echo "!!! FAILED at line $LINENO: $BASH_COMMAND (exit $?)"' ERR
export DEBIAN_FRONTEND=noninteractive
DRIVER_BRANCH="${DRIVER_BRANCH:-595}"
K3S_CHANNEL="${K3S_CHANNEL:-stable}"
WITH_VLLM="${WITH_VLLM:-false}"
VLLM_TAG="${VLLM_TAG:-v0.36.0}"
WITH_MODEL="${WITH_MODEL:-false}"
IMAGES_DIR=/var/lib/rancher/k3s/agent/images
MANIFEST=/etc/gpu-course-image.txt
mkdir -p "$IMAGES_DIR" /opt/gpu-course/charts

say() { echo "=== $*"; }

say "1. OS up to date (the driver modules must match the kernel we boot)"
apt-get update -y
apt-get dist-upgrade -y
apt-get install -y curl ca-certificates gnupg jq python3-yaml skopeo

say "2. NVIDIA driver ${DRIVER_BRANCH} (server, open kernel modules, prebuilt for the GCP kernel) + nvidia-smi"
# Names taken from the working install on 2026-12-26. No DKMS build needed.
KVER_FLAVOUR=gcp
apt-get install -y \
  "linux-modules-nvidia-${DRIVER_BRANCH}-server-open-${KVER_FLAVOUR}" \
  "nvidia-headless-no-dkms-${DRIVER_BRANCH}-server-open" \
  "nvidia-utils-${DRIVER_BRANCH}-server"
touch /var/lib/gpu-driver-done

say "3. NVIDIA container toolkit (k3s finds it and adds the nvidia runtime)"
curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey \
  | gpg --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg
curl -fsSL https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list \
  | sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' \
  > /etc/apt/sources.list.d/nvidia-container-toolkit.list
apt-get update -y
apt-get install -y nvidia-container-toolkit

say "4. Tailscale (program only, logged out, no key)"
curl -fsSL https://pkgs.tailscale.com/stable/ubuntu/jammy.noarmor.gpg -o /usr/share/keyrings/tailscale-archive-keyring.gpg
curl -fsSL https://pkgs.tailscale.com/stable/ubuntu/jammy.tailscale-keyring.list -o /etc/apt/sources.list.d/tailscale.list
apt-get update -y
apt-get install -y tailscale

say "5. k3s binary, install script and airgap images (${K3S_CHANNEL} channel)"
# GET, not HEAD: update.k3s.io does not answer HEAD requests.
K3S_VERSION=$(curl -fsSL -o /dev/null -w '%{url_effective}' "https://update.k3s.io/v1-release/channels/${K3S_CHANNEL}" | sed 's#.*/##')
[[ "$K3S_VERSION" == v* ]] || { echo "!!! could not read the k3s version (got: $K3S_VERSION)"; exit 1; }
echo "k3s version: $K3S_VERSION"
K3S_URL_VER=${K3S_VERSION//+/%2B}
curl -fsSL "https://github.com/k3s-io/k3s/releases/download/${K3S_URL_VER}/k3s" -o /usr/local/bin/k3s
chmod +x /usr/local/bin/k3s
curl -fsSL "https://github.com/k3s-io/k3s/releases/download/${K3S_URL_VER}/k3s-airgap-images-amd64.tar.zst" \
  -o "$IMAGES_DIR/k3s-airgap-images-amd64.tar.zst"
curl -fsSL https://get.k3s.io -o /usr/local/bin/k3s-install.sh
chmod +x /usr/local/bin/k3s-install.sh

say "6. Helm and the GPU Operator chart"
curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
helm repo add nvidia https://helm.ngc.nvidia.com/nvidia >/dev/null
helm repo update >/dev/null
if [ -z "${GPU_OPERATOR_VERSION:-}" ]; then
  GPU_OPERATOR_VERSION=$(helm search repo nvidia/gpu-operator -o json | jq -r '.[0].version')
fi
helm pull nvidia/gpu-operator --version "$GPU_OPERATOR_VERSION" -d /opt/gpu-course/charts

say "7. GPU Operator images (driver and toolkit come from the host, so they are skipped)"
helm show values nvidia/gpu-operator --version "$GPU_OPERATOR_VERSION" > /tmp/gpu-operator-values.yaml
helm template gpu-operator nvidia/gpu-operator --version "$GPU_OPERATOR_VERSION" \
  --set driver.enabled=false --set toolkit.enabled=false \
  | awk '/^[[:space:]]*image:/{print $2}' | tr -d '"' > /tmp/images-rendered.txt
python3 - <<'PY' > /tmp/images-values.txt
import yaml
v = yaml.safe_load(open("/tmp/gpu-operator-values.yaml"))
skip = {"driver", "toolkit", "vgpuManager", "vgpuDeviceManager", "vfioManager",
        "sandboxDevicePlugin", "kataManager", "ccManager", "gds", "gdrcopy", "sandboxWorkloads"}
def walk(node, name=""):
    if isinstance(node, dict):
        if name in skip:
            return
        if all(k in node for k in ("repository", "image", "version")) and node["version"]:
            print(f'{node["repository"]}/{node["image"]}:{node["version"]}')
        for k, x in node.items():
            walk(x, k)
walk(v)
PY
{
  cat /tmp/images-rendered.txt /tmp/images-values.txt
  echo "nvcr.io/nvidia/cuda:12.4.1-base-ubuntu22.04"   # nvidia-smi / sample pod in lessons
  if [ "$WITH_VLLM" = "true" ]; then echo "docker.io/vllm/vllm-openai:${VLLM_TAG}"; fi
} | grep -v '^$' | sort -u > /opt/gpu-course/images.txt

FAILED=0
while read -r img; do
  name=$(echo "$img" | tr '/:@' '___')
  echo "  pull $img"
  if ! skopeo copy --retry-times 3 "docker://$img" "docker-archive:$IMAGES_DIR/$name.tar:$img"; then
    echo "  WARN: could not pull $img"; FAILED=$((FAILED+1))
  fi
done < /opt/gpu-course/images.txt

say "7b. Model weights for the offline restricted mode (WITH_MODEL=${WITH_MODEL})"
install -m 755 /tmp/fetch-model.sh /usr/local/bin/fetch-model
if [ "$WITH_MODEL" = "true" ]; then
  fetch-model
fi

say "8. Manifest"
{
  echo "built:            $(date -u +%FT%TZ)"
  echo "nvidia driver:    ${DRIVER_BRANCH}-server-open ($(dpkg-query -W -f='${Version}' "nvidia-headless-no-dkms-${DRIVER_BRANCH}-server-open"))"
  echo "container toolkit: $(dpkg-query -W -f='${Version}' nvidia-container-toolkit)"
  echo "tailscale:        $(dpkg-query -W -f='${Version}' tailscale)"
  echo "k3s:              ${K3S_VERSION}"
  echo "gpu-operator:     ${GPU_OPERATOR_VERSION}"
  echo "images not pulled: ${FAILED}"
  echo "model baked:      $( [ -f /opt/models/Qwen2-7B-Instruct/.complete ] && tail -1 /opt/models/Qwen2-7B-Instruct/.complete || echo no )"
  echo "images:"
  sed 's/^/  /' /opt/gpu-course/images.txt
} > "$MANIFEST"
cat "$MANIFEST"

say "9. Clean up"
apt-get clean
rm -rf /var/lib/apt/lists/* /tmp/*
journalctl --rotate && journalctl --vacuum-time=1s || true
