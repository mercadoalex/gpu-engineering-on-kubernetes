#!/usr/bin/env bash
# Build the Tailscale policy (ACL) from students.txt and, with --apply, push it.
#
# Per student NAME there are two tags:
#   tag:stu-NAME-lab  the student's iximiuz playground
#   tag:stu-NAME-gpu  the student's GPU VM
# Rules:
#   lab -> its own gpu only: 6443 (Kubernetes API) and 8080 (kubeconfig),
#          plus 22 (Tailscale SSH) when mode is admin
#   gpu -> nothing (no rule = blocked)
#   one student -> another student: nothing (blocked)
#   tailnet admins -> everything (to debug)
# Everything not listed is blocked. This REPLACES the default allow-all policy.
#
# Usage: ./build-policy.sh            print the policy
#        ./build-policy.sh --apply    validate and push it (needs TS_API_KEY)
set -euo pipefail
cd "$(dirname "$0")"
touch students.txt
NAMES=$(grep -E '^[a-z0-9-]+$' students.txt | sort -u || true)
# Student mode (file "mode": admin or restricted). In restricted mode the lab
# gets NO SSH to its VM: only the Kubernetes API (6443) and the kubeconfig (8080).
MODE=$(tr -d '[:space:]' < mode 2>/dev/null || echo admin)

POLICY=$(printf '%s\n' $NAMES | jq -R -s --arg mode "$MODE" '
  split("\n") | map(select(length > 0)) as $n
  | {
      tagOwners: ($n | map({("tag:stu-\(.)-lab"): ["autogroup:admin"], ("tag:stu-\(.)-gpu"): ["autogroup:admin"]}) | add // {}),
      grants: (
        ($n | map({src: ["tag:stu-\(.)-lab"], dst: ["tag:stu-\(.)-gpu"], ip: (if $mode == "admin" then ["tcp:22", "tcp:6443", "tcp:8080"] else ["tcp:6443", "tcp:8080"] end)}))
        + [{src: ["autogroup:admin"], dst: ["*"], ip: ["*"]}]
      ),
      ssh: (
        (if $mode == "admin" then ($n | map({action: "accept", src: ["tag:stu-\(.)-lab"], dst: ["tag:stu-\(.)-gpu"], users: ["student"]})) else [] end)
        + (if ($n | length) > 0 then [{action: "check", src: ["autogroup:admin"], dst: ($n | map("tag:stu-\(.)-gpu")), users: ["student", "root", "autogroup:nonroot"]}] else [] end)
        + [{action: "check", src: ["autogroup:member"], dst: ["autogroup:self"], users: ["autogroup:nonroot", "root"]}]
      )
    }')

if [ "${1:-}" != "--apply" ]; then
  echo "$POLICY"
  exit 0
fi

: "${TS_API_KEY:?Set TS_API_KEY (Tailscale API access token, starts with tskey-api-)}"
TS_API_KEY=$(printf '%s' "$TS_API_KEY" | tr -d '[:space:]')
[[ "$TS_API_KEY" =~ ^tskey-api-[A-Za-z0-9-]+$ ]] || { echo "TS_API_KEY does not look like an API access token (tskey-api-...)."; exit 1; }
API=https://api.tailscale.com/api/v2/tailnet/-
echo "Validating policy..."
curl -fsS --retry 2 -H "Authorization: Bearer $TS_API_KEY" -H "Content-Type: application/json" \
  -d "$POLICY" "$API/acl/validate" | jq -e '(.message // "") == ""' >/dev/null \
  || { echo "Policy is NOT valid. Nothing changed."; exit 1; }
curl -fsS --retry 2 -H "Authorization: Bearer $TS_API_KEY" -H "Content-Type: application/json" \
  -d "$POLICY" "$API/acl" >/dev/null
echo "Policy applied for: $(printf '%s ' $NAMES)"
