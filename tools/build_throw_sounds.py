#!/usr/bin/env python3
"""Synthesises sounds/throw/: the molotov's lighter and the pipe bomb's burning fuse (CC0, this repository).

    python3 tools/build_throw_sounds.py
"""

import array
import math
import random
import subprocess
import tempfile
import wave
from pathlib import Path

RATE = 44100
OUT = Path(__file__).resolve().parent.parent / "sounds" / "throw"


def silence(seconds):
    return [0.0] * int(seconds * RATE)


def band(samples, low, high):
    """One-pole high-pass at `low` Hz then low-pass at `high` Hz."""
    a = math.exp(-2.0 * math.pi * low / RATE)
    b = math.exp(-2.0 * math.pi * high / RATE)
    out, slow, smooth = [], 0.0, 0.0
    for x in samples:
        slow = (1.0 - a) * x + a * slow
        smooth = (1.0 - b) * (x - slow) + b * smooth
        out.append(smooth)
    return out


def noise(rng, count):
    return [rng.uniform(-1.0, 1.0) for _ in range(count)]


def add(into, samples, at, gain):
    start = int(at * RATE)
    for i, x in enumerate(samples):
        if start + i < len(into):
            into[start + i] += x * gain


def burst(rng, seconds, low, high, decay):
    body = band(noise(rng, int(seconds * RATE)), low, high)
    return [x * math.exp(-i / (decay * RATE)) for i, x in enumerate(body)]


def lighter():
    rng = random.Random(7)
    out = silence(1.3)
    # The thumb rolls the flint wheel: a run of tiny sharp teeth.
    for k in range(14):
        add(out, burst(rng, 0.012, 2500, 9000, 0.0022), 0.02 + k * 0.0065 + rng.uniform(0, 0.002), 0.5 + rng.uniform(0, 0.3))
    # The rag catches: a soft low rush that swells and settles, with a little crackle.
    rush = band(noise(rng, int(1.1 * RATE)), 80, 750)
    for i, x in enumerate(rush):
        t = i / RATE
        rush[i] = x * min(1.0, t / 0.18) * math.exp(-max(0.0, t - 0.18) / 0.35)
    add(out, rush, 0.13, 1.8)
    for _ in range(40):
        add(out, burst(rng, 0.008, 1200, 6000, 0.0015), rng.uniform(0.2, 1.1), rng.uniform(0.05, 0.25))
    return out


def fuse():
    rng = random.Random(11)
    seconds = 6.2
    out = silence(seconds)
    # The match head, then a steady hiss that flickers, with sparks spitting off it.
    add(out, burst(rng, 0.35, 900, 7000, 0.09), 0.0, 1.2)
    hiss = band(noise(rng, int(seconds * RATE)), 3000, 9500)
    level, target = 0.6, 0.6
    for i, x in enumerate(hiss):
        if i % 441 == 0:
            target = rng.uniform(0.35, 1.0)
        level += (target - level) * 0.01
        hiss[i] = x * level * min(1.0, i / (0.15 * RATE))
    add(out, hiss, 0.05, 0.55)
    for _ in range(int(seconds * 28)):
        add(out, burst(rng, 0.01, 1800, 8000, 0.0018), rng.uniform(0.1, seconds - 0.05), rng.uniform(0.1, 0.55))
    return out


def write(name, samples, work):
    peak = max(abs(x) for x in samples) or 1.0
    data = array.array("h", (int(x / peak * 0.7 * 32767) for x in samples))
    raw = Path(work) / (name + ".wav")
    with wave.open(str(raw), "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(data.tobytes())
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", str(raw), "-c:a", "libvorbis", "-q:a", "5",
                    str(OUT / (name + ".ogg"))], check=True)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as work:
        write("lighter_strike", lighter(), work)
        write("fuse_burn", fuse(), work)


if __name__ == "__main__":
    main()
