#!/usr/bin/env bash
# Boot script. Slow when the image is not pre-baked.
set -euo pipefail
if ! command -v nvidia-smi >/dev/null; then
  apt-get update -y
  apt-get install -y ubuntu-drivers-common
  ubuntu-drivers install --gpgpu
fi
curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC="--tls-san $(curl -s -H 'Metadata-Flavor: Google' http://metadata.google.internal/computeMetadata/v1/instance/network-interfaces/0/access-configs/0/external-ip)" sh -
# Next step (not here): GPU Operator via helm, then hand the kubeconfig to the student.
