#!/usr/bin/env python3
"""Synthesise the box sounds into sounds/box/*.ogg (own work, released CC0). Deterministic; needs only ffmpeg.

    tools/build_box_sounds.py [name...]
"""
import math
import random
import struct
import subprocess
import sys
import tempfile
import wave
from pathlib import Path

RATE = 44100
OUT = Path(__file__).resolve().parent.parent / "sounds" / "box"
TAU = math.tau


def silence(seconds):
    return [0.0] * int(RATE * seconds)


def add(into, what, at=0.0, gain=1.0):
    start = int(RATE * at)
    for i, v in enumerate(what):
        if start + i < len(into):
            into[start + i] += v * gain
    return into


def env(i, n, attack, decay):
    t = i / RATE
    rise = min(1.0, t / attack) if attack > 0 else 1.0
    tail = min(1.0, (n - i) / (RATE * 0.02))
    return rise * math.exp(-t / decay) * tail


def tone(seconds, f0, f1=None, attack=0.002, decay=1.0, wobble=0.0, wobble_hz=5.0):
    n = int(RATE * seconds)
    f1 = f0 if f1 is None else f1
    out, phase = [], 0.0
    for i in range(n):
        k = i / n
        f = f0 * (f1 / f0) ** k * (1.0 + wobble * math.sin(TAU * wobble_hz * i / RATE))
        phase += TAU * f / RATE
        out.append(math.sin(phase) * env(i, n, attack, decay))
    return out


def noise(seconds, low, high=0.0, attack=0.002, decay=1.0, seed=1):
    """Band noise: a one-pole low pass at `low` Hz minus one at `high` Hz."""
    rng = random.Random(seed)
    n = int(RATE * seconds)
    a, b = 1.0 - math.exp(-TAU * low / RATE), 1.0 - math.exp(-TAU * high / RATE)
    x = y = 0.0
    out = []
    for i in range(n):
        white = rng.uniform(-1.0, 1.0)
        x += a * (white - x)
        y += b * (x - y)
        out.append((x - y) * env(i, n, attack, decay))
    return out


def drive(samples, amount):
    return [math.tanh(v * amount) for v in samples]


def seamless(samples, fade=0.25):
    """Fold the tail over the head so the file loops without a click."""
    n = int(RATE * fade)
    body = samples[:-n]
    for i in range(n):
        k = i / n
        body[i] = body[i] * math.sqrt(k) + samples[len(samples) - n + i] * math.sqrt(1.0 - k)
    return body


def echo(samples, delays=(0.071, 0.113, 0.179, 0.263), gain=0.32):
    out = samples[:]
    for j, delay in enumerate(delays):
        add(out, samples, delay, gain / (j + 1) ** 0.6)
    return out


def open_bad():
    s = silence(3.4)
    add(s, drive(tone(1.6, 70, 28, decay=0.55), 2.5), 0.0, 1.0)
    add(s, noise(0.5, 900, 60, decay=0.12, seed=2), 0.0, 1.4)
    for f in (55.0, 58.3, 82.4, 87.3):
        add(s, drive(tone(3.0, f, f * 0.94, attack=0.5, decay=1.6, wobble=0.012, wobble_hz=4.1), 3.0), 0.25, 0.2)
    add(s, tone(2.2, 620, 410, attack=0.8, decay=0.9, wobble=0.05, wobble_hz=11), 0.5, 0.07)
    return echo(s)


def open_good():
    s = silence(2.6)
    add(s, tone(0.8, 90, 55, decay=0.3), 0.0, 0.9)
    for i, f in enumerate((110.0, 164.8, 220.0, 277.2)):
        add(s, tone(2.3, f, attack=0.04 + i * 0.05, decay=0.9, wobble=0.003), 0.06, 0.28)
        add(s, tone(1.2, f * 2.76, decay=0.3), 0.06, 0.04)
    return echo(s)


def open_neutral():
    s = silence(2.4)
    add(s, tone(1.0, 75, 40, decay=0.35), 0.0, 0.9)
    add(s, noise(1.8, 500, 120, attack=1.1, decay=1.2, seed=3), 0.0, 0.9)
    for f in (98.0, 103.8):
        add(s, tone(2.0, f, attack=0.6, decay=1.0), 0.1, 0.3)
    return echo(s)


def spawn():
    s = silence(1.4)
    add(s, drive(tone(0.5, 85, 38, decay=0.14), 2.0), 0.0, 1.0)
    add(s, noise(0.35, 1400, 150, decay=0.06, seed=4), 0.0, 1.3)
    for i, f in enumerate((212.0, 347.0, 521.0)):
        add(s, tone(0.9, f, decay=0.16), 0.01 + i * 0.004, 0.14)
    return echo(s)


def deny():
    s = silence(0.6)
    for at in (0.0, 0.16):
        add(s, drive(tone(0.2, 120, 70, decay=0.05), 3.0), at, 0.8)
        add(s, noise(0.1, 800, 100, decay=0.02, seed=5), at, 1.0)
    return s


def effect_end():
    s = silence(1.6)
    add(s, tone(1.5, 180, 45, attack=0.02, decay=0.7), 0.0, 0.8)
    add(s, noise(1.0, 400, 60, attack=0.1, decay=0.3, seed=6), 0.0, 0.8)
    return echo(s)


def heartbeat():
    s = silence(0.9)
    for at, g in ((0.0, 1.0), (0.22, 0.7)):
        add(s, drive(tone(0.25, 68, 40, attack=0.012, decay=0.07), 1.6), at, g)
    return s


def click(seed, pitch):
    s = silence(0.12)
    add(s, noise(0.012, 9000, 2500, attack=0.0002, decay=0.003, seed=seed), 0.0, 2.2)
    add(s, tone(0.09, pitch, decay=0.014, attack=0.0002), 0.001, 0.5)
    add(s, tone(0.07, pitch * 2.31, decay=0.008, attack=0.0002), 0.001, 0.25)
    add(s, tone(0.09, 190, 140, decay=0.02), 0.0, 0.35)
    return s


def tick():
    return click(7, 2300)


def bomb_ticking():
    """Three seconds, quickening from four to eleven ticks a second."""
    s = silence(3.0)
    at, i = 0.0, 0
    while at < 2.92:
        add(s, click(7 + i % 2, 2300 if i % 2 == 0 else 1850), at, 0.8 + 0.2 * at / 3.0)
        at += 0.25 - 0.16 * at / 3.0
        i += 1
    return s


def flashbang():
    s = silence(4.5)
    add(s, drive(noise(0.5, 7000, 40, attack=0.0003, decay=0.07, seed=8), 9.0), 0.0, 1.0)
    add(s, drive(tone(0.7, 95, 30, decay=0.2), 3.0), 0.0, 0.8)
    for f, g in ((3150.0, 0.34), (3187.0, 0.2), (6300.0, 0.05)):
        add(s, tone(4.4, f, attack=0.06, decay=1.5), 0.03, g)
    return s


def fire_loop():
    s = noise(5.0, 420, 40, decay=1e9, seed=9)
    s = [v * 2.2 for v in s]
    add(s, noise(5.0, 3000, 900, decay=1e9, seed=10), 0.0, 0.12)
    rng = random.Random(11)
    for i in range(110):
        add(s, noise(0.03, rng.uniform(1800, 7000), 600, attack=0.0002, decay=rng.uniform(0.002, 0.008), seed=100 + i),
            rng.uniform(0.0, 4.9), rng.uniform(0.3, 1.4))
    return seamless(s)


def lava_loop():
    s = [v * 4.0 for v in noise(6.0, 110, 25, decay=1e9, seed=12)]
    rng = random.Random(13)
    for _ in range(26):
        f = rng.uniform(60, 150)
        add(s, tone(0.22, f, f * 2.2, attack=0.03, decay=0.09), rng.uniform(0.0, 5.7), rng.uniform(0.2, 0.6))
    return seamless(s, 0.5)


def acid_loop():
    s = [v * 0.7 for v in noise(5.0, 7000, 2500, decay=1e9, seed=14)]
    rng = random.Random(15)
    for _ in range(90):
        f = rng.uniform(220, 900)
        add(s, tone(0.06, f, f * 1.8, attack=0.008, decay=0.025), rng.uniform(0.0, 4.9), rng.uniform(0.08, 0.35))
    return seamless(s)


def electric_loop():
    rng = random.Random(16)
    n = int(RATE * 4.0)
    s, gate = [], 1.0
    for i in range(n):
        if i % 900 == 0:
            gate = rng.choice((0.25, 0.6, 1.0, 1.0))
        t = i / RATE
        hum = math.tanh(6.0 * math.sin(TAU * 100 * t) + 3.0 * math.sin(TAU * 151 * t))
        crack = rng.uniform(-1, 1) if rng.random() < 0.05 * gate else 0.0
        s.append(hum * 0.22 * gate + crack)
    return seamless(s)


def zap():
    s = silence(0.6)
    add(s, drive(noise(0.35, 9000, 1200, attack=0.0002, decay=0.06, seed=17), 6.0), 0.0, 0.8)
    add(s, drive(tone(0.4, 130, 90, decay=0.12, wobble=0.4, wobble_hz=47), 8.0), 0.0, 0.5)
    return echo(s)


def meteor():
    s = silence(2.6)
    add(s, noise(1.7, 700, 90, attack=1.3, decay=3.0, seed=18), 0.0, 2.0)
    add(s, tone(1.7, 520, 130, attack=1.2, decay=3.0), 0.0, 0.14)
    add(s, drive(tone(0.9, 60, 24, decay=0.3), 3.0), 1.65, 1.1)
    add(s, noise(0.8, 1800, 50, decay=0.18, seed=19), 1.65, 1.8)
    return echo(s)


def jet_loop():
    """A jet overhead: tearing low roar and a thin turbine whine."""
    s = [v * 6.0 for v in noise(6.0, 260, 35, decay=1e9, seed=20)]
    add(s, noise(6.0, 2600, 700, decay=1e9, seed=21), 0.0, 0.55)
    for f, g in ((47.0, 0.35), (71.0, 0.2), (1870.0, 0.035), (2410.0, 0.025)):
        add(s, tone(6.0, f, decay=1e9, wobble=0.006, wobble_hz=7.0 + f % 3), 0.0, g)
    return seamless(drive(s, 1.6), 0.6)


def missile_launch():
    s = silence(1.8)
    add(s, drive(noise(0.25, 8000, 300, attack=0.0003, decay=0.05, seed=22), 7.0), 0.0, 0.9)
    add(s, drive(tone(0.6, 110, 36, decay=0.18), 2.5), 0.0, 0.7)
    add(s, noise(1.7, 3800, 250, attack=0.05, decay=0.55, seed=23), 0.02, 2.4)
    return echo(s)


def missile_loop():
    """A rocket coming in: hard hiss over a shaking low burn."""
    s = [v * 1.8 for v in noise(3.0, 5200, 900, decay=1e9, seed=24)]
    add(s, noise(3.0, 320, 50, decay=1e9, seed=25), 0.0, 3.5)
    add(s, tone(3.0, 930, decay=1e9, wobble=0.03, wobble_hz=13), 0.0, 0.09)
    add(s, tone(3.0, 58, decay=1e9, wobble=0.1, wobble_hz=29), 0.0, 0.3)
    return seamless(drive(s, 2.0), 0.4)


def bomb_whistle():
    """Two close whistles sliding down, swelling to the end: the impact is where the file stops."""
    s = silence(2.6)
    for f, g in ((1850.0, 0.5), (1893.0, 0.35), (3710.0, 0.06)):
        add(s, tone(2.6, f, f * 0.28, decay=1e9, wobble=0.008, wobble_hz=9), 0.0, g)
    add(s, noise(2.6, 2400, 600, decay=1e9, seed=26), 0.0, 0.3)
    return [v * (0.12 + 0.88 * (i / len(s)) ** 2) for i, v in enumerate(s)]


def missile_impact():
    s = silence(3.0)
    add(s, drive(noise(0.3, 9000, 200, attack=0.0002, decay=0.045, seed=27), 10.0), 0.0, 1.0)
    add(s, drive(tone(1.3, 90, 27, decay=0.35), 3.5), 0.01, 1.0)
    add(s, noise(2.0, 1100, 40, decay=0.4, seed=28), 0.02, 2.6)
    add(s, noise(0.6, 6000, 2500, attack=0.05, decay=0.14, seed=29), 0.18, 0.4)
    return echo(s)


def bomb_impact():
    """Heavier and longer than the missile: the ground thump, then rumble and falling rubble."""
    s = silence(4.4)
    add(s, drive(noise(0.4, 5000, 60, attack=0.0003, decay=0.08, seed=30), 9.0), 0.0, 0.9)
    add(s, drive(tone(2.4, 62, 19, decay=0.7), 4.0), 0.0, 1.0)
    add(s, noise(4.2, 240, 25, attack=0.05, decay=1.2, seed=31), 0.05, 5.0)
    rng = random.Random(32)
    for i in range(60):
        add(s, noise(0.04, rng.uniform(700, 3500), 300, attack=0.0002, decay=rng.uniform(0.004, 0.012), seed=200 + i),
            rng.uniform(0.35, 2.4), rng.uniform(0.15, 0.7))
    return echo(s, (0.11, 0.19, 0.31, 0.47), 0.38)


# name -> (builder, peak level)
SOUNDS = {
    "open_bad": (open_bad, 0.95), "open_good": (open_good, 0.75), "open_neutral": (open_neutral, 0.8),
    "spawn": (spawn, 0.85), "deny": (deny, 0.7), "effect_end": (effect_end, 0.7), "heartbeat": (heartbeat, 0.9),
    "tick": (tick, 0.85), "bomb_ticking": (bomb_ticking, 0.85), "flashbang": (flashbang, 0.95),
    "fire_loop": (fire_loop, 0.7), "lava_loop": (lava_loop, 0.7), "acid_loop": (acid_loop, 0.55),
    "electric_loop": (electric_loop, 0.6), "zap": (zap, 0.9), "meteor": (meteor, 0.95),
    "jet_loop": (jet_loop, 0.85), "missile_launch": (missile_launch, 0.9), "missile_loop": (missile_loop, 0.75),
    "bomb_whistle": (bomb_whistle, 0.75), "missile_impact": (missile_impact, 0.95), "bomb_impact": (bomb_impact, 0.98),
}


def write(name, samples, peak):
    top = max(abs(v) for v in samples) or 1.0
    frames = struct.pack("<%dh" % len(samples), *(int(v / top * peak * 32767) for v in samples))
    with tempfile.NamedTemporaryFile(suffix=".wav") as tmp:
        with wave.open(tmp.name, "wb") as out:
            out.setnchannels(1)
            out.setsampwidth(2)
            out.setframerate(RATE)
            out.writeframes(frames)
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", tmp.name, "-c:a", "libvorbis", "-q:a", "4",
                        "-fflags", "+bitexact", "-map_metadata", "-1", str(OUT / f"{name}.ogg")], check=True, timeout=60)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name in sys.argv[1:] or SOUNDS:
        build, peak = SOUNDS[name]
        write(name, build(), peak)
        print(name)


if __name__ == "__main__":
    main()
