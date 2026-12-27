#!/usr/bin/env python3
"""Builds the interface clicks, map stings and toy sounds from CC0 Freesound previews.

usage: python3 -I tools/build_stings.py <dir of <freesound id>.mp3> <gs-audio stock dir>
Sources and authors: sounds/CREDITS.md. ui_deny is cut from gs-audio's recorded dry fire.
"""
import os, re, subprocess, sys

S, STOCK = sys.argv[1], sys.argv[2]
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "sounds")


def make(src, name, ss=0.0, to=None, fade=0.03, target=-18.0):
    dst = os.path.join(OUT, name + ".ogg")
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    cut = ["-ss", str(ss)] + (["-to", str(to)] if to else [])
    head = "highpass=f=60,silenceremove=start_periods=1:start_threshold=-48dB,areverse," \
           f"silenceremove=start_periods=1:start_threshold=-48dB,afade=t=in:d={fade},areverse"
    probe = subprocess.run(["ffmpeg", "-nostats", *cut, "-i", src, "-ac", "1", "-af",
                            head + ",ebur128=peak=true", "-f", "null", "-"], capture_output=True, text=True).stderr
    loud = re.findall(r"I:\s+(-?[\d.]+) LUFS", probe)
    peak = re.findall(r"Peak:\s+(-?[\d.]+) dBFS", probe)
    lufs = float(loud[-1]) if loud else -70.0
    # Too short to measure: go by the peak.
    gain = target - lufs if lufs > -60 else -3.0 - float(peak[-1])
    gain = max(-20.0, min(24.0, gain))
    subprocess.run(["ffmpeg", "-y", "-v", "error", *cut, "-i", src, "-ac", "1", "-ar", "44100", "-af",
                    f"{head},volume={gain}dB,alimiter=limit=0.89:level=disabled",
                    "-c:a", "libvorbis", "-q:a", "4", dst], check=True)


def fs(number):
    return os.path.join(S, f"{number}.mp3")


make(fs(348225), "ui_click")
make(os.path.join(STOCK, "weapons", "dry_heavy_0.ogg"), "ui_deny")
make(fs(760245), "objective")
make(fs(45933), "map_start", to=5.0, fade=1.2)
make(fs(569356), "map_won", to=4.8, fade=0.8)
make(fs(701308), "map_lost", fade=0.5)
make(fs(505628), "toys/bounce_1")
make(fs(319785), "toys/bounce_2")
make(fs(461118), "toys/rubber_1", to=0.24)
make(fs(461118), "toys/rubber_2", ss=0.88, to=0.95 + 0.25)
make(fs(164625), "toys/horn_1")
make(fs(431320), "toys/bell_1", to=1.7, fade=0.3)
make(fs(383631), "toys/bell_2", to=1.1, fade=0.3)
make(fs(472478), "toys/boing_1")
make(fs(472477), "toys/boing_2")

# The files that used to be Kenney effects or synthesised stand-ins: gs-audio's recordings (CC0)
# and this game's own recorded gore, under the same names so nothing else changes.
for name, source in (
    ("explosion_1", "explosion_0"), ("explosion_2", "explosion_1"), ("woosh", "swing_heavy_0"),
    ("rock_hit", "impact_0"), ("punch_1", "melee_flesh_0"), ("punch_2", "melee_flesh_1"),
    ("punch_heavy", "melee_flesh_2"), ("riot_clank", "melee_metal_0"), ("weapon_shot", "rifle_fire_0"),
    ("weapon_swing", "swing_0"), ("weapon_launch", "launcher_fire_0"), ("weapon_beam", "beam_fire_0"),
    ("weapon_throw", "throw_0"),
):
    make(os.path.join(STOCK, "weapons", source + ".ogg"), name)
for name, source in (("slime_1", "gore_splat_1"), ("slime_2", "gore_splat_2")):
    make(os.path.join(OUT, "real", source + ".ogg"), name)
