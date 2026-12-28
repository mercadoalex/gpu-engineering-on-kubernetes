---
kind: unit
title: "100% Utilization Is Not Useful Work: Measure MFU on an L4"
name: lesson-mfu-useful-work-unit-1
---

## nvidia-smi says 100%. Your GPU may be doing 12% of its job.

Picture a restaurant kitchen. A small light on the oven says "the oven is on". It is on all day, so the light is always lit. Does that tell you how many dishes the kitchen cooked? No. It only tells you the oven was never switched off.

`nvidia-smi` has a light like that. Its **utilization** number says the GPU was *busy*. It does not say how much *useful work* the GPU did. This lesson teaches you to measure the second thing.

| In the kitchen | On the GPU |
|---|---|
| The oven light | `nvidia-smi` utilization |
| Dishes cooked per hour | Tokens generated per second |
| The most dishes the kitchen could cook | The GPU's peak calculation speed |
| Dishes cooked ÷ most possible | **MFU** (Model FLOPs Utilization) |

Why does a Kubernetes engineer care? Because you pay for the GPU by the hour, and the number your dashboard shows can look perfect while most of what you paid for sits idle.

::image-box
---
:src: __static__/mfu-busy-vs-useful-v1.png
:alt: Two panels side by side. Left panel titled "What nvidia-smi sees": ten green slices labelled "kernel" in a row, the text "Is at least one kernel running? Yes, yes, yes", and a full green bar labelled utilization.gpu 100 percent, "the GPU is busy". Right panel titled "What the math sees": a grid of 80 small squares where only 8 are lit blue, the text "Most of the chip's calculation power sits unused", and a box labelled MFU about 12 percent, "useful work, as a share of peak". A footer says both numbers are true at the same time and that this is an illustration, not a measurement.
:max-width: 860px
---
_Both numbers are true at once. "Busy" asks if anything is running. MFU asks how much of the chip's possible math was done. The 12% here is an illustration, not a measurement._
::

::hint-box
---
:summary: Do I need to know AI or advanced math for this lesson?
---
No. You need to know what a Kubernetes Deployment is, and how to multiply and divide. Every term is explained the first time it shows up.

You will use one model (Qwen2-7B-Instruct), one GPU (the L4 from Module 6) and one formula with three steps. If a word is new, it is in the **Key concepts reference** at the end.
::

::hint-box
---
:summary: Do I need a real GPU? What does it cost?
---
Yes. This lesson runs on the **L4 GPU from Module 6** (the lessons before this one gave you access with `gpu-join`). It will use about 45 to 60 minutes of your GPU time, and that time counts toward your daily and course GPU-hour caps. The first start also downloads about 15 GB of model weights, so the first run is slower.

If you have not done Module 6 yet, do that first. Remember the course rule: the GPU is for course work only.
::

---

## 1. Put a real model on the L4

You need something to measure. You will serve **Qwen2-7B-Instruct**: a language model with about 7.6 billion **parameters**. A parameter is one learned number inside the model. The model's "knowledge" is those billions of numbers, called its **weights**.

Two facts about this model, taken from its model card and file index on Hugging Face (a site that hosts models):

- It has exactly **7,615,616,512** parameters, all stored in **BF16** (a number format that uses 2 bytes per number). So the weights take about **15.2 GB**. The L4 has 24 GB of memory, so it fits.
- It uses the Apache-2.0 license and needs no login to download.

You will serve it with **vLLM**, an open-source server that runs language models fast. vLLM answers HTTP requests in the same format as the OpenAI API, and it publishes counters at `/metrics`. One of those counters, `vllm:generation_tokens_total`, counts every **token** it has generated. A token is a small piece of text, roughly three quarters of a word.

> ⚠ Reference only — do not paste this. These are the lines of the Deployment that matter:

```yaml
image: vllm/vllm-openai:v0.36.0      # pinned version
args:
- --model=Qwen/Qwen2-7B-Instruct
- --served-model-name=qwen2-7b
- --dtype=bfloat16                   # the 2-bytes-per-number format
- --max-model-len=8192               # longest prompt + answer
- --gpu-memory-utilization=0.90      # vLLM may use 90% of the 24 GB
resources:
  limits:
    nvidia.com/gpu: "1"              # the whole L4
```

::hint-box
---
:summary: Why is --gpu-memory-utilization set by hand?
---
vLLM keeps the leftover GPU memory after the weights for its **KV cache** (the notes it keeps about every conversation that is running). How much it takes by default changed between versions. Setting the value yourself means your run does not depend on that default.
::

::hint-box
---
:summary: I am on a k3s VM, not GKE. Does anything change?
---
One thing. The k3s VM path needs `runtimeClassName: nvidia` under `spec.template.spec`. GKE does not. Add it with `kubectl patch` if your pod stays `Pending` or cannot see the GPU. The lesson commands are the same on both.
::

**Activity — Terminal:** Point `kubectl` at your GPU cluster, then deploy the model.

```bash
# Use the kubeconfig that gpu-join saved for you.
export KUBECONFIG=$HOME/.kube/gpu.yaml
kubectl get nodes
```

```bash
# Deploy vLLM (Deployment + Service) from the course repo.
# If your account has a read-only model volume called "models" (restricted mode,
# pods have no internet), use the offline file. Otherwise use the normal one.
if kubectl get pvc models > /dev/null 2>&1; then F=vllm-qwen2-7b-local.yaml; else F=vllm-qwen2-7b.yaml; fi
echo "Using $F"
kubectl apply -f https://raw.githubusercontent.com/mercadoalex/gpu-engineering-on-kubernetes/main/course-1/manifests/$F
```

::hint-box
---
:summary: Why are there two files, and what is that "models" volume?
---
In **restricted mode** your pods cannot reach the internet, and they cannot mount a folder of the machine directly. That keeps the course GPU for course work only. So the administrator downloads the model **once, onto the VM**, checks every big file against the SHA-256 fingerprint that Hugging Face lists, and shares that folder with you as a **read-only volume** named `models`.

The offline file mounts that volume, switches the Hugging Face libraries to offline mode, and starts with a small first step that waits until the copy is finished. Nothing is downloaded by your pod. The model is the same: Qwen2-7B-Instruct at one fixed version.
::

> ⏱ The first start loads about 15 GB into the GPU. In the normal mode it also **downloads** them first. In restricted mode the VM may still be copying the files, and your pod waits for it. Expect several minutes. Watch the log until you see the server say it is ready:

```bash
# In restricted mode the first container is the "wait for the model" step:
kubectl logs -f deploy/vllm -c vllm || kubectl logs -f deploy/vllm -c wait-for-model
```

Press `Ctrl+C` when the server is up. In the log, find the line that says how many tokens fit in the **GPU KV cache**. Write that number down. You will use it in section 5.

::simple-task
---
:tasks: tasks
:name: verify_vllm_ready
---
#active
Wait until `kubectl get deploy vllm` shows `1/1` ready.

#completed
vLLM is serving Qwen2-7B on your L4 ✓
::

---

## 2. Look at the oven light

Before you do any math, look at what the dashboard says. Send some traffic and read the utilization number.

In the first terminal tab, ask the model one question:

**Activity — Terminal:** Open a port to the model and ask it something.

```bash
export KUBECONFIG=$HOME/.kube/gpu.yaml
kubectl port-forward svc/vllm 18001:8000 > /dev/null 2>&1 &
sleep 3
curl -s http://127.0.0.1:18001/v1/completions -H 'Content-Type: application/json' -d '{"model":"qwen2-7b","prompt":"Say hello to a GPU.","max_tokens":40}'
```

Now keep one request running in a loop, and read the number `nvidia-smi` reports from inside the pod:

```bash
# Terminal tab 1: one request after another, for about a minute.
for i in $(seq 4); do curl -s -o /dev/null http://127.0.0.1:18001/v1/completions -H 'Content-Type: application/json' -d '{"model":"qwen2-7b","prompt":"Write a long story about a GPU.","max_tokens":256,"ignore_eos":true}'; done
```

```bash
# Terminal tab 2, while tab 1 is running: ask the GPU how busy it is.
export KUBECONFIG=$HOME/.kube/gpu.yaml
kubectl exec deploy/vllm -- nvidia-smi --query-gpu=utilization.gpu --format=csv
```

You will probably see a high number even though **only one request** is being served. Remember it. That is the oven light.

When you are done, stop the port-forward so the next section can use its own:

```bash
pkill -f 'port-forward svc/vllm 18001' || true
```

::hint-box
---
:summary: What exactly does that number mean?
---
NVIDIA's own documentation (NVML, the library behind `nvidia-smi`) defines it as the **percent of time during the last sample period when one or more kernels was executing on the GPU**. The sample period is between 1 second and 1/6 of a second, depending on the product.

A **kernel** is a small program that runs on the GPU. So the number answers "was *any* kernel running?". It does not say how many of the GPU's cores that kernel used, or how much of its math speed. One tiny kernel running all the time gives 100%.
::

::hint-box
---
:summary: What if my number is not high?
---
That is fine, and a good result to write down. This lesson does not promise any figure. Your hardware, driver and vLLM version decide it. The point is to compare the dashboard number with the MFU you will measure next.
::

::hint-box
---
:summary: Does the AMD world have the same trap?
---
Probably, but check on your card. On AMD GPUs the tool is `amd-smi`, and it also reports a utilization number. Read its documentation to see exactly what it counts before you trust it. The MFU idea and the formula are the same on AMD. Only the peak number in step 3 changes (see the hint in section 6). This lesson was written for an NVIDIA L4, so everything you do here is NVIDIA.
::

---

## 3. The formula: three steps

The oven light is not enough, so you need a different number. It is called **MFU**, short for **Model FLOPs Utilization**. A **FLOP** is one small calculation with decimal numbers (like 3.5 × 2.1). **FLOP/s** is how many of them happen each second. **TFLOP/s** means trillions (10¹²) per second.

MFU asks: *of the calculations this GPU could do in a second, how many did real work for the model?* You get it in three steps.

::image-box
---
:src: __static__/mfu-three-step-formula-v1.png
:alt: Top row of three blue boxes joined by arrows. Box 1 "Count tokens": read vLLM's counter vllm:generation_tokens_total twice, a few seconds apart, giving tokens per second. Box 2 "Turn tokens into work": multiply by 2 and by the number of parameters, because there are 2 operations per parameter for each new token, giving TFLOP/s achieved. Box 3 "Compare with the peak": divide by the GPU's peak, 121 TFLOP/s for the L4 in dense BF16, giving MFU. Bottom row of three amber boxes with made-up numbers: 1,000 tokens per second, then 1,000 x 2 x 7e9 equals 14 TFLOP/s, then 14 divided by 121 equals 11.6 percent MFU. A caption says this is not a measurement.
:max-width: 860px
---
_Three steps: count tokens, turn them into work, divide by the peak. The orange row uses made-up numbers, so you can follow the arithmetic before you measure anything._
::

**Step 1: tokens per second.** Read the vLLM counter twice. The difference divided by the seconds between the reads is the speed.

**Step 2: tokens become work.** For each new token, the model does about **2 operations for every parameter**. This is the standard rule of thumb from the scaling-laws paper by Kaplan and others (2020). It is an approximation: it ignores some smaller costs, such as attention over a long conversation.

So: `work per second = tokens per second × 2 × parameters`.

**Step 3: compare with the peak.** Every GPU has a top calculation speed from its datasheet. For the L4 in BF16 it is **121 TFLOP/s**. Divide step 2 by that.

::hint-box
---
:summary: Why 121 and not 242? NVIDIA's page says 242.
---
NVIDIA's L4 page lists "BFLOAT16 Tensor Core 242 teraFLOPS" with an asterisk. The note under the table says the figures are shown **with sparsity** and that the specifications are **one-half lower without sparsity**.

"Sparsity" is a trick where the chip skips some zeros in a special way. Your model does not use it. So the honest peak for your work is half: **121 TFLOP/s**. Using 242 would cut every MFU in half and make the GPU look worse than it is.
::

::hint-box
---
:summary: The model has 7.6 billion parameters. Why does the formula use 7e9?
---
Not every parameter does math for each token. The **embedding table** (152,064 words × 3,584 numbers = about 0.545 billion parameters) is only *looked up*, not multiplied. Subtract it and about **7.07 billion** parameters are left. The open-source tool you will use later, `scan`, rounds this to **7e9**. We use the same number so your result and `scan`'s are comparable.

You can derive these from the model's `config.json`: `vocab_size` 152064 and `hidden_size` 3584.
::

::hint-box
---
:summary: What are "dense" and "BF16"?
---
**BF16** (bfloat16) is a number format that takes 2 bytes per number and is common for running models. **Dense** means every number counts, with no skipping tricks. The peak for dense BF16 is the right divisor when your model runs in BF16, as yours does.
::

---

## 4. Measure it at three loads

Now you will measure, not guess. You will download a small script, run it at **1**, **8** and **32** requests at the same time, and keep the results.

The word for "requests at the same time" is **concurrency**. Think of it as the number of customers talking to the kitchen at once.

Each run does this:

1. Starts that many workers that send requests all the time.
2. Waits 10 seconds so the batch fills up.
3. Reads `vllm:generation_tokens_total` at the start and at the end of a 20-second window. That gives tokens per second.
4. Reads `nvidia-smi` utilization once per second and averages it.
5. Computes `MFU = tokens/s × 2 × 7e9 ÷ 121e12`.
6. Adds one line to `~/mfu/results.csv`.

**Activity — Terminal:** Download the script and run the three loads. Each run takes about 40 seconds.

```bash
curl -fsSL https://raw.githubusercontent.com/mercadoalex/gpu-engineering-on-kubernetes/main/course-1/scripts/mfu-measure.sh -o ~/mfu-measure.sh
export KUBECONFIG=$HOME/.kube/gpu.yaml
bash ~/mfu-measure.sh 1 20
```

```bash
bash ~/mfu-measure.sh 8 20
```

```bash
bash ~/mfu-measure.sh 32 20
```

Look at the three blocks of output. Compare the line **nvidia-smi util** with the line **MFU** in each one.

::hint-box
---
:summary: The script has no placeholders. How do I know it is safe to run?
---
It is a short Bash file in the course repo. You can read it first with `less ~/mfu-measure.sh`. It uses only `curl`, `awk` and `kubectl`, talks to your own vLLM through a port-forward, and writes to `~/mfu/`. It does not change anything in the cluster.
::

::hint-box
---
:summary: Why ignore_eos, a short prompt and 256 tokens?
---
`ignore_eos` tells vLLM to keep generating even if the model would stop early. That makes every answer the same length, so your numbers are steady from run to run. The prompt is short on purpose, so almost all the time is spent **generating** (decode) and little on **reading the prompt** (prefill).

This means your numbers describe a **decode-heavy workload**. A real service with long prompts will look different. That is a limit of this experiment, not a bug.
::

::hint-box
---
:summary: What if a run says "vLLM is not answering"?
---
Check that the pod is Ready (`kubectl get deploy vllm`) and that nothing else already uses local port 18000 (`pkill -f 'port-forward svc/vllm'`). Then run the same command again.
::

::hint-box
---
:summary: My nvidia-smi column says n/a. Why?
---
With **MIG** on (the GPU split into slices, Lesson 6.3), `nvidia-smi` shows `[N/A]` for utilization. The script skips non-numbers. The L4 has no MIG, so you should see numbers. If you still see n/a, `nvidia-smi` is not reachable in the pod: check `kubectl exec deploy/vllm -- nvidia-smi`.
::

Look at your three rows:

```bash
awk -F, 'NR>1 {printf "concurrency %-3s  tokens/s %8s   nvidia-smi util %6s %%   MFU %6s %%\n", $2, $5, $6, $8}' ~/mfu/results.csv
```

Two things to notice. First, how the **tokens/s** column changes with concurrency. Second, how far apart the **util_pct** and **mfu_pct** columns are.

::simple-task
---
:tasks: tasks
:name: verify_three_levels_measured
---
#active
Run `bash ~/mfu-measure.sh` at concurrency **1**, **8** and **32**, so `~/mfu/results.csv` has three rows with different concurrency levels.

#completed
Three loads measured and saved ✓
::

---

## 5. Do it by hand, then ask why it is so low

A script gave you a number. Now you will check it with a pencil, so you know the number is not magic.

Take your **concurrency-8** row (if you have more than one, use the last). Read its tokens per second:

**Activity — Terminal:** Print the tokens/s of your last concurrency-8 run.

```bash
awk -F, '$2==8 {t=$5} END {print "tokens/s at concurrency 8:", t}' ~/mfu/results.csv
```

Now do the three steps yourself:

1. `TFLOP/s = tokens/s × 2 × 7,000,000,000 ÷ 1,000,000,000,000`
2. `MFU % = TFLOP/s ÷ 121 × 100`

Write your answer in percent. A calculator on your phone is fine.

```bash
read -r -p "Your hand-calculated MFU for concurrency 8, in % (example: 1.8): " V; echo "$V" > ~/mfu/hand-calc.txt
```

::hint-box
---
:summary: My hand number is a bit different from the script's. Is that a problem?
---
Small differences come from rounding. The check allows 10% difference. If you are far off, the usual mistakes are: forgetting the `× 2`, using 7.6 instead of 7 (billion), dividing by 242 instead of 121, or using tokens per **minute**.
::

::simple-task
---
:tasks: tasks
:name: verify_hand_calculation
---
#active
Compute the MFU of your concurrency-8 row by hand and save it with the command above. It must be within 10% of the script's number.

#completed
Your pencil matches the script ✓
::

### Why is the number so low?

Look at your concurrency-1 row. The MFU is tiny. Is the GPU broken? No. This is how a language model **writes**.

A model writes one token at a time. This part is called **decode**. For each new token, the GPU must **read all 15.2 GB of weights** out of its memory, do a little math with them, and write one token. Then it does it again.

How fast can the L4 read its memory? **300 GB/s**, per NVIDIA's spec page. So just one read of the weights takes about 15.2 GB ÷ 300 GB/s ≈ **51 milliseconds**. That is a speed limit of about **20 tokens per second** for one request, no matter how strong the GPU's calculators are.

The calculators wait for the data. In the kitchen: one cook needs 51 ms to bring all the ingredients from the fridge for a single plate.

::image-box
---
:src: __static__/mfu-decode-reads-weights-v1.png
:alt: Two panels. Left, "1 request at a time": a GPU memory box holding weights of 15.2 GB, an arrow labelled "read all at 300 GB/s" to a green GPU chip, the text "One step takes about 51 ms", and one green square meaning "1 token per step"; below, "on-paper ceiling: 20 tokens/s, MFU at most 0.2 %". Right, "32 requests at a time": the same memory, arrow and chip, but 32 green squares meaning "32 tokens per step", and "on-paper ceiling: 630 tokens/s, MFU at most 7.3 %". A footer says that with the same weights and the same read, more requests share it, so more of each step is useful, which is why MFU rises with concurrency, and that these are arithmetic from published specs and real numbers are lower.
:max-width: 860px
---
_Every decode step reads all the weights. If 32 requests share that one read, you get 32 tokens for the same wait._
::

That is why **concurrency** matters. If 32 requests are in the same step, the GPU reads the weights once and makes 32 tokens. The wait is the same. The useful work is 32 times bigger. This idea is called **batching**, and you will see how vLLM does it well in Lesson 7.3.

::image-box
---
:src: __static__/mfu-paper-ceiling-v1.png
:alt: Bar chart titled "The paper ceiling, and where you will land". The horizontal axis is concurrency: 1, 4, 8, 16, 32, 64, 128, 256. The bars show the memory-bound MFU ceiling: 0.2, 0.9, 1.8, 3.6, 7.3, 14.6, 29.2 and 58.3 percent. An amber band between 35 and 50 percent is labelled scan's healthy band, with the note that the README gives no concrete source. A green box says your measurements go below these bars and the gap between them is what you investigate.
:max-width: 860px
---
_The ceiling is memory speed only: it ignores the KV-cache reads, the prompt, and overhead. Real runs land below it._
::

Compare your three rows with the ceiling. In your terminal:

**Activity — Terminal:** Print the paper ceiling for each level you measured, next to your result.

```bash
awk -F, 'NR>1 {c=$2; ceil=c/0.0508*2*7e9/121e12*100; printf "concurrency %-3s  measured %6.2f %%   paper ceiling %6.2f %%\n", c, $8, ceil}' ~/mfu/results.csv
```

::hint-box
---
:summary: What if my measured MFU is HIGHER than the paper ceiling?
---
Then one of your inputs is inconsistent, and it is worth finding which. Check the dtype (is the model really BF16?), the model name, and the peak you used. A result above the ceiling usually means a wrong parameter count or a different number format than you assumed. `scan` prints a warning in the same situation.
::

::hint-box
---
:summary: Where does 0.0508 come from?
---
It is the time to read the weights once: 15,231,233,024 bytes (7,615,616,512 parameters × 2 bytes) ÷ 300,000,000,000 bytes per second ≈ 0.0508 seconds. The ceiling at concurrency C is `C ÷ 0.0508` tokens per second. This ignores the KV cache reads, so real runs are slower.
::

::hint-box
---
:summary: Could a bigger batch reach the "healthy" 35 to 50%?
---
On paper the memory ceiling passes 35% at about 128 to 256 requests at once. In practice, the KV cache takes memory too. Each token of conversation costs 56 KiB of KV cache for this model (2 × 28 layers × 4 KV heads × 128 numbers × 2 bytes). The log line you saved in section 1 tells you how many tokens fit, and so how many conversations can run together. Do that division yourself and compare with 128 or 256.
::

---

## 6. Ask a second opinion: scan

You now have your own estimate. Let a tool that someone else wrote do the same job and compare.

[`scan`](https://github.com/ingero-io/scan) is an open-source (Apache-2.0) command-line tool by Ingero. It reads vLLM's `/metrics`, finds your GPU model through `nvidia-smi`, and prints its estimate of MFU. It uses the same formula you just used, with its own model table (7e9 for `qwen2-7b`) and its own peak table (121 for the L4).

It must run **where the GPU is**, because it asks `nvidia-smi` about the GPU. So you will copy it into the vLLM pod. The script does that for you when it finds `~/scan`.

**Activity — Terminal:** Download scan **v0.1.0**, check its checksum, and run your concurrency-8 measurement again, now with scan beside it.

```bash
cd ~ && curl -sSL https://github.com/ingero-io/scan/releases/download/v0.1.0/scan_linux_amd64.tar.gz -o scan.tgz
echo "47f584c2d0202caca55f3516b22261db842819c61ff30785ed332f13e78053d9  scan.tgz" | sha256sum -c -
tar xzf scan.tgz scan && ./scan --version
```

```bash
export KUBECONFIG=$HOME/.kube/gpu.yaml
bash ~/mfu-measure.sh 8 20
cat ~/mfu/scan-c8.txt
```

Compare the **MFU** line of your result with the **MFU** line in scan's output. They should be in the same ballpark.

::hint-box
---
:summary: Why check a checksum?
---
You are about to run a program from the internet, inside your cluster's pod. The release page publishes a list of file fingerprints (SHA-256). If the file you got has the same fingerprint, it is the file the author published. This habit costs five seconds and is part of operating GPU clusters safely.
::

::hint-box
---
:summary: Why are my number and scan's number not identical?
---
Four honest reasons. (1) The two tools read the counter over slightly different windows. (2) Load is never perfectly steady. (3) `scan` rounds the model to 7e9, and so do you, but small differences in timing remain. (4) Both only count **generated** tokens. The work of reading the prompt (prefill) is real, and neither tool counts it. Both numbers are **estimates**.
::

::hint-box
---
:summary: scan shows a dollar figure and a "healthy" band. Should I trust them?
---
Treat them as hints. The dollar line depends on a price you give it. The "healthy 35 to 50%" band is described as coming from public benchmarks, but its README gives no concrete source, so this lesson does not use it as a rule. Also notice the project is young (its first release is from June 2026). Read the number as "you are around X%", exactly as the tool says about itself.
::

::hint-box
---
:summary: What does scan do with MIG or with an AMD GPU?
---
With **MIG** on, scan **refuses to compute** (its code says the per-GPU peak describes a whole board, not the slice). You saw MIG on an A100 in Lesson 6.3. For **AMD**, scan reads `amd-smi` (or `rocm-smi`) and has a peak for the MI300X. We did not run this lesson on AMD, so check that your AMD card is in scan's table before you trust it.
::

::simple-task
---
:tasks: tasks
:name: verify_scan_compared
---
#active
Run `bash ~/mfu-measure.sh 8 20` with `~/scan` in place, so a row in `~/mfu/results.csv` has a scan MFU value.

#completed
You compared your number with scan's ✓
::

---

## 7. What to do with the number

MFU is not a grade to push to 100%. For one small GPU running a 7B model in BF16, it can be low and still be normal. Read it like this:

| You see | It may mean |
|---|---|
| Dashboard 100%, MFU low | The GPU is busy, but each step does little. Look at **batching**: more concurrent requests share each weight read |
| MFU rises when you add concurrency | You are memory-bound. More batch means more useful work, until the KV cache or your latency target stops you |
| MFU is far below the paper ceiling | Something else costs time: scheduling, the prompt (prefill), small kernels. Dig deeper |
| MFU above the paper ceiling | An input is wrong (dtype, parameters, peak) |

Three more points to keep in your head:

- **Latency comes first.** A service that must answer in under a second cannot always wait to fill a big batch. A low MFU that meets the latency promise can be the right answer.
- **Numbers change the divisor.** If you serve in FP8 instead of BF16, the peak is higher, so the same tokens give a lower MFU. Always say which peak you used.
- **There are better signals inside the GPU.** NVIDIA's DCGM tool has profiling metrics such as `DCGM_FI_PROF_PIPE_TENSOR_ACTIVE` (how busy the tensor-math units are) and `DCGM_FI_PROF_DRAM_ACTIVE` (how busy the memory is). You met DCGM in Module 5. They are a closer look than the oven light, and `nvidia-smi` utilization is only the start.

::hint-box
---
:summary: What did this lesson NOT measure?
---
Be honest about it. The experiment used short prompts and a fixed answer length, one model, one GPU, and 20-second windows. Your numbers say nothing about long prompts, real traffic, other models, or quality of answers. They also use a *spec* peak, and a real GPU does not sustain its spec peak. Treat every figure here as an estimate you can repeat, not as a benchmark for publication.
::

::simple-task
---
:tasks: tasks
:name: verify_lesson_complete
---
#active
All 5 tasks are green — this lesson is complete.

#completed
MFU lesson complete. You can tell busy from useful ✓
::

---

## Key concepts reference

| Concept | Detail |
|---|---|
| GPU utilization (`nvidia-smi`) | Percent of time at least one kernel was running. Says "busy", not "useful" |
| Kernel | A small program that runs on the GPU |
| Parameter / weights | One learned number inside the model; all of them together are the weights |
| Token | A small piece of text, roughly ¾ of a word |
| FLOP, FLOP/s, TFLOP/s | One decimal calculation; per second; trillions per second |
| BF16 | A number format using 2 bytes per number |
| Peak (dense) | The GPU's top calculation speed without sparsity tricks. L4 BF16: 121 TFLOP/s |
| MFU | Model FLOPs Utilization = (tokens/s × 2 × parameters) ÷ peak |
| Prefill / decode | Reading the prompt / writing the answer one token at a time |
| KV cache | Notes the model keeps about each running conversation; it uses GPU memory |
| Concurrency | How many requests are being served at the same time |
| Memory-bound | Speed limited by how fast data moves from memory, not by math speed |
| scan | Open-source MFU estimator by Ingero (Apache-2.0); an estimate, not a measurement |

---

## Sources

- [NVIDIA L4 Tensor Core GPU](https://www.nvidia.com/en-us/data-center/l4/): 24 GB, 300 GB/s, BF16 242 TFLOPS "with sparsity, one-half lower without" (121 dense)
- [NVML `nvmlUtilization_t`](https://docs.nvidia.com/deploy/archive/R525/nvml-api/structnvmlUtilization__t.html): what `utilization.gpu` means
- [vLLM metrics design](https://docs.vllm.ai/en/latest/design/metrics.html): `vllm:generation_tokens_total`
- [Qwen2-7B-Instruct model card](https://huggingface.co/Qwen/Qwen2-7B-Instruct): Apache-2.0, BF16 weights
- [ingero-io/scan](https://github.com/ingero-io/scan): the MFU estimator used in section 6
- [Kaplan et al., Scaling Laws for Neural Language Models (2020)](https://arxiv.org/abs/2001.08361): the "2 operations per parameter per token" rule of thumb
- [NVIDIA DCGM feature overview](https://docs.nvidia.com/datacenter/dcgm/latest/user-guide/feature-overview.html): profiling metrics

---

<!-- TODO: Add platform challenge card once labctl assigns a slug
## Now Prove It

::card
---
:challenge: challenges.<platform-slug>
---
::
-->
