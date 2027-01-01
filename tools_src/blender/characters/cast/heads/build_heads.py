"""T-629: the dead's close-up head maps. build_heads.py <enhanced dir> [id ...]   (run from the repo root)

Each cast character paints its whole body on one 1024 px atlas, so a face is about 310 x 260 px. This takes the head
panel of that atlas (u 0..0.640625, v 0..0.3203125), lays an enhanced close-up of the face (<dir>/hi_<id>.png, made from
the panel's own face crop) back over the exact same features, carries its skin tone out to the sides, and writes
assets/ours/characters/cast/heads/head_<id>.png (2048 x 1024), which gravelight/enemies/cast_zombie.gd gives to the
undead heads only. The living people keep their own atlas.
"""
import io, json, os, struct, sys
import cv2, numpy as np
from PIL import Image

PANEL = (0, 0, 656, 328)          # atlas px
CROP = (128, 28, 528, 328)        # the face crop inside the panel that was enhanced
OUT = (2048, 1024)
IDS = ["soldier", "ganger", "paratrooper", "mp", "villager", "dockworker", "labstaff", "technician", "miner", "miner_b",
       "miner_c", "sailor", "nurse", "villager_f"]
LIVING = {"paratrooper", "mp", "miner_b", "miner_c"}   # their atlas is a living man's
TOP = {"mp": .15, "nurse": .11, "miner_b": .05}   # the hat's edge, where the close-up drew it somewhere else
BARE = {"ganger", "labstaff", "miner_c"}   # no hat: the forehead belongs to the face


def atlas(cid):
    b = open(f"assets/ours/characters/cast/char_{cid}.glb", "rb").read()
    n = struct.unpack("<I", b[12:16])[0]
    j = json.loads(b[20:20 + n])
    v = j["bufferViews"][j["images"][0]["bufferView"]]
    o = 28 + n + v.get("byteOffset", 0)
    return np.asarray(Image.open(io.BytesIO(b[o:o + v["byteLength"]])).convert("RGB"))


def blur(a, s):
    return cv2.GaussianBlur(a, (0, 0), s)


def build(cid, src):
    sx, sy = OUT[0] / 656, OUT[1] / 328
    pan = atlas(cid)[PANEL[1]:PANEL[3], PANEL[0]:PANEL[2]]
    base = cv2.resize(pan, OUT, interpolation=cv2.INTER_LANCZOS4).astype(np.float32)
    x0, y0, x1, y1 = [int(round(v * s)) for v, s in zip(CROP, (sx, sy, sx, sy))]
    w, h = x1 - x0, y1 - y0
    hi = cv2.resize(cv2.imread(f"{src}/hi_{cid}.png")[:, :, ::-1], (w, h), interpolation=cv2.INTER_AREA).astype(np.float32)
    org = base[y0:y1, x0:x1]
    # 1. line the features up: an affine fit on the eyes-nose-mouth window, on edges rather than tone
    g = lambda a: cv2.normalize(blur(cv2.Laplacian(blur(cv2.cvtColor(a.clip(0, 255).astype(np.uint8), cv2.COLOR_RGB2GRAY).astype(np.float32), 5), cv2.CV_32F), 5), None, 0, 1, cv2.NORM_MINMAX)
    win = np.zeros((h, w), np.uint8); win[int(h * .12):int(h * .82), int(w * .22):int(w * .78)] = 255
    M = np.eye(2, 3, dtype=np.float32)
    try:
        cc, M = cv2.findTransformECC(g(org), g(hi), M, cv2.MOTION_AFFINE, (cv2.TERM_CRITERIA_EPS | cv2.TERM_CRITERIA_COUNT, 200, 1e-6), win, 5)
    except cv2.error:
        cc = -1
    if cc > 0 and np.abs(M[:, :2] - np.eye(2)).max() < .08 and np.abs(M[:, 2]).max() < 60:
        hi = cv2.warpAffine(hi, M, (w, h), flags=cv2.INTER_LINEAR | cv2.WARP_INVERSE_MAP, borderMode=cv2.BORDER_REPLICATE)
    # 2. violet belongs to the gravelight, never to skin: bruises go to dull plum-brown, irises to milk, cold blue to ash
    hsv = cv2.cvtColor(hi.clip(0, 255).astype(np.uint8), cv2.COLOR_RGB2HSV).astype(np.float32)
    lum = hi.mean(2, keepdims=True)
    eye = np.zeros((h, w), np.float32)
    for ex in (.345, .665):
        cv2.circle(eye, (int(w * ex), int(h * .26)), int(w * .07), 1., -1)
    eye = blur(eye, 8)
    vio = blur((np.clip((hsv[..., 0] - 126) / 8, 0, 1) * np.clip((172 - hsv[..., 0]) / 8, 0, 1) * np.clip((hsv[..., 1] - 18) / 25, 0, 1)).astype(np.float32), 2)
    blu = blur((np.clip((hsv[..., 0] - 88) / 8, 0, 1) * np.clip((134 - hsv[..., 0]) / 8, 0, 1) * np.clip((hsv[..., 1] - 12) / 25, 0, 1)).astype(np.float32), 2)
    milk = lum * np.array([.97, 1., .98]); plum = lum * np.array([1.16, .92, .90]); ash = lum * np.array([.965, 1.005, 1.03])
    for k, tone in ((np.clip(vio * (1 - eye), 0, 1) * .85, plum), (np.clip(blu * (1 - eye), 0, 1) * .85, ash), (np.clip((vio + blu) * eye, 0, 1) * .9, milk)):
        hi = hi * (1 - k[..., None]) + tone * k[..., None]
    # 3. the face only: an egg round it, narrower at the jaw; the hat's edge comes along, the new background does not
    yy, xx = np.mgrid[0:h, 0:w]; u = (xx / w - .5025); v = yy / h
    half = np.interp(v, [0, .12, .35, .62, .8, .93, 1.], [.20, .235, .262, .250, .222, .185, .15])
    top = TOP.get(cid, .05 if cid in BARE else .02)
    m = np.clip((half - np.abs(u)) / .035, 0, 1) * np.clip((v - top) / .05, 0, 1) * np.clip((.985 - v) / .05, 0, 1)
    m = blur((m * m * (3 - 2 * m)).astype(np.float32), 4)[..., None]
    # 4. its tone runs on into the cheeks, ears and neck: the sides keep their own light and dark, and take the face's
    # colour and overall brightness. Only what is skin-coloured takes it; a hat, a hood or a helmet stays itself.
    skin = (v > .22)[..., None].astype(np.float32)
    wt = np.repeat(m * skin, 3, 2).astype(np.float32)
    big = np.zeros((OUT[1], OUT[0], 1), np.float32); big[y0:y1, x0:x1] = m
    full_hi = base.copy(); full_hi[y0:y1, x0:x1] = hi
    fw = np.zeros_like(base); fw[y0:y1, x0:x1] = wt
    near = blur((full_hi * fw).astype(np.float32), 70); nw = blur(fw, 70)
    mean_hi = (hi * wt).sum((0, 1)) / wt.sum((0, 1)); mean_org = (org * wt).sum((0, 1)) / wt.sum((0, 1))
    tone = (near + mean_hi * .04) / (nw + .04)
    tone = tone / tone.mean(2, keepdims=True)
    lift = np.clip(mean_hi.mean() / mean_org.mean(), .55, 1.25)
    bh = cv2.cvtColor(blur(base, 5).clip(0, 255).astype(np.uint8), cv2.COLOR_RGB2HSV).astype(np.float32)
    uu = np.abs(np.arange(OUT[0]) / OUT[0] - .5); vv = np.arange(OUT[1]) / OUT[1]
    if cid in LIVING:    # a healthy face was reused here: all of its bare skin turns, ears and neck too
        warm = (bh[..., 0] > 3) & (bh[..., 0] < 21) & (bh[..., 1] > 62) & (bh[..., 2] > 48)
        reach = np.clip((vv - (.0 if cid in BARE else .17)) / .06, 0, 1)[:, None, None] * np.ones((1, OUT[0], 1))
        if cid == "paratrooper":    # the helmet net is as warm as skin
            reach = reach * np.maximum(np.clip((.27 - uu) / .03, 0, 1)[None, :, None], np.clip((vv - .68) / .03, 0, 1)[:, None, None])
    else:
        warm = ((bh[..., 0] < 22) | (bh[..., 0] > 165)) & (bh[..., 2] > 55)
        reach = np.clip(1 - (uu - .17) / .11, 0, 1)[None, :, None] * np.clip((vv - .30) / .10, 0, 1)[:, None, None]
    k = blur(warm.astype(np.float32), 10)[..., None] * reach
    side = base.mean(2, keepdims=True) * lift * tone
    out = base * (1 - k) + side * k
    # 5. grain for the stretched sides, so they do not read as blur next to a sharp face
    rng = np.random.default_rng(1944 + IDS.index(cid))
    n = rng.normal(size=(OUT[1], OUT[0])).astype(np.float32)
    tex = (blur(n, 1.2) * 2.6 + blur(rng.normal(size=(OUT[1], OUT[0])).astype(np.float32), 3.5) * 5.)[..., None]
    dark = (base.mean(2, keepdims=True) < 14)
    out = out * np.where(dark, 1, 1 + tex * .045 * (1 - big))
    out[y0:y1, x0:x1] = out[y0:y1, x0:x1] * (1 - m) + hi * m
    d = "assets/ours/characters/cast/heads"; os.makedirs(d, exist_ok=True)
    Image.fromarray(out.clip(0, 255).astype(np.uint8)).save(f"{d}/head_{cid}.png", optimize=True)
    print(f"{cid:12s} fit {cc:.3f} shift {M[0, 2]:+.1f},{M[1, 2]:+.1f} scale {M[0, 0]:.3f},{M[1, 1]:.3f}", flush=True)


if __name__ == "__main__":
    src = sys.argv[1]
    for cid in sys.argv[2:] or IDS:
        if os.path.exists(f"{src}/hi_{cid}.png"):
            build(cid, src)
