"""T-585, the Moon line. Run tools/trailer/moon_line.py from the repo root.

Source is smoke_front_moon.tscn in a window at 1920x1080 with --fixed-fps 60 -- --film:
five pictures recorded at 24 fps by Godot (moon_ring, moon_conductor, moon_gate,
moon_launch, moon_arrival). The launch is the game's own, cameras and all.
The only stills are the opening and closing title cards.

Writes the launcher's cut (1280x720) and its poster. With --extras it also writes a
1920x1080 master and a 1080x1920 cut for phones to build/trailers/merge (not in git).
"""
import argparse
import io
from pathlib import Path
import subprocess as sp
from tempfile import TemporaryDirectory

import numpy as np
from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageOps
from scipy import signal
from scipy.io import wavfile

from one_front import FPS, SR, GOLD, IVORY, HIDDEN, font, text, wash

WIDE, FULL, TALL = (1280, 720), (1920, 1080), (1080, 1920)
# folder, first frame, frames, label, caption, where the tall cut looks (0 left .. 1 right)
CUTS = (
    ("moon_ring", 0, 96, "THE EXPRESS", "The line is a full circle now.", .56),
    ("moon_conductor", 14, 72, "THE CONDUCTOR", "He calls the stops. He tells jokes.", .5),
    ("moon_gate", 20, 84, "ROUND 38", "The gate goes up at Kaltenbrunn.", .47),
    ("moon_launch", 16, 96, "ALL ABOARD", "Everyone holds the lever.", .62),
    ("moon_launch", 126, 96, "MONDLINIE", "Up the ramp and off the end.", .5),
    ("moon_launch", 228, 90, "NEXT STOP", "The Moon. Your guns come too.", .5),
    ("moon_arrival", 0, 96, "MONDLICHT", "The next round starts here.", .93),
)
OPEN, CLOSE = 48, 42
OPEN_STILL, CLOSE_STILL = ("moon_launch", 262), ("moon_arrival", 60)
FRAMES = OPEN + sum(cut[2] for cut in CUTS) + CLOSE
SECONDS = FRAMES // FPS
TITLE = "THE MOON LINE"


def sound(path):
    """An original low string pulse in 4/4 that climbs with the train, then bells for the Moon."""
    mix = np.zeros((SR * SECONDS, 2))
    beat = np.arange(SR) / SR
    bar = np.arange(2 * SR) / SR

    def add(at, samples, gain, pan=0):
        start = int(at * SR)
        clip = samples[:len(mix) - start] * gain
        mix[start:start + len(clip)] += clip[:, None] * np.sqrt([1 - pan, 1 + pan])

    def hz(note):
        return 440 * 2 ** ((note - 69) / 12)

    def bell(root, decay):
        w = 2 * np.pi * root * bar
        return (np.sin(w) + .38 * np.sin(2.03 * w) + .2 * np.sin(4.19 * w)) * np.exp(-decay * bar) * (1 - np.exp(-140 * bar))

    # One bar is two seconds. The card and the ring walk in D, the launch climbs a step a bar, the Moon has no bass.
    for i, note in enumerate((38, 38, 41, 38, 36, 38, 40, 41, 43, 45, 46, 50, 0, 0, 38)):
        if not note:
            continue
        launch = 6 <= i <= 11
        for pan in (-.56, .56):
            w = 2 * np.pi * hz(note) * (1 + pan * .004)
            bow = sum(np.sin(w * bar * k + .1 * np.sin(19 * bar)) / k for k in (1, 2, 3, 4, 6))
            add(i * 2, bow * np.sin(np.pi * bar / 2) ** .56, .074 if launch else .064, pan)
        steps = (0, 1, 2, 3, 4, 5, 6, 7) if launch else (0, 4) if i in (0, 5, 14) else (0, 3, 4, 7)
        for step in steps:
            pulse = np.sin(2 * np.pi * 48 * beat + 12 * (1 - np.exp(-38 * beat)))
            add(i * 2 + step / 4, pulse * np.exp(-11 * beat), .24 if step == 0 else .15 if step == 4 else .1)
        if i in (0, 2, 4, 8, 10):
            for step, ratio in enumerate((4, 3, 2) if i < 6 else (2, 3, 4)):
                add(i * 2 + .5 * step, bell(hz(note) * ratio, 3), .08, step * .36 - .36)
    for at, note, pan in ((24.4, 74, -.3), (25.4, 81, .3), (26.4, 78, 0), (27.3, 86, .2)):
        add(at, bell(hz(note), 2.2), .075, pan)
    held = np.arange(4 * SR) / SR
    for note in (50, 57):
        pad = sum(np.sin(2 * np.pi * hz(note) * k * held) / k ** 1.5 for k in (1, 2, 3))
        add(24.3, pad * np.sin(np.pi * held / 4) ** 1.2, .034)

    def fx(at, name, seconds, gain, pan=0):
        audio = Path("gravelight/audio/sfx") / name
        buf = sp.check_output(["ffmpeg", "-v", "error", "-i", str(audio), "-t", str(seconds),
                               "-ar", str(SR), "-ac", "1", "-f", "f32le", "-"], creationflags=HIDDEN)
        x = np.frombuffer(buf, dtype="<f4")
        x = x * signal.windows.tukey(len(x), .16) / max(.001, abs(x).max())
        add(at, x, gain, pan)
        add(at + .24, x, gain * .2, -pan)

    fx(.02, "world/cart_bell_01.wav", 2.4, .40)
    fx(.1, "ambience/map01/railyard_bed.ogg", 12.2, .20)
    fx(2.05, "map04a/a1_train_steam.wav", 3.6, .22, -.25)
    fx(2.9, "world/traps/ore_cart_rumble_01.wav", 2.8, .27, .2)
    fx(6.1, "world/cart_bell_01.wav", 2.4, .22, .25)
    fx(9.15, "ambience/map01/chain_clank_03.ogg", 2.0, .34, -.2)
    fx(9.6, "map04a/a1_train_whistle.wav", 2.8, .26)
    fx(12.83, "world/m4d_pad_launch.wav", 2.4, .50)
    for at, gain, pan in ((13.6, .26, -.15), (16.6, .31, .15), (19.6, .33, -.1)):
        fx(at, "world/m4d_vent_roar.wav", 3.6, gain, pan)
    fx(22.3, "world/m4d_vent_roar.wav", 2.1, .2)
    fx(24.3, "world/m4d_dome_lights.wav", 3.2, .27)
    fx(24.4, "ambience/map04d_hall_bed.wav", 3.8, .2)
    fx(28.3, "world/bell_chapel_toll_01.wav", 1.6, .26)
    mix[-SR:] *= np.linspace(1, 0, SR)[:, None] ** 1.3
    pcm = np.tanh(mix * 1.45)
    wavfile.write(path, SR, (pcm * (28500 / abs(pcm).max())).astype("<i2"))


def shot(src, tag, index):
    path = src / tag / ("%04d.jpg" % index)
    with Image.open(path) as raw:
        if raw.size != FULL:
            raise ValueError(f"{path} must be 1920 by 1080")
        return raw.convert("RGB")


def fit(image, size, look=.5):
    """The picture at the cut's size: scaled for the wide cuts, cropped round `look` for the tall one."""
    if size == TALL:
        return ImageOps.fit(image, size, Image.Resampling.BICUBIC, centering=(look, .5))
    return image if image.size == size else image.resize(size, Image.Resampling.LANCZOS)


def dress(image, size, label, caption):
    """The lower third the other launcher films carry: a gold rule, the place, one line."""
    w, h = size
    image = Image.composite(Image.new("RGB", size, "#04070a"), image, wash(size, False))
    draw = ImageDraw.Draw(image)
    if size == TALL:
        text(draw, w // 2, h - 421, label, "type", 38, GOLD, w - 150, "mm")
        words = caption.split()
        i = min(range(1, len(words)), key=lambda j: abs(len(" ".join(words[:j])) - len(caption) / 2))
        for row, part in enumerate((words[:i], words[i:])):
            text(draw, w // 2, h - 330 + row * 78, " ".join(part), "copy", 73, IVORY, w - 140, "mm")
        return image
    k = w / 1280
    draw.rectangle((62 * k, 559 * k, 67 * k, 646 * k), fill=GOLD)
    text(draw, 88 * k, 573 * k, label, "type", round(24 * k), GOLD, 1120 * k)
    text(draw, 86 * k, 630 * k, caption, "copy", round(49 * k), IVORY, 1120 * k)
    return image


def title(still, size, end=False):
    """An enamel sign against a soft-focus view of the line."""
    w, h = size
    image = fit(still, size).filter(ImageFilter.GaussianBlur(7 * w / 1280))
    image = Image.blend(image, Image.new("RGB", size, "#090e14"), .42)
    draw = ImageDraw.Draw(image)
    sub = "FROM ROUND 38     /     HOLD THE LEVER" if end else "KALTENBRUNN     /     MONDLICHT"
    if size == TALL:
        x, y, space = 68, 1010, 944
        text(draw, x, y - 84, "CLAUDE ZOMBIES     /     ONE FRONT", "type", 34, GOLD, space)
        draw.rectangle((x, y - 39, x + space, y - 36), fill=GOLD)
        text(draw, x - 3, y + 58, TITLE, "display", 180, IVORY, space)
        draw.rectangle((x, y + 161, x + space, y + 163), fill=GOLD)
        text(draw, x, y + 208, sub, "type", 36, IVORY, space)
        return image
    k = w / 1280
    for y in (292, 427):
        draw.line((189 * k, y * k, 1091 * k, y * k), fill=GOLD, width=round(3 * k))
    text(draw, 640 * k, 248 * k, "CLAUDE ZOMBIES     /     ONE FRONT", "type", round(26 * k), GOLD, 870 * k, "mm")
    text(draw, 640 * k, 367 * k, TITLE, "display", round(104 * k), IVORY, 880 * k, "mm")
    text(draw, 640 * k, 479 * k, sub, "type", round(28 * k), IVORY, 870 * k, "mm")
    return image


def poster(card, most):
    """The opening card at the news gallery's size, as good as `most` bytes allow."""
    image = card.resize((960, 540), Image.Resampling.LANCZOS)
    for quality in range(88, 30, -2):
        data = io.BytesIO()
        image.save(data, format="JPEG", quality=quality, optimize=True)
        if data.tell() <= most:
            return data.getvalue()
    raise ValueError("The Moon line poster exceeds its news allocation")


def frames(src, size):
    card = title(shot(src, *OPEN_STILL), size)
    for n in range(OPEN):
        yield ImageEnhance.Brightness(card).enhance(min(1, (n + 1) / 7))
    white = Image.new("RGB", size, "#f6f6f4")
    for tag, first, count, label, caption, look in CUTS:
        for n in range(count):
            image = fit(shot(src, tag, first + n), size, look)
            if tag == "moon_arrival" and n < 14:   # out of the launch's white
                image = Image.blend(white, image, (n + 1) / 15)
            yield dress(image, size, label, caption)
    closer = title(shot(src, *CLOSE_STILL), size, True)
    for n in range(CLOSE):
        yield ImageEnhance.Brightness(closer).enhance(min(1, (CLOSE - 1 - n) / 12))


def encode(src, size, track, movie, rate, most=None):
    cmd = ["ffmpeg", "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "%dx%d" % size,
           "-r", str(FPS), "-i", "-", "-i", str(track), "-c:v", "libx264", "-profile:v", "high",
           "-preset", "fast", "-threads", "3", "-pix_fmt", "yuv420p", "-crf", "18", "-maxrate", rate,
           "-bufsize", "4500k", "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", str(movie)]
    with sp.Popen(cmd, stdin=sp.PIPE, creationflags=HIDDEN) as enc:
        for image in frames(src, size):
            enc.stdin.write(image.tobytes())
        enc.stdin.close()
        if enc.wait() or (most and movie.stat().st_size > most):
            raise RuntimeError("The Moon line encode or size check failed")
    sp.run(["ffmpeg", "-v", "error", "-xerror", "-i", str(movie), "-f", "null", "-"], creationflags=HIDDEN, check=True)


def render(src, root, extras, poster_bytes):
    film = root / "launcher/media/merge/T-585.mp4"
    cover = root / "launcher/assets/news/merge_T-585.jpg"
    art = poster(title(shot(src, *OPEN_STILL), WIDE), poster_bytes)
    with TemporaryDirectory(dir=film.parent) as tmp:
        track = Path(tmp) / "moon.wav"
        movie = Path(tmp) / "moon.mp4"
        sound(track)
        encode(src, WIDE, track, movie, "3600k", 15_000_000)
        movie.replace(film)
        cover.write_bytes(art)
        print(f"{film} ({film.stat().st_size:,} bytes) and {cover} ({len(art):,} bytes)")
        if extras:
            out = root / "build/trailers/merge"
            out.mkdir(parents=True, exist_ok=True)
            for size, name, rate in ((FULL, "T-585_1080p.mp4", "9000k"), (TALL, "T-585_vertical.mp4", "7500k")):
                encode(src, size, track, out / name, rate)
                print(f"{out / name} ({(out / name).stat().st_size:,} bytes)")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--frames", type=Path, default=Path(".smoke_logs/film"))
    parser.add_argument("--root", type=Path, default=Path("."))
    parser.add_argument("--extras", action="store_true", help="also the 1080p master and the tall cut, in build/")
    parser.add_argument("--poster-bytes", type=int, default=80_000, help="what the news gallery has left for the poster")
    args = parser.parse_args()
    render(args.frames, args.root, args.extras, args.poster_bytes)
