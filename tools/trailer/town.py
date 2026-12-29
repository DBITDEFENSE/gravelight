"""T-607, the town film: 30 seconds. Run tools/trailer/town.py from the repo root.

Source is film_town.tscn in a window at 1920x1080 with --fixed-fps 60 -- --front: the game itself, no
stills but the two title cards. Writes a 1920x1080 film to build/trailers/town (not in git); the picture
grammar is the other launcher films' (one_front.py, moon_line.py). The music is made here; the sounds are
the game's own.
"""
import argparse
from pathlib import Path
import subprocess as sp
from tempfile import TemporaryDirectory

import numpy as np
from PIL import Image, ImageDraw, ImageEnhance, ImageFilter
from scipy import signal
from scipy.io import wavfile

from one_front import FPS, SR, GOLD, IVORY, HIDDEN, text
from moon_line import dress, shot, FULL

# folder, first frame, frames, label, caption
CUTS = (
    ("square", 4, 84, "KREUZWEG", "There is a town here now."),
    ("tree", 8, 54, "THE SQUARE", "Two days before Christmas."),
    ("shops", 6, 48, "OPEN LATE", "Guns, ammunition, groceries."),
    ("train", 6, 84, "THE EXPRESS", "A new station. A new line round."),
    ("bruno", 24, 60, "BRUNO", "Good dog. Better with upgrades."),
    ("hound", 23, 72, "ROUND 6 AND UP", "A new boss every round."),
    ("dogs", 6, 54, "THE PACK", "Not every dog is Bruno."),
    ("cousin_hammer", 31, 40, "THE COUSINS", "One."),
    ("cousin_reach", 30, 40, "THE COUSINS", "Two."),
    ("cousin_alix", 26, 40, "THE COUSINS", "All of them."),
    ("horde", 22, 48, "LAST TRAIN", "Merry Christmas."),
)
OPEN, CLOSE = 42, 54
FRAMES = OPEN + sum(c[2] for c in CUTS) + CLOSE
TURN = OPEN + sum(c[2] for c in CUTS[:5])   # the frame the picture turns: the hound


def starts():
    at, out = OPEN, {}
    for c in CUTS:
        out[c[0]] = at / FPS
        at += c[2]
    out["close"] = at / FPS
    return out


def sound(path):
    """A music box plays a small tune of our own in D minor; at the hound it breaks and the drums come in."""
    secs = FRAMES / FPS
    mix = np.zeros((int(SR * secs) + 1, 2))
    at_ = starts()
    turn = TURN / FPS

    def add(at, samples, gain, pan=0.0):
        start = int(at * SR)
        if start >= len(mix):
            return
        clip = samples[:len(mix) - start] * gain
        mix[start:start + len(clip)] += clip[:, None] * np.sqrt([1 - pan, 1 + pan])

    def hz(note):
        return 440 * 2 ** ((note - 69) / 12)

    def box(note, bend=0.0, long=1.6):
        t = np.arange(int(long * SR)) / SR
        w = 2 * np.pi * hz(note) * (t - bend * t * t)
        return (np.sin(w) + .32 * np.sin(3.01 * w) * np.exp(-6 * t) + .12 * np.sin(5.9 * w) * np.exp(-14 * t)) * np.exp(-3.1 * t) * (1 - np.exp(-400 * t))

    step = .25
    tune = (74, None, 77, 81, 79, None, 77, 76, 77, None, 74, 69, 70, None, 74, None,
            72, None, 76, 79, 77, None, 76, 74, 73, None, 76, 81, 74, None, None, None)
    n = 0
    t = .35
    while t < turn - .05:
        note = tune[n % len(tune)]
        left = turn - t
        if note:
            add(t, box(note, bend=.10 * max(0, 1 - left / 1.5)), .17, -.25 if n % 2 else .25)
        if n % 8 == 0:
            for q in ((50, 57), (46, 53), (48, 55), (45, 52))[(n // 8) % 4]:
                p = np.arange(int(2.2 * SR)) / SR
                add(t, sum(np.sin(2 * np.pi * hz(q) * k * p) / k ** 1.6 for k in (1, 2, 3)) * np.sin(np.pi * p / 2.2) ** .8, .05)
        n += 1
        t += step
    # the second half: a low string figure and drums, faster through the Cousins
    beat = np.arange(int(.5 * SR)) / SR
    drum = np.sin(2 * np.pi * 46 * beat + 14 * (1 - np.exp(-34 * beat))) * np.exp(-10 * beat)
    rng = np.random.default_rng(7)
    tick = signal.lfilter([1, -.94], [1], rng.standard_normal(int(.08 * SR))) * np.exp(-60 * np.arange(int(.08 * SR)) / SR)
    end = at_["horde"]
    t, i = turn, 0
    while t < end:
        fast = t >= at_["cousin_hammer"] - .01
        add(t, drum, .5 if i % 4 == 0 else .27)
        add(t + .125, tick, .09, .3)
        if fast:
            add(t + .125, drum, .2)
        note = (38, 38, 39, 38, 41, 41, 39, 36)[(i // 2) % 8]
        w = np.arange(int(.27 * SR)) / SR
        saw = sum(np.sin(2 * np.pi * hz(note) * k * w) / k for k in range(1, 9)) * np.exp(-5 * w) * (1 - np.exp(-200 * w))
        for pan, det in ((-.5, .996), (.5, 1.004)):
            add(t, np.interp(np.arange(len(saw)) * det, np.arange(len(saw)), saw), .10, pan)
        i += 1
        t = turn + i * .25
    for name in ("cousin_hammer", "cousin_reach", "cousin_alix"):   # a hit on each of them
        add(at_[name], drum, .7)
        w = np.arange(int(1.4 * SR)) / SR
        add(at_[name], sum(np.sin(2 * np.pi * hz(m) * w * k) / k for m in (50, 51, 57) for k in (1, 2, 3)) * np.exp(-3.4 * w), .07)
    # the box winds down over the last pictures
    for k, note in enumerate((74, 77, 81, 79, 77, 74)):
        add(end + .3 + k * (.36 + .05 * k), box(note, bend=.012 * k, long=2.2), .15)

    def fx(at, name, seconds, gain, pan=0.0, skip=0.0):
        audio = Path("gravelight/audio") / name
        buf = sp.check_output(["ffmpeg", "-v", "error", "-ss", str(skip), "-i", str(audio), "-t", str(seconds), "-ar", str(SR), "-ac", "1", "-f", "f32le", "-"], creationflags=HIDDEN)
        x = np.frombuffer(buf, dtype="<f4")
        x = x * signal.windows.tukey(len(x), .16) / max(.001, abs(x).max())
        add(at, x, gain, pan)
        add(at + .22, x, gain * .18, -pan)

    fx(0, "sfx/ambience/wind_howl.wav", turn, .10)
    fx(.05, "sfx/world/bell_chapel_toll_01.wav", 3.2, .30)
    fx(at_["train"], "sfx/map04a/a1_train_steam.wav", 3.4, .26, -.2)
    fx(at_["train"] + .5, "sfx/map04a/a1_train_whistle.wav", 2.8, .28, .2)
    fx(at_["bruno"] + .3, "sfx/ambience/dog_far_01.wav", 1.6, .34)
    fx(turn - .1, "bosses/boss_roar_low_1.ogg", 3.0, .62)
    fx(turn + 1.3, "sfx/deep/ambush_grab_snarl_01.wav", 1.4, .34, -.3)
    fx(at_["dogs"], "sfx/deep/ambush_grab_snarl_02.wav", 1.4, .40, .3)
    fx(at_["dogs"] + .9, "sfx/deep/ambush_grab_snarl_03.wav", 1.3, .36, -.3)
    fx(at_["cousin_hammer"], "bosses/boss_roar_low_2.ogg", 2.2, .4)
    fx(at_["cousin_alix"], "bosses/boss_roar_low_3.ogg", 2.4, .42)
    fx(at_["horde"], "sfx/terror/horde_swell_01.wav", 2.9, .34)
    fx(at_["close"], "sfx/world/bell_chapel_toll_01.wav", 2.2, .5)
    fade = int(.7 * SR)
    mix[-fade:] *= np.linspace(1, 0, fade)[:, None] ** 1.3
    pcm = np.tanh(mix * 1.5)
    wavfile.write(path, SR, (pcm * (28500 / abs(pcm).max())).astype("<i2"))


def title(still, end=False):
    w, h = FULL
    image = still.filter(ImageFilter.GaussianBlur(10))
    image = Image.blend(image, Image.new("RGB", FULL, "#090e14"), .42)
    draw = ImageDraw.Draw(image)
    k = w / 1280
    for y in (292, 427):
        draw.line((189 * k, y * k, 1091 * k, y * k), fill=GOLD, width=round(3 * k))
    text(draw, 640 * k, 248 * k, "CLAUDE ZOMBIES     /     ONE FRONT", "type", round(26 * k), GOLD, 870 * k, "mm")
    text(draw, 640 * k, 367 * k, "CLAUDE ZOMBIES" if end else "KREUZWEG", "display", round((92 if end else 104) * k), IVORY, 880 * k, "mm")
    text(draw, 640 * k, 479 * k, "THE TOWN IS OPEN     /     UPDATE TO PLAY" if end else "23 DECEMBER 1944", "type", round(28 * k), IVORY, 870 * k, "mm")
    return image


def frames(src):
    card = title(shot(src, "tree", 20))
    for n in range(OPEN):
        yield ImageEnhance.Brightness(card).enhance(min(1, (n + 1) / 9))
    for tag, first, count, label, caption in CUTS:
        for n in range(count):
            image = dress(ImageEnhance.Brightness(shot(src, tag, first + n)).enhance(1.22), FULL, label, caption)
            if tag == "hound" and n < 5:   # the lamps drop out for a moment
                image = ImageEnhance.Brightness(image).enhance((n + 1) / 6)
            yield image
    closer = title(shot(src, "horde", 60), True)
    for n in range(CLOSE):
        yield ImageEnhance.Brightness(closer).enhance(min(1, (CLOSE - 1 - n) / 14))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--frames", type=Path, default=Path(".smoke_logs/film"))
    ap.add_argument("--out", type=Path, default=Path("build/trailers/town/town_30s_1080p.mp4"))
    a = ap.parse_args()
    assert FRAMES == 30 * FPS, FRAMES
    a.out.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=a.out.parent) as tmp:
        track = Path(tmp) / "town.wav"
        sound(track)
        cmd = ["ffmpeg", "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "%dx%d" % FULL, "-r", str(FPS), "-i", "-",
               "-i", str(track), "-c:v", "libx264", "-profile:v", "high", "-preset", "medium", "-pix_fmt", "yuv420p", "-crf", "19",
               "-maxrate", "9000k", "-bufsize", "12000k", "-af", "loudnorm=I=-15:TP=-1.5:LRA=9", "-ar", str(SR), "-c:a", "aac", "-b:a", "192k", "-shortest", "-movflags", "+faststart", str(a.out)]
        with sp.Popen(cmd, stdin=sp.PIPE, creationflags=HIDDEN) as enc:
            for image in frames(a.frames):
                enc.stdin.write(image.tobytes())
            enc.stdin.close()
            if enc.wait():
                raise RuntimeError("encode failed")
    print(a.out, a.out.stat().st_size)


if __name__ == "__main__":
    main()
