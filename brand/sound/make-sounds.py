#!/usr/bin/env python3
"""Generates the Filigrane sounds (32 kHz stereo WAV, pure synthesis, no dependency).

Usage: make-sounds.py FOLDER [NAME...]   (without NAME: all)
The alert sounds a notification can use (Settings > Notifications) go to FOLDER/alerts, in mono.
Idea: the sound of paper and writing, never a bell: dull, discreet, no shrill treble. Filtered noise
and small low thumps, a little left/right alternating echo for air, low volume. `note` (glass bell) stays
available for other sounds.
"""
import math
import os
import struct
import sys
import wave

SR = 32000
PARTIALS = [(1.0, 1.0, 1.0), (2.76, 0.30, 0.55), (5.40, 0.10, 0.35), (8.93, 0.04, 0.22)]  # (ratio, level, relative duration)


def note(freq, dur, detune=0.0, attack=0.006, bright=1.0):
    n = int(SR * dur)
    out = [0.0] * n
    for ratio, amp, life in PARTIALS:
        f = freq * ratio
        if f > 0.45 * SR:
            continue
        for d in ([-detune, detune] if detune else [0.0]):
            w = 2 * math.pi * (f + d * ratio) / SR
            tau = dur * life / 4.0
            for i in range(n):
                t = i / SR
                att = min(1.0, t / attack)
                att = 0.5 - 0.5 * math.cos(math.pi * att)
                out[i] += (amp if ratio == 1.0 else amp * bright) * att * math.exp(-t / tau) * math.sin(w * i)
    return out


def mix(notes, total):
    n = int(SR * total)
    buf = [0.0] * n
    for start, samples, gain in notes:
        o = int(start * SR)
        for i, v in enumerate(samples):
            if o + i < n:
                buf[o + i] += v * gain
    return buf


def lowpass(buf, cutoff):
    """Two-pole low-pass (12 dB/octave): muffles the treble."""
    a = 1 - math.exp(-2 * math.pi * cutoff / SR)
    for _ in range(2):
        y = 0.0
        for i, v in enumerate(buf):
            y += a * (v - y)
            buf[i] = y
    return buf


def finish(buf, peak=0.42):
    # echo: 3 weakened repetitions, alternating left/right
    n = len(buf) + int(SR * 0.4)
    left = buf + [0.0] * (n - len(buf))
    right = list(left)
    for k, (delay, gain) in enumerate([(0.085, 0.32), (0.17, 0.18), (0.26, 0.09)]):
        o = int(delay * SR)
        tgt = right if k % 2 == 0 else left
        for i, v in enumerate(buf):
            tgt[o + i] += v * gain
    m = max(max(abs(x) for x in left), max(abs(x) for x in right)) or 1.0
    k = peak / m
    fade = int(SR * 0.12)
    for i in range(fade):
        g = (i / fade)
        left[n - 1 - i] *= g
        right[n - 1 - i] *= g
    return [x * k for x in left], [x * k for x in right]


def save(path, lr):
    left, right = lr
    with wave.open(path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(b"".join(struct.pack("<hh", int(a * 32767), int(b * 32767)) for a, b in zip(left, right)))


import random


def noise(n, seed):
    rnd = random.Random(seed)
    return [rnd.uniform(-1.0, 1.0) for _ in range(n)]


def highpass(buf, cutoff):
    a = math.exp(-2 * math.pi * cutoff / SR)
    px = py = 0.0
    for i, v in enumerate(buf):
        py = a * (py + v - px)
        px = v
        buf[i] = py
    return buf


def grain(dur, seed, low, high, decay):
    """Grain of filtered noise (band-pass low..high Hz) with an exponential envelope: a \"tick\" or a rustle."""
    n = int(SR * dur)
    g = noise(n, seed)
    g = highpass(lowpass(g, high), low)
    return [v * math.exp(-i / (SR * decay)) for i, v in enumerate(g)]


def thump(freq, dur, decay):
    """Small low thump (the key hitting the roller)."""
    n = int(SR * dur)
    return [math.sin(2 * math.pi * freq * i / SR) * math.exp(-i / (SR * decay)) for i in range(n)]


def key(seed, hard=1.0):
    """A typewriter keystroke: dull thud + flat click."""
    t = thump(150, 0.05, 0.012)
    c = grain(0.05, seed, 700, 3200, 0.006)
    return [(a * 0.9 + b * 0.8) * hard for a, b in zip(t + [0.0] * 4000, c + [0.0] * 4000)][:int(SR * 0.06)]


def hum(freq, dur, decay, harmonics=6):
    """Electric hum: fundamental + harmonics (softened sawtooth), which dies out quickly."""
    n = int(SR * dur)
    out = [0.0] * n
    for h in range(1, harmonics + 1):
        w = 2 * math.pi * freq * h / SR
        for i in range(n):
            out[i] += math.sin(w * i) / h
    return [v * math.exp(-i / (SR * decay)) for i, v in enumerate(out)]


def sweep(f0, f1, dur, level=1.0):
    """Sinusoidal glissando from f0 to f1 (a device powering up), bell-shaped envelope."""
    n = int(SR * dur)
    ph = 0.0
    out = []
    for i in range(n):
        f = f0 + (f1 - f0) * (i / n) ** 2
        ph += 2 * math.pi * f / SR
        out.append(math.sin(ph) * math.sin(math.pi * i / n) ** 1.5 * level)
    return out


def sparks(dur, seed, density=90.0):
    """Sparks: very short, dry crackles, more numerous at the start."""
    rnd = random.Random(seed)
    n = int(SR * dur)
    out = [0.0] * n
    t = 0.0
    while t < dur:
        g = grain(rnd.uniform(0.0015, 0.004), rnd.randrange(10**6), 1500, 5500, 0.0012)
        o = int(t * SR)
        amp = rnd.uniform(0.4, 1.0) * (1 - t / dur)
        for i, v in enumerate(g):
            if o + i < n:
                out[o + i] += v * amp
        t += rnd.expovariate(density * (1.3 - t / dur))
    return out


def click(seed):
    """Contact qui s'enclenche: un « clic » sec et bref."""
    return [a * 1.0 + b * 0.6 for a, b in zip(grain(0.012, seed, 1200, 4500, 0.002), thump(220, 0.012, 0.004))]


SOUNDS = {
    # "Typing": two typewriter keys, muffled (dull thud + flat click), at 0.11 s. Notification.
    # Candidates for the charger plugged in (electric, discreet)
    "contact": lambda: finish(lowpass(mix([(0.0, click(11), 1.0), (0.02, hum(100, 0.22, 0.07), 0.35)], 0.45), 3800), peak=0.40),
    "arc": lambda: finish(lowpass(mix([(0.0, click(12), 0.8), (0.0, sparks(0.18, 4), 0.8), (0.05, sweep(300, 1400, 0.26), 0.35)], 0.5), 4200), peak=0.40),
    "charge": lambda: finish(lowpass(mix([(0.0, click(13), 0.7), (0.03, sweep(420, 640, 0.12), 0.45), (0.15, sweep(520, 860, 0.16), 0.45)], 0.45), 2600), peak=0.38),
    "notification": lambda: finish(mix([(0.0, key(1), 1.0), (0.11, key(2), 0.85)], 0.4), peak=0.45),
}

def modal(freq, dur, partials, attack=0.002):
    """Struck object: (frequency ratio, level, decay in seconds) per partial."""
    n = int(SR * dur)
    out = [0.0] * n
    for ratio, amp, decay in partials:
        w = 2 * math.pi * freq * ratio / SR
        for i in range(n):
            out[i] += amp * min(1.0, i / (SR * attack)) * math.exp(-i / (SR * decay)) * math.sin(w * i)
    return out


def wood(freq, dur=0.25):
    return modal(freq, dur, [(1, 1.0, 0.045), (3.9, 0.35, 0.012), (9.2, 0.1, 0.006)])


def bar(freq, dur=0.5):
    return modal(freq, dur, [(1, 1.0, 0.16), (4.0, 0.18, 0.035)])


def tine(freq, dur=0.6):
    return modal(freq, dur, [(1, 1.0, 0.2), (5.95, 0.22, 0.03), (14.0, 0.05, 0.01)])


def metal(freq, dur, decay):
    return modal(freq, dur, [(1, 1.0, decay), (2.0, 0.45, decay * 0.7), (2.76, 0.3, decay * 0.5), (5.4, 0.12, decay * 0.25)])


def tone(freq, dur, level=1.0, edge=0.012):
    n = int(SR * dur)
    e = int(SR * edge)
    return [level * min(1.0, i / e, (n - i) / e) * math.sin(2 * math.pi * freq * i / SR) for i in range(n)]


def drop(f0, f1, dur=0.09):
    n = int(SR * dur)
    ph = 0.0
    out = []
    for i in range(n):
        ph += 2 * math.pi * (f0 + (f1 - f0) * i / n) / SR
        out.append(math.sin(ph) * min(1.0, i / 60) * math.exp(-i / (SR * dur / 3)))
    return out


def alert(parts, length, peak=0.4, cutoff=6000):
    """parts: (start, samples[, gain])"""
    return finish(lowpass(mix([(p[0], p[1], p[2] if len(p) > 2 else 1.0) for p in parts], length), cutoff), peak=peak)


C5, D5, E5, G5, A5, C6, E6, G6 = 523.25, 587.33, 659.25, 783.99, 880.0, 1046.5, 1318.5, 1568.0

ALERTS = {
    # paper and desk
    "tap": lambda: alert([(0, key(3))], 0.2, 0.45),
    "page": lambda: alert([(0, grain(0.22, 21, 900, 4200, 0.09)), (0.12, grain(0.14, 22, 1200, 4800, 0.04), 0.7)], 0.35),
    "pencil": lambda: alert([(0, grain(0.03, 23, 1500, 5000, 0.004)), (0.1, grain(0.03, 24, 1500, 5000, 0.004)), (0.2, grain(0.03, 25, 1500, 5000, 0.004))], 0.3),
    "stamp": lambda: alert([(0, thump(95, 0.2, 0.035)), (0, grain(0.08, 26, 200, 1500, 0.02), 0.8)], 0.3, 0.5),
    "rustle": lambda: alert([(0, grain(0.1, 27, 1500, 5200, 0.05)), (0.09, grain(0.1, 28, 1200, 4500, 0.05), 0.8), (0.2, grain(0.12, 29, 900, 4000, 0.04), 0.6)], 0.4),
    "return": lambda: alert([(0, grain(0.18, 30, 700, 3000, 0.12), 0.5), (0.18, click(31)), (0.2, metal(2100, 0.5, 0.12), 0.45)], 0.7),
    # wood
    "knock": lambda: alert([(0, wood(330))], 0.3, 0.5),
    "double-knock": lambda: alert([(0, wood(330)), (0.14, wood(330), 0.8)], 0.4, 0.5),
    "woodblock": lambda: alert([(0, wood(880)), (0.09, wood(660), 0.8)], 0.35),
    "marimba": lambda: alert([(0, bar(C5)), (0.11, bar(E5)), (0.22, bar(G5))], 0.7),
    "kalimba": lambda: alert([(0, tine(A5)), (0.13, tine(E6), 0.8)], 0.75),
    # glass
    "glass": lambda: alert([(0, note(A5 * 1.5, 0.6))], 0.6, 0.35),
    "chime": lambda: alert([(0, note(E5, 0.7)), (0.14, note(C5, 0.8))], 0.95),
    "crystal": lambda: alert([(0, note(C6 * 2, 0.5, bright=0.6))], 0.5, 0.28, 8000),
    "triad": lambda: alert([(0, note(C5, 0.8)), (0.09, note(E5, 0.75)), (0.18, note(G5, 0.8))], 1.0),
    "rise": lambda: alert([(0, note(G5, 0.5)), (0.1, note(C6, 0.6))], 0.7),
    "fall": lambda: alert([(0, note(C6, 0.5)), (0.1, note(G5, 0.6))], 0.7),
    # metal
    "bell": lambda: alert([(0, metal(C6, 1.0, 0.28))], 1.0, 0.35),
    "desk-bell": lambda: alert([(0, click(32), 0.4), (0.005, metal(E6 * 1.5, 0.8, 0.2))], 0.8, 0.3, 8000),
    "tubular": lambda: alert([(0, metal(C5, 1.1, 0.35)), (0.25, metal(G5 * 0.5, 1.0, 0.35), 0.7)], 1.3),
    "gong": lambda: alert([(0, modal(130, 1.4, [(1, 1.0, 0.5), (1.48, 0.7, 0.4), (2.09, 0.45, 0.3), (2.56, 0.3, 0.2)], 0.02))], 1.4, 0.45, 2500),
    # water
    "drop": lambda: alert([(0, drop(600, 1500))], 0.25),
    "two-drops": lambda: alert([(0, drop(550, 1300)), (0.13, drop(750, 1800), 0.8)], 0.35),
    "bubble": lambda: alert([(0, drop(220, 700, 0.14)), (0.1, drop(330, 900, 0.1), 0.6)], 0.3),
    # soft electronics
    "blip": lambda: alert([(0, tone(A5, 0.07))], 0.15, 0.3),
    "beep": lambda: alert([(0, tone(C6, 0.09)), (0.15, tone(C6, 0.09))], 0.3, 0.28),
    "ping": lambda: alert([(0, modal(G6, 0.5, [(1, 1.0, 0.1)]))], 0.5, 0.3),
    "pulse": lambda: alert([(0, tone(D5, 0.06)), (0.08, tone(A5, 0.06)), (0.16, tone(D5 * 2, 0.1))], 0.35, 0.3),
    "whistle": lambda: alert([(0, sweep(900, 1900, 0.28))], 0.35, 0.28),
    "sonar": lambda: alert([(0, modal(740, 0.9, [(1, 1.0, 0.22)], 0.01)), (0.4, modal(740, 0.5, [(1, 1.0, 0.12)], 0.01), 0.3)], 0.95, 0.35),
}


def save_mono(path, lr):
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(b"".join(struct.pack("<h", int((a + b) / 2 * 32767)) for a, b in zip(*lr)))


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    for name in sys.argv[2:] or [*SOUNDS, *ALERTS]:
        if name in ALERTS:
            os.makedirs(f"{sys.argv[1]}/alerts", exist_ok=True)
            save_mono(f"{sys.argv[1]}/alerts/{name}.wav", ALERTS[name]())
        else:
            save(f"{sys.argv[1]}/{name}.wav", SOUNDS[name]())
        print(name)
