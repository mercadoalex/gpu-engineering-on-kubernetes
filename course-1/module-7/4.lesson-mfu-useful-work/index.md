---
kind: lesson
title: "100% Utilization Is Not Useful Work: Measure MFU on an L4"
description: |
  nvidia-smi can say 100% while your GPU does a small part of its possible work. In this lesson you serve a real 7B model on the L4, read what the dashboard number means, measure tokens per second at three loads, turn them into MFU (Model FLOPs Utilization) with a three-step formula, explain why decode on a small GPU is limited by memory, and compare your number with an open-source estimator.
name: lesson-mfu-useful-work
slug: lesson-mfu-useful-work
createdAt: 2026-12-28
updatedAt: 2026-12-28
categories:
  - kubernetes
tagz:
  - mfu
  - gpu-utilization
  - nvidia-smi
  - vllm
  - l4
  - observability
playground:
  name: gpu-engineering-on-kubernetes-62a4150c
# challenges:   (commented out — no platform slug yet)
#   <platform-slug>: {}
tasks:
  verify_vllm_ready:
    machine: dev-machine
    user: laborant
    run: |
      export KUBECONFIG=$HOME/.kube/gpu.yaml
      # The first start downloads ~15 GB of weights, so this task polls until the
      # Deployment reports a ready replica.
      READY=$(kubectl get deploy vllm -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
      [ "${READY:-0}" -ge 1 ] || { echo "vLLM is not Ready yet (the first start can take several minutes)..."; exit 1; }
      echo "vLLM is Ready ✓"

  verify_three_levels_measured:
    machine: dev-machine
    user: laborant
    run: |
      F=$HOME/mfu/results.csv
      [ -f "$F" ] || { echo "No $F yet. Run: bash ~/mfu-measure.sh 1 20"; exit 1; }
      # Columns: timestamp,concurrency,window_s,tokens,tokens_per_s,util_pct,tflops,mfu_pct,scan_mfu_pct
      # Passes when there are rows for at least 3 different concurrency levels, every
      # row has tokens/s > 0, and the stored MFU matches tokens/s x 2 x 7e9 / 121e12
      # within 5%. It grades the arithmetic, never a performance number.
      awk -F, 'NR>1 && $5+0>0 {n++; c[$2]=1; mf=$5*2*7e9/121e12*100; d=mf-$8; if (d<0) d=-d; if (d>0.05*mf+0.01) bad++}
               END {k=0; for (x in c) k++; if (n<3 || k<3) {print "Need rows for 3 different concurrency levels (have " k+0 ")."; exit 1}
                    if (bad>0) {print "Some rows do not match tokens/s x 2 x 7e9 / 121e12."; exit 1}
                    print k " concurrency levels measured ✓"}' "$F"

  verify_hand_calculation:
    machine: dev-machine
    user: laborant
    needs:
      - verify_three_levels_measured
    run: |
      F=$HOME/mfu/results.csv
      H=$HOME/mfu/hand-calc.txt
      [ -s "$H" ] || { echo "Write your hand-calculated MFU (in %) into $H"; exit 1; }
      # Passes when the number is within 10% (plus 0.05 points) of ANY concurrency-8 row,
      # so rounding by hand is fine and a later re-run of the same level does not break it.
      awk -F, -v hand="$(tr -d ' %\n' < "$H")" '$2==8 {seen=1; d=hand-$8; if (d<0) d=-d; if (hand+0>0 && d<=0.10*$8+0.05) ok=1; last=$8} END {
        if (!seen) {print "No concurrency-8 row in results.csv. Run: bash ~/mfu-measure.sh 8 20"; exit 1}
        if (!ok) {print "Your number (" hand ") is not within 10% of a measured concurrency-8 MFU (last: " last ")."; exit 1}
        print "Hand calculation matches ✓"}' "$F"

  verify_scan_compared:
    machine: dev-machine
    user: laborant
    needs:
      - verify_three_levels_measured
    run: |
      F=$HOME/mfu/results.csv
      # scan_mfu_pct is the 9th column; any row with a number counts.
      awk -F, 'NR>1 && $9 ~ /^[0-9.]+$/ {n++} END {if (n<1) {print "No row has a scan MFU yet. Install scan (~/scan) and run: bash ~/mfu-measure.sh 8 20"; exit 1}; print n " row(s) with a scan MFU ✓"}' "$F"

  verify_lesson_complete:
    machine: dev-machine
    user: laborant
    needs:
      - verify_vllm_ready
      - verify_three_levels_measured
      - verify_hand_calculation
      - verify_scan_compared
    run: |
      echo "MFU lesson complete ✓"
---
