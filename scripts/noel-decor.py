#!/usr/bin/env python3
"""Draw the ornaments of the noel theme ([decor] of themes/noel/theme.toml) .

The frame and the hat are small SVG files (SVG Tiny, what Qt draws). The snow, the firs and the garland are pictures
at twice their size (NAME@2x.png): relief, grain and shadows need pixels. Tiles repeat without a seam. Seeded: the same files
every run. Needs rsvg-convert and magick.
usage: noel-decor.py [DIR]
"""
import math
import random
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

OUT = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent / "themes/noel/decor"
SNOW, SHADE, LINE = "#e6ecf0", "#b4c6d6", "#8fa9bf"
RED, DEEP_RED, GOLD = "#e5383b", "#a4161a", "#ffc94d"


def save(name, w, h, body, defs=""):
    OUT.mkdir(parents=True, exist_ok=True)
    head = f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">'
    text = f"{head}<defs>{defs}</defs>\n" + "\n".join(body) + "\n</svg>\n"
    (OUT / f"{name}.svg").write_text(text)


def path(d, fill, extra=""):
    return f'<path d="{d}" fill="{fill}" {extra}/>'


def circle(x, y, r, fill, extra=""):
    return f'<circle cx="{x:.1f}" cy="{y:.1f}" r="{r:.1f}" fill="{fill}" {extra}/>'


def rect(x, y, w, h, fill, r=0, extra=""):
    return f'<rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}" rx="{r}" fill="{fill}" {extra}/>'


def smooth(points):
    """Curve through points, flat at each one: hills and drips."""
    d = f"{points[0][0]:.1f} {points[0][1]:.1f}"
    for (x0, y0), (x1, y1) in zip(points, points[1:]):
        m = (x0 + x1) / 2
        d += f" C{m:.1f} {y0:.1f} {m:.1f} {y1:.1f} {x1:.1f} {y1:.1f}"
    return d


def toy_fir(x, base, h, tone="#1f7a4d", dark="#14573a", lights=True, rng=None):
    """A snowy fir standing on `base`."""
    w, out = h * 0.62, [rect(x - h * 0.045, base - h * 0.14, h * 0.09, h * 0.16, "#7a4a2b")]
    for i in range(3):
        bottom = base - h * 0.1 - i * h * 0.24
        half, tall = w / 2 * (1 - i * 0.24), h * 0.4
        left, right, tip = x - half, x + half, bottom - tall
        out.append(path(f"M{x:.1f} {tip:.1f} Q{x + half * .35:.1f} {bottom - tall * .3:.1f} {right:.1f} {bottom:.1f} "
                        f"Q{x:.1f} {bottom + h * .07:.1f} {left:.1f} {bottom:.1f} "
                        f"Q{x - half * .35:.1f} {bottom - tall * .3:.1f} {x:.1f} {tip:.1f} Z", tone))
        out.append(path(f"M{x:.1f} {tip:.1f} Q{x + half * .35:.1f} {bottom - tall * .3:.1f} {right:.1f} {bottom:.1f} "
                        f"Q{x + half * .4:.1f} {bottom + h * .03:.1f} {x:.1f} {bottom + h * .035:.1f} Z", dark))
        out.append(path(f"M{left:.1f} {bottom:.1f} Q{x - half * .5:.1f} {bottom - tall * .42:.1f} {x - half * .2:.1f} "
                        f"{bottom - tall * .52:.1f} Q{x - half * .4:.1f} {bottom - tall * .1:.1f} {left:.1f} {bottom:.1f} Z", SNOW))
        if lights and h > 30:
            for k, f in enumerate((-0.45, 0.05, 0.5)):
                out.append(circle(x + half * f, bottom - h * .035, h * .022, "#ffd98a"))
    out.append(star(x, base - h * 0.97, max(2.5, h * 0.07)))
    return out


def star(x, y, r, fill=GOLD):
    pts = []
    for i in range(10):
        a, k = -math.pi / 2 + i * math.pi / 5, r if i % 2 == 0 else r * 0.45
        pts.append(f"{x + k * math.cos(a):.1f} {y + k * math.sin(a):.1f}")
    return path("M" + " L".join(pts) + " Z", fill)


def snowman(x, base, h):
    r1, r2 = h * 0.27, h * 0.19
    y1, y2 = base - r1 * 0.9, base - r1 * 1.75 - r2 * 0.6
    line = f'stroke="{LINE}" stroke-width="{h * .02:.1f}"'
    hat = y2 - r2 * 0.75
    return [circle(x, y1, r1, SNOW, line), circle(x, y2, r2, SNOW, line),
            rect(x - r2 * 1.15, hat - h * .03, r2 * 2.3, h * .05, "#22303a", 1),
            rect(x - r2 * .75, hat - h * .2, r2 * 1.5, h * .19, "#22303a", 1),
            rect(x - r2 * .75, hat - h * .08, r2 * 1.5, h * .05, RED),
            circle(x - r2 * .35, y2 - r2 * .15, h * .022, "#22303a"), circle(x + r2 * .35, y2 - r2 * .15, h * .022, "#22303a"),
            path(f"M{x:.1f} {y2:.1f} L{x + r2 * 1.3:.1f} {y2 + r2 * .25:.1f} L{x:.1f} {y2 + r2 * .35:.1f} Z", "#ff8c32"),
            rect(x - r2, y2 + r2 * .72, r2 * 2, h * .07, RED, 2), rect(x + r2 * .3, y2 + r2 * .8, h * .07, h * .2, DEEP_RED, 2),
            circle(x, y1 - r1 * .1, h * .022, "#22303a"), circle(x, y1 + r1 * .4, h * .022, "#22303a")]


def gift(x, base, s, box=RED, ribbon=GOLD):
    y = base - s
    return [rect(x - s / 2, y, s, s, box, 1.5), rect(x - s * .1, y, s * .2, s, ribbon),
            rect(x - s * .56, y - s * .1, s * 1.12, s * .24, box, 1.5, f'stroke="{ribbon}" stroke-width=".6"'),
            path(f"M{x:.1f} {y - s * .08:.1f} C{x - s * .55:.1f} {y - s * .6:.1f} {x - s * .5:.1f} {y + s * .05:.1f} {x:.1f} {y - s * .08:.1f} "
                 f"C{x + s * .55:.1f} {y - s * .6:.1f} {x + s * .5:.1f} {y + s * .05:.1f} {x:.1f} {y - s * .08:.1f} Z", ribbon)]


def hat(x, y, s, tilt=-14):
    """Santa's hat, its brim centred on (x, y)."""
    return [f'<g transform="translate({x} {y}) rotate({tilt}) scale({s / 40:.3f})">',
            path("M-17 -4 C-14 -26 0 -34 14 -28 C24 -24 28 -14 27 -5 C22 -14 16 -17 13 -15 C16 -10 17 -7 17 -4 Z", RED),
            path("M13 -15 C16 -10 17 -7 17 -4 L4 -4 C10 -8 12 -12 13 -15 Z", DEEP_RED),
            rect(-20, -7, 40, 11, SNOW, 5.5, f'stroke="{SHADE}"'), circle(27, -3, 5.5, SNOW, f'stroke="{SHADE}"'), "</g>"]


def wave(rng, w, octaves):
    """A line that repeats every w: a sum of (step, height) waves."""
    parts = [(max(1, round(w / step)) * (1 + (k % 2)), h, rng.uniform(0, 6.283)) for step, h in octaves for k in range(2)]
    return lambda x: sum(h / 2 * math.sin(6.283 * n * x / w + p) for n, h, p in parts)


def magick(*args):
    subprocess.run(["magick", *map(str, args)], check=True)


def raster(w, h, body, out, defs="", scale=4):
    svg = out.with_suffix(".svg")
    svg.write_text(f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}"><defs>{defs}</defs>' + "\n".join(body) + "</svg>")
    subprocess.run(["rsvg-convert", "-z", str(scale), "-o", out, svg], check=True)


def snowed(tmp, name, w, h, outline, seed, relief=7, shadow=True, fade=False):
    """Snow in the shape of `outline`: lit from the upper left, bluish where it turns away, with grain and a soft shadow."""
    mask, lit, flat = (tmp / f"{name}-{k}.png" for k in ("mask", "lit", "flat"))
    raster(w, h, [f'<rect width="{w}" height="{h}" fill="#000"/>', path(outline, "#fff")], mask)
    size, tile = f"{w * 4}x{h * 4}", ("-virtual-pixel", "tile")
    # Height: rounded at the edges, with soft lumps and fine grain; then the light on it
    magick("(", mask, "-colorspace", "gray", *tile, "-blur", f"0x{relief}", ")",
           "(", "-size", size, "-seed", seed, "xc:gray50", "+noise", "Random", "-colorspace", "gray", *tile, "-blur", "0x11", "-normalize", ")",
           "(", "-size", size, "-seed", seed + 1, "xc:gray50", "+noise", "Random", "-colorspace", "gray", *tile, "-blur", "0x2.2", "-normalize", ")",
           "-poly", "0.80,1 0.15,1 0.035,1", *tile, "-shade", "115x42", "-blur", "0x1", "-normalize", lit)
    magick("-size", "1x256", "gradient:#eff2f4-#d3dde6", "gradient:#d3dde6-#8ea5bb", "-append", "-rotate", "90", "+repage", tmp / f"{name}-ramp.png")
    magick(lit, "-colorspace", "sRGB", "-type", "TrueColor", "-sigmoidal-contrast", "2.5,32%", tmp / f"{name}-ramp.png", "-clut",
           "(", "-size", size, "-seed", seed + 2, "xc:gray50", "-attenuate", ".5", "+noise", "Gaussian", "-colorspace", "gray", "-blur", "0x.8",
           "-colorspace", "sRGB", "-type", "TrueColor", ")", "-compose", "Mathematics", "-define", "compose:args=0,1,.8,-.4", "-composite", "PNG24:" + str(flat))
    magick(flat, "(", mask, "-colorspace", "gray", "-blur", "0x1.2", ")", "-alpha", "off", "-compose", "CopyOpacity", "-composite", "PNG32:" + str(flat))
    if shadow:
        magick("(", mask, "-colorspace", "gray", *tile, "-roll", "+0+7", "-blur", "0x5", "-evaluate", "multiply", ".45", "-write", "mpr:s", "+delete", ")",
               "-size", size, "xc:#06101c", "mpr:s", "-compose", "CopyOpacity", "-composite", flat, "-compose", "Over", "-composite", flat)
    if fade:
        magick(
            flat, "(", "+clone", "-alpha", "extract", "(", "-size", f"{h * 4}x{round(w * 2.4)}", "xc:white", "-size", f"{h * 4}x{round(w * 1.4)}", "gradient:white-black",
            "-size", f"{h * 4}x{w * 4 - round(w * 2.4) - round(w * 1.4)}", "xc:black", "-append", "-rotate", "-90", "+repage", ")",
            "-compose", "Multiply", "-composite", ")", "-compose", "CopyOpacity", "-composite", flat)
    return flat


def line_to(f, x0, x1, step=1.0):
    n = max(2, round(abs(x1 - x0) / step))
    return " ".join(f"L{x0 + (x1 - x0) * i / n:.2f} {f(x0 + (x1 - x0) * i / n):.2f}" for i in range(n + 1))


def strip(tmp, rng, name, w, cap, h, top, base, drip, edge, swell):
    """A strip of snow w wide between two ends of `cap` that taper off to `edge`, the line the snow lies on.

    The middle of an end is thicker than the strip: it covers the place where the repeated part is cut; then it fades into it."""
    over, under = wave(rng, w, [(70, swell), (24, swell * .5), (7, .5)]), wave(rng, w, [(48, drip * .6), (19, drip * .4), (6, .5)])
    up, down = (lambda x: top + over(x)), (lambda x: base + under(x) + .8 * drip * max(0, math.sin(6.283 * round(w / 62) * x / w + 1 + under(x) / drip)) ** 4)
    body = snowed(tmp, name, w, h, "M" + line_to(up, 0, w)[1:] + " " + line_to(down, w, 0) + " Z", 7)
    a, m = cap * .12, cap * .5
    ease = lambda v: v * v * (3 - 2 * v)
    hump, foot = top - swell * 1.3, base + drip * 1.7
    rough, rag = wave(rng, cap, [(20, .5), (6, .4)]), wave(rng, cap, [(15, .9), (6, .5)])

    def high(x):
        return edge + (hump - edge) * ease((x - a) / (m - a)) ** .8 + rough(x) * min(1, (x - a) / 6) if x < m else hump + (top - hump) * ease((x - m) / (cap - m)) + rough(x)

    def low(x):
        return edge + (foot - edge) * ease((x - a) / (m - a)) + rag(x) * min(1, (x - a) / 6) if x < m else foot + (base - foot) * ease((x - m) / (cap - m)) + rag(x)
    end = snowed(tmp, name + "-end", cap, h, "M" + line_to(high, a, cap)[1:] + " " + line_to(low, cap, a) + " Z", 11, fade=True)
    flop = tmp / f"{name}-flop.png"
    magick(end, "-flop", flop)
    magick(end, body, flop, "+append", "+repage", "-resize", "50%", "-depth", "8", OUT / f"{name}@2x.png")


def needles(rng, x, y, angle, length, light, size=5.0, dense=1.0):
    """A twig and its needles, the ones behind first. `light` 0..1."""
    out, n = [], int(length * 2.6 * dense)
    dx, dy = math.cos(angle), math.sin(angle)
    out.append(f'<path d="M{x:.2f} {y:.2f} l{dx * length:.2f} {dy * length:.2f}" stroke="#4a3a28" stroke-width=".7"/>')
    for i in range(n):
        s = i / n
        px, py = x + dx * length * s, y + dy * length * s
        side = -1 if i % 2 else 1
        a = angle + side * rng.uniform(.35, .95) * (1.1 - .5 * s)
        r = size * rng.uniform(.7, 1.1) * (1 - .35 * s)
        # Needles that look up catch the light
        v = min(1, max(0, light * .75 + .3 * -math.sin(a) + rng.uniform(-.16, .16)))
        c = [round(lo + (hi - lo) * v) for lo, hi in ((9, 92), (34, 134), (24, 84))]
        out.append(f'<path d="M{px:.2f} {py:.2f} l{math.cos(a) * r:.2f} {math.sin(a) * r:.2f}" stroke="rgb({c[0]},{c[1]},{c[2]})" stroke-width=".55"/>')
    return out


GLOW = ('<radialGradient id="glow"><stop offset="0" stop-color="#ffd793" stop-opacity=".75"/><stop offset=".3" stop-color="#ffb655" stop-opacity=".28"/>'
        '<stop offset="1" stop-color="#ff9a30" stop-opacity="0"/></radialGradient>')


def garland(tmp, w=480, h=44, period=240):
    """A real one: fir branches wound along a rope, with small warm lights. Two files, some lights dimmer in the second."""
    rng = random.Random(24)
    rope = lambda x: 9 + 15 * (1 - abs(math.cos(math.pi * x / period)) ** 1.6)
    twigs = []
    for i in range(400):
        x = i * w / 400 + rng.uniform(-1, 1)
        depth, off = rng.random(), rng.gauss(0, 2.4)
        slope = math.atan2(rope(x + 1) - rope(x - 1), 2)
        twigs.append((depth, x, rope(x) + off, slope + rng.choice((-1, 1)) * rng.uniform(.15, .95), rng.uniform(6, 10), depth * .7 + .22 - off * .06))
    twigs.sort()
    body = []
    for depth, x, y, a, n, light in twigs:
        for shift in ((0, w) if x < 20 else (0, -w) if x > w - 20 else (0,)):
            body += needles(random.Random(int(depth * 1e9)), x + shift, y, a, n, light, 4.6)
    lamps = [(12 + i * w / 26 + rng.uniform(-3, 3), rng.uniform(-4, 5)) for i in range(26)]

    def lights():
        out = []
        for i, (x, dy) in enumerate(lamps):
            on = 1 if i % 3 else .45
            y = rope(x) + dy
            for shift in (-w, 0, w):
                out += [circle(x + shift, y, 10, "url(#glow)", f'opacity="{on}"'), circle(x + shift, y, 1.25, "#fff1cf", f'opacity="{.5 + on / 2}"')]
        return out
    png = tmp / "bar.png"
    raster(w, h, ['<g fill="none" stroke-linecap="round">', *body, "</g>", *lights()], png, GLOW)
    magick(png, "+repage", "-resize", "50%", "-depth", "8", OUT / "bar@2x.png")


def fir(rng, x, base, h, tone=0.0):
    """A fir with branches that hang, snow lying on them; `tone` lightens it."""
    out = [f'<path d="M{x:.1f} {base:.1f} V{base - h * .9:.1f}" stroke="#3d2e20" stroke-width="{h * .035:.2f}"/>']
    rows = max(9, int(h / 4.2))
    for i in range(rows):
        s = i / rows
        y, half = base - h * (.1 + .86 * s), h * .27 * (1 - s) ** .85 + h * .015
        count = max(3, int(7 * (1 - s)) + 2)
        for k in sorted(range(count), key=lambda _: rng.random()):
            u = -1 + 2 * (k + rng.uniform(.2, .8)) / count
            reach = half * rng.uniform(.8, 1.12) * abs(u) ** .4
            a = math.pi / 2 - (1 if u > 0 else -1) * (.35 + .8 * abs(u))
            size = max(1.3, h * .045)
            out += needles(rng, x + u * half * .15, y, a, reach, .42 - .22 * u + tone + s * .1, size, max(.8, 40 / h * .8))
            if abs(u) > .25 and rng.random() < .8:
                # Snow lies along the upper side of the branch
                bx, by = x + u * half * .15 + math.cos(a) * reach * .3, y + math.sin(a) * reach * .3 - size * .25
                ex, ey = x + u * half * .15 + math.cos(a) * reach * .95, y + math.sin(a) * reach * .95 - size * .15
                t = h * rng.uniform(.018, .032)
                out.append(f'<path d="M{bx:.2f} {by:.2f} Q{(bx + ex) / 2:.2f} {(by + ey) / 2 - t:.2f} {ex:.2f} {ey:.2f}" stroke="{rng.choice(["#d3dce4", "#c3d0dc", "#dfe5ea", "#a9bbcb"])}" stroke-width="{t:.2f}"/>')
    return out


def grove(rng, trees):
    """Firs (x, base, height, tone), the far ones first."""
    out = ['<g fill="none" stroke-linecap="round">']
    for x, base, h, tone in trees:
        out += fir(rng, x, base, h, tone)
    return out + ["</g>"]


def landscape(tmp, rng, name, w, h, trees, low, swell, wrap=True):
    """Firs standing in a bank of snow that fills the bottom."""
    up = wave(rng, w, [(w / max(2, w / 190), swell), (w / max(5, w / 70), swell * .35), (9, .25)])
    ground = snowed(tmp, name, w, h, "M" + line_to(lambda x: low + up(x), 0, w)[1:] + f" L{w} {h + 9} L0 {h + 9} Z", 5, 9, shadow=False)
    png = tmp / f"{name}-firs.png"
    raster(w, h, grove(rng, trees), png)
    magick(png, ground, "-compose", "Over", "-composite", "+repage", "-resize", "50%", "-depth", "8", OUT / f"{name}@2x.png")


def frame(name, body, stripe, light, size=80, w=8, r=26, slice_=28):
    """Candy cane frame in nine slices: thin slanted stripes on a plain band. No stripe touches the edge of a slice."""
    p, c = size - 2 * slice_, size / 2
    ring = lambda inset, width, colour, alpha=1: rect(inset, inset, size - 2 * inset, size - 2 * inset, "none", r - inset,
                                                      f'stroke="{colour}" stroke-width="{width}" stroke-opacity="{alpha}"')
    out = [ring(w / 2, w, body)]
    t = p * .3
    x = slice_ + (p - t - w) / 2
    side = path(f"M{x:.1f} 0 h{t:.1f} l{w} {w} h{-t:.1f} Z", stripe)
    # One stripe in the middle of the corner, slanted like the others
    m, k = r - w, math.pi / 4
    at = lambda radius, a: f"{r - radius * math.cos(a):.2f} {r - radius * math.sin(a):.2f}"
    half, turn = t / 2 / (r - w / 2), w / 2 / (r - w / 2)
    corner = path(f"M{at(r, k - half - turn)} L{at(r, k + half - turn)} L{at(m, k + half + turn)} L{at(m, k - half + turn)} Z", stripe)
    for a in range(0, 360, 90):
        out += [f'<g transform="rotate({a} {c} {c})">', side, corner, "</g>"]
    # Rounded like a cane: a light line on the outside, a dark one against the window
    out += [ring(1.5, 1.6, light, .22), ring(w - 1, 2, "#000000", .28)]
    save(name, size, size, out)


def main():
    for old in (*OUT.glob("*.svg"), *OUT.glob("*.png")):
        old.unlink()
    OUT.mkdir(parents=True, exist_ok=True)
    frame("window-frame", "#7c2230", "#d9b8a6", "#ffffff")
    frame("window-frame-inactive", "#1d4535", "#3f6b58", "#ffffff")
    save("hat", 58, 46, hat(23, 38, 40))
    save("empty", 180, 170, toy_fir(38, 158, 96) + toy_fir(146, 158, 80, "#2f9e63", "#1f7a4d") + snowman(92, 160, 112)
         + gift(130, 160, 18) + [path(f"M{smooth([(4, 160), (50, 152), (100, 157), (140, 151), (176, 160)])} L176 166 L4 166 Z", SNOW)])
    with tempfile.TemporaryDirectory() as d, ThreadPoolExecutor(4) as pool:
        tmp, rnd = Path(d), random.Random
        rng = rnd(9)
        # Along the bottom of the screen: a wood of uneven firs
        wood = sorted(((26 + i * 960 / 23 + rng.uniform(-14, 14), 64, rng.uniform(24, 58), rng.uniform(-.1, .12)) for i in range(23)), key=lambda v: rng.random())
        jobs = [
            # Top of a window: 56 high, on the frame whose top is at 38
            pool.submit(strip, tmp, rnd(3), "window-top", 340, 56, 56, 34, 43, 4, 47, 2.2),
            pool.submit(strip, tmp, rnd(4), "card-top", 300, 28, 22, 5, 11, 3, 8, 1.6),
            pool.submit(strip, tmp, rnd(5), "button", 88, 12, 10, 2.2, 5, 1.2, 3.6, .7),
            pool.submit(garland, tmp),
            pool.submit(landscape, tmp, rnd(6), "taskbar", 960, 72, wood, 62, 4),
            pool.submit(landscape, tmp, rnd(8), "sidebar", 240, 196, [(26, 166, 96, -.12), (204, 166, 108, -.12), (118, 164, 84, -.14),
                        (70, 174, 132, 0), (160, 176, 104, .04), (222, 178, 60, .06), (16, 180, 52, .06)], 168, 7),
        ]
        png = tmp / "figures.png"
        raster(380, 56, grove(rnd(12), [(40, 38, 28, -.05), (54, 38, 35, 0), (69, 38, 21, .06), (188, 38, 24, 0), (201, 38, 32, .03), (318, 38, 34, 0), (333, 38, 24, .05), (300, 38, 19, .05)]), png)
        magick(png, "+repage", "-resize", "50%", "-depth", "8", OUT / "window-figures@2x.png")
        for j in jobs:
            j.result()


main()
