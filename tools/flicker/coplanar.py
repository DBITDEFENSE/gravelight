"""T-609: surfaces that lie in one plane and face one way, so the picture flashes between them.

Reads .smoke_logs/flicker/tris.bin and tris.json (gravelight/tools_src/probe_flicker.gd). Every triangle is
sampled on a 5 cm lattice of its own plane; a lattice point covered by two materials within `gap` metres is a fight.
Usage: python tools/flicker/coplanar.py [gap_m] [x0 z0 x1 z1] [--settle]
--settle writes data/gravelight/map00_flush.json (BatchSettle) from the fights inside the map's StaticBatches; the
probe must have run with that file taken away.
"""
import json
import os
import sys
from collections import defaultdict

import numpy as np

STEP = 0.05
SETTLE = "--settle" in sys.argv
sys.argv = [a for a in sys.argv if a != "--settle"]
# who stands proud of whom, inner to outer
RANK = ["snow", "dirt", "brick_cellar", "cellar_stone", "limewash", "plaster", "wainscot_matte", "wainscot", "planks", "floorboards", "shingles", "beam", "iron"]
gap = float(sys.argv[1]) if len(sys.argv) > 1 else 0.0015
rect = [float(a) for a in sys.argv[2:6]] if len(sys.argv) > 5 else None
rows = json.load(open(".smoke_logs/flicker/tris.json"))
tris = np.fromfile(".smoke_logs/flicker/tris.bin", "<f4").reshape(-1, 3, 3).astype(float)
owner = np.repeat(np.arange(len(rows)), [int(r[1]) for r in rows])
ids = {}
mat = np.array([ids.setdefault(r[3], len(ids)) for r in rows])[owner]
n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
area = np.linalg.norm(n, axis=1) / 2
ok = area > 1e-4
if rect:
    c = tris.mean(1)
    ok &= (c[:, 0] > rect[0]) & (c[:, 2] > rect[1]) & (c[:, 0] < rect[2]) & (c[:, 2] < rect[3])
ok &= ~((n[:, 1] > 0.9 * 2 * area) & (tris[:, :, 1].max(1) < 0.4))   # the undersides of what stands on the ground (fronts wind clockwise: their cross product points in)
tris, owner, mat, n, area = tris[ok], owner[ok], mat[ok], n[ok], area[ok]
n = n / (2 * area[:, None])
uniq, inv = np.unique(np.round(n * 50).astype(int), axis=0, return_inverse=True)
inv = inv.ravel()
order = np.argsort(inv, kind="stable")
cuts = np.flatnonzero(np.diff(inv[order])) + 1
found = defaultdict(lambda: [0, None, 1.0, 0.0])
flush = {}
for part in np.split(order, cuts):
    if len(np.unique(mat[part])) < 2:
        continue
    key = uniq[inv[part[0]]]
    nn = key / np.linalg.norm(key)
    u = np.cross(nn, [0, 1, 0] if abs(nn[1]) < .9 else [1, 0, 0])
    u /= np.linalg.norm(u)
    v = np.cross(nn, u)
    A, B, Z, T = [], [], [], []
    for i in part:
        a, b = tris[i] @ u, tris[i] @ v
        ga = np.arange(np.ceil(a.min() / STEP), np.floor(a.max() / STEP) + 1)
        gb = np.arange(np.ceil(b.min() / STEP), np.floor(b.max() / STEP) + 1)
        if len(ga) == 0 or len(gb) == 0 or len(ga) * len(gb) > 6e6:
            continue
        pa, pb = np.meshgrid(ga, gb)
        s = np.array([(a[(k + 1) % 3] - a[k]) * (pb * STEP - b[k]) - (b[(k + 1) % 3] - b[k]) * (pa * STEP - a[k]) for k in range(3)])
        inside = (s >= 0).all(0) | (s <= 0).all(0)
        if not inside.any():
            continue
        qa, qb = pa[inside], pb[inside]
        m = n[i]
        A.append(qa.astype(np.int32)); B.append(qb.astype(np.int32))
        Z.append((tris[i][0] @ m - qa * STEP * (m @ u) - qb * STEP * (m @ v)) / (m @ nn))
        T.append(np.full(len(qa), i))
    if not A:
        continue
    A, B, Z, T = map(np.concatenate, (A, B, Z, T))
    o = np.lexsort((Z, B, A))
    A, B, Z, T = A[o], B[o], Z[o], T[o]
    hit = np.flatnonzero((A[1:] == A[:-1]) & (B[1:] == B[:-1]) & (Z[1:] - Z[:-1] < gap) & (mat[T[1:]] != mat[T[:-1]]))
    for h in hit:
        i, j = T[h], T[h + 1]
        if SETTLE and np.abs(nn).max() > 0.9999 and all(rows[owner[q]][2].startswith("StaticBatches/") for q in (i, j)):
            r = [RANK.index(k) if k in RANK else -1 for k in (rows[owner[q]][3].split("|")[0].replace("lib_", "") for q in (i, j))]
            axis = int(np.abs(nn).argmax())
            if min(r) >= 0 and r[0] != r[1]:
                q = i if r[0] > r[1] else j
                name = rows[owner[q]][3].split("|")[0]
                # (a cross product of a front points into the wall: the face looks the other way)
                f = flush.setdefault((name, axis, -int(np.sign(nn[axis])), round(float(tris[q][0][axis]), 3)), [max(r), 0, tris[q].min(0), tris[q].max(0)])
                f[1] += 1; f[2] = np.minimum(f[2], tris[q].min(0)); f[3] = np.maximum(f[3], tris[q].max(0))
        names = sorted(rows[owner[q]][3].split("|")[0] + " @" + rows[owner[q]][2][-64:] for q in (i, j))
        p = u * A[h] * STEP + v * B[h] * STEP + nn * Z[h]
        e = found[(names[0], names[1], tuple(key), tuple(np.round(p / 3).astype(int)))]
        g = (Z[h + 1] - Z[h]) * 1000
        e[0] += 1
        e[1] = p if e[1] is None else e[1]
        e[2], e[3] = min(e[2], g), max(e[3], g)
out = sorted(found.items(), key=lambda kv: -kv[1][0])
print("fights: %d places, %.2f m2" % (len(out), sum(e[0] for _, e in out) * STEP * STEP))
for (ra, rb, key, _), e in out[:80]:
    print("%.3f m2 at (%.2f %.2f %.2f) n%s gap %.1f-%.1f mm | %s | %s" % (e[0] * STEP * STEP, *e[1], tuple(round(-int(k) / 50, 1) for k in key), e[2], e[3], ra, rb))

pairs = defaultdict(lambda: [0, 0.0, None])
for (ra, rb, key, _), e in out:
    k = tuple(sorted((ra.split(' @')[0] + '@' + ra.split(' @')[1].split('/')[0], rb.split(' @')[0] + '@' + rb.split(' @')[1].split('/')[0])))
    pairs[k][0] += 1; pairs[k][1] += e[0] * STEP * STEP; pairs[k][2] = tuple(round(float(c), 1) for c in e[1])
print('by pair')
for k, v in sorted(pairs.items(), key=lambda kv: -kv[1][1])[:45]:
    print('%7.2f m2 %4d  %s  e.g. %s' % (v[1], v[0], ' | '.join(k), v[2]))
if SETTLE:
    faces = [[k[0], k[1], k[2], round(float(f[2][k[1]]), 4), round(0.0012 * f[0], 4)] + [round(float(c), 3) for c in (*f[2], *f[3])]
             for k, f in sorted(flush.items()) if f[1] * STEP * STEP > 0.02]
    with open("data/gravelight/map00_flush.json", "w", encoding="utf-8", newline="\n") as o:
        o.write('{\n  "_doc": "T-609: faces of the Crossroads map laid flush with the one behind them (gravelight/world/batch_settle.gd). Written by tools/flicker/coplanar.py --settle.",\n  "faces": [\n    '
                + ",\n    ".join(json.dumps(f) for f in faces) + "\n  ]\n}\n")
    print("settle:", len(faces), "faces")
