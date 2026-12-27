#!/usr/bin/env python3
"""
BRIEF: Lesson 3.6 (HAMi architecture) diagrams, authored as SVG and rendered to PNG.
Style from .kiro/steering/visual-style.md and the existing hami-fakegpu-on-k3s-v1.png:
deep navy #0D1117, cards #161B22 with electric-blue #2F81F7 borders, neon-green #39D353
GPU chips with glow, amber #F0883E warnings, coral #F85149 errors, off-white #E6EDF3
labels, faint hexagon texture, big off-white title top-left. 16:9, 2752x1536 output.

Each image is one function. Edit a function and re-run:
    python3 make_images.py            # all images
    python3 make_images.py capacity   # one image
Writes SVG next to this script and PNG into the lesson __static__ folder.
"""
import math
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "..", "course-1", "module-3", "6.lesson-hami-architecture", "__static__")

W, H = 1376, 768
NAVY, CARD, BLUE, GREEN, AMBER, RED, TEXT, STEEL, MUTED = (
    "#0D1117", "#161B22", "#2F81F7", "#39D353", "#F0883E", "#F85149", "#E6EDF3", "#21262D", "#8B949E")
SANS = "Helvetica Neue, Helvetica, Arial, sans-serif"
MONO = "Menlo, SF Mono, monospace"


def esc(s):
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


class Svg:
    def __init__(self):
        self.parts = []

    def add(self, s):
        self.parts.append(s)

    # ---- primitives -------------------------------------------------------
    def text(self, x, y, s, size=20, color=TEXT, anchor="start", weight=400, mono=False, opacity=1):
        fam = MONO if mono else SANS
        self.add(f'<text x="{x}" y="{y}" font-family="{fam}" font-size="{size}" font-weight="{weight}" '
                 f'fill="{color}" text-anchor="{anchor}" opacity="{opacity}" xml:space="preserve">{esc(s)}</text>')

    def box(self, x, y, w, h, stroke=BLUE, fill=CARD, rx=14, sw=3, dash=False, opacity=1, id_=None):
        d = ' stroke-dasharray="10 8"' if dash else ""
        i = f' id="{id_}"' if id_ else ""
        self.add(f'<rect{i} x="{x}" y="{y}" width="{w}" height="{h}" rx="{rx}" fill="{fill}" '
                 f'stroke="{stroke}" stroke-width="{sw}"{d} opacity="{opacity}"/>')

    def label_box(self, x, y, w, h, label, size=22, stroke=BLUE, color=TEXT, mono=False, dash=False, fill=CARD, weight=400):
        self.box(x, y, w, h, stroke=stroke, dash=dash, fill=fill)
        lines = label.split("\n")
        lh = size * 1.25
        top = y + h / 2 - (len(lines) - 1) * lh / 2 + size * 0.35
        for i, ln in enumerate(lines):
            self.text(x + w / 2, top + i * lh, ln, size=size, color=color, anchor="middle", mono=mono, weight=weight)

    def pill(self, x, y, s, size=16, stroke=BLUE, color=TEXT, mono=True, fill=CARD):
        w = len(s) * size * (0.62 if mono else 0.55) + 28
        h = size + 18
        self.box(x, y, w, h, stroke=stroke, fill=fill, rx=h / 2, sw=2)
        self.text(x + w / 2, y + h / 2 + size * 0.36, s, size=size, color=color, anchor="middle", mono=mono)
        return w

    def line(self, pts, color=BLUE, sw=3, dash=False, arrow=True):
        d = "M " + " L ".join(f"{px} {py}" for px, py in pts)
        da = ' stroke-dasharray="10 8"' if dash else ""
        m = f' marker-end="url(#arrow-{color[1:]})"' if arrow else ""
        self.add(f'<path d="{d}" fill="none" stroke="{color}" stroke-width="{sw}"{da}{m} '
                 f'stroke-linejoin="round"/>')

    def dot(self, cx, cy, r=7, color=GREEN):
        self.add(f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="{color}"/>')

    def num(self, cx, cy, n):
        self.add(f'<circle cx="{cx}" cy="{cy}" r="20" fill="{BLUE}"/>')
        self.text(cx, cy + 8, str(n), size=22, color=NAVY, anchor="middle", weight=700)

    def gpu(self, cx, cy, s=110, label="GPU", color=GREEN, glow=True):
        """Chip with pins, like the existing lesson image."""
        g = ' filter="url(#glow)"' if glow else ""
        half = s / 2
        pins = []
        n = 7
        for i in range(n):
            off = -half * 0.72 + i * (half * 1.44 / (n - 1))
            pl = s * 0.12
            pins.append(f'<rect x="{cx + off - 3}" y="{cy - half - pl}" width="6" height="{pl}" rx="2" fill="{color}"/>')
            pins.append(f'<rect x="{cx + off - 3}" y="{cy + half}" width="6" height="{pl}" rx="2" fill="{color}"/>')
            pins.append(f'<rect x="{cx - half - pl}" y="{cy + off - 3}" width="{pl}" height="6" rx="2" fill="{color}"/>')
            pins.append(f'<rect x="{cx + half}" y="{cy + off - 3}" width="{pl}" height="6" rx="2" fill="{color}"/>')
        self.add(f'<g{g}>' + "".join(pins) +
                 f'<rect x="{cx - half}" y="{cy - half}" width="{s}" height="{s}" rx="{s * 0.12}" fill="{NAVY}" stroke="{color}" stroke-width="5"/>'
                 f'<rect x="{cx - half * 0.66}" y="{cy - half * 0.66}" width="{s * 0.66}" height="{s * 0.66}" rx="{s * 0.08}" fill="{color}"/>'
                 '</g>')
        if label:
            self.text(cx, cy + s * 0.1, label, size=s * 0.22, color=NAVY, anchor="middle", weight=700)

    def title(self, s, sub=None):
        self.text(56, 92, s, size=54, weight=700)
        if sub:
            self.text(58, 132, sub, size=22, color=MUTED)

    # ---- document ---------------------------------------------------------
    def render(self, name):
        markers = "".join(
            f'<marker id="arrow-{c[1:]}" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="5" markerHeight="5" orient="auto-start-reverse">'
            f'<path d="M0 0 L10 5 L0 10 z" fill="{c}"/></marker>' for c in (BLUE, GREEN, AMBER, RED, MUTED, TEXT))
        hexes = hex_texture()
        svg = (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}">'
               f'<!-- BRIEF: {esc(name)} (see make_images.py docstring) -->'
               f'<defs>{markers}'
               '<filter id="glow" x="-50%" y="-50%" width="200%" height="200%">'
               '<feGaussianBlur stdDeviation="9" result="b"/><feMerge><feMergeNode in="b"/><feMergeNode in="SourceGraphic"/></feMerge></filter>'
               '</defs>'
               f'<rect id="background" width="{W}" height="{H}" fill="{NAVY}"/>{hexes}'
               + "".join(self.parts) + "</svg>")
        svg_path = os.path.join(HERE, f"{name}.svg")
        with open(svg_path, "w") as f:
            f.write(svg)
        png_path = os.path.join(OUT, f"{name}.png")
        subprocess.run(["rsvg-convert", "-w", str(W * 2), "-h", str(H * 2), "-o", png_path, svg_path], check=True)
        print("wrote", png_path)


def hex_texture():
    """Faint hexagon grid in the bottom corners, like the existing images."""
    r = 34
    out = []
    for row in range(-1, 9):
        for col in range(-1, 26):
            cx = col * r * 1.5
            cy = row * r * math.sqrt(3) + (col % 2) * r * math.sqrt(3) / 2
            # only near the bottom-left and bottom-right corners
            dl = math.hypot(cx, cy - H)
            dr = math.hypot(cx - W, cy - H)
            d = min(dl, dr)
            if d > 380:
                continue
            op = 0.10 * (1 - d / 380)
            pts = " ".join(f"{cx + r * math.cos(math.pi / 3 * k):.1f},{cy + r * math.sin(math.pi / 3 * k):.1f}" for k in range(6))
            out.append(f'<polygon points="{pts}" fill="none" stroke="{TEXT}" stroke-width="1.2" opacity="{op:.3f}"/>')
    return '<g id="hex-texture">' + "".join(out) + "</g>"


# ============================================================================
def capacity():
    s = Svg()
    s.title("A fake GPU is just a number")
    # node card
    x, y, w, h = 480, 175, 430, 470
    s.box(x, y, w, h, id_="node")
    s.text(x + 28, y + 50, "worker node", size=28, weight=600)
    s.text(x + 28, y + 82, "status.capacity", size=19, color=MUTED, mono=True)
    rows = [("cpu", "4"), ("memory", "16Gi"), ("pods", "110")]
    ry = y + 110
    for k, v in rows:
        s.box(x + 24, ry, w - 48, 54, stroke=STEEL, fill=NAVY, rx=10, sw=2)
        s.text(x + 46, ry + 35, f"{k}:", size=21, mono=True)
        s.text(x + w - 46, ry + 35, v, size=21, mono=True, anchor="end")
        ry += 66
    # GPU row
    gy = ry + 6
    s.add(f'<g filter="url(#glow)"><rect x="{x + 24}" y="{gy}" width="{w - 48}" height="86" rx="10" fill="#0f2a17" stroke="{GREEN}" stroke-width="3"/></g>')
    s.text(x + 46, gy + 38, "nvidia.com/gpu:", size=23, mono=True, color=GREEN, weight=700)
    s.text(x + w - 46, gy + 38, "2", size=26, mono=True, color=GREEN, anchor="end", weight=700)
    s.text(x + 46, gy + 68, "simulated Tesla-K80, ~11 GB each", size=17, color=TEXT, opacity=0.85)
    # callout (left)
    cx, cy, cw, ch = 46, 470, 360, 130
    s.box(cx, cy, cw, ch, stroke=AMBER, fill="#1f1a12", dash=True, id_="callout")
    s.text(cx + 22, cy + 42, "patched by fake-gpu-operator's", size=20, color=AMBER, weight=600)
    s.text(cx + 22, cy + 72, "device-plugin", size=20, color=AMBER, weight=600, mono=True)
    s.text(cx + 22, cy + 106, "no real hardware behind it", size=20, color=TEXT)
    s.line([(cx + cw, cy + 65), (x + 24, gy + 43)], color=AMBER, dash=True)
    # scheduler (right)
    sx, sy, sw_, sh = 1000, 400, 320, 100
    s.label_box(sx, sy, sw_, sh, "kube-scheduler", size=27, weight=600)
    s.line([(sx, sy + 50), (x + w + 14, sy + 50)], color=BLUE)
    s.text(sx + sw_ / 2, sy + sh + 34, "reads the node's capacity", size=19, anchor="middle", color=TEXT)
    # thought bubble
    bx, by = 1160, 265
    s.add(f'<ellipse cx="{bx}" cy="{by}" rx="190" ry="78" fill="{CARD}" stroke="{TEXT}" stroke-width="2.5"/>')
    s.add(f'<circle cx="{bx - 40}" cy="{by + 96}" r="12" fill="{CARD}" stroke="{TEXT}" stroke-width="2.5"/>')
    s.add(f'<circle cx="{bx - 60}" cy="{by + 120}" r="7" fill="{CARD}" stroke="{TEXT}" stroke-width="2.5"/>')
    s.text(bx, by - 8, "I see 2 GPUs.", size=24, anchor="middle", weight=600)
    s.text(bx, by + 26, "I can't tell they're fake.", size=21, anchor="middle")
    s.render("hami-fakegpu-on-k3s-capacity-v1")


def webhook():
    s = Svg()
    s.title("One HAMi pod, two containers", "namespace kube-system")
    # pod card
    px, py, pw, ph = 400, 175, 470, 330
    s.box(px, py, pw, ph, id_="pod")
    s.text(px + 30, py + 50, "hami-scheduler", size=28, weight=600)
    s.dot(px + pw - 120, py + 41, 8, GREEN)
    s.text(px + pw - 104, py + 50, "2/2", size=24, mono=True, color=GREEN)
    s.label_box(px + 30, py + 85, pw - 60, 95, "scheduler", size=26)
    s.label_box(px + 30, py + 205, pw - 60, 95, "webhook", size=26)
    # api server
    ax, ay, aw, ah = 1010, 205, 310, 90
    s.label_box(ax, ay, aw, ah, "kube-apiserver", size=25, weight=600)
    s.line([(px + pw - 30, py + 132), (ax, py + 132)])
    s.text((px + pw + ax) / 2 - 10, py + 117, "binds GPU pods", size=18, anchor="middle")
    s.text((px + pw + ax) / 2 - 10, py + 162, "to nodes", size=18, anchor="middle")
    # incoming pod
    ix, iy, iw, ih = 50, 345, 250, 90
    s.label_box(ix, iy, iw, ih, "new GPU pod", size=23)
    s.line([(ix + iw, iy + 45), (px + 30, py + 252)])
    s.text(ix + 4, iy + ih + 34, "webhook mutates", size=18, anchor="start")
    s.text(ix + 4, iy + ih + 60, "spec.schedulerName", size=17, mono=True, color=BLUE)
    # chart objects
    names = ["Deployment", "Service", "ConfigMap", "ServiceAccount"]
    cw, gap = 200, 22
    total = len(names) * cw + (len(names) - 1) * gap
    cx0 = px + pw / 2 - total / 2
    for i, n in enumerate(names):
        s.label_box(cx0 + i * (cw + gap), 590, cw, 62, n, size=19, stroke=STEEL)
    s.text(px + pw / 2, 575, "also created by the chart", size=17, color=MUTED, anchor="middle")
    s.line([(px + pw / 2, py + ph), (px + pw / 2, 548)], color=MUTED, sw=2, arrow=False, dash=True)
    # disabled daemonset
    dx, dy, dw, dh = 1010, 420, 310, 120
    s.box(dx, dy, dw, dh, stroke=MUTED, fill="#11151b", dash=True, opacity=0.9)
    s.text(dx + 28, dy + 48, "device-plugin", size=22, color=MUTED, mono=True)
    s.text(dx + 28, dy + 80, "DaemonSet", size=22, color=MUTED)
    s.text(dx + 28, dy + 108, "DISABLED", size=18, color=RED, weight=700)
    xx, xy = dx + dw - 50, dy + 60
    s.add(f'<g stroke="{RED}" stroke-width="7" stroke-linecap="round"><line x1="{xx - 22}" y1="{xy - 22}" x2="{xx + 22}" y2="{xy + 22}"/><line x1="{xx + 22}" y1="{xy - 22}" x2="{xx - 22}" y2="{xy + 22}"/></g>')
    s.render("hami-scheduler-webhook-v1")


def chain():
    s = Svg()
    s.title("HAMi scheduling chain")
    top = 190
    # step 1
    s.num(60, top - 20, 1)
    s.label_box(40, top, 250, 70, "kubectl apply", size=22, mono=True)
    s.box(40, top + 95, 250, 160, stroke=STEEL, fill=NAVY, rx=10, sw=2)
    for i, ln in enumerate(["kind: Pod", "resources:", "  limits:", "    nvidia.com/gpumem:", "      4000"]):
        s.text(58, top + 128 + i * 27, ln, size=16, mono=True, color=GREEN if "gpumem" in ln or "4000" in ln else TEXT)
    # step 2
    s.num(370, top - 20, 2)
    s.label_box(350, top, 270, 110, "HAMi mutating\nwebhook", size=22)
    s.box(350, top + 135, 270, 90, stroke=AMBER, fill="#1f1a12", rx=10, sw=2, dash=True)
    s.text(485, top + 170, "writes", size=16, color=AMBER, anchor="middle")
    s.text(485, top + 202, "schedulerName=hami-scheduler", size=14.5, mono=True, color=AMBER, anchor="middle")
    s.line([(290, top + 35), (350, top + 35)])
    # step 3
    s.num(700, top - 20, 3)
    s.label_box(680, top, 280, 90, "hami-scheduler", size=24, weight=600)
    s.text(820, top + 118, "accounts for gpumem", size=17, anchor="middle")
    s.text(820, top + 142, "+ gpucores slices", size=17, anchor="middle")
    s.line([(620, top + 45), (680, top + 45)])
    # candidate nodes
    s.box(680, top + 170, 130, 80, stroke=GREEN, rx=10)
    s.text(745, top + 205, "node-a", size=18, anchor="middle")
    s.text(745, top + 233, "fits", size=16, anchor="middle", color=GREEN, weight=700)
    s.box(830, top + 170, 130, 80, stroke=MUTED, rx=10, dash=True)
    s.text(895, top + 205, "node-b", size=18, anchor="middle", color=MUTED)
    s.text(895, top + 233, "full", size=16, anchor="middle", color=RED, weight=700)
    # step 4
    s.num(1040, top - 20, 4)
    nx, ny, nw, nh = 1020, top, 320, 300
    s.box(nx, ny, nw, nh, stroke=GREEN)
    s.text(nx + 22, ny + 38, "node-a", size=22, weight=600)
    s.gpu(nx + nw / 2, ny + 200, 90)
    s.label_box(nx + 18, ny + 60, 130, 50, "existing pod", size=16, stroke=STEEL)
    s.label_box(nx + nw - 148, ny + 60, 130, 50, "new pod", size=16)
    s.line([(nx + 83, ny + 110), (nx + nw / 2 - 30, ny + 140)], color=GREEN, sw=2.5)
    s.line([(nx + nw - 83, ny + 110), (nx + nw / 2 + 30, ny + 140)], color=GREEN, sw=2.5)
    s.text(nx + nw / 2, ny + nh + 32, "two pods share one GPU", size=18, anchor="middle")
    s.line([(960, top + 45), (nx, top + 45)])
    # bypass branch
    by = 610
    s.label_box(40, by, 330, 80, "pod with annotation\nhami.io/webhook: ignore", size=18)
    s.label_box(760, by, 330, 80, "default kube-scheduler", size=21)
    s.line([(370, by + 40), (760, by + 40)], color=MUTED, dash=True)
    s.text(565, by + 28, "skips the webhook", size=17, color=MUTED, anchor="middle")
    s.render("hami-scheduling-chain-v1")


def resource_model():
    s = Svg()
    s.title("HAMi slices one GPU two ways")
    tenants = [("tenant A", BLUE, 30), ("tenant B", GREEN, 20), ("tenant C", AMBER, 25)]
    # GPU card
    gx, gy, gw, gh = 360, 160, 700, 505
    s.add(f'<g filter="url(#glow)"><rect x="{gx}" y="{gy}" width="{gw}" height="{gh}" rx="18" fill="{CARD}" stroke="{GREEN}" stroke-width="4"/></g>')
    s.text(gx + 30, gy + 48, "one physical GPU  ·  NVIDIA L4  ·  24 GB", size=23, weight=600, color=GREEN)
    s.add(f'<line x1="{gx + gw / 2}" y1="{gy + 75}" x2="{gx + gw / 2}" y2="{gy + gh - 25}" stroke="{STEEL}" stroke-width="2" stroke-dasharray="8 8"/>')
    # memory half
    s.text(gx + 30, gy + 100, "memory", size=20, color=MUTED)
    s.text(gx + 30, gy + 125, "nvidia.com/gpumem", size=16, mono=True, color=MUTED)
    blocks = 6
    bh = 46
    bx, bw = gx + 40, 270
    owners = [0, 1, 2, None, None, None]
    for i in range(blocks):
        yy = gy + 145 + i * (bh + 8)
        o = owners[i]
        col = tenants[o][1] if o is not None else STEEL
        fill = col if o is not None else NAVY
        s.box(bx, yy, bw, bh, stroke=col, fill=fill, rx=8, sw=2, opacity=1 if o is not None else 0.9)
        s.text(bx + bw / 2, yy + 30, "gpumem: 4000 MB" if o is not None else "free 4000 MB", size=17, mono=True,
               anchor="middle", color=NAVY if o is not None else MUTED, weight=600 if o is not None else 400)
    s.text(bx + bw / 2, gy + 145 + blocks * (bh + 8) + 16, "6 x 4000 MB = 24 GB", size=15, color=MUTED, anchor="middle")
    # compute half: donut
    s.text(gx + gw / 2 + 30, gy + 100, "compute", size=20, color=MUTED)
    s.text(gx + gw / 2 + 30, gy + 125, "nvidia.com/gpucores", size=16, mono=True, color=MUTED)
    cx, cy, r1, r2 = gx + gw * 0.75, gy + 300, 125, 70
    start = -90
    shares = [(t[1], t[2], f"{t[2]}%") for t in tenants] + [(STEEL, 25, "free")]
    for col, pct, lab in shares:
        a0, a1 = math.radians(start), math.radians(start + pct * 3.6)
        large = 1 if pct > 50 else 0
        p = (f"M {cx + r1 * math.cos(a0):.1f} {cy + r1 * math.sin(a0):.1f} "
             f"A {r1} {r1} 0 {large} 1 {cx + r1 * math.cos(a1):.1f} {cy + r1 * math.sin(a1):.1f} "
             f"L {cx + r2 * math.cos(a1):.1f} {cy + r2 * math.sin(a1):.1f} "
             f"A {r2} {r2} 0 {large} 0 {cx + r2 * math.cos(a0):.1f} {cy + r2 * math.sin(a0):.1f} Z")
        s.add(f'<path d="{p}" fill="{col}" stroke="{CARD}" stroke-width="4"/>')
        mid = math.radians(start + pct * 1.8)
        lr = (r1 + r2) / 2
        s.text(cx + lr * math.cos(mid), cy + lr * math.sin(mid) + 6, lab, size=16, anchor="middle",
               color=NAVY if col != STEEL else MUTED, weight=700)
        start += pct * 3.6
    s.text(cx, cy + 8, "100%", size=20, anchor="middle", color=MUTED)
    s.pill(cx - 85, cy + r1 + 18, "gpucores: 30%", size=17, stroke=BLUE, color=BLUE)
    # tenants (left) with arrows to their memory block
    for i, (name, col, pct) in enumerate(tenants):
        ty = gy + 145 + i * (bh + 8)
        s.box(60, ty, 200, bh, stroke=col, rx=10, sw=3)
        s.text(78, ty + 30, name, size=19, weight=600)
        s.text(246, ty + 30, f"cores {pct}%", size=13.5, color=col, anchor="end", mono=True)
        s.line([(260, ty + bh / 2), (bx - 6, ty + bh / 2)], color=col, sw=2.5)
    s.text(W / 2, 728, "one 24 GB L4  →  many isolated tenants, each with its own gpumem + gpucores", size=23, anchor="middle")
    s.render("hami-resource-model-gpumem-gpucores-v1")


def boundary():
    s = Svg()
    s.title("The honest boundary")
    mid = W / 2
    s.add(f'<rect x="40" y="160" width="{mid - 60}" height="560" rx="18" fill="#0f2316" stroke="{GREEN}" stroke-width="2" opacity="0.95"/>')
    s.add(f'<rect x="{mid + 20}" y="160" width="{mid - 60}" height="560" rx="18" fill="#251a10" stroke="{AMBER}" stroke-width="2" opacity="0.95"/>')
    s.add(f'<line x1="{mid}" y1="150" x2="{mid}" y2="730" stroke="{TEXT}" stroke-width="2.5" stroke-dasharray="12 10"/>')
    s.text(mid, 142, "the honest boundary", size=18, anchor="middle", color=MUTED)
    s.text(70, 210, "Works on fake GPUs", size=30, weight=700, color=GREEN)
    s.text(70, 242, "this lesson", size=19, color=TEXT, opacity=0.8)
    s.text(mid + 50, 210, "Needs a real GPU", size=30, weight=700, color=AMBER)
    s.text(mid + 50, 242, "Lesson 6.4", size=19, color=TEXT, opacity=0.8)
    left = ["capacity advertising", "HAMi scheduler + webhook", "schedulerName rewrite", "pod reaches Running", "simulated nvidia-smi output"]
    right = ["real gpumem VRAM partition", "real gpucores compute limit", "OOM on over-request", "binpack vs spread packing", "CUDA execution"]
    for i, t in enumerate(left):
        y = 280 + i * 84
        s.box(70, y, mid - 120, 66, stroke=GREEN, fill=CARD, rx=12, sw=2)
        s.add(f'<path d="M {96} {y + 34} l 10 11 l 20 -22" fill="none" stroke="{GREEN}" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"/>')
        s.text(146, y + 42, t, size=21)
    for i, t in enumerate(right):
        y = 280 + i * 84
        x = mid + 50
        s.box(x, y, mid - 120, 66, stroke=AMBER, fill=CARD, rx=12, sw=2)
        # small GPU chip icon
        s.add(f'<rect x="{x + 22}" y="{y + 19}" width="28" height="28" rx="4" fill="none" stroke="{AMBER}" stroke-width="3"/>'
              f'<rect x="{x + 30}" y="{y + 27}" width="12" height="12" rx="2" fill="{AMBER}"/>')
        s.text(x + 76, y + 42, t, size=21)
    s.render("hami-what-needs-real-gpu-v1")


def webui():
    s = Svg()
    s.title("HAMi WebUI (optional)")
    fx, fy, fw, fh = 40, 150, W - 80, 580
    s.box(fx, fy, fw, fh, stroke=STEEL, fill="#0b0f14", rx=16, sw=2)
    # window bar
    for i, c in enumerate((RED, AMBER, GREEN)):
        s.dot(fx + 26 + i * 22, fy + 24, 6, c)
    s.text(fx + 110, fy + 30, "hami-webui", size=16, mono=True, color=MUTED)
    # sidebar
    s.add(f'<rect x="{fx}" y="{fy + 48}" width="200" height="{fh - 48}" fill="{CARD}"/>')
    for i, n in enumerate(["Nodes", "GPUs", "Tasks"]):
        yy = fy + 100 + i * 56
        if n == "GPUs":
            s.add(f'<rect x="{fx + 12}" y="{yy - 30}" width="176" height="44" rx="8" fill="#13233d"/>')
        s.text(fx + 34, yy, n, size=21, color=BLUE if n == "GPUs" else TEXT, weight=600 if n == "GPUs" else 400)
    # line chart
    cx, cy, cw, ch = fx + 230, fy + 70, fw - 260, 170
    s.box(cx, cy, cw, ch, stroke=STEEL, rx=10, sw=2)
    s.text(cx + 20, cy + 32, "cluster GPU utilization (24h)", size=18)
    pts = []
    vals = [22, 30, 28, 45, 52, 48, 60, 72, 65, 58, 70, 78, 74, 66, 55, 62, 68, 80, 76, 70]
    for i, v in enumerate(vals):
        px = cx + 30 + i * (cw - 60) / (len(vals) - 1)
        py = cy + ch - 20 - v * (ch - 70) / 100
        pts.append((px, py))
    s.line(pts, color=BLUE, sw=3, arrow=False)
    for gl in (0.33, 0.66):
        s.add(f'<line x1="{cx + 20}" y1="{cy + 50 + (ch - 70) * gl}" x2="{cx + cw - 20}" y2="{cy + 50 + (ch - 70) * gl}" stroke="{STEEL}" stroke-width="1"/>')
    # GPU cards
    data = [(12, 45), (20, 80), (6, 25), (16, 60)]
    gw_, gh_ = (cw - 3 * 20) / 4, 200
    for i, (mem, core) in enumerate(data):
        x = cx + i * (gw_ + 20)
        y = cy + ch + 25
        s.box(x, y, gw_, gh_, stroke=BLUE, rx=12, sw=2)
        s.gpu(x + 48, y + 52, 46, label="", glow=False)
        s.text(x + 90, y + 46, f"GPU {i}", size=18, weight=600)
        s.text(x + 90, y + 70, "node-a" if i < 2 else "node-b", size=15, color=MUTED, mono=True)
        for j, (lab, frac, col) in enumerate([(f"gpumem used {mem} / 24 GB", mem / 24, GREEN), (f"gpucores {core}%", core / 100, BLUE)]):
            by = y + 112 + j * 44
            s.text(x + 18, by, lab, size=14.5)
            s.add(f'<rect x="{x + 18}" y="{by + 9}" width="{gw_ - 36}" height="10" rx="5" fill="{STEEL}"/>'
                  f'<rect x="{x + 18}" y="{by + 9}" width="{(gw_ - 36) * frac:.1f}" height="10" rx="5" fill="{col}"/>')
    # banner
    bw, bh = 900, 70
    bx, by = W / 2 - bw / 2 + 100, fy + fh - bh - 18
    s.box(bx, by, bw, bh, stroke=AMBER, fill="#2a1d10", rx=12, sw=2.5)
    s.text(bx + bw / 2, by + 30, "Needs Prometheus + a manual node annotation", size=20, anchor="middle", color=AMBER, weight=600)
    s.text(bx + bw / 2, by + 56, "not part of the graded path in this lesson", size=17, anchor="middle")
    s.render("hami-webui-tour-v1")


IMAGES = {"capacity": capacity, "webhook": webhook, "chain": chain,
          "resource": resource_model, "boundary": boundary, "webui": webui}

if __name__ == "__main__":
    for key in (sys.argv[1:] or IMAGES):
        IMAGES[key]()
