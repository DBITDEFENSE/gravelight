"""T-589, the flight to the Moon: the film the Moon line plays out of its launch's white.
Run it from the repo root:  python tools/trailer/moon_flight.py

Source: assets/user_supplied/cutscenes/moon_flight/shot_01.mp4, shot_02.mp4, shot_03.mp4 (not in git; what they
are and how they were made is in assets/video/cutscenes/SOURCE.txt): three five-second shots, 1920x1080, 24 fps,
silent, made with Higgsfield from three keyframes that were drawn from the game's own pictures of the Express.

Writes assets/video/cutscenes/moon_flight.ogv (Ogg Theora, 1920x1080, 24 fps, with its sound), the clip
gravelight/world/front_moon_line.gd plays, and build/trailers/moon_flight/moon_flight.mp4, the same cut to look at.

The cut: above the cloud, the crossing, the run in at the landing dome, with half-second dissolves, in from white
and out to black. Its length is SECONDS, which must be "seconds" of moon.flight in data/gravelight/front_express.json.
The second shot came out brown where the others are red: its reds are turned back toward the train's own paint.

The sound is the game's own (the boosters' roar, the pad, the ore cart's rumble, the dome's lights) under an
original pad and four bells, the Moon motif of the launcher's film (tools/trailer/moon_line.py).

Theora is written by the encoder tools/cinema/archive_reel.py picks: on Windows that is WSL's ffmpeg, because the
Windows builds' libtheora writes streams no decoder accepts. The game's own decoder plays its output as it is.
"""
from pathlib import Path
import subprocess as sp
import sys

import numpy as np
from scipy import signal
from scipy.io import wavfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools" / "cinema"))
import archive_reel as reel  # noqa: E402

SRC = ROOT / "assets" / "user_supplied" / "cutscenes" / "moon_flight"
OUT = ROOT / "assets" / "video" / "cutscenes" / "moon_flight.ogv"
LOOK = ROOT / "build" / "trailers" / "moon_flight" / "moon_flight.mp4"
SFX = ROOT / "gravelight" / "audio" / "sfx"
FPS, SR = 24, 48000
SIZE = (1920, 1080)
# file, first second used, last second used
SHOTS = (("shot_01.mp4", 0.0, 4.4), ("shot_02.mp4", 0.2, 4.8), ("shot_03.mp4", 0.0, 5.0))
MIX = 0.5       # a dissolve
IN, BLACK = 0.6, 0.7
SECONDS = sum(b - a for _, a, b in SHOTS) - MIX * (len(SHOTS) - 1)
# the second shot's paint: in its reds, green and blue are taken down (more magenta, more yellow, a little black),
# which turns the brown back to the oxblood of the other two and leaves the cream, the Moon and the Earth alone
PAINT = {1: "selectivecolor=reds=0 0.9 0.45 0.1"}
HIDDEN = getattr(sp, "CREATE_NO_WINDOW", 0)


def graph():
    """The picture: each shot cut to its part, dissolved into the next, in from white and out to black."""
    parts, at = [], 0.0
    for i, (_, a, b) in enumerate(SHOTS):
        paint = PAINT.get(i, "")
        parts.append("[%d:v]trim=%g:%g,setpts=PTS-STARTPTS,fps=%d,scale=%d:%d:flags=lanczos,%sformat=yuv420p[s%d]"
                     % (i, a, b, FPS, SIZE[0], SIZE[1], paint + "," if paint else "", i))
    last, at = "s0", SHOTS[0][2] - SHOTS[0][1]
    for i in range(1, len(SHOTS)):
        parts.append("[%s][s%d]xfade=transition=fade:duration=%g:offset=%g[x%d]" % (last, i, MIX, at - MIX, i))
        last, at = "x%d" % i, at + SHOTS[i][2] - SHOTS[i][1] - MIX
    parts.append("[%s]fade=t=in:st=0:d=%g:color=white,fade=t=out:st=%g:d=%g,format=yuv420p,split=2[v1][v2]"
                 % (last, IN, SECONDS - BLACK, BLACK))
    return ";".join(parts)


def sound(path):
    """The boosters carry over from the launch and die away into space; a pad and four bells for the crossing,
    some 8 dB under the rest (space is still); the boosters again, the dust and the dome's lights for the run in.
    Peak well under full: the clip plays on the master bus beside the game's own sounds."""
    count = int(round(SR * SECONDS))
    mix = np.zeros((count, 2))

    def add(at, samples, gain, pan=0.0):
        start = int(at * SR)
        clip = samples[:max(0, count - start)] * gain
        mix[start:start + len(clip)] += clip[:, None] * np.sqrt([1 - pan, 1 + pan])

    def fx(name, seconds, loop=False):
        cmd = ["ffmpeg", "-v", "error"] + (["-stream_loop", "-1"] if loop else []) + [
            "-i", str(SFX / name), "-t", str(seconds), "-ar", str(SR), "-ac", "1", "-f", "f32le", "-"]
        x = np.frombuffer(sp.check_output(cmd, creationflags=HIDDEN), dtype="<f4").astype(np.float64)
        return x / max(.001, abs(x).max())

    def shape(samples, points):
        xs, ys = zip(*points)
        return samples * np.interp(np.arange(len(samples)) / SR, xs, ys)

    def low(samples, cut):
        b, a = signal.butter(2, cut / (SR / 2))
        return signal.lfilter(b, a, samples)

    def hz(note):
        return 440 * 2 ** ((note - 69) / 12)

    def bell(root, decay):
        t = np.arange(2 * SR) / SR
        w = 2 * np.pi * root * t
        return (np.sin(w) + .38 * np.sin(2.03 * w) + .2 * np.sin(4.19 * w)) * np.exp(-decay * t) * (1 - np.exp(-140 * t))

    cross = SHOTS[0][2] - SHOTS[0][1] - MIX          # the crossing comes in here
    dome = SECONDS - (SHOTS[2][2] - SHOTS[2][1])     # and the Moon's ground here
    roar = fx("world/m4d_vent_roar.wav", SECONDS, True)
    # above the cloud at full burn, a murmur in space, full again over the Moon
    add(0, shape(roar, ((0, .30), (cross - .3, .24), (cross + .7, .0), (dome - .1, .0), (dome + .4, .27), (SECONDS - 1.0, .30),
                        (SECONDS - .3, .08), (SECONDS, 0))), 1.0)
    add(0, shape(low(roar, 260), ((0, 0), (cross, 0), (cross + .8, .035), (dome - .3, .03), (dome + .3, 0), (SECONDS, 0))), 1.0)
    held = np.arange(int((dome - cross + 1.0) * SR)) / SR
    for note, pan in ((50, -.2), (57, .2)):
        pad = sum(np.sin(2 * np.pi * hz(note) * k * held) / k ** 1.5 for k in (1, 2, 3))
        add(cross, pad * np.sin(np.pi * held / held[-1]) ** 1.2, .026, pan)
    for i, (note, pan) in enumerate(((74, -.3), (81, .3), (78, 0), (86, .2))):
        add(cross + .9 + i * .85, bell(hz(note), 2.2), .055, pan)
    add(dome + .05, fx("world/m4d_pad_launch.wav", 2.6), .26)
    rumble = low(fx("world/traps/ore_cart_rumble_01.wav", SECONDS - dome, True), 420)
    add(dome + .2, shape(rumble, ((0, 0), (.5, .20), (SECONDS - dome - 1.1, .22), (SECONDS - dome - .3, 0))), 1.0, -.15)
    add(SECONDS - 1.5, fx("world/m4d_dome_lights.wav", 1.5), .24)
    beat = np.arange(SR) / SR
    add(SECONDS - .75, np.sin(2 * np.pi * 44 * beat + 10 * (1 - np.exp(-30 * beat))) * np.exp(-7 * beat), .30)
    tail = int(.45 * SR)
    mix[-tail:] *= np.linspace(1, 0, tail)[:, None] ** 1.3
    pcm = np.tanh(mix * 1.4)
    wavfile.write(path, SR, (pcm * (20500 / abs(pcm).max())).astype("<i2"))


def main():
    shots = [SRC / name for name, _, _ in SHOTS]
    missing = [str(p) for p in shots if not p.exists()]
    if missing:
        raise SystemExit("moon_flight: missing " + ", ".join(missing))
    if not reel.encoder():
        raise SystemExit("moon_flight: no working Theora encoder (see tools/cinema/archive_reel.py encoder())")
    OUT.parent.mkdir(parents=True, exist_ok=True)
    LOOK.parent.mkdir(parents=True, exist_ok=True)
    work = LOOK.parent / "work"   # kept: WSL's ffmpeg holds its folder a moment longer than it runs
    work.mkdir(exist_ok=True)
    wav = str(work / "sound.wav")
    sound(wav)
    args = []
    for p in shots:
        args += ["-i", str(p)]
    args += ["-i", wav, "--out",
             "-map", "[v1]", "-map", "%d:a" % len(shots)] + reel.theora(bitrate="8M") + [
             "-c:a", "libvorbis", "-q:a", "5", "-r", str(FPS), "-t", "%.4f" % SECONDS] + reel.out_flags(True) + [str(OUT),
             "-map", "[v2]", "-map", "%d:a" % len(shots), "-c:v", "libx264", "-preset", "slow", "-crf", "17",
             "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "192k", "-r", str(FPS), "-t", "%.4f" % SECONDS,
             "-movflags", "+faststart", str(LOOK)]
    reel.run_ff(args, str(work), graph())
    check = sp.run([reel.ffmpeg(), "-v", "error", "-nostdin", "-i", str(OUT), "-f", "null", "-"], capture_output=True,
                   text=True, creationflags=HIDDEN)
    if check.returncode != 0 or check.stderr.strip():
        raise SystemExit("moon_flight: the clip does not decode cleanly:\n" + check.stderr[-2000:])
    frames = sp.run([reel.ffprobe(), "-v", "error", "-count_frames", "-select_streams", "v", "-show_entries",
                     "stream=nb_read_frames", "-of", "csv=p=0", str(OUT)], capture_output=True, text=True,
                    creationflags=HIDDEN).stdout.strip()
    print("moon_flight: %.1f s, %s frames, %.1f MB (%s), with %s" % (
        SECONDS, frames, OUT.stat().st_size / 1e6, OUT.relative_to(ROOT).as_posix(), reel.encoder_name()))


if __name__ == "__main__":
    main()
