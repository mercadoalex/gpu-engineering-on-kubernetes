#!/usr/bin/env bash
# Remove ONE student: destroy their VM, drop their Terraform workspace,
# remove their tags and rules from Tailscale.
# Usage: ./remove-student.sh ana
set -euo pipefail
cd "$(dirname "$0")"
NAME="${1:?student name}"
PROJECT_ID="${GCP_PROJECT:-gpu-course-mercadoalex-26}"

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

( cd ../terraform/gpu-student-vm
  terraform init -input=false >/dev/null
  if terraform workspace select "$NAME" >/dev/null 2>&1; then
    terraform destroy -input=false -auto-approve -var "project_id=$PROJECT_ID" -var "student=$NAME"
    terraform workspace select default >/dev/null
    terraform workspace delete "$NAME"
  fi )

touch students.txt
grep -vx "$NAME" students.txt > students.tmp || true
mv students.tmp students.txt
./build-policy.sh --apply
echo "Removed $NAME."
