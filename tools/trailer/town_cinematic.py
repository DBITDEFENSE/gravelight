"""T-608, the cinematic town trailer: 27 seconds. Run tools/trailer/town_cinematic.py from the repo root.

Source is eight AI-made clips (Higgsfield, Seedance 2.6), each started from a still that was itself drawn
from frames of the game. They are not the game's own picture, and the end card says so. The clips are named
V1.mp4 to V8.mp4 and are not in git; --clips says where they are. Each keeps its own sound under a score made
here. Writes a 1920x1080 film to build/trailers/town (not in git).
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
from moon_line import FULL

# clip, first frame, frames, caption, gain of the clip's own sound
CUTS = (
    (1, 2, 40, "Kreuzweg.", .16),
    (2, 8, 46, "Two days before Christmas.", .34),
    (3, 3, 78, "The Express still runs.", .55),
    (4, 17, 70, "One good dog.", .60),
    (5, 29, 67, "Too many bad ones.", .60),
    (6, 10, 86, "", .85),
    (7, 4, 92, "The Cousins are here.", .55),
    (8, 0, 96, "Hold the square.", .60),
)
FAST = {1: 2.3, 2: 1.9}   # the two quiet shots run quicker than they were made: the owner found the opening slow
CLOSE = 73
FRAMES = sum(c[2] for c in CUTS) + CLOSE
W, H = FULL


def starts():
    at, out = 0, {}
    for c in CUTS:
        out[c[0]] = at / FPS
        at += c[2]
    out["close"] = at / FPS
    return out


def clip_sound(path, first, seconds, fast=1.0):
    raw = sp.run(["ffmpeg", "-v", "error", "-ss", str(first / FPS), "-i", str(path), "-af", "atempo=%s" % min(2.0, fast), "-t", str(seconds), "-vn", "-ar", str(SR), "-ac", "2", "-f", "f32le", "-"],
                 stdout=sp.PIPE, check=True, creationflags=HIDDEN).stdout
    return np.frombuffer(raw, dtype="<f4").reshape(-1, 2).copy()


def sound(path, clips):
    """A music box alone in the square; it dies with the lamp, then low strings and drums build to the last stand."""
    secs = FRAMES / FPS
    mix = np.zeros((int(SR * secs) + 1, 2))
    at_ = starts()

    def add(at, samples, gain, pan=0.0):
        start = int(at * SR)
        if start >= len(mix):
            return
        clip = samples[:len(mix) - start] * gain
        mix[start:start + len(clip)] += clip[:, None] * np.sqrt([1 - pan, 1 + pan])

    def hz(note):
        return 440 * 2 ** ((note - 69) / 12)

    def box(note, bend=0.0, long=1.8):
        t = np.arange(int(long * SR)) / SR
        w = 2 * np.pi * hz(note) * (t - bend * t * t)
        return (np.sin(w) + .32 * np.sin(3.01 * w) * np.exp(-6 * t) + .12 * np.sin(5.9 * w) * np.exp(-14 * t)) * np.exp(-2.8 * t) * (1 - np.exp(-400 * t))

    def pad(notes, long):
        t = np.arange(int(long * SR)) / SR
        x = sum(np.sin(2 * np.pi * hz(q) * d * k * t) / k ** 1.4 for q in notes for d in (.997, 1.003) for k in (1, 2, 3, 4))
        return x * np.sin(np.pi * np.minimum(t / long, 1)) ** .6

    # the box, slower and lower as the lamp goes
    dead = at_[2] + .65   # the lamp goes out
    tune = (74, 77, 81, 79, 77, 76, 77, 74, 69, 70, 74, 72, 76, 74, 73, 69)
    t, n = 0, 0
    while t < dead:
        slow = max(0, (t - at_[2]) / .65)
        add(t, box(tune[n % 16], bend=.05 * slow), .085, -.25 if n % 2 else .25)
        t += .19 + .14 * slow
        n += 1
    add(0, pad((38, 45), at_[2] + 1), .011)
    add(at_[2], pad((37, 38, 44), 2.6), .02)

    beat = np.arange(int(1.1 * SR)) / SR
    drum = np.sin(2 * np.pi * 44 * beat + 15 * (1 - np.exp(-30 * beat))) * np.exp(-6 * beat)
    boom = np.arange(int(2.6 * SR)) / SR
    hit = np.sin(2 * np.pi * 33 * boom + 26 * (1 - np.exp(-16 * boom))) * np.exp(-2.1 * boom)
    rng = np.random.default_rng(11)
    tick = signal.lfilter([1, -.94], [1], rng.standard_normal(int(.08 * SR))) * np.exp(-60 * np.arange(int(.08 * SR)) / SR)

    add(0, hit, .50)
    for k in range(7):   # a pulse under the square, closing in on the train
        add(.42 + .42 * k, drum, .16 + .05 * k)

    def riser(at, long, gain):
        u = np.arange(int(long * SR)) / SR
        x = signal.lfilter([1, -.8], [1], rng.standard_normal(len(u))) * (u / long) ** 3
        add(at - long, x * .35 + np.sin(2 * np.pi * (90 * u + 130 * u ** 2 / long)) * (u / long) ** 2 * .4, gain)

    for key in (3, 6, 7, 8):
        riser(at_[key], 1.7 if key == 3 else 1.2, .30 if key == 3 else .22)
        add(at_[key], hit, .75)
    for key in (4, 5):
        add(at_[key], hit, .42)

    # strings and drums from the train to the hound, then again for the last stand
    figure = (38, 38, 41, 38, 43, 41, 39, 37)
    for first, last, step, loud in ((at_[3], at_[6], .25, .8), (at_[8], at_["close"], .1875, 1.0)):
        i = 0
        t = first
        while t < last - .1:
            add(t, drum, (.42 if i % 4 == 0 else .17) * loud)
            add(t + step / 2, tick, .07 * loud, .3)
            w = np.arange(int(.26 * SR)) / SR
            f = hz(figure[(i // 2) % 8])
            for pan, det in ((-.5, .996), (.5, 1.004)):
                add(t, sum(np.sin(2 * np.pi * f * det * k * w) / k for k in range(1, 9)) * np.exp(-6 * w) * (1 - np.exp(-200 * w)), .09 * loud, pan)
            i += 1
            t = first + i * step
        add(first, pad((50, 53, 57), last - first), .028 * loud)
    # the Cousins: nearly nothing, a heartbeat and a sour chord
    add(at_[7], pad((49, 50, 56), at_[8] - at_[7]), .022)
    t = at_[7] + .9
    while t < at_[8] - .4:
        add(t, drum, .38)
        add(t + .22, drum, .24)
        t += .85
    # the title: one hit, and the box again
    add(at_["close"], hit, .95)
    for k, note in enumerate((74, 77, 81, 79, 74)):
        add(at_["close"] + .35 + k * (.38 + .05 * k), box(note, bend=.012 * k, long=2.2), .20)

    for number, first, count, _, gain in CUTS:
        x = clip_sound(clips / ("V%d.mp4" % number), first, count / FPS + .15, FAST.get(number, 1.0))
        x /= max(.02, np.abs(x).max())
        fade = int(.06 * SR)
        x[:fade] *= np.linspace(0, 1, fade)[:, None]
        x[-fade * 2:] *= np.linspace(1, 0, fade * 2)[:, None]
        s = int(at_[number] * SR)
        x = x[:len(mix) - s]
        mix[s:s + len(x)] += x * gain
    fade = int(.6 * SR)
    mix[-fade:] *= np.linspace(1, 0, fade)[:, None] ** 1.3
    pcm = np.tanh(mix * 1.2)
    wavfile.write(path, SR, (pcm * (28500 / abs(pcm).max())).astype("<i2"))


def read(path, first, count, fast=1.0):
    cmd = ["ffmpeg", "-v", "error", "-i", str(path), "-vf", "trim=start_frame=%d,setpts=(PTS-STARTPTS)/%s,fps=%d,scale=%d:%d:flags=lanczos" % (first, fast, FPS, W, H), "-frames:v", str(count),
           "-an", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"]
    with sp.Popen(cmd, stdout=sp.PIPE, creationflags=HIDDEN) as p:
        for n in range(count):
            raw = p.stdout.read(W * H * 3)
            if len(raw) != W * H * 3:
                raise RuntimeError("%s ends at frame %d" % (path, first + n))
            yield Image.frombytes("RGB", FULL, raw)
        p.stdout.read()


def caption(words):
    """The line on its own layer, once a shot."""
    layer = Image.new("RGBA", FULL)
    if words:
        text(ImageDraw.Draw(layer), W / 2, H - 84, words, "type", 44, IVORY, W * .8, "mm")
    return layer


def title(still):
    image = Image.blend(still.filter(ImageFilter.GaussianBlur(14)), Image.new("RGB", FULL, "#06090d"), .62)
    draw = ImageDraw.Draw(image)
    k = W / 1280
    for y in (282, 417):
        draw.line((189 * k, y * k, 1091 * k, y * k), fill=GOLD, width=round(3 * k))
    text(draw, 640 * k, 240 * k, "ONE FRONT     /     KREUZWEG", "type", round(26 * k), GOLD, 870 * k, "mm")
    text(draw, 640 * k, 355 * k, "CLAUDE ZOMBIES", "display", round(92 * k), IVORY, 880 * k, "mm")
    text(draw, 640 * k, 466 * k, "THE TOWN IS OPEN", "type", round(28 * k), IVORY, 870 * k, "mm")
    text(draw, 640 * k, 588 * k, "Cinematic trailer. Not in-game footage.", "type", round(17 * k), IVORY, 870 * k, "mm")
    return image


def frames(clips):
    last = None
    for number, first, count, words, _ in CUTS:
        line = caption(words)
        for n, image in enumerate(read(clips / ("V%d.mp4" % number), first, count, FAST.get(number, 1.0))):
            last = image.copy()
            if words:
                show = min(1, max(0, (n - 3) / 5), (count - 1 - n) / 6)
                layer = line.copy()
                layer.putalpha(line.getchannel("A").point(lambda v, s=show: int(v * s)))
                image.paste(layer, (0, 0), layer)
            if number == CUTS[0][0] and n < 4:
                image = ImageEnhance.Brightness(image).enhance((n + 1) / 4)
            if number == 7 and n < 6:   # out of the dark after the roar
                image = ImageEnhance.Brightness(image).enhance((n + 1) / 7)
            yield image
    closer = title(last)
    for n in range(CLOSE):
        yield ImageEnhance.Brightness(closer).enhance(min(1, (CLOSE - 1 - n) / 14))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--clips", type=Path, required=True)
    ap.add_argument("--out", type=Path, default=Path("build/trailers/town/town_cinematic_1080p.mp4"))
    a = ap.parse_args()
    assert FRAMES == 27 * FPS, FRAMES
    a.out.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=a.out.parent) as tmp:
        track = Path(tmp) / "town.wav"
        sound(track, a.clips)
        cmd = ["ffmpeg", "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "%dx%d" % FULL, "-r", str(FPS), "-i", "-",
               "-i", str(track), "-c:v", "libx264", "-profile:v", "high", "-preset", "medium", "-pix_fmt", "yuv420p", "-crf", "18",
               "-maxrate", "12000k", "-bufsize", "16000k", "-af", "alimiter=limit=0.82:level=false:attack=3:release=80", "-ar", str(SR), "-c:a", "aac", "-b:a", "192k", "-shortest", "-movflags", "+faststart", str(a.out)]
        with sp.Popen(cmd, stdin=sp.PIPE, creationflags=HIDDEN) as enc:
            for image in frames(a.clips):
                enc.stdin.write(image.tobytes())
            enc.stdin.close()
            if enc.wait():
                raise RuntimeError("encode failed")
    print(a.out, a.out.stat().st_size)


if __name__ == "__main__":
    main()
