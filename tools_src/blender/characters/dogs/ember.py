"""The Hoellenhund's fire: where it shows through the burnt coat (the wounds and between the ribs), from the dead dog's
own colour map. python3 ember.py  (after build_dogs.py; writes totenhund_ember.png)"""
import os, numpy as np, cv2
D = os.path.join(os.path.dirname(__file__), *[".."] * 4, "assets/ours/characters/dogs/totenhund/textures")
N = 1024
RIBS = [(0.045, 0.705, 0.145, 0.83), (0.385, 0.865, 0.495, 0.965)]   # u0, v0, u1, v1 of the two flanks on the map
a = cv2.resize(cv2.imread(os.path.join(D, "totenhund_albedo.png"))[..., :3], (N, N), interpolation=cv2.INTER_AREA).astype(np.float32) / 255
b, g, r = a[..., 0], a[..., 1], a[..., 2]
lum = a.mean(2)
step = lambda x, lo, hi: np.clip((x - lo) / (hi - lo), 0, 1)
wound = step(r - np.maximum(g, b) * 1.35, 0.015, 0.06) * step(0.42 - lum, 0.0, 0.12)
low = cv2.GaussianBlur(lum, (0, 0), 1.6)
gap = step(cv2.GaussianBlur(lum, (0, 0), 9) - low, 0.008, 0.034)
where = np.zeros((N, N), np.float32)
for u0, v0, u1, v1 in RIBS:
    cv2.ellipse(where, (int((u0 + u1) / 2 * N), int((v0 + v1) / 2 * N)), (int((u1 - u0) / 2 * N), int((v1 - v0) / 2 * N)), 0, 0, 360, 1.0, -1)
where = cv2.GaussianBlur(where, (0, 0), 9) * cv2.erode((lum > 0.03).astype(np.float32), np.ones((15, 15)))
m = np.maximum(cv2.GaussianBlur(wound, (0, 0), 1.0), gap * where)
m = np.clip(m + 0.35 * cv2.GaussianBlur(m, (0, 0), 5), 0, 1)
cv2.imwrite(os.path.join(D, "totenhund_ember.png"), (m * 255).astype(np.uint8))
print("ember", m.mean())
