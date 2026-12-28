#!/usr/bin/env python3
"""
BRIEF: Lesson 7.4 diagrams ("100% utilization is not useful work"), authored as SVG
and rendered to PNG. Same style as lesson 3.6 (see ../lesson-3.6/make_images.py and
.kiro/steering/visual-style.md): navy #0D1117, cards #161B22 with blue borders,
green GPU chip, amber warnings, off-white labels, big title top-left, 16:9.

All numbers on the images are either (a) arithmetic from published specs (L4:
121 TFLOP/s dense BF16, 300 GB/s, Qwen2-7B: 7,615,616,512 parameters) or
(b) labelled "example". Nothing on them is a measurement.

    python3 make_images.py            # all images
    python3 make_images.py formula    # one image
Writes SVG next to this script and PNG into the lesson __static__ folder.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "lesson-3.6"))
import make_images as base  # noqa: E402  (shared Svg helper)

OUT = os.path.join(HERE, "..", "..", "course-1", "module-7", "4.lesson-mfu-useful-work", "__static__")
os.makedirs(OUT, exist_ok=True)
base.HERE = HERE
base.OUT = OUT

Svg = base.Svg
W, H = base.W, base.H
NAVY, CARD, BLUE, GREEN, AMBER, RED, TEXT, STEEL, MUTED = (
    base.NAVY, base.CARD, base.BLUE, base.GREEN, base.AMBER, base.RED, base.TEXT, base.STEEL, base.MUTED)

# ---- numbers used by the images (derivations are in AUTOR-LECCION-7.4-MFU.md) ----
PEAK = 121.0          # TFLOP/s, L4 dense BF16
BW = 300e9            # bytes/s, L4 memory bandwidth
PARAMS_FLOP = 7e9     # parameters that do math per token (scan's table value)
WEIGHT_BYTES = 7615616512 * 2
STEP_S = WEIGHT_BYTES / BW


def ceiling(batch):
    tps = min(batch / STEP_S, PEAK * 1e12 / (2 * PARAMS_FLOP))
    return tps, 100 * tps * 2 * PARAMS_FLOP / (PEAK * 1e12)


# ============================================================================
def busy_vs_useful():
    s = Svg()
    s.title("Busy is not the same as useful")
    # left: what nvidia-smi sees
    lx, ly, lw, lh = 40, 170, 620, 470
    s.box(lx, ly, lw, lh, id_="left")
    s.text(lx + 28, ly + 48, "What nvidia-smi sees", size=28, weight=600)
    s.text(lx + 28, ly + 80, "one second of the GPU's life, cut in slices", size=18, color=MUTED)
    # timeline: every slice has a kernel running
    n = 10
    sw = (lw - 56) / n
    for i in range(n):
        x = lx + 28 + i * sw
        s.box(x + 2, ly + 120, sw - 4, 70, stroke=GREEN, fill="#0f2a17", rx=8, sw=2)
        s.text(x + sw / 2, ly + 160, "kernel", size=12, anchor="middle", color=GREEN, mono=True)
    s.text(lx + 28, ly + 225, "Is at least one kernel running? Yes, yes, yes ...", size=19)
    s.text(lx + 28, ly + 255, "(a kernel is a small program that runs on the GPU)", size=16, color=MUTED)
    # big dial
    s.box(lx + 28, ly + 290, lw - 56, 150, stroke=STEEL, fill=NAVY, rx=12, sw=2)
    s.text(lx + 52, ly + 335, "utilization.gpu", size=20, mono=True, color=MUTED)
    s.add(f'<rect x="{lx + 52}" y="{ly + 355}" width="{lw - 104}" height="26" rx="13" fill="{STEEL}"/>'
          f'<rect x="{lx + 52}" y="{ly + 355}" width="{lw - 104}" height="26" rx="13" fill="{GREEN}"/>')
    s.text(lx + 52, ly + 420, "100 %", size=36, weight=700, color=GREEN)
    s.text(lx + 190, ly + 418, "\"the GPU is busy\"", size=20)
    # right: what the math sees
    rx = 700
    s.box(rx, ly, lw, lh, id_="right")
    s.text(rx + 28, ly + 48, "What the math sees", size=28, weight=600)
    s.text(rx + 28, ly + 80, "how much of the chip's peak calculation was done", size=18, color=MUTED)
    cols, rows = 16, 5
    cw = (lw - 56) / cols
    lit = {0, 1, 2, 16, 17, 32, 33, 48}  # a few lit squares (illustration)
    for r in range(rows):
        for c in range(cols):
            k = r * cols + c
            on = k in lit
            s.add(f'<rect x="{rx + 28 + c * cw + 2:.1f}" y="{ly + 112 + r * 36}" width="{cw - 4:.1f}" height="30" rx="5" '
                  f'fill="{BLUE if on else NAVY}" stroke="{BLUE if on else STEEL}" stroke-width="2"/>')
    s.text(rx + 28, ly + 320, "Most of the chip's calculation power sits unused.", size=19)
    s.box(rx + 28, ly + 340, lw - 56, 100, stroke=STEEL, fill=NAVY, rx=12, sw=2)
    s.text(rx + 52, ly + 380, "MFU", size=20, mono=True, color=MUTED)
    s.text(rx + 52, ly + 422, "~ 12 %", size=36, weight=700, color=BLUE)
    s.text(rx + 230, ly + 420, "\"useful work, as a share of peak\"", size=19)
    s.text(W / 2, 700, "Both numbers are true at the same time.  Illustration, not a measurement.", size=21, anchor="middle")
    s.render("mfu-busy-vs-useful-v1")


def formula():
    s = Svg()
    s.title("MFU in three steps")
    y = 215
    bw, bh = 340, 230
    xs = [40, 518, 996]
    heads = ["1  Count tokens", "2  Turn tokens into work", "3  Compare with the peak"]
    bodies = [
        ["read vLLM's counter", "vllm:generation_tokens_total", "twice, a few seconds apart", "", "= tokens per second"],
        ["x 2  x  parameters", "", "2 operations per parameter", "for each new token", "= TFLOP/s achieved"],
        ["divide by the GPU's peak", "", "L4: 121 TFLOP/s", "(dense BF16)", "= MFU"],
    ]
    for x, h, b in zip(xs, heads, bodies):
        s.box(x, y, bw, bh)
        s.text(x + 24, y + 46, h, size=24, weight=600)
        for i, ln in enumerate(b):
            mono = "vllm:" in ln or ln.startswith("L4")
            col = GREEN if ln.startswith("=") else TEXT
            s.text(x + 24, y + 95 + i * 30, ln, size=16.5 if "vllm:" in ln else 20, color=col, mono=mono, weight=700 if col == GREEN else 400)
    s.line([(xs[0] + bw, y + bh / 2), (xs[1], y + bh / 2)])
    s.line([(xs[1] + bw, y + bh / 2), (xs[2], y + bh / 2)])
    # example row
    ey = 520
    s.text(40, ey - 20, "Example with made-up numbers (not a measurement)", size=22, color=AMBER, weight=600)
    s.box(40, ey, bw, 110, stroke=AMBER, rx=12, sw=2)
    s.text(64, ey + 50, "1 000 tokens/s", size=28, mono=True)
    s.box(518, ey, bw, 110, stroke=AMBER, rx=12, sw=2)
    s.text(542, ey + 42, "1 000 x 2 x 7e9", size=24, mono=True)
    s.text(542, ey + 80, "= 14 TFLOP/s", size=26, mono=True, weight=700, color=GREEN)
    s.box(996, ey, bw, 110, stroke=AMBER, rx=12, sw=2)
    s.text(1020, ey + 42, "14 / 121", size=24, mono=True)
    s.text(1020, ey + 80, "= 11.6 % MFU", size=26, mono=True, weight=700, color=GREEN)
    s.line([(40 + bw, ey + 55), (518, ey + 55)], color=AMBER)
    s.line([(518 + bw, ey + 55), (996, ey + 55)], color=AMBER)
    s.text(W / 2, 722, "Your job in the lab: replace the made-up number with the one you measure.", size=21, anchor="middle")
    s.render("mfu-three-step-formula-v1")


def decode_reads_weights():
    s = Svg()
    s.title("Every decode step reads all the weights")
    panels = [(40, 1, "1 request at a time"), (708, 32, "32 requests at a time")]
    for x, batch, name in panels:
        w = 628
        s.box(x, 165, w, 420)
        s.text(x + 26, 210, name, size=27, weight=600)
        # memory with weights
        s.box(x + 26, 245, 240, 150, stroke=BLUE, fill=NAVY, rx=12, sw=2)
        s.text(x + 146, 285, "GPU memory", size=19, anchor="middle", color=MUTED)
        s.box(x + 44, 305, 204, 70, stroke=BLUE, fill="#13233d", rx=8, sw=2)
        s.text(x + 146, 336, "weights", size=20, anchor="middle", weight=600)
        s.text(x + 146, 362, "15.2 GB", size=18, anchor="middle", mono=True, color=BLUE)
        # arrow to chip
        s.line([(x + 266, 320), (x + 400, 320)])
        s.text(x + 333, 305, "read all", size=17, anchor="middle")
        s.text(x + 333, 350, "at 300 GB/s", size=16, anchor="middle", color=MUTED)
        s.gpu(x + 490, 320, 84, label="")
        # output tokens
        s.text(x + 26, 440, "One step takes about 51 ms (15.2 GB / 300 GB/s)", size=19)
        s.text(x + 26, 472, "It produces", size=19)
        for i in range(min(batch, 16)):
            col = i % 16
            s.add(f'<rect x="{x + 150 + col * 28}" y="{452 + (i // 16) * 0}" width="22" height="28" rx="5" fill="{GREEN}"/>')
        if batch == 1:
            s.text(x + 190, 472, "", size=19)
            s.text(x + 26, 530, "1 token per step", size=26, weight=700, color=GREEN)
        else:
            for i in range(16, 32):
                col = i - 16
                s.add(f'<rect x="{x + 150 + col * 28}" y="486" width="22" height="28" rx="5" fill="{GREEN}"/>')
            s.text(x + 26, 548, "32 tokens per step", size=26, weight=700, color=GREEN)
        t, m = ceiling(batch)
        s.text(x + 26, 574, f"on-paper ceiling: {t:,.0f} tokens/s, MFU at most {m:.1f} %", size=18, color=AMBER, mono=True)
    s.text(W / 2, 640, "Same weights, same read. More requests share it, so more of each step is useful.", size=22, anchor="middle")
    s.text(W / 2, 676, "This is why MFU rises with concurrency.", size=22, anchor="middle", weight=600)
    s.text(W / 2, 724, "Arithmetic from published specs. Real numbers are lower. Measure them.", size=18, anchor="middle", color=MUTED)
    s.render("mfu-decode-reads-weights-v1")


def ceilings():
    s = Svg()
    s.title("The paper ceiling, and where you will land")
    s.text(58, 132, "Qwen2-7B in BF16 on one L4. Memory-bound ceiling only: no KV-cache reads, no prefill, no overhead.", size=20, color=MUTED)
    cx, cy, cw, ch = 140, 190, 1140, 440
    s.add(f'<line x1="{cx}" y1="{cy + ch}" x2="{cx + cw}" y2="{cy + ch}" stroke="{TEXT}" stroke-width="2"/>')
    s.add(f'<line x1="{cx}" y1="{cy}" x2="{cx}" y2="{cy + ch}" stroke="{TEXT}" stroke-width="2"/>')
    levels = [1, 4, 8, 16, 32, 64, 128, 256]
    maxv = 60.0
    for g in (0, 10, 20, 30, 40, 50, 60):
        yy = cy + ch - g / maxv * ch
        s.add(f'<line x1="{cx}" y1="{yy}" x2="{cx + cw}" y2="{yy}" stroke="{STEEL}" stroke-width="1"/>')
        s.text(cx - 14, yy + 6, f"{g} %", size=16, anchor="end", color=MUTED)
    bw_ = cw / len(levels)
    for i, b in enumerate(levels):
        _, m = ceiling(b)
        h = m / maxv * ch
        x = cx + i * bw_ + bw_ * 0.18
        w = bw_ * 0.64
        s.add(f'<rect x="{x:.1f}" y="{cy + ch - h:.1f}" width="{w:.1f}" height="{h:.1f}" rx="6" fill="{BLUE}"/>')
        s.text(x + w / 2, cy + ch - h - 10, f"{m:.1f} %", size=18, anchor="middle", weight=600)
        s.text(x + w / 2, cy + ch + 30, str(b), size=18, anchor="middle", mono=True)
    s.text(cx + cw / 2, cy + ch + 62, "requests running at the same time (concurrency)", size=19, anchor="middle")
    s.text(cx - 100, cy - 14, "MFU ceiling", size=17, color=MUTED)
    # healthy band
    y1 = cy + ch - 50 / maxv * ch
    y2 = cy + ch - 35 / maxv * ch
    s.add(f'<rect x="{cx}" y="{y1:.1f}" width="{cw}" height="{y2 - y1:.1f}" fill="{AMBER}" opacity="0.14"/>')
    s.text(cx + 14, y1 + 26, "scan's \"healthy\" band, 35-50 % (the README gives no concrete source)", size=17, anchor="start", color=AMBER)
    # reading hint
    s.box(cx + 30, cy + 205, 470, 96, stroke=GREEN, fill=CARD, rx=12, sw=2)
    s.text(cx + 52, cy + 241, "Your measurements go below these bars.", size=19, weight=600, color=GREEN)
    s.text(cx + 52, cy + 273, "The gap between them is what you investigate.", size=18)
    s.render("mfu-paper-ceiling-v1")


IMAGES = {"busy": busy_vs_useful, "formula": formula, "decode": decode_reads_weights, "ceilings": ceilings}

if __name__ == "__main__":
    for key in (sys.argv[1:] or IMAGES):
        IMAGES[key]()
