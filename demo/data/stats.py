"""Sismographe: a week of invented measures, one bucket every five minutes (format: fili-stats, core/src/store.rs)."""
import math, random, time
from datetime import datetime, timezone

STEP, HZ, CORES, MIB = 300, 100, 8, 1024
# kind, name, share of a core in use (%), in the background (%), memory (MiB), focus (part of the working time),
# written and received (KiB per second in use)
GROUPS = [
    ("a", "google-chrome-stable", 34, 3.0, 1180, .30, 60, 90), ("a", "fili-notes", 2.4, .02, 92, .16, 1, 0),
    ("a", "fili-mail-daemo", .2, .12, 31, 0, 3, 5), ("a", "fili-mail", 3.1, .02, 118, .12, 1, 0),
    ("a", "fili-file", 4.2, .02, 96, .10, 6, 0), ("a", "fili-preview", 6.5, .02, 140, .08, 1, 0),
    ("a", "fili-term", 5.2, .4, 88, .14, 2, 0), ("a", "fili-im", 1.6, .10, 84, .06, 1, 4),
    ("a", "fili-music", 1.9, 1.1, 74, .02, 0, 0), ("a", "fili-cal", 1.2, .01, 86, .02, 0, 1),
    ("a", "quickshell", .9, .9, 142, 0, 1, 0), ("a", "niri", 1.6, 1.4, 64, 0, 0, 0),
    ("a", "pipewire", .5, .4, 18, 0, 0, 0), ("a", "wireplumber", .1, .05, 16, 0, 0, 0), ("a", "fili-stats", .1, .1, 3, 0, 1, 0),
    ("s", "NetworkManager", .05, .05, 14, 0, 0, 0), ("s", "dbus", .08, .08, 5, 0, 0, 0), ("s", "cupsd", .01, .01, 7, 0, 0, 0),
    ("s", "chronyd", .01, .01, 4, 0, 0, 0), ("s", "udevd", .02, .02, 6, 0, 0, 0),
    ("t", "cargo", 120, 110, 420, 0, 900, 0), ("t", "git", 1, 1, 12, 0, 30, 20), ("k", "kernel", 1.1, 1.1, 0, 0, 0, 0),
]


def activity(t):
    """0 (asleep) to 1: the office hours, quieter at noon and at the weekend."""
    d = datetime.fromtimestamp(t)
    h = d.hour + d.minute / 60
    if not 8 <= h < 22.5:
        return 0
    a = .55 + .45 * math.sin((h - 8) / 10 * math.pi) if h < 18 else .3
    return a * (.4 if 12.3 < h < 13.5 else 1) * (.45 if d.weekday() >= 5 else 1)


def build(home, root, inside):
    rnd = random.Random(7)
    out = home / ".local/state/filigrane/fili-stats"; out.mkdir(parents=True, exist_ok=True)
    end = int(time.time()) // STEP * STEP
    days = {}
    for t in range(end - 7 * 86400, end + 1, STEP):
        # The last hours are always working hours, whenever the film is made
        a = max(activity(t), .75 if t > end - 8 * 3600 else 0)
        if not a:
            continue
        lines, busy, mem, rx_all, tx_all = [], 0, 1500, 0, 0
        for i, (kind, name, use, back, rss, focus, wr, rx) in enumerate(GROUPS):
            wave = .6 + .4 * math.sin(t / (2300 + 310 * i) + i) + rnd.uniform(-.15, .15)
            if kind == "t" and wave < .62:
                continue
            on = focus * a * wave
            cpu = int((use * min(1, on * 2.2 if focus else a * wave) + back * wave) / 100 * STEP * HZ)
            bg = min(cpu, int(back * wave / 100 * STEP * HZ)) if focus else cpu
            m = int(rss * (.9 + .1 * wave) * MIB); w = int(wr * 1024 * STEP * .2 * a * wave); r = int(rx * 1024 * STEP * a * wave)
            lines.append(f"G {kind} {name} {cpu} {m} {w // 3} {w} {r} {r // 9} 1 {int(STEP * min(1, on))} {int(m * 1.15)} {bg} {w // 3}")
            lines.append(f"K {kind} {name} {int(m * .7)} 0 {8 + i % 9} {30 + 3 * i} {int(STEP * back * 9)} 0")
            busy += cpu; mem += m // MIB; rx_all += r; tx_all += r // 9
        day = datetime.fromtimestamp(t, timezone.utc).strftime("%Y-%m-%d")
        days.setdefault(day, [f"H 1 {HZ} {STEP}"]).extend(
            [f"T {t} {STEP * 1000} 1", f"M {busy} {STEP * HZ * CORES} {mem * MIB} 0 {int(a * 900)} 0 0 {int(a * 500)} {rx_all} {tx_all} "
             f"{int(5200 + 6000 * a)} {int(41 + 14 * a)} {int(1400 + 1500 * a)} 0", *lines])
    for day, text in days.items():
        (out / f"{day}.log").write_text("\n".join(text) + "\n")
