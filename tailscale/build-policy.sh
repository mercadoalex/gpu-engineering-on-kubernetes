#!/usr/bin/env bash
# Build the Tailscale policy (ACL) from students.txt and, with --apply, push it.
#
# Per student NAME there are two tags:
#   tag:stu-NAME-lab  the student's iximiuz playground
#   tag:stu-NAME-gpu  the student's GPU VM
# Rules:
#   lab -> its own gpu only, tcp 22 (Tailscale SSH) and 6443 (Kubernetes API)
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

POLICY=$(printf '%s\n' $NAMES | jq -R -s '
  split("\n") | map(select(length > 0)) as $n
  | {
      tagOwners: ($n | map({("tag:stu-\(.)-lab"): ["autogroup:admin"], ("tag:stu-\(.)-gpu"): ["autogroup:admin"]}) | add // {}),
      grants: (
        ($n | map({src: ["tag:stu-\(.)-lab"], dst: ["tag:stu-\(.)-gpu"], ip: ["tcp:22", "tcp:6443"]}))
        + [{src: ["autogroup:admin"], dst: ["*"], ip: ["*"]}]
      ),
      ssh: (
        ($n | map({action: "accept", src: ["tag:stu-\(.)-lab"], dst: ["tag:stu-\(.)-gpu"], users: ["student"]}))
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
echo "Policy applied for: ${NAMES:-<no students>}"
