"""T-609: the pixels that flash in a held view (.smoke_logs/flicker/<view>_NN.jpg from probe_flicker.gd).

A pixel's score is the median jump between one frame and the next, in 0..255: a still surface scores 0 to 2, a
fight or a flashing shadow scores high in frame after frame, a snowflake or a wisp of smoke passes once and does not.
Writes <view>_heat.jpg (the frame, dimmed, with what flashes in red) and prints the worst patches.
"""
import glob
import os
import sys

import numpy as np
from PIL import Image

D = ".smoke_logs/flicker/"
views = sys.argv[1:] or sorted({os.path.basename(p)[:-7] for p in glob.glob(D + "*_[0-9][0-9].jpg")})
for v in views:
    f = [np.asarray(Image.open(p).convert("RGB"), dtype=np.int16) for p in sorted(glob.glob(D + v + "_[0-9][0-9].jpg"))]
    s = np.stack(f)
    j = np.abs(np.diff(s, axis=0)).max(3)
    score = np.median(j, 0)
    hot = score > 9
    print("%-9s flashing pixels %6d  (%.3f %%)  mean frame light %s" % (v, hot.sum(), 100 * hot.mean(), [round(float(x.mean()), 1) for x in s[::6]]))
    h, w = hot.shape
    b = 40
    t = hot[:h // b * b, :w // b * b].reshape(h // b, b, w // b, b).sum((1, 3))
    for k in np.argsort(-t, axis=None)[:6]:
        y, x = divmod(int(k), t.shape[1])
        if t[y, x] > 25:
            print("     patch x %d y %d: %d" % (x * b, y * b, t[y, x]))
    im = (s[0] * 0.55).astype(np.uint8)
    im[hot] = [255, 30, 30]
    Image.fromarray(im).save(D + v + "_heat.jpg", quality=88)
