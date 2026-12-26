#!/usr/bin/env bash
# Create everything for ONE student:
#   1. tags + ACL rules in Tailscale
#   2. two one-use, ephemeral keys (lab and gpu), 1 day
#   3. the student's A100 VM (own Terraform workspace), with the gpu key
#   4. print the lab key, to give the student privately
#
# Usage: ./new-student.sh ana [ttl_hours]
#        ./new-student.sh ana --no-vm   free test: rules + keys only, no VM.
#           Prints the gpu key too, to use on a stand-in machine.
# Needs: jq, terraform, gcloud ADC login, and a Tailscale API access token.
set -euo pipefail
cd "$(dirname "$0")"
NAME="${1:?student name, lowercase, e.g. ana}"
NO_VM=0
TTL=3
for a in "${@:2}"; do
  case "$a" in
    --no-vm) NO_VM=1 ;;
    *) TTL="$a" ;;
  esac
done
PROJECT_ID="${GCP_PROJECT:-gpu-course-mercadoalex-26}"
[[ "$NAME" =~ ^[a-z0-9-]{2,20}$ ]] || { echo "Name must be 2-20 chars: a-z 0-9 -"; exit 1; }

if [ -z "${TS_API_KEY:-}" ]; then
  read -r -s -p "Tailscale API access token (tskey-api-..., hidden): " TS_API_KEY; echo
  [ -n "$TS_API_KEY" ] || { echo "Empty token. Nothing done."; exit 1; }
fi
export TS_API_KEY

# 1. Tags and rules
touch students.txt
grep -qx "$NAME" students.txt || echo "$NAME" >> students.txt
./build-policy.sh --apply

# 2. Keys
make_key() { # $1 = tag suffix (lab|gpu)
  curl -fsS -H "Authorization: Bearer $TS_API_KEY" -H "Content-Type: application/json" \
    -d "{\"description\":\"stu-$NAME-$1\",\"expirySeconds\":86400,\"capabilities\":{\"devices\":{\"create\":{\"reusable\":false,\"ephemeral\":true,\"preauthorized\":true,\"tags\":[\"tag:stu-$NAME-$1\"]}}}}" \
    https://api.tailscale.com/api/v2/tailnet/-/keys | jq -r .key
}
GPU_KEY=$(make_key gpu)
LAB_KEY=$(make_key lab)

if [ "$NO_VM" = 1 ]; then
  echo
  echo "Free test for $NAME (no VM). Keys: one use, 1 day. Do not commit or post them."
  echo "  gpu key (stand-in VM):  $GPU_KEY"
  echo "  lab key (playground):   $LAB_KEY"
  echo "On the stand-in, use hostname gpu-student-$NAME."
  exit 0
fi

# 3. VM, one Terraform workspace per student so VMs do not replace each other
cd ../terraform/gpu-student-vm
terraform init -input=false >/dev/null
terraform workspace select -or-create "$NAME" >/dev/null
TF_VAR_tailscale_auth_key="$GPU_KEY" terraform apply -input=false -auto-approve \
  -var "project_id=$PROJECT_ID" -var "student=$NAME" -var "ttl_hours=$TTL"
unset GPU_KEY

# 4. Hand-off
echo
echo "Student: $NAME   VM lifetime: ${TTL}h   Key valid: 1 day, one use"
echo "Give this key to the student PRIVATELY. Do not commit or post it:"
echo
echo "  $LAB_KEY"
echo
echo "In the iximiuz playground the student runs: gpu-join"
