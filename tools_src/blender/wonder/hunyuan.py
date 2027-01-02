"""The wonder weapons from Hunyuan 3D v3.1 (T-646): a raw 500,000-triangle result made into the game's model.

    blender -b --factory-startup -P tools_src/blender/wonder/hunyuan.py -- --id ashlight --raw <raw.glb> --views <folder>
        --pylib <folder with xatlas and cv2> --out assets/ours/wonder/ashlight [--work <folder>] [--tris 26000] [--fast]

The raw model was generated from five photoreal views of our own gun (gravelight/tools_src/wonder_sheet.gd draws the
blueprint, an image model paints it, Hunyuan 3D makes the solid), so it lies over the old model almost exactly:

  1. fit     the raw mesh is turned into the game's frame and laid over the old model (a trimmed nearest-surface fit,
             each axis with its own scale), so the sights, the hands and every pivot in model_fit.json stay true;
  2. parts   the moving parts (the crank, the bell, the magazine...) are cut out of it where the old part was, and the
             cut is closed on both sides; glass, fluid, light and the needles stay the old geometry, because the game
             drives them with its own shaders;
  3. low     every part is decimated, unwrapped (xatlas) into one atlas;
  4. bake    the raw surface (normals, colour, metal, roughness, occlusion) goes into the atlas;
  5. paint   the photoreal views are projected back on, lined up by optical flow: their grain, scratches, dirt and
             edge wear as a ratio on the colour (never their lighting), and their hue;
  6. write   albedo / normal / ORM 2048 and model.glb, the parts as named nodes, the live surfaces with their names.
"""
import argparse, json, math, os, struct, sys, shutil, tempfile, time
import bpy, bmesh
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
LIVE = {"glass", "fluid", "glow", "coil_glow", "emitter", "arc", "runes", "halo", "orb"}

# cut: moving parts taken out of the raw solid, {part: reach in metres}; cylinder: one of them by a round cut along the
# barrel, (x, y, radius, from z, to z); keep: old parts kept whole with their old
# paint; hide: old parts the blueprint left out (no part of the fit); dials: gauges (the face's centre in the game's
# frame, the radius over the bezel, the side it looks to) that stay the old geometry, under the old needle;
# sink: boxes (low corner, high corner) in which the raw solid is pressed down to the box's floor; graft: boxes whose old
# geometry is put in, and how far it is moved (the eye looks through these: a sight is narrow or open); old_instead: a part cut out and thrown away because the raw solid only hints at it; wrap: an old part laid onto a new one's skin.
CFG = {
    "ashlight": {"cut": {"Mag": 0.006}, "cylinder": {"Mag": (0, 0.0745, 0.0142, -0.078, 0.05)}, "keep": ["Needle", "Halo"], "hide": ["Halo", "Needle"], "dials": [(-0.0226, 0.03, -0.058, 0.0115, -1)],
                 "sink": [((-0.014, 0.0665, -0.306), (0.014, 0.12, -0.278)), ((-0.0055, 0.0892, 0.018), (0.0055, 0.12, 0.036)), ((-0.01, 0.0885, -0.096), (0.01, 0.12, -0.074))], "graft": [((-0.008, 0.062, -0.304), (0.008, 0.12, -0.28), (0, -0.002, 0))]},
    "totenglocke": {"cut": {"Bell": 0.012, "Crank": 0.016, "Hammer": 0.008}, "keep": ["Runes", "Pawl"], "hide": ["Runes"], "wrap": {"Runes": "Bell"}},
    "elmsfeuer": {"cut": {"Crank": 0.007}, "old_instead": ["Crank"], "keep": ["Dial", "Arc", "Orb", "Crank"], "hide": ["Arc", "Orb", "Dial"], "dials": [(-0.033, 0.06, -0.08, 0.0155, -1)], "graft": [((-0.008, 0.088, -0.412), (0.008, 0.12, -0.388))]},
    "lodestone": {"cut": {"Cradle": 0.012, "Coil": 0.006, "Yoke": 0.008, "Grip_L": 0.006, "Grip_R": 0.006}, "keep": ["Sphere", "Corona"], "hide": ["Sphere", "Corona"]},
    "undertow": {"cut": {"Harpoon": 0.006, "Pump": 0.006, "Trigger": 0.004, "Gauge": 0.006}, "keep": ["Chain", "Needle", "Glow"], "hide": ["Chain", "Needle", "Glow"], "dials": [], "wrap": {"Glow": "Body"}},
    "moon_sickle": {"cut": {"Mag": 0.006}, "keep": ["Rocket"], "hide": ["Rocket"],
                    "sink": [((-0.012, 0.0455, -0.404), (0.012, 0.12, -0.366))], "graft": [((-0.007, 0.028, -0.398), (0.007, 0.12, -0.372))]},
    "suncatcher": {"cut": {"Dial": 0.01, "Mag": 0.006}, "keep": [], "hide": [], 
                   "sink": [((-0.024, 0.0772, 0.074), (0.024, 0.125, 0.112)), ((-0.016, 0.0715, -0.55), (0.016, 0.125, -0.516))],
                   "graft": [((-0.03, 0.074, 0.07), (0.03, 0.125, 0.112)), ((-0.007, 0.06, -0.541), (0.007, 0.125, -0.519))]},
}


def log(*a):
    print("[hy]", *a, flush=True)


def args():
    p = argparse.ArgumentParser()
    for n in ("id", "raw", "views", "pylib", "out", "old", "dump", "work"):
        p.add_argument("--" + n, default="")
    p.add_argument("--tris", type=int, default=26000)
    p.add_argument("--tex", type=int, default=2048)
    p.add_argument("--fast", action="store_true")
    p.add_argument("--stage", default="all")
    return p.parse_args(sys.argv[sys.argv.index("--") + 1:])


A = args()
if A.pylib:
    sys.path.insert(0, os.path.abspath(A.pylib))
import cv2
import xatlas

ID = A.id
C = CFG[ID]
SS = A.tex if A.fast else A.tex * 2          # the bake's size: halved at the end
WORK = os.path.abspath(A.work or tempfile.mkdtemp(prefix="hy_"))
os.makedirs(WORK, exist_ok=True)


# ------------------------------------------------------------------------------------------------ small things

def to_blender(v):
    """Game frame (-Z forward, +Y up) -> Blender (Z up)."""
    v = np.asarray(v, float)
    return np.stack([v[:, 0], -v[:, 2], v[:, 1]], 1)


def arrays(ob):
    me = ob.data
    me.calc_loop_triangles()
    v = np.empty(len(me.vertices) * 3, "f"); me.vertices.foreach_get("co", v)
    t = np.empty(len(me.loop_triangles) * 3, "i"); me.loop_triangles.foreach_get("vertices", t)
    return v.reshape(-1, 3).astype(float), t.reshape(-1, 3)


def new_mesh(name, v, f, uv=None):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(p) for p in v], [], [tuple(int(i) for i in t) for t in f])
    if uv is not None:
        l = me.uv_layers.new(name="UVMap")
        l.data.foreach_set("uv", np.asarray(uv, "f").ravel())
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def only(ob, *more):
    bpy.ops.object.select_all(action="DESELECT")
    for o in (ob,) + more:
        o.select_set(True)
    bpy.context.view_layer.objects.active = ob


def smooth(ob, angle=40.0):
    me = ob.data
    me.polygons.foreach_set("use_smooth", np.ones(len(me.polygons), bool))
    me.set_sharp_from_angle(angle=math.radians(angle))


# ------------------------------------------------------------------------------------------------ the old model

def old_parts():
    """{part: [(kind, object)]}: kind "solid" or a live material's name, in Blender's frame."""
    out = {}
    if A.dump:
        d = json.load(open(A.dump))
        for k, s in enumerate(d["surfaces"]):
            kind = s["kind"]
            kind = {"glow_ice": "glow", "glow_gold": "glow", "glow_violet": "glow", "mirror": "solid"}.get(kind, kind)
            ob = new_mesh("old_%s_%d" % (s["part"], k), to_blender(s["v"]), np.array(s["i"]).reshape(-1, 3)[:, ::-1])
            ob["tint"] = s["color"]
            ob["mirror"] = s["kind"] == "mirror"
            out.setdefault(s["part"], []).append((kind, ob))
        return out
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=A.old)
    for ob in [o for o in bpy.data.objects if o not in before]:
        if ob.type != "MESH":
            continue
        part = ob.name.split(".")[0]
        ob.data.transform(ob.matrix_world); ob.matrix_world = Matrix()
        ob.parent = None
        mats = [m.name.split(".")[0] if m else "" for m in ob.data.materials]
        for mi, mn in enumerate(mats):
            bm = bmesh.new(); bm.from_mesh(ob.data)
            bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index != mi], context="FACES")
            me = bpy.data.meshes.new("old_%s_%s" % (part, mn)); bm.to_mesh(me); bm.free()
            me.materials.append(ob.data.materials[mi])
            me.polygons.foreach_set("material_index", np.zeros(len(me.polygons), "i"))
            o2 = bpy.data.objects.new(me.name, me); bpy.context.scene.collection.objects.link(o2)
            out.setdefault(part, []).append((mn if mn in LIVE else "solid", o2))
        bpy.data.objects.remove(ob, do_unlink=True)
    return out


def raw_model():
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=A.raw)
    ms = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
    ob = ms[0]
    if len(ms) > 1:
        only(ob, *ms[1:]); bpy.ops.object.join()
    ob.data.transform(Matrix.Rotation(-math.pi / 2, 4, "Z") @ ob.matrix_world)   # its muzzle -X -> Blender +Y
    ob.matrix_world = Matrix(); ob.parent = None
    for o in [o for o in bpy.data.objects if o not in before and o != ob]:
        bpy.data.objects.remove(o, do_unlink=True)
    ob.name = "raw"
    bm = bmesh.new(); bm.from_mesh(ob.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    bm.to_mesh(ob.data); bm.free()
    return ob


def fit(raw, old):
    """Lay the raw solid over the old one. Returns the residual."""
    vs, fs, n = [], [], 0
    for part, items in old.items():
        if part in C["hide"]:
            continue
        for kind, ob in items:
            if kind != "solid":
                continue
            v, f = arrays(ob); vs.append(v); fs.append(f + n); n += len(v)
    ov, of = np.concatenate(vs), np.concatenate(fs)
    bvh = BVHTree.FromPolygons([tuple(p) for p in ov], [tuple(int(i) for i in t) for t in of])
    rv, rf = arrays(raw)
    lo, hi, rlo, rhi = ov.min(0), ov.max(0), rv.min(0), rv.max(0)
    s0 = (hi[1] - lo[1]) / (rhi[1] - rlo[1])
    # the views were cut to the old gun's own bounds, so the raw solid's box is that box: each axis by its box, then
    # a few rounds of sliding (never scaling: a nearest-surface fit would shrink it)
    S = np.clip((hi - lo) / (rhi - rlo), s0 * 0.9, s0 * 1.1)
    T = (lo + hi) / 2 - S * (rlo + rhi) / 2
    T0 = T.copy()
    rng = np.random.default_rng(1)
    pick = rv[rng.choice(len(rv), min(9000, len(rv)), False)]
    for it in range(12):
        p = pick * S + T
        q = np.empty_like(p); d = np.empty(len(p))
        for i, x in enumerate(p):
            r = bvh.find_nearest(Vector(x)); q[i] = r[0]; d[i] = r[3]
        ok = d < np.quantile(d, 0.7)
        T = T0 + np.clip(T + (q[ok] - p[ok]).mean(0) - T0, -0.006, 0.006)
    log("fit scale", (S / s0).round(4), "slid mm", ((T - T0) * 1000).round(2), "residual mm p50/p72/p90", (np.quantile(d, [0.5, 0.72, 0.9]) * 1000).round(2))
    raw.data.transform(Matrix.Translation(Vector(T)) @ Matrix.Diagonal((*S, 1)))
    raw.data.update()
    bend(raw, ov, of)
    sink_dials(raw)
    for a, b in C.get("sink", []):
        v, _ = arrays(raw); lo_, hi_ = np.sort(to_blender([a, b]), 0)
        hit = ((v[:, :2] > lo_[:2]) & (v[:, :2] < hi_[:2])).all(1) & (v[:, 2] > lo_[2]) & (v[:, 2] < hi_[2])
        v[hit, 2] = lo_[2]
        raw.data.vertices.foreach_set("co", v.astype("f").ravel()); raw.data.update(); log("sunk", int(hit.sum()), "verts")
    return ov, of


class Lattice:
    """A smooth displacement over the gun's box: values on a coarse grid, blended in between."""
    def __init__(self, lo, hi, n):
        self.lo = lo - 0.02; self.hi = hi + 0.02; self.n = np.array(n); self.g = np.zeros((*n, 3))

    def weights(self, p):
        u = np.clip((p - self.lo) / (self.hi - self.lo), 0, 1) * (self.n - 1)
        i0 = np.minimum(u.astype(int), self.n - 2); f = u - i0
        idx, w = [], []
        for c in range(8):
            o = np.array([(c >> k) & 1 for k in range(3)])
            j = i0 + o
            idx.append(j[:, 0] * self.n[1] * self.n[2] + j[:, 1] * self.n[2] + j[:, 2])
            w.append(np.prod(np.where(o, f, 1 - f), 1))
        return np.stack(idx, 1), np.stack(w, 1)

    def at(self, p):
        i, w = self.weights(p)
        return (self.g.reshape(-1, 3)[i] * w[..., None]).sum(1)

    def solve(self, p, d, w, stiff):
        N = int(np.prod(self.n)); i, k = self.weights(p)
        M = np.zeros((N, N)); B = np.zeros((N, 3))
        for a in range(8):
            np.add.at(B, i[:, a], (k[:, a] * w)[:, None] * d)
            for b in range(8):
                np.add.at(M, (i[:, a], i[:, b]), k[:, a] * k[:, b] * w)
        scale = w.sum() / N
        ids = np.arange(N).reshape(self.n)
        for ax in range(3):          # neighbours move alike, and bends stay gentle
            a = np.take(ids, range(0, self.n[ax] - 1), ax).ravel(); b = np.take(ids, range(1, self.n[ax]), ax).ravel()
            c = stiff * scale
            np.add.at(M, (a, a), c); np.add.at(M, (b, b), c); np.add.at(M, (a, b), -c); np.add.at(M, (b, a), -c)
        M[np.arange(N), np.arange(N)] += 0.01 * scale
        self.g = np.linalg.solve(M, B).reshape(*self.n, 3)


def sample(v, f, n, rng):
    a, b, c = v[f[:, 0]], v[f[:, 1]], v[f[:, 2]]
    cr = np.cross(b - a, c - a); ar = np.linalg.norm(cr, axis=1)
    i = rng.choice(len(f), n, p=ar / ar.sum()); r = rng.random((n, 2)); q = np.sqrt(r[:, :1]); r2 = r[:, 1:]
    return a[i] * (1 - q) + b[i] * q * (1 - r2) + c[i] * q * r2, cr[i] / np.maximum(ar[i], 1e-12)[:, None]


def bend(raw, ov, of):
    """The raw solid is a few millimetres off here and there (the model guesses depth and proportion). A soft lattice
    pulls every feature onto its place on the old gun, from both sides: each surface looks for the other's."""
    low = raw.copy(); low.data = raw.data.copy(); bpy.context.scene.collection.objects.link(low)
    m = low.modifiers.new("d", "DECIMATE"); m.ratio = 40000 / len(low.data.polygons); only(low); bpy.ops.object.modifier_apply(modifier="d")
    lv, lf = arrays(low); bpy.data.objects.remove(low, do_unlink=True)
    rng = np.random.default_rng(2)
    L = (ov.max(0) - ov.min(0))
    old_bvh = BVHTree.FromPolygons([tuple(p) for p in ov], [tuple(int(i) for i in t) for t in of])
    full = np.zeros_like(lv)
    stages = [((3, 6, 3), 0.018, 3.0, 8), ((4, 11, 5), 0.011, 1.2, 9), ((5, 18, 8), 0.007, 0.6, 10)]
    marks = dial_marks(raw)
    rv, _ = arrays(raw)
    for n, reach, stiff, rounds in stages:
        lat = Lattice(ov.min(0), ov.max(0), n)
        base = lv.copy()
        for it in range(rounds):
            cur = base + lat.at(base)
            a, an = sample(cur, lf, 9000, rng)
            src0, dst, wt = [], [], []
            # new -> old. The lattice lives in the space before this stage's move: undo it by one fixed-point step
            inv = lambda x: x - lat.at(x - lat.at(x))
            for x, nx in zip(a, an):
                r = old_bvh.find_nearest(Vector(x), reach)
                if r[0] is None: continue
                c = abs(r[1].dot(Vector(nx)))
                if c < 0.5: continue
                src0.append(x); dst.append(tuple(r[0])); wt.append(c / (1 + (r[3] / (reach * 0.4)) ** 2))
            cb = BVHTree.FromPolygons([tuple(p) for p in cur], [tuple(int(i) for i in t) for t in lf])
            b, bn = sample(ov, of, 9000, rng)
            for x, nx in zip(b, bn):
                r = cb.find_nearest(Vector(x), reach)
                if r[0] is None: continue
                c = abs(r[1].dot(Vector(nx)))
                if c < 0.5: continue
                src0.append(tuple(r[0])); dst.append(tuple(x)); wt.append(c / (1 + (r[3] / (reach * 0.4)) ** 2))
            S0 = np.array(src0); D0 = np.array(dst); p0 = inv(S0); d0 = D0 - p0; wt = np.array(wt)
            for (vi, _m), (x, y, z, r, side) in zip(marks, C.get("dials", [])):
                q0 = rv[vi][:: max(1, len(vi) // 300)]; c = to_blender([(x, y, z)])[0]
                mid = np.median(rv[vi], 0); go = np.array([0, c[1] - mid[1], c[2] - mid[2]])
                far = np.hypot(p0[:, 1] - mid[1], p0[:, 2] - mid[2]) < r * 1.6     # the plain surface round it does not hold it back
                wt = np.where(far & ((p0[:, 0] - c[0]) * side > -0.012), wt * 0.05, wt)
                p0 = np.concatenate([p0, q0]); d0 = np.concatenate([d0, np.repeat(go[None], len(q0), 0)]); wt = np.concatenate([wt, np.full(len(q0), 1.5)])
            lat.solve(p0, d0, wt, stiff)
        lv = base + lat.at(base)
        rv = rv + lat.at(rv)
        e = np.linalg.norm(D0 - S0, axis=1) * 1000
        log("bend", n, "pairs", len(e), "mm p50/p90", np.quantile(e, [0.5, 0.9]).round(2), "most moved mm", round(float(np.linalg.norm(lat.g, axis=-1).max() * 1000), 1))
    raw.data.vertices.foreach_set("co", rv.astype("f").ravel()); raw.data.update()


def vertex_colours(ob):
    """The raw model's colour at each vertex (linear)."""
    im = tex_of(ob.data.materials[0])[0]; w, h = im.size
    a = np.empty(w * h * 4, "f"); im.pixels.foreach_get(a); a = a.reshape(h, w, 4)[..., :3]
    me = ob.data
    uv = np.empty(len(me.loops) * 2, "f"); me.uv_layers[0].data.foreach_get("uv", uv); uv = uv.reshape(-1, 2) % 1.0
    vi = np.empty(len(me.loops), "i"); me.loops.foreach_get("vertex_index", vi)
    out = np.zeros((len(me.vertices), 3), "f")
    out[vi] = a[np.minimum((uv[:, 1] * h).astype(int), h - 1), np.minimum((uv[:, 0] * w).astype(int), w - 1)]
    return out


def dial_marks(raw):
    """Where the raw solid put each gauge (its pale face), as [(the vertices there, how far they have to go)]."""
    if not C.get("dials"): return []
    v, _ = arrays(raw); col = vertex_colours(raw); out = []
    for x, y, z, r, side in C["dials"]:
        c = to_blender([(x, y, z)])[0]
        near = (np.hypot(v[:, 1] - c[1], v[:, 2] - c[2]) < 0.026) & ((v[:, 0] - c[0]) * side > -0.008)
        mx, mn = col.max(1), col.min(1)
        pale = near & (mx > 0.16) & (mn > 0.66 * mx)
        if pale.sum() < 60:
            log("gauge face not found", int(pale.sum())); continue
        m = np.median(v[pale], 0); d = np.array([0, c[1] - m[1], c[2] - m[2]])
        hit = near & (np.hypot(v[:, 1] - m[1], v[:, 2] - m[2]) < r)
        log("gauge", int(pale.sum()), "pale verts, off by mm", (d * 1000).round(1))
        out.append((np.nonzero(hit)[0], m))
    return out


def sink_dials(raw):
    """Under an old gauge the raw solid's own steps back: the old one is laid on top."""
    for x, y, z, r, side in C.get("dials", []):
        v, _ = arrays(raw); c = to_blender([(x, y, z)])[0]
        rad = np.hypot(v[:, 1] - c[1], v[:, 2] - c[2])
        out = (v[:, 0] - c[0]) * side
        hit = (rad < r * 1.25) & (out > -0.0045) & (out < 0.02)
        k = np.clip((r * 1.25 - rad[hit]) / (r * 0.3), 0, 1)
        v[hit, 0] -= side * (out[hit] + 0.0045) * k
        raw.data.vertices.foreach_set("co", v.astype("f").ravel()); raw.data.update()


def grafts(old):
    """The old sights, where the raw solid's are closed or missing."""
    res = []
    for a, b, *by in C.get("graft", []):
        lo_, hi_ = np.sort(to_blender([a, b]), 0)
        for kind, ob in old["Body"]:
            if kind != "solid": continue
            bm = bmesh.new(); bm.from_mesh(ob.data)
            away = [f for f in bm.faces if not all(lo_[k] < f.calc_center_median()[k] < hi_[k] for k in range(3))]
            bmesh.ops.delete(bm, geom=away, context="FACES")
            if by: bmesh.ops.translate(bm, verts=bm.verts, vec=Vector(to_blender([by[0]])[0]))      # a sight may sit lower than it did
            me = bpy.data.meshes.new("old_sight"); bm.to_mesh(me); bm.free()
            if not len(me.polygons): continue
            if ob.data.materials: me.materials.append(ob.data.materials[0])
            o = bpy.data.objects.new("old_sight", me); bpy.context.scene.collection.objects.link(o)
            if "tint" in ob: o["tint"] = list(ob["tint"])
            res.append(o); log("sight kept,", len(me.polygons), "faces")
    return res


def old_dials(old):
    """The old gauges (bezel and face) as objects of their own, out of the part that carried them."""
    res = []
    for x, y, z, r, side in C.get("dials", []):
        c = to_blender([(x, y, z)])[0]
        for kind, ob in old["Body"]:
            if kind != "solid": continue
            bm = bmesh.new(); bm.from_mesh(ob.data)
            away = []
            for f in bm.faces:
                m = f.calc_center_median()
                if math.hypot(m.y - c[1], m.z - c[2]) > r or (m.x - c[0]) * side < -0.007: away.append(f)
            bmesh.ops.delete(bm, geom=away, context="FACES")
            me = bpy.data.meshes.new("old_gauge"); bm.to_mesh(me); bm.free()
            if not len(me.polygons): continue
            me.materials.append(ob.data.materials[0])
            o = bpy.data.objects.new("old_gauge", me); bpy.context.scene.collection.objects.link(o); res.append(o)
            log("gauge kept,", len(me.polygons), "faces")
    return res


# ------------------------------------------------------------------------------------------------ the parts

def cut_parts(raw, old):
    v, t = arrays(raw)
    names = ["Body"] + list(C["cut"])
    tri_part, vs, fs, n = [], [], [], 0
    for part, items in old.items():
        if part in C["hide"]:
            continue
        for kind, ob in items:
            if kind != "solid":
                continue
            a, f = arrays(ob); vs.append(a); fs.append(f + n); n += len(a)
            tri_part += [names.index(part) if part in names else 0] * len(f)
    bvh = BVHTree.FromPolygons([tuple(p) for p in np.concatenate(vs)], [tuple(int(i) for i in q) for q in np.concatenate(fs)])
    lab = np.zeros(len(v), "i")
    for i, x in enumerate(v):
        r = bvh.find_nearest(Vector(x))
        k = tri_part[r[2]]
        if k and r[3] < C["cut"][names[k]]:
            lab[i] = k
    for nme, (cx, cy, r, z0, z1) in C.get("cylinder", {}).items():      # a round part comes out along its axis (the barrel's): a clean circle
        k = names.index(nme); inside = (np.hypot(v[:, 0] - cx, v[:, 2] - cy) < r) & (-v[:, 1] > z0) & (-v[:, 1] < z1)
        lab[lab == k] = 0; lab[inside] = k
    # the border runs smoother after a few rounds of "what most neighbours say"
    me = raw.data
    e = np.empty(len(me.edges) * 2, "i"); me.edges.foreach_get("vertices", e); e = e.reshape(-1, 2)
    for _ in range(2 if C.get("cylinder") else 14):
        votes = np.zeros((len(v), len(names)), "f")
        np.add.at(votes, e[:, 0], np.eye(len(names), dtype="f")[lab[e[:, 1]]])
        np.add.at(votes, e[:, 1], np.eye(len(names), dtype="f")[lab[e[:, 0]]])
        votes[np.arange(len(v)), lab] += 0.5
        lab = votes.argmax(1)
    # small islands (a speck of "Crank" on the frame) go back to the neighbour they sit in
    from collections import deque
    adj_s = np.argsort(np.concatenate([e[:, 0], e[:, 1]]), kind="stable")
    src = np.concatenate([e[:, 0], e[:, 1]])[adj_s]; dst = np.concatenate([e[:, 1], e[:, 0]])[adj_s]
    start = np.searchsorted(src, np.arange(len(v) + 1))
    seen = np.zeros(len(v), bool)
    for s in range(len(v)):
        if seen[s] or lab[s] == 0:
            continue
        seen[s] = True; q = deque([s]); comp = [s]
        while q:
            a = q.popleft()
            for b in dst[start[a]:start[a + 1]]:
                if not seen[b] and lab[b] == lab[s]:
                    seen[b] = True; q.append(b); comp.append(b)
        if len(comp) < 0.06 * (lab == lab[s]).sum():
            lab[comp] = 0
    out = {}
    pl = np.empty(len(me.polygons) * 3, "i"); me.polygons.foreach_get("vertices", pl); pl = pl.reshape(-1, 3)
    fl = np.where((lab[pl[:, 0]] == lab[pl[:, 1]]) | (lab[pl[:, 0]] == lab[pl[:, 2]]), lab[pl[:, 0]], lab[pl[:, 1]])
    for k, nme in enumerate(names):
        keep = fl == k
        if keep.sum() < 50:
            log("part", nme, "has no faces in the raw model"); continue
        ob = raw.copy(); ob.data = raw.data.copy(); ob.name = "hi_" + nme
        bpy.context.scene.collection.objects.link(ob)
        bm = bmesh.new(); bm.from_mesh(ob.data); bm.faces.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[bm.faces[i] for i in np.nonzero(~keep)[0]], context="FACES")
        rim = [x for x in bm.edges if x.is_boundary]
        if rim and len(names) > 1:
            new = bmesh.ops.holes_fill(bm, edges=rim, sides=0)["faces"]
            bmesh.ops.triangulate(bm, faces=new)
        bm.to_mesh(ob.data); bm.free()
        out[nme] = ob
        log("part", nme, int(keep.sum()), "faces", len(rim), "on the cut")
    return out


def wrap(old, hi):
    """Runes and bands that lay on the old skin lie on the new one: the same height over it, at least a hair."""
    for part, on in C.get("wrap", {}).items():
        was = [arrays(o) for k, o in old[on] if k == "solid"]
        a = BVHTree.FromPolygons([tuple(p) for p in was[0][0]], [tuple(int(i) for i in t) for t in was[0][1]])
        nv, nf = arrays(hi[on]); b = BVHTree.FromPolygons([tuple(p) for p in nv], [tuple(int(i) for i in t) for t in nf])
        for k, ob in old.get(part, []):
            v, _ = arrays(ob); mv = []
            for i, x in enumerate(v):
                x = Vector(x); r = a.find_nearest(x); q = b.find_nearest(x, 0.02)
                if r[0] is None or q[0] is None: continue
                h = (x - r[0]).dot(r[1]); out = q[1] if q[1].dot(r[1]) > 0 else -q[1]
                p = q[0] + out * max(h, 0.0007); mv.append((Vector(v[i]) - p).length); v[i] = p
            ob.data.vertices.foreach_set("co", v.astype("f").ravel()); ob.data.update()
            log("wrapped", part, k, "onto", on, "moved mm p50/max", (np.quantile(mv, [0.5, 1.0]) * 1000).round(2) if mv else "-")


def lower(hi, budget):
    """{part: low object}: one ratio for all, a floor for the small ones."""
    total = sum(len(o.data.polygons) for o in hi.values())
    out = {}
    for n, o in hi.items():
        lo = o.copy(); lo.data = o.data.copy(); lo.name = "lo_" + n
        bpy.context.scene.collection.objects.link(lo)
        while lo.data.uv_layers:
            lo.data.uv_layers.remove(lo.data.uv_layers[0])
        want = max(420, int(budget * len(o.data.polygons) / total * (1.0 if n == "Body" else 1.25)))
        m = lo.modifiers.new("d", "DECIMATE"); m.ratio = min(1.0, want / len(o.data.polygons)); m.use_collapse_triangulate = True
        only(lo); bpy.ops.object.modifier_apply(modifier="d")
        bm = bmesh.new(); bm.from_mesh(lo.data)
        bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-6)
        bmesh.ops.triangulate(bm, faces=bm.faces)
        bm.to_mesh(lo.data); bm.free()
        smooth(lo, 44.0)
        out[n] = lo
        log("low", n, len(lo.data.polygons))
    return out


def unwrap(objs):
    """One atlas over all `objs` (xatlas), written to their uv layer "atlas"."""
    at = xatlas.Atlas()
    data = []
    for o in objs:
        v, t = arrays(o)
        # xatlas splits at the normals it is given: the sharp edges of the low mesh
        at.add_mesh((v * 10).astype("f4"), t.astype("u4"))
        data.append((o, t))
    co = xatlas.ChartOptions(); co.max_iterations = 2 if A.fast else 4; co.normal_deviation_weight = 2.0; co.max_cost = 2.4
    po = xatlas.PackOptions(); po.resolution = A.tex; po.padding = 5; po.bilinear = True; po.bruteForce = False; po.create_image = False
    at.generate(chart_options=co, pack_options=po)
    size = max(at.width, at.height)
    log("atlas", at.width, at.height, "charts", at.chart_count, "use", round(at.utilization, 3))
    for i, (o, t) in enumerate(data):
        vmap, idx, uv = at[i]
        uv = uv.copy(); uv[:, 0] *= at.width / size; uv[:, 1] *= at.height / size
        me = o.data
        for l in [l for l in me.uv_layers if l.name == "atlas"]:
            me.uv_layers.remove(l)
        l = me.uv_layers.new(name="atlas")
        flat = np.zeros((len(me.loops), 2), "f")
        loops = np.empty(len(me.loop_triangles) * 3, "i"); me.loop_triangles.foreach_get("loops", loops)
        flat[loops] = uv[idx.ravel()]
        l.data.foreach_set("uv", flat.ravel())
        me.uv_layers.active = l
        l.active_render = True


# ------------------------------------------------------------------------------------------------ the bake

def cycles():
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    try:
        pr = bpy.context.preferences.addons["cycles"].preferences
        for kind in ("OPTIX", "CUDA"):
            try:
                pr.compute_device_type = kind; pr.get_devices()
                if any(d.type == kind for d in pr.devices):
                    for d in pr.devices:
                        d.use = d.type == kind
                    sc.cycles.device = "GPU"; break
            except Exception:
                pass
    except Exception as e:
        log("cpu", e)
    sc.cycles.use_denoising = False


def image(name, size, color=False):
    im = bpy.data.images.new(name, size, size, alpha=True, float_buffer=True, is_data=True)
    im.generated_color = (0, 0, 0, 0)
    return im


def tex_of(mat):
    """(albedo image, orm image, normal image) of a glTF material."""
    alb = orm = nor = None
    for n in mat.node_tree.nodes:
        if n.type != "TEX_IMAGE" or n.image is None:
            continue
        for l in n.outputs[0].links:
            to = l.to_node
            if to.type == "BSDF_PRINCIPLED" and l.to_socket.name == "Base Color": alb = n.image
            elif to.type == "NORMAL_MAP": nor = n.image
            elif to.type in ("SEPARATE_COLOR", "SEPRGB"): orm = n.image
            elif to.type in ("MIX", "MIX_RGB") and alb is None: alb = n.image
    return alb, orm, nor


def probe_material(name, imgs, uvname, tint=None, mirror=False):
    """A material whose surface is one chosen map (emission), or a plain one with the normal map."""
    m = bpy.data.materials.new(name); m.use_nodes = True
    nt = m.node_tree; nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    em = nt.nodes.new("ShaderNodeEmission"); df = nt.nodes.new("ShaderNodeBsdfDiffuse")
    uv = nt.nodes.new("ShaderNodeUVMap"); uv.uv_map = uvname
    src = {}
    for k, im in imgs.items():
        if im is None: continue
        t = nt.nodes.new("ShaderNodeTexImage"); t.image = im; t.interpolation = "Cubic"
        nt.links.new(uv.outputs[0], t.inputs[0]); src[k] = t.outputs[0]
    if "normal" in src:
        im = imgs["normal"]; im.colorspace_settings.name = "Non-Color"
        nm = nt.nodes.new("ShaderNodeNormalMap"); nm.uv_map = uvname
        nt.links.new(src["normal"], nm.inputs["Color"]); nt.links.new(nm.outputs[0], df.inputs["Normal"])
    if "orm" in src: imgs["orm"].colorspace_settings.name = "Non-Color"
    if "albedo" not in src:
        c = nt.nodes.new("ShaderNodeRGB"); c.outputs[0].default_value = (*[float(linear(np.array(min(1.0, x) * 0.92))) for x in (tint or (0.73, 0.73, 0.73))], 1); src["albedo"] = c.outputs[0]
    if "orm" not in src:
        c = nt.nodes.new("ShaderNodeRGB"); c.outputs[0].default_value = (1, 0.12 if mirror else 0.38, 1, 1); src["orm"] = c.outputs[0]
    g = nt.nodes.new("ShaderNodeNewGeometry"); src["pos"] = g.outputs["Position"]
    return m, src, out, em, df


def bake_all(pairs):
    """pairs: [(high object, low object, reach)]. Returns {map: HxWx4 array, bottom row first}."""
    cycles()
    sc = bpy.context.scene
    maps = {k: image("bk_" + k, SS) for k in ("albedo", "orm", "pos", "normal", "ao")}
    mats = {}
    for hi, lo, reach in pairs:
        src_mat = hi.data.materials[0] if hi.data.materials and hi.data.materials[0] and hi.data.materials[0].use_nodes else None
        im = dict(zip(("albedo", "orm", "normal"), tex_of(src_mat))) if src_mat else {}
        uvn = next((l.name for l in hi.data.uv_layers if l.name != "atlas"), "")
        key = src_mat.name if src_mat else hi.name
        if key not in mats:
            mats[key] = probe_material("pr_" + key, im, uvn, list(hi["tint"]) if "tint" in hi else None, bool(hi.get("mirror", False)))
        hi["_m"] = key
        lo.data.materials.clear()
        lm = bpy.data.materials.get("bake_target") or bpy.data.materials.new("bake_target")
        lm.use_nodes = True
        lo.data.materials.append(lm)
        lo.data.polygons.foreach_set("material_index", np.zeros(len(lo.data.polygons), "i"))
        hi.data.materials.clear(); hi.data.materials.append(mats[key][0])
        hi.data.polygons.foreach_set("material_index", np.zeros(len(hi.data.polygons), "i"))
    lm = bpy.data.materials["bake_target"]
    node = lm.node_tree.nodes.get("T") or lm.node_tree.nodes.new("ShaderNodeTexImage"); node.name = "T"
    lm.node_tree.nodes.active = node; node.select = True
    everything = {o for p in pairs for o in p[:2]}
    for kind in ("albedo", "orm", "pos", "normal", "ao"):
        node.image = maps[kind]
        for key, (m, src, out, em, df) in mats.items():
            if kind in ("albedo", "orm", "pos"):
                m.node_tree.links.new(src[kind], em.inputs[0]); m.node_tree.links.new(em.outputs[0], out.inputs[0])
            else:
                m.node_tree.links.new(df.outputs[0], out.inputs[0])
        sc.cycles.samples = {"ao": 24 if A.fast else 96, "normal": 4 if A.fast else 8}.get(kind, 4)
        for hi, lo, reach in pairs:
            for o in bpy.data.objects:
                o.hide_render = True
            hi.hide_render = False; lo.hide_render = False
            if kind == "ao":       # the whole gun shades itself, the low meshes stay out of it
                for h2, l2, _ in pairs:
                    h2.hide_render = not (h2.name.startswith("hi_") or h2 == hi)
            only(lo, hi)
            bpy.context.view_layer.objects.active = lo
            bt = {"normal": "NORMAL", "ao": "AO"}.get(kind, "EMIT")
            bpy.ops.object.bake(type=bt, use_selected_to_active=True, cage_extrusion=reach, max_ray_distance=reach * 2.2, margin=0,
                                use_clear=False, normal_space="TANGENT", normal_r="POS_X", normal_g="POS_Y", normal_b="POS_Z", target="IMAGE_TEXTURES")
        log("baked", kind)
    res = {}
    for k, im in maps.items():
        a = np.empty(SS * SS * 4, "f"); im.pixels.foreach_get(a); res[k] = a.reshape(SS, SS, 4)
    return res


# ------------------------------------------------------------------------------------------------ the paint

def views_of(ov, hi_objs):
    """Orthographic pictures of the raw solid exactly like the sheets: {view: (albedo luma, position map, mask)}."""
    sc = bpy.context.scene
    N = 2048
    lo_, hi_ = ov.min(0), ov.max(0)          # (the blueprint centred the gun's own bounds)
    return N, lo_, hi_


def render_views(hi_objs, box, mats_pos):
    """The position pass of the raw solid from the five sides at the sheets' own scale (2048 px = longest / 0.92)."""
    sc = bpy.context.scene
    N = 2048
    lo, hi = box
    span = (hi - lo).max() / 0.92
    c = (lo + hi) / 2
    dirs = {"left": ((-1, 0, 0), (0, 0, 1)), "right": ((1, 0, 0), (0, 0, 1)), "top": ((0, 0, 1), (1, 0, 0)), "front": ((0, 1, 0), (0, 0, 1)), "back": ((0, -1, 0), (0, 0, 1))}
    cam = bpy.data.objects.new("vc", bpy.data.cameras.new("vc")); sc.collection.objects.link(cam); sc.camera = cam
    cam.data.type = "ORTHO"; cam.data.ortho_scale = span; cam.data.clip_start = 0.001; cam.data.clip_end = 10
    sc.render.resolution_x = sc.render.resolution_y = N; sc.render.resolution_percentage = 100
    sc.render.film_transparent = True
    sc.render.image_settings.file_format = "OPEN_EXR"; sc.render.image_settings.color_depth = "32"; sc.render.image_settings.color_mode = "RGBA"
    sc.view_settings.view_transform = "Raw"
    sc.cycles.samples = 1; sc.cycles.pixel_filter_type = "BOX"; sc.cycles.filter_width = 0.01
    for o in bpy.data.objects:
        o.hide_render = True
    for o in hi_objs:
        o.hide_render = False
    out = {}
    for name, (d, up) in dirs.items():
        d = Vector(d); z = d; y = Vector(up); x = y.cross(z)
        m = Matrix((x, y, z)).transposed().to_4x4(); m.translation = Vector(c) + d * 2
        cam.matrix_world = m
        for kind in ("pos", "albedo"):
            for key, (mt, src, ou, em, df) in mats_pos.items():
                mt.node_tree.links.new(src[kind], em.inputs[0]); mt.node_tree.links.new(em.outputs[0], ou.inputs[0])
            p = os.path.join(WORK, "v_%s_%s.exr" % (name, kind)); sc.render.filepath = p
            bpy.ops.render.render(write_still=True)
            im = bpy.data.images.load(p); im.colorspace_settings.name = "Non-Color"
            a = np.empty(N * N * 4, "f"); im.pixels.foreach_get(a); a = a.reshape(N, N, 4)[::-1].copy(); bpy.data.images.remove(im)
            out.setdefault(name, {})[kind] = a
        out[name].update(x=np.array(x), y=np.array(y), d=np.array(d), c=np.array(c), span=span)
    bpy.data.objects.remove(cam, do_unlink=True)
    return out


def srgb(a): return np.where(a <= 0.0031308, a * 12.92, 1.055 * np.power(np.clip(a, 1e-7, None), 1 / 2.4) - 0.055)
def linear(a): return np.where(a <= 0.04045, a / 12.92, np.power((np.clip(a, 0, None) + 0.055) / 1.055, 2.4))


def mblur(a, mask, s):
    """Gaussian blur inside a mask (the white paper never bleeds in)."""
    w = cv2.GaussianBlur(mask, (0, 0), s)
    b = cv2.GaussianBlur(a * (mask[..., None] if a.ndim == 3 else mask), (0, 0), s)
    return b / np.maximum(w, 1e-4)[..., None] if a.ndim == 3 else b / np.maximum(w, 1e-4)


def paint(bk, box, mats, hi_objs, lows):
    """The atlas colour: the raw model's own, the photo's grain and hue laid over it where a view sees the surface."""
    vw = render_views(hi_objs, box, mats)
    pos = bk["pos"][..., :3]; cover = bk["albedo"][..., 3] > 0.5
    n_obj = bk["nobj"]
    H = np.zeros((SS, SS), "f"); W = np.zeros((SS, SS), "f"); AB = np.zeros((SS, SS, 2), "f"); WC = np.zeros((SS, SS), "f"); LL = np.zeros((SS, SS), "f")
    dbg = []
    for name, v in vw.items():
        ph = cv2.imread(os.path.join(A.views, "%s_%s.png" % (ID, name)))[..., ::-1].astype("f") / 255
        if name == "top":
            ph = ph          # cut.py already turned it: the muzzle left, the gun's left side at the bottom
        N = ph.shape[0]
        # the sheet's picture axes: left/right as rendered; the top view has the muzzle on the left
        a = v["albedo"]; mask = (a[..., 3] > 0.5).astype("f"); P = v["pos"]
        pmask = (ph.min(-1) < 0.965).astype("f"); pmask = cv2.morphologyEx(pmask, cv2.MORPH_OPEN, np.ones((3, 3)))
        g1 = srgb(a[..., :3]).mean(-1)
        # light the raw picture a little so that its edges show as the photo's do
        nz = np.zeros((N, N), "f")
        dep = (P[..., :3] * v["d"]).sum(-1); dep = np.where(mask > 0, dep, dep[mask > 0].min() if mask.any() else 0)
        gx, gy = cv2.Sobel(dep.astype("f"), cv2.CV_32F, 1, 0), cv2.Sobel(dep.astype("f"), cv2.CV_32F, 0, 1)
        px = v["span"] / N
        shade = 1.0 / np.sqrt(1 + (gx / (8 * px)) ** 2 + (gy / (8 * px)) ** 2)
        g1 = g1 * (0.35 + 0.65 * shade)
        g2 = ph.mean(-1)
        def norm(g, mk):
            mu = mblur(g, mk, 14); sd = np.sqrt(np.maximum(mblur((g - mu) ** 2, mk, 14), 1e-5)); z = (g - mu) / sd
            return np.clip((np.where(mk > 0, z, -2.5) + 2.5) / 5 * 255, 0, 255).astype("u1")
        dis = cv2.DISOpticalFlow_create(cv2.DISOPTICAL_FLOW_PRESET_MEDIUM)
        dis.setFinestScale(3); dis.setVariationalRefinementIterations(8)
        fl = dis.calc(norm(g1, mask), norm(g2, pmask), None)
        both = ((mask > 0) & (pmask > 0)).astype("f")
        fl = np.clip(mblur(np.clip(fl, -40, 40), both, 30), -14, 14)
        yy, xx = np.mgrid[0:N, 0:N].astype("f")
        ph2 = cv2.remap(ph, xx + fl[..., 0], yy + fl[..., 1], cv2.INTER_CUBIC, borderValue=(1, 1, 1))
        pm2 = cv2.remap(pmask, xx + fl[..., 0], yy + fl[..., 1], cv2.INTER_LINEAR)
        inner = cv2.erode(((pm2 > 0.9) & (mask > 0)).astype("u1"), np.ones((5, 5))).astype("f")
        lab = cv2.cvtColor(np.clip(ph2, 0, 1).astype("f"), cv2.COLOR_RGB2LAB)
        L = lab[..., 0] + 6.0
        ratio = np.log(L / np.maximum(mblur(L, inner, 11), 1.0))
        ab = mblur(lab[..., 1:], inner * np.clip((lab[..., 0] - 8) / 18, 0.02, 1) * np.clip((97 - lab[..., 0]) / 22, 0.02, 1), 3.0)
        # every texel of the atlas into this picture
        rel = pos - v["c"]
        u = (rel @ v["x"]) / v["span"] * N + N / 2 - 0.5
        w = N / 2 - 0.5 - (rel @ v["y"]) / v["span"] * N
        um, wm = u.astype("f"), w.astype("f")
        seen = cv2.remap(dep.astype("f"), um, wm, cv2.INTER_NEAREST, borderValue=-9)
        dt = (pos @ v["d"])
        face = np.clip(n_obj @ v["d"], 0, 1)
        vis = (np.abs(seen - dt) < 0.0025 + 2.5 * px) & cover
        ok = cv2.remap(inner, um, wm, cv2.INTER_LINEAR)
        k = np.where(vis, face ** 3, 0) * ok * (0.8 if name in ("front", "back") else 1.0)
        r = cv2.remap(ratio.astype("f"), um, wm, cv2.INTER_CUBIC)
        c2 = cv2.remap(ab.astype("f"), um, wm, cv2.INTER_LINEAR)
        LL += k * cv2.remap(mblur(lab[..., 0], inner, 8).astype("f"), um, wm, cv2.INTER_LINEAR)
        H += k * np.clip(r, -0.9, 0.7); W += k; AB += k[..., None] * c2; WC += k
        log("view", name, "flow px", np.abs(fl[mask > 0]).mean().round(2) if mask.any() else 0, "seen", round(float((k > 0.05).sum() / max(1, cover.sum())), 3))
        dbg.append(np.hstack([(np.clip(ph, 0, 1) * 255).astype("u1")[::3, ::3], np.repeat(norm(g1, mask)[::3, ::3, None], 3, 2), (np.clip(ph2 * 0.5 + srgb(a[..., :3]) * 0.5, 0, 1) * 255).astype("u1")[::3, ::3]]))
    cv2.imwrite(os.path.join(WORK, ID + "_flow.jpg"), np.vstack(dbg)[..., ::-1])
    conf = np.clip(W * 2.2, 0, 1)
    return np.where(W > 1e-4, H / np.maximum(W, 1e-4), 0) * conf, AB / np.maximum(WC, 1e-4)[..., None], conf, LL / np.maximum(W, 1e-4)


def dilate(a, mask, rounds=24):
    a = a.copy(); m = mask.astype("f")
    k = np.ones((3, 3), "f")
    for _ in range(rounds):
        s = cv2.filter2D(m, -1, k, borderType=cv2.BORDER_CONSTANT)
        f = cv2.filter2D(a * m[..., None], -1, k, borderType=cv2.BORDER_CONSTANT)
        grow = (m < 0.5) & (s > 0)
        a[grow] = (f / np.maximum(s, 1e-6)[..., None])[grow]; m[grow] = 1
    return a


def object_normals(lows):
    """The low meshes' smooth normal per texel (rasterised in UV space), for choosing the view."""
    out = np.zeros((SS, SS, 3), "f")
    for o in lows:
        me = o.data; me.calc_loop_triangles()
        uv = np.empty(len(me.loops) * 2, "f"); me.uv_layers["atlas"].data.foreach_get("uv", uv); uv = uv.reshape(-1, 2)
        v, t = arrays(o)
        loops = np.empty(len(me.loop_triangles) * 3, "i"); me.loop_triangles.foreach_get("loops", loops); loops = loops.reshape(-1, 3)
        n = np.cross(v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]]); n /= np.maximum(np.linalg.norm(n, axis=1), 1e-12)[:, None]
        pts = (uv[loops] * SS * 8).round().astype("i")
        for i in range(len(t)):
            cv2.fillConvexPoly(out, pts[i], [float(x) for x in n[i]], lineType=cv2.LINE_8, shift=3)
    b = cv2.GaussianBlur(out, (0, 0), 3)
    return (b / np.maximum(np.linalg.norm(b, axis=-1), 1e-6)[..., None]).astype("f")


def compose(bk, ratio, ab, conf, photo_l, tune):
    cover = bk["albedo"][..., 3] > 0.5
    raw = np.clip(bk["albedo"][..., :3], 0, 1)
    orm = np.clip(bk["orm"][..., :3], 0, 1); rough, metal = orm[..., 1], orm[..., 2]
    ao = np.clip(bk["ao"][..., 0], 0, 1)
    keep = bk["keep"]                      # texels of the parts that keep their old paint
    lab = cv2.cvtColor(srgb(raw).astype("f"), cv2.COLOR_RGB2LAB)
    L = lab[..., 0]
    lift = tune.get("lift", 1.18)
    k = conf * tune.get("grain", 0.85)
    L2 = L * (1 + (lift - 1) * np.clip(metal, 0, 1)) * np.exp(np.clip(ratio, -0.8, 0.55) * k)
    # dirt in the corners, the metal dulled there
    grime = np.clip((0.62 - ao) / 0.62, 0, 1) ** 1.3 * tune.get("grime", 0.55)
    L2 = L2 * (1 - 0.5 * grime)
    hue = conf * tune.get("hue", 0.75)
    rich = 1 + (tune.get("rich", 1.18) - 1) * np.clip(metal, 0, 1)
    lab2 = np.dstack([np.clip(L2, 1, 97), (lab[..., 1] * (1 - hue) + ab[..., 0] * hue) * rich, (lab[..., 2] * (1 - hue) + ab[..., 1] * hue) * rich])
    col = np.clip(cv2.cvtColor(lab2.astype("f"), cv2.COLOR_LAB2RGB), 0, 1)
    col = np.where(keep[..., None], srgb(raw), col)
    r2 = np.clip(rough + tune.get("rough", 0.0) - np.clip(ratio, -0.6, 0.6) * k * 0.28 + grime * 0.25, 0.14, 0.95)
    r2 = np.where(keep, rough, r2)
    o2 = np.dstack([np.where(keep, orm[..., 0] * ao, 0.25 + 0.75 * ao), r2, metal])
    # the grain as relief, strongest where the surface is not metal (the leather's weave, the wood's figure)
    nrm = bk["normal"][..., :3] * 2 - 1
    h = cv2.GaussianBlur(np.where(cover, ratio * k, 0).astype("f"), (0, 0), 1.2)
    gx, gy = cv2.Sobel(h, cv2.CV_32F, 1, 0) / 8, cv2.Sobel(h, cv2.CV_32F, 0, 1) / 8
    amt = tune.get("relief", 2.2) * (1 - 0.75 * np.clip(metal, 0, 1)) * (~keep)
    nrm[..., 0] -= np.clip(gx * amt, -0.5, 0.5); nrm[..., 1] -= np.clip(gy * amt, -0.5, 0.5)
    nrm /= np.maximum(np.linalg.norm(nrm, axis=-1), 1e-5)[..., None]
    nrm = np.where(cover[..., None], nrm, [0, 0, 1])
    res = {}
    for n, a in (("albedo", col), ("orm", o2), ("normal", nrm * 0.5 + 0.5)):
        a = dilate(a.astype("f"), cover, 20 if A.fast else 40)
        if SS != A.tex:
            a = cv2.resize(a, (A.tex, A.tex), interpolation=cv2.INTER_AREA)
        if n == "normal":
            q = a * 2 - 1; q /= np.maximum(np.linalg.norm(q, axis=-1), 1e-5)[..., None]; a = q * 0.5 + 0.5
        res[n] = (np.clip(a[::-1], 0, 1) * 255 + 0.5).astype("u1")
    return res


# ------------------------------------------------------------------------------------------------ write

LOOK = {"glass": ((0.8, 0.85, 0.85), 0.0, 0.05, 0.0), "fluid": ((0.55, 0.2, 1.0), 0, 0.2, 2.0), "glow": ((0.55, 0.2, 1.0), 0, 0.3, 2.5), "coil_glow": ((0.55, 0.2, 1.0), 0, 0.3, 1.4),
        "emitter": ((0.55, 0.2, 1.0), 0, 0.3, 3.0), "arc": ((0.62, 0.42, 1.0), 0, 0.3, 5.0), "runes": ((0.55, 0.2, 1.0), 0, 0.3, 3.0), "halo": ((0.75, 0.45, 1.0), 0, 0.3, 2.5), "orb": ((0.6, 0.5, 1.0), 0, 0.3, 5.0)}


def write(parts, tex, out):
    import importlib
    os.makedirs(os.path.join(out, "textures"), exist_ok=True)
    for n, a in tex.items():
        cv2.imwrite(os.path.join(out, "textures", "%s_%s.png" % (ID, n)), a[..., ::-1])
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import wonder_lib as W
    class Shell(W.Model):
        def __init__(self): self.id = ID; self.parts = []
    m = Shell()
    for im in list(bpy.data.images):
        if im.name.startswith(ID + "_"): bpy.data.images.remove(im)
    for mt in bpy.data.materials: mt.name = "was_" + mt.name      # the game finds glass and light by these names: they must be free
    for ob in bpy.data.objects: ob.name = "was_" + ob.name
    for me in bpy.data.meshes: me.name = "was_" + me.name
    baked, special = [], []
    for part, items in parts.items():
        for fam, ob in items:
            while len(ob.data.uv_layers) > 1:
                ob.data.uv_layers.remove(next(l for l in ob.data.uv_layers if l.name != "atlas"))
            if ob.data.uv_layers: ob.data.uv_layers[0].name = "UVMap"
            else: ob.data.uv_layers.new(name="UVMap")
            (baked if fam == "solid" else special).append(W.Part(ob, part, "baked" if fam == "solid" else fam))
    for k, v in LOOK.items():
        W.SPECIAL_LOOK.setdefault(k, v)
    paths = {n: os.path.join(out, "textures", "%s_%s.png" % (ID, n)) for n in tex}
    m._final_materials(baked, special, paths)
    keep = {p.obj.name for p in m.parts}
    for o in list(bpy.data.objects):
        if o.name not in keep: bpy.data.objects.remove(o, do_unlink=True)
    for o in bpy.data.objects:
        o.hide_render = False; o.hide_set(False)
    rep = m._report()
    m._export(os.path.join(out, "model.glb"), out)
    json.dump(rep, open(os.path.join(WORK, ID + "_report.json"), "w"), indent=1)
    log("wrote", out, "tris", rep["tris"], "nodes", {n["name"]: n["tris"] for n in rep["nodes"]}, "box", rep["bbox_min"], rep["bbox_max"])


def main():
    t0 = time.time()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    old = old_parts()
    raw = raw_model()
    log("raw", len(raw.data.polygons), "faces", round(time.time() - t0, 1), "s")
    ov, of = fit(raw, old)
    hi = cut_parts(raw, old)
    bpy.data.objects.remove(raw, do_unlink=True)
    for n in C.get("old_instead", []):
        if n in hi: bpy.data.objects.remove(hi.pop(n), do_unlink=True)
    wrap(old, hi)
    live_tris = sum(len(ob.data.polygons) for p, it in old.items() for k, ob in it if k != "solid" or p in C["keep"])
    lo = lower(hi, max(8000, A.tris - live_tris))
    pairs = [(hi[n], lo[n], 0.0016) for n in hi]
    parts = {n: [("solid", lo[n])] for n in lo}
    kept = []
    for p, items in old.items():
        for kind, ob in items:
            if kind != "solid":
                smooth(ob, 40); parts.setdefault(p, []).append((kind, ob))
            elif p in C["keep"]:
                l2 = ob.copy(); l2.data = ob.data.copy(); l2.name = "lo_keep_" + p; bpy.context.scene.collection.objects.link(l2)
                smooth(l2, 35); kept.append(l2); pairs.append((ob, l2, 0.0004)); parts.setdefault(p, []).append(("solid", l2))
    for ob in old_dials(old):
        l2 = ob.copy(); l2.data = ob.data.copy(); l2.name = "lo_gauge"; bpy.context.scene.collection.objects.link(l2)
        smooth(l2, 35); kept.append(l2); pairs.append((ob, l2, 0.0004)); parts["Body"].append(("solid", l2))
    for ob in grafts(old):
        l2 = ob.copy(); l2.data = ob.data.copy(); l2.name = "lo_sight"; bpy.context.scene.collection.objects.link(l2)
        smooth(l2, 35); pairs.append((ob, l2, 0.0004)); parts["Body"].append(("solid", l2))
        if not A.dump: kept.append(l2)          # (a gun from code has plain colours: the photo paints it)
    lows = [l for _, l, _ in pairs]
    unwrap(lows)
    bk = bake_all(pairs)
    bk["nobj"] = object_normals(lows)
    km = np.zeros((SS, SS), "u1")
    for o in kept:
        me = o.data; uv = np.empty(len(me.loops) * 2, "f"); me.uv_layers["atlas"].data.foreach_get("uv", uv); uv = uv.reshape(-1, 2)
        me.calc_loop_triangles(); loops = np.empty(len(me.loop_triangles) * 3, "i"); me.loop_triangles.foreach_get("loops", loops)
        for tri in (uv[loops.reshape(-1, 3)] * SS).round().astype("i"): cv2.fillConvexPoly(km, tri, 1)
    bk["keep"] = km > 0
    mats = {}
    for h, _, _ in pairs:
        mats[h["_m"]] = PROBES[h["_m"]]
    raw_mats = {h["_m"]: PROBES[h["_m"]] for n, h in hi.items()}
    ratio, ab, conf, pl = paint(bk, (ov.min(0), ov.max(0)), raw_mats, list(hi.values()), lows)
    tune = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "hunyuan_paint.json"))).get(ID, {}) if os.path.exists(os.path.join(os.path.dirname(os.path.abspath(__file__)), "hunyuan_paint.json")) else {}
    np.savez_compressed(os.path.join(WORK, ID + "_bake.npz"), ratio=ratio.astype("f2"), ab=ab.astype("f2"), conf=conf.astype("f2"), pl=pl.astype("f2"), keep=bk["keep"], albedo=bk["albedo"].astype("f2"), orm=bk["orm"].astype("f2"), normal=bk["normal"].astype("f2"), ao=bk["ao"][..., 0].astype("f2"))
    tex = compose(bk, ratio, ab, conf, pl, tune)
    write(parts, tex, os.path.abspath(A.out))
    log("done in", round(time.time() - t0), "s")


PROBES = {}
_probe = probe_material
def probe_material(name, *a, **k):
    r = _probe(name, *a, **k); PROBES[name[3:]] = r
    return r

main()
