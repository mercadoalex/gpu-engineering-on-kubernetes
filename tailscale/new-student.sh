#!/usr/bin/env bash
# Create everything for ONE student:
#   1. tags + ACL rules in Tailscale
#   2. two one-use, ephemeral keys (lab and gpu), 1 day
#   3. the student's A100 VM (own Terraform workspace), with the gpu key
#   4. print the lab key, to give the student privately
#
# Usage: ./new-student.sh ana [ttl_hours] [--extra]
#        Caps: 1-4 h per VM, 4 h per day, 8 h per course (hours.log).
#        --extra lets the instructor go past the day/course cap on purpose.
#        ./new-student.sh ana --no-vm   free test: rules + keys only, no VM.
#           Prints the gpu key too, to use on a stand-in machine.
# Needs: jq, terraform, gcloud ADC login, and a Tailscale API access token.
set -euo pipefail
cd "$(dirname "$0")"
NAME="${1:?student name, lowercase, e.g. ana}"
NO_VM=0
EXTRA=0
TTL=3
for a in "${@:2}"; do
  case "$a" in
    --no-vm) NO_VM=1 ;;
    --extra) EXTRA=1 ;;
    *) TTL="$a" ;;
  esac
done
MAX_PER_VM=4
MAX_PER_DAY=4
MAX_PER_COURSE=8
PROJECT_ID="${GCP_PROJECT:-gpu-course-mercadoalex-26}"
[[ "$NAME" =~ ^[a-z0-9-]{2,20}$ ]] || { echo "Name must be 2-20 chars: a-z 0-9 -"; exit 1; }

# Hour caps. Checked BEFORE anything is created or charged.
if [ "$NO_VM" = 0 ]; then
  [[ "$TTL" =~ ^[0-9]+$ ]] && [ "$TTL" -ge 1 ] && [ "$TTL" -le "$MAX_PER_VM" ] \
    || { echo "ttl_hours must be 1 to $MAX_PER_VM."; exit 1; }
  touch hours.log
  TODAY=$(date +%F)
  USED_TODAY=$(awk -v d="$TODAY" -v n="$NAME" '$1==d && $2==n {s+=$3} END {print s+0}' hours.log)
  USED_TOTAL=$(awk -v n="$NAME" '$2==n {s+=$3} END {print s+0}' hours.log)
  echo "$NAME: used today ${USED_TODAY}h of ${MAX_PER_DAY}h, course ${USED_TOTAL}h of ${MAX_PER_COURSE}h, asking ${TTL}h."
  if [ "$EXTRA" = 0 ]; then
    [ $((USED_TODAY + TTL)) -le "$MAX_PER_DAY" ] || { echo "Over the daily cap. Nothing done. Use --extra only on purpose."; exit 1; }
    [ $((USED_TOTAL + TTL)) -le "$MAX_PER_COURSE" ] || { echo "Over the course cap. Nothing done. Use --extra only on purpose."; exit 1; }
  else
    echo "--extra: going past the cap on purpose."
  fi
  # One VM per student at a time.
  if (cd ../terraform/gpu-student-vm && terraform init -input=false >/dev/null && terraform workspace select "$NAME" >/dev/null 2>&1 \
      && terraform state list 2>/dev/null | grep -q google_compute_instance.vm); then
    echo "$NAME already has a VM in Terraform state. Run ./remove-student.sh $NAME first (it may have expired already)."
    exit 1
  fi
fi

if [ -z "${TS_API_KEY:-}" ]; then
  read -r -s -p "Tailscale API access token (tskey-api-..., hidden): " TS_API_KEY; echo
  [ -n "$TS_API_KEY" ] || { echo "Empty token. Nothing done."; exit 1; }
fi
# Clean and check the token: a wrong paste (auth key, extra text, hidden
# characters) gives confusing 401 or HTTP/2 PROTOCOL_ERROR answers.
TS_API_KEY=$(printf '%s' "$TS_API_KEY" | tr -d '[:space:]')
[[ "$TS_API_KEY" =~ ^tskey-api-[A-Za-z0-9-]+$ ]] || {
  case "$TS_API_KEY" in
    tskey-auth-*) echo "That is an auth key (tskey-auth-...). Paste the API access token (tskey-api-...).";;
    *) echo "That does not look like a Tailscale API access token. It must start with tskey-api- and have only letters, numbers and dashes.";;
  esac
  exit 1
}
export TS_API_KEY

# 1. Tags and rules
touch students.txt
grep -qx "$NAME" students.txt || echo "$NAME" >> students.txt
./build-policy.sh --apply

# 2. Keys
make_key() { # $1 = tag suffix (lab|gpu)
  curl -fsS --retry 2 -H "Authorization: Bearer $TS_API_KEY" -H "Content-Type: application/json" \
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
# Use the pre-baked image (image/) when it exists: first boot goes from
# ~10 min and 2 reboots to a few minutes and 1 reboot (MIG only).
IMAGE_ARGS=()
if BAKED=$(gcloud compute images describe-from-family gpu-course-vm --project="$PROJECT_ID" --format="value(selfLink)" 2>/dev/null) && [ -n "$BAKED" ]; then
  echo "Using pre-baked image: ${BAKED##*/}"
  IMAGE_ARGS=(-var "boot_image=$BAKED")
else
  echo "No pre-baked image found. Using plain Ubuntu (slow first boot)."
fi
TF_VAR_tailscale_auth_key="$GPU_KEY" terraform apply -input=false -auto-approve \
  -var "project_id=$PROJECT_ID" -var "student=$NAME" -var "ttl_hours=$TTL" -var "student_mode=$(tr -d '[:space:]' < ../../tailscale/mode 2>/dev/null || echo admin)" ${IMAGE_ARGS[@]+"${IMAGE_ARGS[@]}"}
unset GPU_KEY
# Count the full TTL: the VM may run that long even if the student stops early.
echo "$TODAY $NAME $TTL $([ "$EXTRA" = 1 ] && echo extra)" >> ../../tailscale/hours.log

# 4. Hand-off
echo
echo "Student: $NAME   VM lifetime: ${TTL}h   Key valid: 1 day, one use"
echo "Give this key to the student PRIVATELY. Do not commit or post it:"
echo
echo "  $LAB_KEY"
echo
echo "In the iximiuz playground the student runs: gpu-join"
