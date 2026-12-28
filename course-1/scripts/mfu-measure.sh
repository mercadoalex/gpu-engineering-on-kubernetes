#!/usr/bin/env bash
# Lesson 7.4 - measure tokens/s, nvidia-smi "utilization" and MFU at one
# concurrency level, and append the result to ~/mfu/results.csv.
#
# Usage:   mfu-measure.sh CONCURRENCY [WINDOW_SECONDS]
# Example: mfu-measure.sh 8 20
#
# What it does, in order:
#   1. starts CONCURRENCY workers that send requests all the time (decode-heavy:
#      short prompt, 256 new tokens, ignore_eos so every answer has the same length)
#   2. waits RAMP seconds so the batch is full
#   3. reads vLLM's counter  vllm:generation_tokens_total  at the start and at the
#      end of the window  ->  tokens per second
#   4. while it waits, samples nvidia-smi utilization once per second
#   5. MFU = tokens/s x 2 x PARAMS / (PEAK_TFLOPS x 1e12)
#   6. (optional) runs ingero-io/scan at the same time and records its MFU
#
# Needs: bash, curl, awk, kubectl, a vLLM Deployment reachable with kubectl.
# Everything can be overridden with environment variables (see below).
set -euo pipefail

CONC="${1:?usage: mfu-measure.sh CONCURRENCY [WINDOW_SECONDS]}"
WINDOW="${2:-20}"

export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/gpu.yaml}"
# Namespace of the vLLM Deployment: NS if set, else the one in your kubeconfig
# (restricted mode puts you in "student"), else "default".
NS="${NS:-$(kubectl config view --minify -o jsonpath='{.contexts[0].context.namespace}' 2>/dev/null || true)}"
NS="${NS:-default}"
DEPLOY="${DEPLOY:-vllm}"            # Deployment (and Service) name
MODEL="${MODEL:-qwen2-7b}"          # --served-model-name; also the scan model key
PARAMS="${PARAMS:-7e9}"             # parameters that do math per token (see lesson)
PEAK_TFLOPS="${PEAK_TFLOPS:-121}"   # dense BF16, NVIDIA L4
RAMP="${RAMP:-10}"                  # seconds to fill the batch before measuring
MAX_TOKENS="${MAX_TOKENS:-256}"
PORT="${PORT:-18000}"               # local port for kubectl port-forward
RUN_SCAN="${RUN_SCAN:-auto}"        # auto = run scan if ~/scan exists; 0 = never
OUT="${OUT:-$HOME/mfu}"

# Test hooks (used by the author's mock test; students never set these).
ENDPOINT="${MFU_ENDPOINT:-}"        # direct URL instead of port-forward
SMI_CMD="${MFU_SMI_CMD:-}"          # command that prints one utilization number

mkdir -p "$OUT"
CSV="$OUT/results.csv"
[ -f "$CSV" ] || echo "timestamp,concurrency,window_s,tokens,tokens_per_s,util_pct,tflops,mfu_pct,scan_mfu_pct" > "$CSV"

PIDS=()
cleanup() {
  for p in ${PIDS[@]+"${PIDS[@]}"}; do kill "$p" 2>/dev/null || true; done
  wait 2>/dev/null || true
}
trap cleanup EXIT

now() { if [ -n "${EPOCHREALTIME:-}" ]; then echo "$EPOCHREALTIME"; else date +%s; fi; }

# --- 1. where is vLLM? -------------------------------------------------------
if [ -z "$ENDPOINT" ]; then
  kubectl -n "$NS" port-forward "svc/$DEPLOY" "$PORT:8000" >"$OUT/port-forward.log" 2>&1 &
  PIDS+=($!)
  ENDPOINT="http://127.0.0.1:$PORT"
  for _ in $(seq 30); do curl -sf "$ENDPOINT/health" >/dev/null 2>&1 && break; sleep 1; done
fi
curl -sf "$ENDPOINT/health" >/dev/null || { echo "vLLM is not answering at $ENDPOINT/health"; exit 1; }

tokens_total() {
  # Sum the counter over every label set. Lines look like:
  #   vllm:generation_tokens_total{engine="0",model_name="qwen2-7b"} 27453.0
  local metrics
  metrics=$(curl -sf "$ENDPOINT/metrics")
  echo "$metrics" | awk '/^vllm:generation_tokens_total/ {s += $NF} END {printf "%.0f\n", s}'
}

util_now() {
  # One utilization number. Non-numbers (for example "[N/A]" when MIG is on) are skipped.
  local v
  if [ -n "$SMI_CMD" ]; then
    v=$(eval "$SMI_CMD" 2>/dev/null | head -1 | tr -d ' %')
  else
    v=$(kubectl -n "$NS" exec "deploy/$DEPLOY" -- sh -c \
      'nvidia-smi --query-gpu=utilization.gpu --format=csv,noheader,nounits 2>/dev/null || /usr/local/nvidia/bin/nvidia-smi --query-gpu=utilization.gpu --format=csv,noheader,nounits' \
      2>/dev/null | head -1 | tr -d ' %')
  fi
  case "$v" in ''|*[!0-9.]*) echo "";; *) echo "$v";; esac
}

# --- 2. load: CONC workers, each sends one request after another ------------
BODY=$(printf '{"model":"%s","prompt":"Write a long story about a GPU that only wants to rest.","max_tokens":%s,"temperature":0,"ignore_eos":true}' "$MODEL" "$MAX_TOKENS")
worker() {
  while :; do
    curl -s -o /dev/null -X POST "$ENDPOINT/v1/completions" -H 'Content-Type: application/json' -d "$BODY" || sleep 1
  done
}
echo "Starting $CONC worker(s)..."
for _ in $(seq "$CONC"); do worker & PIDS+=($!); done
echo "Ramp-up: $RAMP s"
sleep "$RAMP"

# --- 3. optional scan, same window ------------------------------------------
SCAN_MFU=""
SCAN_OUT="$OUT/scan-c$CONC.txt"
SCAN_PID=""
if [ "$RUN_SCAN" != "0" ] && [ -x "$HOME/scan" ] && [ -z "${MFU_ENDPOINT:-}" ]; then
  # scan must run where the GPU is: inside the vLLM pod. Copy the binary in
  # (no tar needed), then run it against the pod's own /metrics.
  kubectl -n "$NS" exec -i "deploy/$DEPLOY" -- sh -c 'cat > /tmp/scan && chmod +x /tmp/scan' < "$HOME/scan"
  ( kubectl -n "$NS" exec "deploy/$DEPLOY" -- env PATH="/usr/local/nvidia/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" \
      /tmp/scan --endpoint http://localhost:8000/metrics --model "$MODEL" --interval "${WINDOW}s" > "$SCAN_OUT" 2>&1 || true ) &
  SCAN_PID=$!
fi

# --- 4. the measurement window ----------------------------------------------
T0=$(now); N0=$(tokens_total)
UTILS=""
echo "Measuring for $WINDOW s (nvidia-smi sampled once per second)..."
END=$(awk -v t="$T0" -v w="$WINDOW" 'BEGIN {printf "%.3f", t + w}')
while awk -v n="$(now)" -v e="$END" 'BEGIN {exit !(n < e)}'; do
  u=$(util_now); [ -n "$u" ] && UTILS="$UTILS $u"
  sleep 1
done
T1=$(now); N1=$(tokens_total)
[ -n "$SCAN_PID" ] && wait "$SCAN_PID" 2>/dev/null || true

# --- 5. the math -------------------------------------------------------------
read -r TPS UTIL TFLOPS MFU DT < <(awk -v n0="$N0" -v n1="$N1" -v t0="$T0" -v t1="$T1" \
    -v p="$PARAMS" -v peak="$PEAK_TFLOPS" -v utils="$UTILS" 'BEGIN {
  dt = t1 - t0; tps = (n1 - n0) / dt
  k = split(utils, a, " "); s = 0; for (i = 1; i <= k; i++) s += a[i]
  util = (k > 0) ? s / k : -1
  tfl = tps * 2 * p / 1e12
  printf "%.1f %.1f %.2f %.2f %.1f\n", tps, util, tfl, 100 * tfl / peak, dt }')

if [ -s "$SCAN_OUT" ]; then
  SCAN_MFU=$(awk '/^ *MFU +:/ {gsub(/%/, "", $3); print $3; exit}' "$SCAN_OUT")
fi

UTIL_TXT="$UTIL"; [ "$UTIL" = "-1.0" ] && { UTIL_TXT="n/a"; UTIL=""; }
echo "$(date -u +%FT%TZ),$CONC,$DT,$((N1 - N0)),$TPS,$UTIL,$TFLOPS,$MFU,$SCAN_MFU" >> "$CSV"

cat <<EOF

 concurrency     : $CONC
 window          : $DT s   ($((N1 - N0)) new tokens)
 tokens/s        : $TPS
 nvidia-smi util : ${UTIL_TXT}${UTIL:+ %}      <- what the dashboard shows
 useful work     : $TFLOPS TFLOP/s of $PEAK_TFLOPS peak
 MFU             : $MFU %             <- tokens/s x 2 x $PARAMS / peak
 scan MFU        : ${SCAN_MFU:+$SCAN_MFU %}${SCAN_MFU:-not run}

 saved to $CSV
EOF
