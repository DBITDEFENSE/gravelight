#!/usr/bin/env python3
"""GRAVELIGHT T-591: what a train ride sounds like, synthesized from scratch.

No recordings and no samples: gen_audio.py's DSP core and gen_audio_bosses.py's building blocks, the way the jet's
and the Sherman's packs were made. License: Ours (original work); the folder gravelight/audio/express/ carries
SOURCE.txt + LICENSE.txt. The keys go into data/gravelight/audio.json as ONE block at the END of "sounds" (every key
starts "ride_", sorted; a key already there is replaced).

Loops (RideSound sets their level and pitch every drawn frame from the train's speed; a service's "sound" block):
  ride_roll         steel wheels on steel rail: a low rumble, the hollow drum of the car body over it, a faint singing
  ride_wind         the air through the open sides of a coach: a broad rush that flutters, a whistle that wanders
One-shots:
  ride_knock_1..4   a wheelset over a rail joint: a dull thump through the floor and the click of steel on steel
  ride_mast_1..3    a mast going by the open side: a short rush of air that falls in pitch as it passes

Every key's volume_db is set here so that the key measures LEVEL LUFS (BS.1770, amb_loudness.py's meter: integrated
for a loop, the loudest 400 ms for a one-shot, the mean of its files), so the numbers in a service's "sound" block
are decibels from one known level.

Run from the repo root:   python gravelight/tools_src/gen_audio_express.py
then reimport:             godot --headless --import --path .
Needs numpy, scipy and ffmpeg on PATH.
"""
from __future__ import annotations

import math
import os
import sys

sys.argv = sys.argv[:1]
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_audio as A                        # noqa: E402
import gen_audio_bosses as B                 # noqa: E402  (its building blocks and its OGG emitter; nothing runs on import)
import gen_audio_sherman as S                # noqa: E402  (its manifest writer: one block at the end of "sounds")
import amb_loudness as L                     # noqa: E402  (the mix's meter)
import vo_loudness as V                      # noqa: E402
import numpy as np                           # noqa: E402

N, tax, white, pink, brown = A.N, A.tax, A.white, A.pink, A.brown
lp, hp, bp, reson, nrm = A.lp, A.hp, A.bp, A.reson, A.nrm
place, smooth_rand, reverb, loopify, periodic = A.place, A.smooth_rand, A.reverb, A.loopify, A.periodic
SR = A.SR

LEVEL = -20.0                                # LUFS: what every key measures with its volume_db
MEASURED: dict[str, list[float]] = {}


def r_(name: str, i: int = 0):
    return A.rng_for("ride_%s_%d" % (name, i))


def put(key: str, name: str, x, peak_db: float, loop: bool = False, **meta):
    """Writes one file of `key` and notes how loud it is (as the emitter will leave it)."""
    x = np.nan_to_num(np.asarray(x, dtype=float))
    y = nrm(x - np.mean(x), 10 ** (peak_db / 20.0))
    if not loop:
        y = A.fade(y, 0.002, 0.04)
    MEASURED.setdefault(key, []).append(V.integrated_lufs(y, SR) if loop else L.momentary_max(y, SR))
    B.emit_ogg(key, "express/" + name, x, peak_db=peak_db, loop=loop, bus="SFX", **meta)


def set_levels():
    for key, vals in MEASURED.items():
        mean = 10 * math.log10(sum(10 ** (v / 10) for v in vals) / len(vals))
        A.KEYS[key]["volume_db"] = round((LEVEL - mean) * 2) / 2
        print("  %-12s %d file(s), %6.1f LUFS as written, volume_db %+.1f" % (key, len(vals), mean, A.KEYS[key]["volume_db"]))


# ─────────────────────────────────────────────────────────────── loops

def gen_roll():
    # the mass of the train on the rail, the car body drumming over it, steel grinding on steel, the rail singing
    r = r_("roll")
    sec = 6.0
    rumble = lp(brown(r, sec), 110) * 0.3
    drum = bp(pink(r, sec), 70, 420)
    roar = bp(pink(r, sec), 250, 900) * 0.5
    grind = bp(white(r, sec), 500, 1900) * 0.12
    sing = reson(white(r, sec), periodic(1180.0, sec), 40) * 0.05 + reson(white(r, sec), periodic(1730.0, sec), 55) * 0.03
    wobble = 0.82 + 0.18 * smooth_rand(r, sec, 3.0)           # wheels that are not quite round
    slow = 0.9 + 0.1 * smooth_rand(r, sec, 0.5)
    x = (rumble + (drum + roar + grind) * wobble + sing) * slow
    put("ride_roll", "ride_roll", loopify(x, 0.6), peak_db=-6.0, loop=True, max_voices=2, pitch=[1.0, 1.0], attenuation="loud")


def gen_wind():
    # the air at an open window: a broad rush that buffets, a whistle that wanders, a little hiss
    r = r_("wind")
    sec = 7.0
    rush = bp(pink(r, sec), 180, 3800) * 0.8
    whistle = B.wind(r, sec, 420.0, 1500.0, 0.35) * 0.35
    hiss = hp(white(r, sec), 3500) * 0.02
    flutter = 0.7 + 0.3 * np.abs(smooth_rand(r, sec, 9.0))
    gust = 0.75 + 0.25 * smooth_rand(r, sec, 0.6)
    x = lp((rush * flutter + whistle + hiss) * gust, 6500)
    put("ride_wind", "ride_wind", loopify(x, 0.7), peak_db=-6.0, loop=True, max_voices=2, pitch=[1.0, 1.0], attenuation="world")


# ─────────────────────────────────────────────────────────────── one-shots

def gen_knocks():
    # a wheelset over a joint, as it is heard in the coach: the thump comes up through the floor, the click is the
    # wheel on the rail end, and the frame rings for a moment (kept short and low: a recorded ride showed the ring as
    # a bright line at 600 to 1200 Hz ten times a second)
    for i, (f, click_f, ring_f) in enumerate(((88.0, 1750.0, 286.0), (96.0, 2100.0, 312.0), (82.0, 1900.0, 268.0), (102.0, 1600.0, 330.0))):
        r = r_("knock", i)
        sec = 0.34
        x = np.zeros(N(sec))
        place(x, B.sub_thump(r, f * 1.6, f * 0.62, sec, 0.045), 0.0, 0.7)
        place(x, A.mech_click(r, click_f, 0.05, 0.0035, 14), 0.002, 1.6)
        place(x, bp(white(r, 0.08), 400, 1500) * A.expenv(N(0.08), 0.012), 0.002, 0.9)
        place(x, B.metal_ring(r, ring_f, sec, 0.04, (1.0, 2.31, 3.87), 0.45), 0.004, 0.2)
        x = reverb(lp(x, 6500), r, decay=0.25, wet=0.10, damp=3000)[:N(0.42)]
        put("ride_knock", "ride_knock_%d" % (i + 1), x, peak_db=-3.0, max_voices=6, pitch=[0.95, 1.05], vol_jitter_db=1.0, attenuation="world")


def gen_masts():
    # a mast going by an open side: the air between it and the coach, in and out in a tenth of a second, falling
    # in pitch as it passes
    for i, (f0, f1, wide) in enumerate(((1500.0, 600.0, 0.050), (1300.0, 520.0, 0.058), (1700.0, 680.0, 0.045))):
        r = r_("mast", i)
        sec = 0.36
        t = tax(N(sec))
        mid = sec * 0.45
        curve = f1 + (f0 - f1) / (1.0 + np.exp((t - mid) / 0.03))
        env = np.exp(-0.5 * ((t - mid) / wide) ** 2)
        x = A.sweep_noise(r, sec, f0, f1, q=3.0, bands=12, curve=curve) * env + lp(white(r, sec), 320) * env * 0.9
        put("ride_mast", "ride_mast_%d" % (i + 1), x, peak_db=-3.0, max_voices=3, pitch=[0.94, 1.06], vol_jitter_db=1.0, attenuation="world")


def write_paperwork():
    d = os.path.join(A.GL, "audio", "express")
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, "SOURCE.txt"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write("Title: The sound of a train ride (T-591)\n"
                 "Author: GRAVELIGHT (generated by gravelight/tools_src/gen_audio_express.py)\n"
                 "Source: gravelight/tools_src/gen_audio_express.py (numpy / scipy synthesis, ffmpeg libvorbis)\n"
                 "License: Ours (original work)\n"
                 "Credit line: none required (original work)\n"
                 "Format: OGG Vorbis, 44.1 kHz mono\n"
                 "Files used: every ride_*.ogg in this folder\n"
                 "Notes: synthesized from oscillators and filtered noise; no recordings, no samples, nothing from another game.\n")
    with open(os.path.join(d, "LICENSE.txt"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write("Ours (original work)\n\n"
                 "These sounds were made for GRAVELIGHT by the project itself: gravelight/tools_src/gen_audio_express.py\n"
                 "synthesizes every one from oscillators and filtered noise, with no recording, sample or third-party\n"
                 "sound. They may be used, changed and shipped with the game like the rest of the project's own code.\n")


def main():
    gen_roll()
    gen_wind()
    gen_knocks()
    gen_masts()
    set_levels()
    S.write_manifest()
    write_paperwork()
    total = sum(s for _, s in B.STATS)
    print(f"gen_audio_express: wrote {len(B.STATS)} files ({total:.1f} s of audio), {len(A.KEYS)} keys merged into data/gravelight/audio.json")


if __name__ == "__main__":
    main()
