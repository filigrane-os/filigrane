"""Pictures of the demo, drawn as SVG and rendered with rsvg-convert: landscapes, record covers, faces, posters, a film."""
import math, random, subprocess
from pathlib import Path

# sky top, sky bottom, sun, far hill, middle, sea, foreground, light
PALETTES = {
    "dusk": ("#27304a", "#e2a07a", "#f7dcae", "#6b6480", "#4b4a68", "#35405e", "#1b2233", "#ffe9b8"),
    "dawn": ("#8fa9c4", "#f3d9c4", "#fff3dc", "#a3b1c4", "#7d92ab", "#6d8aa6", "#33465c", "#fff6de"),
    "night": ("#0c1424", "#2b3d5c", "#dfe7f2", "#25344f", "#1a2740", "#142036", "#080d18", "#ffe6a6"),
    "storm": ("#39434d", "#a9b3b5", "#e6e9e4", "#74807f", "#57645f", "#46564f", "#222b2a", "#fbf2cf"),
    "gold": ("#c8793f", "#f6cf87", "#fff1c9", "#b9764d", "#8a5542", "#70493f", "#3a2829", "#fff3d0"),
    "noon": ("#4f8fb5", "#cfe5ea", "#ffffff", "#8fb3b3", "#5f9088", "#3f7f95", "#2a4d4a", "#ffffff"),
}


def ridge(rnd, w, base, amp, step=40):
    pts, ph = [], [rnd.uniform(0, 6.3) for _ in range(3)]
    for x in range(0, w + step, step):
        y = base - amp * (0.5 + 0.3 * math.sin(x / w * 5 + ph[0]) + 0.15 * math.sin(x / w * 13 + ph[1]) + 0.05 * math.sin(x / w * 31 + ph[2]))
        pts.append(f"{x},{y:.0f}")
    return pts


def landscape(palette, seed=1, w=2400, h=1500, tower=0.68, t=None, grain=True):
    """A lighthouse on a coast. t (0..1): time of the film (beam, swell, clouds)."""
    c, rnd, t0 = PALETTES[palette], random.Random(seed), t or 0
    sea, o = h * 0.62, []
    o.append(f'<defs><linearGradient id="s" x2="0" y2="1"><stop stop-color="{c[0]}"/><stop offset="1" stop-color="{c[1]}"/></linearGradient>'
             f'<linearGradient id="w" x2="0" y2="1"><stop stop-color="{c[5]}"/><stop offset="1" stop-color="{c[6]}"/></linearGradient>'
             f'<linearGradient id="b"><stop stop-color="{c[7]}" stop-opacity=".75"/><stop offset="1" stop-color="{c[7]}" stop-opacity="0"/></linearGradient>'
             f'<radialGradient id="g"><stop stop-color="{c[7]}" stop-opacity=".9"/><stop offset="1" stop-color="{c[7]}" stop-opacity="0"/></radialGradient></defs>')
    o.append(f'<rect width="{w}" height="{h}" fill="url(#s)"/>')
    sx, sy = w * rnd.uniform(.2, .45), h * rnd.uniform(.28, .5)
    o.append(f'<circle cx="{sx:.0f}" cy="{sy + t0 * h * .05:.0f}" r="{h * .055:.0f}" fill="{c[2]}"/>')
    if palette == "night":
        o += [f'<circle cx="{rnd.random() * w:.0f}" cy="{rnd.random() * sea * .8:.0f}" r="{rnd.uniform(.8, 2.6) * w / 2400:.1f}" fill="#fff" opacity="{rnd.uniform(.3, .9):.2f}"/>' for _ in range(130)]
    for i in range(6):
        cx = (rnd.random() + t0 * .06 * (1 + i % 3)) % 1.2 * w; cy = h * rnd.uniform(.1, .45); cw = w * rnd.uniform(.08, .22)
        o.append(f'<rect x="{cx - cw / 2:.0f}" y="{cy:.0f}" width="{cw:.0f}" height="{h * .008:.0f}" rx="{h * .004:.0f}" fill="{c[2]}" opacity=".28"/>')
    for k, amp, base in ((3, .20, sea), (4, .10, sea + 2)):
        o.append(f'<polygon points="0,{h} {" ".join(ridge(rnd, w, base, h * amp))} {w},{h}" fill="{c[k]}"/>')
    o.append(f'<rect y="{sea:.0f}" width="{w}" height="{h - sea:.0f}" fill="url(#w)"/>')
    for i in range(70):
        y = sea + (h - sea) * (rnd.random() ** 1.6) * .9 + 4; d = (y - sea) / (h - sea)
        x = rnd.gauss(sx, w * (.05 + .25 * d)) + math.sin(t0 * 12.56 + i) * w * .012; l = w * (.01 + .05 * d) * rnd.uniform(.5, 1.5)
        o.append(f'<rect x="{x - l / 2:.0f}" y="{y:.0f}" width="{l:.0f}" height="{max(2, h * .004 * (1 + d)):.0f}" rx="3" fill="{c[2]}" opacity="{.5 - .35 * d:.2f}"/>')
    if tower:
        tx, ty, u = w * tower, h * .80, h / 100
        ly = ty - 46 * u
        a = t0 * 2 * math.pi if t is not None else math.pi * .97
        reach = math.cos(a) * w * .75; spread = abs(math.cos(a)) * 9 * u + 2 * u
        o.append(f'<g transform="translate({tx:.0f} {ly:.0f}) scale({1 if reach > 0 else -1} 1)"><polygon points="0,-{u:.0f} {abs(reach):.0f},-{spread * 1.6:.0f} {abs(reach):.0f},{spread:.0f} 0,{u:.0f}" fill="url(#b)" opacity=".7"/></g>')
        o.append(f'<circle cx="{tx:.0f}" cy="{ly:.0f}" r="{(7 + 5 * abs(math.sin(a))) * u:.0f}" fill="url(#g)"/>')
        P = lambda *p: " ".join(f"{tx + x * u:.1f},{ty + y * u:.1f}" for x, y in p)
        o.append(f'<polygon points="{P((-4.4, 4), (-2.9, -42), (2.9, -42), (4.4, 4))}" fill="#f4efe6"/>')
        for a0, a1 in ((-32, -24), (-16, -8)):
            e = lambda y: 4.4 - 1.5 * (4 - y) / 46
            o.append(f'<polygon points="{P((-e(a0), a0), (e(a0), a0), (e(a1), a1), (-e(a1), a1))}" fill="#b4473c"/>')
        o.append(f'<polygon points="{P((.4, -42), (2.9, -42), (4.4, 4), (.9, 4))}" fill="#000" opacity=".14"/>')
        o.append(f'<polygon points="{P((-3.9, -43.4), (3.9, -43.4), (3.9, -42), (-3.9, -42))}" fill="{c[6]}"/><polygon points="{P((-2, -48.4), (2, -48.4), (2, -43.4), (-2, -43.4))}" fill="{c[7]}"/>'
                 f'<polygon points="{P((-2.8, -48.4), (0, -52), (2.8, -48.4))}" fill="#b4473c"/>')
    rock = ridge(rnd, w, h * .9, h * .14)
    o.append(f'<polygon points="0,{h} {" ".join(rock)} {w},{h}" fill="{c[6]}"/>')
    return w, h, "".join(o)


def cover(kind, a, b, ink, title, artist, w=800):
    r = random.Random(title); o = [f'<rect width="{w}" height="{w}" fill="{a}"/>']
    if kind == "arcs":
        o += [f'<circle cx="{w * .5}" cy="{w * .72}" r="{60 + i * 52}" fill="none" stroke="{b}" stroke-width="{26 - i * 2}"/>' for i in range(9)]
    elif kind == "sun":
        o.append(f'<circle cx="{w * .5}" cy="{w * .46}" r="{w * .29}" fill="{b}"/>')
        o += [f'<rect x="0" y="{w * (.47 + i * .045):.0f}" width="{w}" height="{4 + i * 4}" fill="{a}"/>' for i in range(7)]
    elif kind == "bars":
        o += [f'<rect x="{50 + i * 44}" y="{w * .5 - (v := r.uniform(40, 270)):.0f}" width="24" height="{2 * v:.0f}" rx="12" fill="{b}"/>' for i in range(16)]
    elif kind == "grid":
        o += [f'<circle cx="{100 + x * 100}" cy="{100 + y * 84}" r="{8 + 32 * abs(math.sin(x * .55 + y * .4)):.0f}" fill="{b}"/>' for x in range(7) for y in range(7)]
    elif kind == "waves":
        for i in range(11):
            p = " ".join(f"{x},{150 + i * 46 + 26 * math.sin(x / 92 + i * .7):.0f}" for x in range(-10, w + 20, 10))
            o.append(f'<polyline points="{p}" fill="none" stroke="{b}" stroke-width="{5 + i * 1.6:.0f}"/>')
    elif kind == "blocks":
        o += [f'<rect x="{x * 200}" y="{y * 150}" width="200" height="150" fill="{b}" opacity="{r.choice((0, .2, .5, 1))}"/>' for x in range(4) for y in range(4)]
    o.append(f'<rect y="{w * .85}" width="{w}" height="{w * .15}" fill="{a}"/><text x="48" y="{w * .912}" font-size="44" font-weight="600" fill="{ink}">{title}</text>'
             f'<text x="48" y="{w * .957}" font-size="28" fill="{ink}" opacity=".75">{artist}</text>')
    return w, w, "".join(o)


def face(seed, bg, skin, hair, shirt, long=False, w=256):
    b = f'<rect width="{w}" height="{w}" fill="{bg}"/>'
    if long: b += f'<path d="M62 130 C50 30 206 30 194 130 L204 226 H52 Z" fill="{hair}"/>'
    b += f'<path d="M30 256 C34 196 88 186 128 186 C168 186 222 196 226 256 Z" fill="{shirt}"/><rect x="106" y="150" width="44" height="50" rx="20" fill="{skin}"/>'
    b += f'<ellipse cx="128" cy="116" rx="48" ry="56" fill="{skin}"/><path d="M78 112 C70 34 186 34 178 112 C170 84 150 74 124 78 C100 80 86 92 78 112 Z" fill="{hair}"/>'
    return w, w, b


def render(svg, path, width=None):
    w, h, body = svg; path = Path(path); path.parent.mkdir(parents=True, exist_ok=True)
    doc = f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}" font-family="Jost">{body}</svg>'.encode()
    png = subprocess.run(["rsvg-convert", *(["-w", str(width)] if width else [])], input=doc, capture_output=True, check=True).stdout
    if path.suffix == ".png": path.write_bytes(png)
    else: subprocess.run(["magick", "png:-", "-quality", "92", str(path)], input=png, check=True)


def pdf(pages, path):
    """Pages (w, h, body) as one PDF."""
    import tempfile
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as d:
        files = []
        for i, (w, h, b) in enumerate(pages):
            f = Path(d) / f"{i}.svg"; f.write_text(f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}" font-family="Jost">{b}</svg>'); files.append(str(f))
        subprocess.run(["rsvg-convert", "-f", "pdf", "-o", str(path), *files], check=True)


def film(path, palette, seed, seconds=14, fps=24, w=1280, h=720):
    from concurrent.futures import ThreadPoolExecutor
    n = seconds * fps; Path(path).parent.mkdir(parents=True, exist_ok=True)
    def frame(i):
        s = landscape(palette, seed, w, h, .64, t=i / n)
        return subprocess.run(["rsvg-convert"], input=f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}">{s[2]}</svg>'.encode(), capture_output=True).stdout
    p = subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "image2pipe", "-c:v", "png", "-r", str(fps), "-i", "-", "-c:v", "libx264", "-crf", "20", "-pix_fmt", "yuv420p", str(path)], stdin=subprocess.PIPE)
    with ThreadPoolExecutor(8) as ex:
        for png in ex.map(frame, range(n)): p.stdin.write(png)
    p.stdin.close(); p.wait()
