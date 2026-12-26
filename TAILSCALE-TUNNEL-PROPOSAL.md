# Proposal: real GPUs for an iximiuz Labs course over a Tailscale tunnel

Course: **GPU Engineering on Kubernetes** (author: Alex Market)
Audience: Ivan Velichko, iximiuz Labs
Status: working prototype, tested on 2026-12-26. Asking for feedback and approval before using it with students.

## 1. Why

iximiuz Labs has no GPUs. Modules 1 to 5 of the course run fully inside the playground (KWOK, HAMi with fake GPUs). Modules 6 to 8 need real hardware:

- Install the NVIDIA GPU Operator on a real node.
- Partition an A100 with MIG (Multi-Instance GPU, which splits one GPU into up to 7 isolated slices).
- Serve and benchmark LLM inference with vLLM.

MIG needs node admin rights, so a shared cluster with a per-namespace kubeconfig is not enough. Each student needs their own short-lived GPU VM.

The goal is to keep the student inside the iximiuz playground and drive the external GPU from there with `kubectl`.

## 2. How it works

Flow, one student:

| Step | Where | What happens |
|---|---|---|
| 1 | Course author's cloud (GCP) | Terraform creates one spot A100 VM for the student. It deletes itself after N hours (`max_run_duration` + `DELETE`). |
| 2 | Same | The VM boots, installs the NVIDIA driver and k3s, and joins a private Tailscale network with a one-use key. |
| 3 | iximiuz playground | The student runs `gpu-join` and pastes their own one-use key. The playground joins the same private network. |
| 4 | iximiuz playground | `gpu-join` waits for the VM and fetches the kubeconfig over the tunnel (`tailscale ssh`). No copy-paste of secrets. |
| 5 | iximiuz playground | `kubectl --kubeconfig ~/.kube/gpu.yaml ...` talks to the student's own GPU cluster. |
| 6 | Cloud | The VM is destroyed at the end of the session, or by its own timer. |

Network path: playground → Tailscale (WireGuard, outbound only) → student's GPU VM. The VM opens **no** inbound port to the internet.

## 3. What changes in the playground image

Only two things, both in `rootfs/Dockerfile`:

1. The `tailscale` package from the official Tailscale apt repository. `tailscaled` is enabled but stays logged out.
2. A small helper, `/usr/local/bin/gpu-join`. It reads a key from the student (hidden input), starts `tailscaled`, runs `tailscale up`, and forgets the key.

**No key, token or credential is baked into the image.**

Script (`rootfs/gpu-join`):

```bash
#!/usr/bin/env bash
set -euo pipefail
read -r -s -p "Paste your Tailscale key (hidden): " KEY
echo
[ -n "$KEY" ] || { echo "Empty key. Nothing done."; exit 1; }
sudo systemctl start tailscaled; sudo tailscale up --auth-key "$KEY" --hostname "lab-$(hostname)-$RANDOM" --accept-dns=false
unset KEY
tailscale status
```

`--accept-dns=false` keeps the playground's own DNS untouched.

## 4. What the tunnel needs from the playground

| Need | Tested on 2026-12-26 | Result |
|---|---|---|
| Outbound HTTPS | `curl https://example.com` | 200 |
| Outbound TCP 6443 | `/dev/tcp/portquiz.net/6443` | open |
| `/dev/net/tun` | `ls -l /dev/net/tun` | present (`crw-rw-rw-`) |
| Download Tailscale | `install.sh` | 200 |
| `tailscale up` | one-use, ephemeral key | connected |
| Reach the GPU VM | `tailscale ping` | 18 ms via DERP relay (Chicago) |
| Kubernetes over the tunnel | `kubectl get nodes` | `Ready` |

The connection used Tailscale's DERP relay, not a direct UDP path. That is fine for `kubectl` traffic. No inbound connection to the playground is needed.

## 5. Security

| Risk | Control |
|---|---|
| Keys leaked from the image | No keys in the image. Each student pastes their own key at run time. |
| Key reused or shared | Keys are one-use, ephemeral, and expire in 1 day. |
| Stale devices | Ephemeral devices are removed by Tailscale when they go offline. |
| GPU VM exposed to the internet | No inbound firewall rule. Only reachable inside the private network. |
| Student reaching another student's VM | Per-student tags (`tag:stu-NAME-lab`, `tag:stu-NAME-gpu`). The ACL allows only lab → its own gpu on tcp 22 and 6443. Everything else is denied; the default allow-all policy is replaced. Tested on 2026-12-26 with two playgrounds: a student's playground reached its own device on tcp 22 and was blocked from another student's device, which no longer even appeared in `tailscale status`. |
| One GPU VM reaching another inside GCP | VMs run in a dedicated VPC (`gpu-students`) with no internal allow rule. Ingress is denied except SSH from Google IAP for the admin. |
| Playground used as a jump host into iximiuz | The tunnel is outbound only. Nothing on the private network is routed back into the iximiuz infrastructure (no subnet routes, no exit node). |
| Runaway cost | VM self-deletes after N hours. Spot VMs only. Budget alerts on a separate billing account. |
| Load on iximiuz | One WireGuard tunnel per student. Traffic is small: `kubectl` API calls and logs. No model weights or datasets go through the playground. |

## 6. Open questions for iximiuz

1. Is it OK, under the iximiuz terms, for a playground to open an outbound WireGuard tunnel (Tailscale) to infrastructure the course author owns?
2. Is it OK to ship the `tailscale` package and `tailscaled` service in a custom playground rootfs?
3. Is the use of `/dev/net/tun` inside the playground VM supported long term, or could it change?
4. Any limits on outbound traffic or long-lived connections we should respect?
5. Would iximiuz prefer a different pattern, for example a plain outbound HTTPS connection to a Kubernetes API with a short-lived token (no VPN)?
6. Could the key be passed into the playground in a supported way (for example a per-user secret), instead of the student pasting it?
7. **Student identity.** Can a playground prove who the student is to an external service? For example, a short-lived signed token (JWT) with the iximiuz user ID and course ID, available inside the playground (env var, file, or local endpoint), plus a public key or JWKS URL to verify it. Details below.

### Why identity matters

Today the course author creates each student's GPU VM and keys by hand. To make it automatic, the playground would call a small broker service owned by the course author:

| Step | Who | What |
|---|---|---|
| 1 | Playground (`gpu-join`) | Sends the iximiuz identity token to the broker over HTTPS. |
| 2 | Broker (Cloud Run) | Verifies the token signature, the course ID, and that the token is fresh. |
| 3 | Broker | Checks the student's remaining GPU hours. One VM per student at a time. |
| 4 | Broker | Creates the student's VM and two one-use Tailscale keys (lab and gpu). |
| 5 | Broker | Returns only the lab key to the playground. The student pastes nothing. |

Without an iximiuz identity, the fallback is a per-student access code sold with the course. That works, but a code can be shared, so we would rather rely on iximiuz identity.

What we would need from iximiuz, if possible:

- A signed token per playground session, with at least: user ID, course or playground ID, issue and expiry time.
- A public key or JWKS URL to verify it.
- Guidance on whether calling an external broker from a playground is acceptable.

The broker would store only the iximiuz user ID and GPU hours used. No email or personal data is needed.

## 7. Fallback without Tailscale

If a VPN is not acceptable, the same design works with a direct connection:

- The GPU VM opens TCP 6443 only to the playground's public egress IPs.
- The student gets a kubeconfig with a short-lived token.

This needs a stable list of iximiuz egress IP ranges. The tunnel is preferred because no port is open to the internet.

## 8. Lessons from the test

- A GCP project needs two quotas for one A100: `PREEMPTIBLE-NVIDIA-A100-GPUS` per region and `GPUS-ALL-REGIONS`. Asking for 2 global GPUs was denied; asking for 1 was approved.
- The Ubuntu `--gpgpu` server driver ships without `nvidia-smi`, and needs one reboot for the new kernel.
- MIG enable needs another reboot in GCP (`--gpu-reset` is not allowed). A pre-baked VM image will remove both reboots.
- Tailscale SSH asks for a browser check the first time. This works, but adds one click for the student.

## 9. Files

- Playground image: `rootfs/Dockerfile`, `rootfs/gpu-join`
- GPU VM per student: `terraform/gpu-student-vm/`
- Shared L4 cluster (modules 6 and 7): `terraform/gpu-cluster/`
- Student isolation and onboarding: `tailscale/` (`new-student.sh`, `remove-student.sh`, `build-policy.sh`)
- Private VPC for student VMs: `terraform/gpu-network/`
- Overall plan (Spanish): `PLAN-GPU-PARA-ALUMNOS.md`

Repository: https://github.com/mercadoalex/gpu-engineering-on-kubernetes
