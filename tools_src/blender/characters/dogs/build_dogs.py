"""The dogs (T-644): Bruno the shepherd, the Totenhund and the three-headed Hoellenhund, from two scans of our own
(images and meshes generated for this game with Higgsfield, 1 January 2027; docs/ASSETS.md) to skinned game models.

    blender -b -P tools_src/blender/characters/dogs/build_dogs.py -- <folder with dogA.glb and dogB.glb> [A|B|all]

Each scan (500,000 triangles, 4K maps) is turned to face the game's way, brought to 0.63 m at the withers, thinned,
unwrapped again and its color, normals, gloss and crevices baked down; weighted to DogRig's bones; given a mouth that
opens, teeth and a tongue; and a coat of fur shells. Writes assets/ours/characters/dogs/<name>/model.glb + textures and
data/gravelight/dog_models.json with the joints DogRig poses. Raw frame: nose toward -Y, +X the dog's left, Z up.
"""
import json
import math
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..", ".."))
ARGS = sys.argv[sys.argv.index("--") + 1:]
SRC = ARGS[0]
WHICH = ARGS[1] if len(ARGS) > 1 else "all"
SCALE = 1.125

# joints in the raw frame as (y, z) with the half width x; legs: shoulder or hip, elbow or stifle, wrist or hock, pastern, toe, tip
DOGS = {
    "A": {
        "name": "bruno", "tris": 20000, "fur_tris": 9000, "layers": 12, "tex": 2048,
        "body": (-0.02, 0.43), "hips": (0.15, 0.455),
        "neck": [(-0.215, 0.49), (-0.27, 0.55), (-0.318, 0.607)], "nose": (-0.50, 0.545),
        "jaw": (-0.335, 0.535), "ear": (-0.33, 0.65, 0.045), "ear_tip": (-0.337, 0.745, 0.085),
        "tail": [(0.385, 0.435), (0.42, 0.335), (0.455, 0.235), (0.50, 0.155), (0.53, 0.075)],
        "legs": {
            "LF": [(-0.19, 0.455, 0.07), (-0.125, 0.30, 0.066), (-0.152, 0.10, 0.056), (-0.157, 0.045, 0.058), (-0.20, 0.02, 0.064), (-0.215, 0.0, 0.064)],
            "RF": [(-0.20, 0.455, 0.07), (-0.145, 0.30, 0.066), (-0.184, 0.10, 0.058), (-0.190, 0.045, 0.062), (-0.24, 0.02, 0.066), (-0.255, 0.0, 0.066)],
            "LH": [(0.285, 0.435, 0.062), (0.245, 0.28, 0.076), (0.40, 0.145, 0.076), (0.392, 0.05, 0.076), (0.355, 0.02, 0.078), (0.335, 0.0, 0.078)],
            "RH": [(0.27, 0.435, 0.062), (0.215, 0.275, 0.076), (0.355, 0.145, 0.072), (0.342, 0.05, 0.072), (0.305, 0.02, 0.076), (0.285, 0.0, 0.076)],
        },
        "mouth": [(-0.356, 0.522), (-0.486, 0.5195)],
    },
    "B": {
        "name": "totenhund", "tris": 14000, "fur_tris": 5000, "layers": 7, "tex": 2048,
        "body": (0.0, 0.43), "hips": (0.17, 0.47),
        "neck": [(-0.21, 0.49), (-0.285, 0.53), (-0.352, 0.572)], "nose": (-0.555, 0.50),
        "jaw": (-0.385, 0.51), "ear": (-0.372, 0.615, 0.045), "ear_tip": (-0.39, 0.705, 0.08),
        "tail": [(0.395, 0.47), (0.44, 0.40), (0.465, 0.31), (0.49, 0.22), (0.53, 0.155)],
        "legs": {
            "LF": [(-0.175, 0.45, 0.07), (-0.115, 0.285, 0.066), (-0.149, 0.09, 0.056), (-0.152, 0.045, 0.062), (-0.19, 0.02, 0.072), (-0.215, 0.0, 0.072)],
            "RF": [(-0.175, 0.45, 0.07), (-0.115, 0.285, 0.066), (-0.149, 0.09, 0.056), (-0.152, 0.045, 0.066), (-0.19, 0.02, 0.078), (-0.215, 0.0, 0.078)],
            "LH": [(0.285, 0.44, 0.065), (0.315, 0.27, 0.08), (0.465, 0.15, 0.078), (0.455, 0.045, 0.08), (0.42, 0.02, 0.082), (0.395, 0.0, 0.082)],
            "RH": [(0.285, 0.44, 0.065), (0.315, 0.27, 0.08), (0.465, 0.15, 0.078), (0.455, 0.045, 0.08), (0.42, 0.02, 0.082), (0.395, 0.0, 0.082)],
        },
        "mouth": None,
    },
}
# the hound's heads, as DogMesh.HEADS3: sideways, back, yaw, lift
HEADS3 = [(0.0, -0.02, 0.0, 0.06), (-0.13, 0.03, 0.62, -0.045), (0.13, 0.03, -0.62, -0.045)]
MAP = Matrix.Rotation(math.pi, 4, "Z") @ Matrix.Scale(SCALE, 4)


def P(y, z, x=0.0):
    """A raw place in the model's Blender frame (nose +Y, scaled)."""
    return MAP @ Vector((x, y, z))


def godot(v):
    return [round(v.x, 4), round(v.z, 4), round(-v.y, 4)]


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def active(o):
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True)
    bpy.context.view_layer.objects.active = o


def load(path):
    bpy.ops.import_scene.gltf(filepath=path)
    o = [x for x in bpy.context.scene.objects if x.type == "MESH"][0]
    o.parent = None
    o.data.transform(o.matrix_world)
    o.matrix_world = Matrix()
    active(o)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=1e-6)
    bpy.ops.object.mode_set(mode="OBJECT")
    if o.data.has_custom_normals:
        bpy.ops.mesh.customdata_custom_splitnormals_clear()
    for p in o.data.polygons:
        p.use_smooth = True
    o.name = "High"
    return o


def verts(o):
    a = np.empty(len(o.data.vertices) * 3, np.float32)
    o.data.vertices.foreach_get("co", a)
    return a.reshape(-1, 3)


def put(o, a):
    o.data.vertices.foreach_set("co", a.astype(np.float32).ravel())
    o.data.update()


def tidy_belly(o):
    """The belly of a family game's dog runs smooth from ribs to loin."""
    a = verts(o)
    y, z = a[:, 1], a[:, 2]
    line = np.interp(y, [0.03, 0.10, 0.16, 0.205, 0.235], [0.262, 0.291, 0.318, 0.34, 0.345])
    k = (y > 0.03) & (y < 0.235) & (np.abs(a[:, 0]) < 0.06) & (z < line) & (z > 0.22)
    edge = np.clip((y[k] - 0.03) / 0.02, 0, 1) * np.clip((0.235 - y[k]) / 0.012, 0, 1) * np.clip((0.06 - np.abs(a[k, 0])) / 0.012, 0, 1)
    a[k, 2] = z[k] * (1 - edge) + (line[k] - 0.006 * np.cos(np.clip(np.abs(a[k, 0]) / 0.06, 0, 1) * 1.5)) * edge
    put(o, a)


def thin(high, tris):
    o = high.copy()
    o.data = high.data.copy()
    bpy.context.collection.objects.link(o)
    active(o)
    m = o.modifiers.new("d", "DECIMATE")
    m.ratio = tris / len(o.data.polygons)
    m.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier="d")
    return o


def unwrap(o):
    active(o)
    while o.data.uv_layers:
        o.data.uv_layers.remove(o.data.uv_layers[0])
    o.data.uv_layers.new(name="UVMap")
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(70), island_margin=0.003, area_weight=0.0)
    bpy.ops.object.mode_set(mode="OBJECT")


def bake(high, low, out, n, d):
    """Color, normal, gloss and crevices of the scan onto the thin mesh."""
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.samples = 1
    src = high.data.materials[0]
    nt = src.node_tree
    bsdf = next(x for x in nt.nodes if x.type == "BSDF_PRINCIPLED")
    output = next(x for x in nt.nodes if x.type == "OUTPUT_MATERIAL")
    color = bsdf.inputs["Base Color"].links[0].from_socket
    rough = bsdf.inputs["Roughness"].links[0].from_socket
    emit = nt.nodes.new("ShaderNodeEmission")
    lm = bpy.data.materials.new("coat")
    lm.use_nodes = True
    low.data.materials.clear()
    low.data.materials.append(lm)
    node = lm.node_tree.nodes.new("ShaderNodeTexImage")
    lm.node_tree.nodes.active = node
    bpy.ops.object.select_all(action="DESELECT")
    high.select_set(True)
    low.select_set(True)
    bpy.context.view_layer.objects.active = low
    b = sc.render.bake
    b.use_selected_to_active = True
    b.cage_extrusion = 0.012
    b.max_ray_distance = 0.03
    b.margin = 12
    res = {}
    for what, kind, size in (("color", "EMIT", n), ("rough", "EMIT", n // 2), ("normal", "NORMAL", n), ("ao", "AO", n // 2)):
        im = bpy.data.images.new(what, size, size, alpha=False, float_buffer=False)
        im.colorspace_settings.name = "sRGB" if what == "color" else "Non-Color"
        node.image = im
        sc.cycles.samples = 24 if kind == "AO" else 2
        if kind == "EMIT":
            nt.links.new(color if what == "color" else rough, emit.inputs["Color"])
            nt.links.new(emit.outputs[0], output.inputs["Surface"])
        else:
            nt.links.new(bsdf.outputs[0], output.inputs["Surface"])
        bpy.ops.object.bake(type=kind)
        a = np.empty(size * size * 4, np.float32)
        im.pixels.foreach_get(a)
        res[what] = a.reshape(size, size, 4)[:, :, :3].copy()
        print("[dogs] baked", what, size, res[what].mean())
    return res


def write_maps(res, d, folder, name):
    os.makedirs(folder, exist_ok=True)
    c = res["color"]   # (the image buffer holds the sRGB values)
    if d["name"] == "totenhund":
        c = np.clip((c - 0.02) * np.array([1.0, 0.965, 0.90]), 0, 1)   # the scan's blue sheen off the hide
    orm = np.dstack([np.clip(res["ao"][:, :, 0] * 1.25, 0, 1) ** 0.7, np.clip(res["rough"][:, :, 1], 0.05, 1), np.zeros_like(res["rough"][:, :, 0])])
    for k, a in (("albedo", c), ("normal", res["normal"]), ("orm", orm)):
        h, w = a.shape[:2]
        im = bpy.data.images.new("out_" + k, w, h, alpha=False, float_buffer=False)
        im.colorspace_settings.name = "sRGB" if k == "albedo" else "Non-Color"
        im.pixels.foreach_set(np.dstack([np.clip(a, 0, 1), np.ones((h, w), np.float32)]).astype(np.float32).ravel())
        im.filepath_raw = os.path.join(folder, "%s_%s.png" % (name, k))
        im.file_format = "PNG"
        im.save()
        bpy.data.images.remove(im)


def skeleton(d):
    """Bone name -> (head, tail) in the model's Blender frame, and the joints for the game."""
    n = d["neck"]
    seg = {"Body": (P(-0.15, 0.44), P(*d["hips"])), "Hips": (P(*d["hips"]), P(d["tail"][0][0] - 0.03, d["tail"][0][1])),
           "Neck1_0": (P(*n[0]), P(*n[1])), "Neck2_0": (P(*n[1]), P(*n[2])), "Head_0": (P(*n[2]), P(*d["nose"]))}
    for s, k in ((1, "EarL_0"), (-1, "EarR_0")):   # +X raw is the dog's left
        seg[k] = (P(d["ear"][0], d["ear"][1], s * d["ear"][2]), P(d["ear_tip"][0], d["ear_tip"][1], s * d["ear_tip"][2]))
    for i in range(4):
        seg["Tail%d" % (i + 1)] = (P(*d["tail"][i]), P(*d["tail"][i + 1]))
    joints = {}
    for leg, row in d["legs"].items():
        s = 1 if leg[0] == "L" else -1
        pts = [P(y, z, s * x) for y, z, x in row]
        joints[leg] = [godot(p) for p in pts]
        for i in range(3):
            seg["%s_%s" % (leg, "ABC"[i])] = (pts[i], pts[i + 1])
        seg["%s_D" % leg] = (pts[3], pts[5])
    out = {"body": godot(P(*d["body"])), "hips": godot(P(*d["hips"])), "neck": [godot(P(*q)) for q in n], "nose": godot(P(*d["nose"])),
           "jaw": godot(P(*d["jaw"])), "ear_l": godot(seg["EarL_0"][0]), "ear_r": godot(seg["EarR_0"][0]), "tail": [godot(P(*q)) for q in d["tail"]], "legs": joints}
    return seg, out


def weigh(o, d, seg):
    """Heat weights from a helper armature, then the parts that are rigid."""
    arm = bpy.data.objects.new("Arm", bpy.data.armatures.new("Arm"))
    bpy.context.collection.objects.link(arm)
    active(arm)
    bpy.ops.object.mode_set(mode="EDIT")
    for n, (a, b) in seg.items():
        e = arm.data.edit_bones.new(n)
        e.head, e.tail = a, b
    bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True)
    arm.select_set(True)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.parent_set(type="ARMATURE_AUTO")
    names = [g.name for g in o.vertex_groups]
    W = np.zeros((len(o.data.vertices), len(names)), np.float32)
    for v in o.data.vertices:
        for g in v.groups:
            W[v.index, g.group] = g.weight
    lost = np.where(W.sum(1) < 1e-4)[0]
    print("[dogs] vertices the heat did not reach:", len(lost))
    co = verts(o)
    if len(lost):   # the nearest bone carries them
        A = np.array([seg[n][0] for n in names]); B = np.array([seg[n][1] for n in names])
        for i in lost:
            t = np.clip(((co[i] - A) * (B - A)).sum(1) / ((B - A) ** 2).sum(1), 0, 1)
            W[i, np.argmin(np.linalg.norm(A + (B - A) * t[:, None] - co[i], axis=1))] = 1
    ix = {n: k for k, n in enumerate(names)}
    raw = (np.array(MAP.inverted().to_3x3()) @ co.T).T
    x, y, z = raw[:, 0], raw[:, 1], raw[:, 2]
    # no leg may hold the other side or the far end of the dog
    for leg in d["legs"]:
        side = np.clip(0.5 + (x if leg[0] == "L" else -x) / 0.05, 0, 1)
        end = np.clip((0.05 - y) / 0.05, 0, 1) if leg[1] == "F" else np.clip((y - 0.10) / 0.06, 0, 1)
        for s in "ABCD":
            W[:, ix["%s_%s" % (leg, s)]] *= side * end
    # the skull is one bone in front of the throat
    hx, hz = d["neck"][2]
    front = np.clip((hx - 0.02 - y) / 0.045, 0, 1) * np.clip((z - (hz - 0.14)) / 0.04, 0, 1)
    keep = [ix["EarL_0"], ix["EarR_0"]]
    for k in range(W.shape[1]):
        if k not in keep and k != ix["Head_0"]:
            W[:, k] *= 1 - front
    W[:, ix["Head_0"]] = np.maximum(W[:, ix["Head_0"]], front)
    ey, ez, ex = d["ear"]
    for s, n in ((1, "EarL_0"), (-1, "EarR_0")):
        k = np.clip((z - (ez + 0.004)) / 0.03, 0, 1) * np.clip((x * s - 0.02) / 0.012, 0, 1) * (np.abs(y - ey) < 0.08)
        W *= (1 - k)[:, None]
        W[:, ix[n]] = k
    # soften, keep four, share out
    W /= np.maximum(W.sum(1, keepdims=True), 1e-6)
    ed = np.empty(len(o.data.edges) * 2, np.int32)
    o.data.edges.foreach_get("vertices", ed)
    ed = ed.reshape(-1, 2)
    hard = (k_ears(raw, d) | (front > 0.6))
    for _ in range(3):
        s = np.zeros_like(W); c = np.zeros(len(W), np.float32)
        np.add.at(s, ed[:, 0], W[ed[:, 1]]); np.add.at(s, ed[:, 1], W[ed[:, 0]])
        np.add.at(c, ed[:, 0], 1); np.add.at(c, ed[:, 1], 1)
        N = W * 0.5 + 0.5 * s / np.maximum(c, 1)[:, None]
        W = np.where(hard[:, None], W, N)
    o.parent = None
    for m in list(o.modifiers):
        o.modifiers.remove(m)
    return names, W, raw


def k_ears(raw, d):
    return (raw[:, 2] > d["ear"][1] + 0.01) & (np.abs(raw[:, 0]) > 0.02) & (np.abs(raw[:, 1] - d["ear"][0]) < 0.08)


def set_weights(o, names, W):
    o.vertex_groups.clear()
    gs = [o.vertex_groups.new(name=n) for n in names]
    top = np.argsort(-W, axis=1)[:, :4]
    for i in range(len(W)):
        w = W[i, top[i]]
        t = w.sum()
        for k, q in zip(top[i], w / t if t > 0 else w):
            if q > 0.004:
                gs[k].add([i], float(q), "REPLACE")


def jaw_weights(W, names, raw, d):
    """Adds the jaw: below the mouth's line in front of the hinge."""
    names = names + ["Jaw_0"]
    W = np.hstack([W, np.zeros((len(W), 1), np.float32)])
    y, z = raw[:, 1], raw[:, 2]
    if d["mouth"]:
        (y0, z0), (y1, z1) = d["mouth"]
        line = np.interp(y, [y1, y0, d["jaw"][0]], [z1, z0, z0 - 0.004])
        k = (z < line) * np.clip((d["jaw"][0] + 0.02 - y) / 0.05, 0, 1) * np.clip((z - 0.47) / 0.02, 0, 1)
    else:
        line = np.interp(y, [-0.53, -0.425, -0.385], [0.452, 0.492, 0.492])
        k = np.clip((line - z) / 0.006, 0, 1) * np.clip((-0.375 - y) / 0.05, 0, 1) * np.clip((z - 0.42) / 0.02, 0, 1)
    W *= (1 - k)[:, None]
    W[:, -1] = k
    return names, W


def open_mouth(o, d):
    """Cuts the closed mouth of the shepherd along its lips and lines it: palate, floor, teeth and tongue."""
    (y0, z0), (y1, z1) = d["mouth"]
    bm = bmesh.new()
    bm.from_mesh(o.data)
    dl = bm.verts.layers.deform.verify()
    jaw = o.vertex_groups["Jaw_0"].index
    head = o.vertex_groups["Head_0"].index
    inv = MAP.inverted()
    a, b = P(y0, z0), P(y1, z1)
    n = (b - a).normalized().cross(Vector((1, 0, 0)))
    if n.z < 0:
        n = -n
    region = [f for f in bm.faces if all((inv @ v.co).y < y0 + 0.004 for v in f.verts)]
    geom = list({v for f in region for v in f.verts}) + list({e for f in region for e in f.edges}) + region
    cut = bmesh.ops.bisect_plane(bm, geom=geom, plane_co=a, plane_no=n, dist=1e-5)["geom_cut"]
    ce = [e for e in cut if isinstance(e, bmesh.types.BMEdge) and all((inv @ v.co).y < y0 for v in e.verts)]
    # the lips only: the longest chain round the muzzle
    r = bmesh.ops.split_edges(bm, edges=ce)
    bm.verts.ensure_lookup_table()
    low = {v for f in bm.faces for v in f.verts if (f.calc_center_median() - a).dot(n) < 0 and (inv @ f.calc_center_median()).y < y0 + 0.002}
    for v in bm.verts:
        p = inv @ v.co
        if p.y < y0 + 0.002 and v[dl]:
            w = v[dl]
            if v in low and p.z > 0.47:
                k = min(1.0, (d["jaw"][0] + 0.02 - p.y) / 0.05)
                w.clear(); w[jaw] = k; w[head] = 1 - k
            elif (v.co - a).dot(n) > -1e-4 and p.z < 0.56:
                w.clear(); w[head] = 1.0
    open_e = [e for e in bm.edges if e.is_boundary and all((inv @ v.co).y < y0 + 0.001 and abs((v.co - a).dot(n)) < 2e-4 for v in e.verts)]
    mats = {m.name: i for i, m in enumerate(o.data.materials)}
    uv = bm.loops.layers.uv.active
    for side in ("up", "down"):
        es = [e for e in open_e if ((e.link_faces[0].calc_center_median() - a).dot(n) > 0) == (side == "up")]
        chain = longest(es)
        print("[dogs] mouth", side, "edges", len(es), "chain", len(chain))
        if len(chain) < 6:
            continue
        g = jaw if side == "down" else head
        ring = []
        for i, v in enumerate(chain):
            p = inv @ v.co
            q = bm.verts.new(P(p.y + 0.008, p.z + (0.014 if side == "up" else -0.007), p.x * 0.62))
            q[dl][g] = 1.0
            ring.append(q)
        for i in range(len(chain) - 1):
            f = bm.faces.new((chain[i], chain[i + 1], ring[i + 1], ring[i]))
            f.material_index = mats["mouth"]; f.smooth = True
        f = bm.faces.new(ring)
        f.material_index = mats["mouth"]
    bmesh.ops.recalc_face_normals(bm, faces=[f for f in bm.faces if f.material_index == mats["mouth"]])
    # (the lining faces the gap)
    for f in bm.faces:
        if f.material_index == mats["mouth"]:
            c = f.calc_center_median()
            want = -n if (c - a).dot(n) > 0 else n
            if abs(f.normal.dot(n)) > 0.3 and f.normal.dot(want) < 0:
                f.normal_flip()

    def cone(y, z, x, h, rad, up, m, bone):
        base = []
        for k in range(6):
            t = math.tau * k / 6
            base.append(bm.verts.new(P(y + math.sin(t) * rad, z, x + math.cos(t) * rad)))
        tip = bm.verts.new(P(y + (0.002 if not up else -0.001), z + (h if up else -h), x))
        for v in base + [tip]:
            v[dl][bone] = 1.0
        for k in range(6):
            f = bm.faces.new((base[k], base[(k + 1) % 6], tip)); f.material_index = mats[m]; f.smooth = True
            if f.normal.length == 0:
                f.normal_update()
        bmesh.ops.recalc_face_normals(bm, faces=list({f for v in base for f in v.link_faces}))
    for s in (-1, 1):
        cone(-0.474, 0.5245, s * 0.0155, 0.0125, 0.0032, False, "bone", head)
        cone(-0.468, 0.5145, s * 0.0135, 0.0105, 0.0028, True, "bone", jaw)
        for i in range(5):
            cone(-0.455 + 0.016 * i, 0.5245, s * (0.0185 + 0.002 * i), 0.006, 0.0036, False, "bone", head)
            cone(-0.452 + 0.016 * i, 0.5145, s * (0.0165 + 0.002 * i), 0.0055, 0.0034, True, "bone", jaw)
        for i in range(2):
            cone(-0.481, 0.5245, s * (0.003 + 0.005 * i), 0.005, 0.0021, False, "bone", head)
            cone(-0.474, 0.5145, s * (0.0028 + 0.0045 * i), 0.0045, 0.002, True, "bone", jaw)
    rows = []   # the tongue
    for i in range(9):
        t = i / 8
        yy = -0.375 - 0.094 * t
        w = 0.0125 * (1 - 0.15 * t) * math.sqrt(max(0.0, 1 - max(0.0, (t - 0.8) / 0.2) ** 2)) + 0.0008
        zz = 0.5125 + 0.004 * math.sin(t * math.pi)
        row = []
        for k in range(8):
            a2 = math.tau * k / 8
            row.append(bm.verts.new(P(yy, zz + math.sin(a2) * 0.0034 - (0.0016 if abs(math.cos(a2)) < 0.3 and math.sin(a2) > 0 else 0), math.cos(a2) * w)))
        for v in row:
            v[dl][jaw] = 1.0
        rows.append(row)
    fs = []
    for r0, r1 in zip(rows, rows[1:]):
        for k in range(8):
            fs.append(bm.faces.new((r0[k], r0[(k + 1) % 8], r1[(k + 1) % 8], r1[k])))
    fs.append(bm.faces.new(rows[-1]))
    for f in fs:
        f.material_index = mats["tongue"]; f.smooth = True
    bmesh.ops.recalc_face_normals(bm, faces=fs)
    bm.to_mesh(o.data)
    bm.free()


def longest(edges):
    """The longest open chain of boundary edges, in order, as verts."""
    link = {}
    for e in edges:
        for v in e.verts:
            link.setdefault(v, []).append(e)
    best = []
    seen = set()
    for start in sorted(link, key=lambda v: len(link[v])):
        if start in seen:
            continue
        chain = [start]; seen.add(start); v = start
        while True:
            nx = [e.other_vert(v) for e in link[v] if e.other_vert(v) not in seen]
            if not nx:
                break
            v = nx[0]; seen.add(v); chain.append(v)
        if len(chain) > len(best):
            best = chain
    return best


def part_teeth(o):
    """The dead dog's upper and lower teeth are one piece in the scan: nothing in front of the mouth's corner may reach
    from the skull to the jaw, or it stretches when he bites."""
    bm = bmesh.new()
    bm.from_mesh(o.data)
    dl = bm.verts.layers.deform.verify()
    jaw = o.vertex_groups["Jaw_0"].index
    inv = MAP.inverted()
    def spans(f):
        w = [v[dl].get(jaw, 0.0) for v in f.verts]
        return max(w) - min(w) > 0.35 and all((inv @ v.co).y < -0.432 for v in f.verts)
    gone = [f for f in bm.faces if spans(f)]
    print("[dogs] faces between the jaws cut:", len(gone))
    bmesh.ops.delete(bm, geom=gone, context="FACES")
    bm.to_mesh(o.data)
    bm.free()


def eyes(o, d, seg):
    """Two embers in the dead dog's sockets."""
    bm = bmesh.new()
    bm.from_mesh(o.data)
    dl = bm.verts.layers.deform.verify()
    head = o.vertex_groups["Head_0"].index
    mi = [m.name for m in o.data.materials].index("glow")
    tree = BVHTree.FromBMesh(bm)
    for s in (-1, 1):
        hit = tree.ray_cast(P(-0.445, 0.5745, s * 0.2), P(0, 0, -s) .normalized())[0]
        c = hit if hit else P(-0.445, 0.5745, s * 0.033)
        r = bmesh.ops.create_uvsphere(bm, u_segments=10, v_segments=7, radius=0.0062 * SCALE, matrix=Matrix.Translation(c - P(0, 0, s * 0.002)))
        for v in r["verts"]:
            v[dl][head] = 1.0
            for f in v.link_faces:
                f.material_index = mi; f.smooth = True
    bm.to_mesh(o.data)
    bm.free()


def fur_length(d, raw, W, names):
    x, y, z = raw[:, 0], raw[:, 1], raw[:, 2]
    w = lambda *n: sum(W[:, names.index(k)] for k in n)
    legs_low = sum(w("%s_C" % l, "%s_D" % l) for l in d["legs"]); legs_mid = sum(w("%s_B" % l) for l in d["legs"])
    tail = w("Tail1", "Tail2", "Tail3", "Tail4"); neck = w("Neck1_0", "Neck2_0"); head = w("Head_0", "Jaw_0", "EarL_0", "EarR_0")
    if d["name"] == "bruno":
        L = 0.011 + 0.014 * neck + 0.019 * tail
        L += 0.012 * np.clip((y - 0.30) / 0.06, 0, 1) * np.clip((z - 0.16) / 0.05, 0, 1) * np.clip((0.44 - z) / 0.05, 0, 1)      # the breeches
        L += 0.007 * np.clip((0.34 - z) / 0.05, 0, 1) * np.clip((z - 0.2) / 0.03, 0, 1) * np.clip((0.07 - np.abs(x)) / 0.03, 0, 1)  # chest and belly
        L *= 1 - 0.72 * legs_mid; L *= 1 - 0.95 * legs_low
        face = np.clip((d["neck"][2][0] - 0.005 - y) / 0.05, 0, 1)
        L *= 1 - face * 0.72; L *= 1 - np.clip((-0.40 - y) / 0.03, 0, 1)
        L *= 1 - 0.8 * w("EarL_0", "EarR_0")
        eye = np.hypot(y + 0.397, z - 0.598) < 0.022
        L[eye] = 0
        L[z < 0.05] = 0
    else:
        L = 0.021 * np.clip(neck * 1.3, 0, 1) * np.clip((z - 0.40) / 0.06, 0, 1)
        L = np.maximum(L, 0.018 * np.clip((z - 0.535) / 0.015, 0, 1) * (y > -0.2) * (y < 0.03))
        L = np.maximum(L, 0.014 * tail)
        L *= 1 - np.clip((d["neck"][2][0] - 0.03 - y) / 0.04, 0, 1)
        patch = 0.5 + 0.5 * np.sin(y * 71 + 3 * np.sin(z * 53)) * np.sin(z * 67 + x * 90)
        L *= 0.35 + 0.65 * (patch > 0.33)
    return np.clip(L, 0, None) * SCALE


def shells(o, d, W, names, raw, n_layers):
    """The coat: copies of the skin, each a little further out and combed back. UV2.x is the height, 0..1."""
    L = fur_length(d, raw, W, names)
    me = o.data
    co = verts(o)
    nr = np.empty(len(me.vertices) * 3, np.float32); me.vertices.foreach_get("normal", nr); nr = nr.reshape(-1, 3)
    legs = np.clip(sum(W[:, names.index("%s_%s" % (l, s))] for l in d["legs"] for s in "BCD"), 0, 1)
    tail = np.clip(sum(W[:, names.index("Tail%d" % k)] for k in (1, 2, 3, 4)), 0, 1)
    comb = np.zeros_like(co)
    comb[:, 1] = -0.9 * (1 - legs) * (1 - tail) - 0.35 * tail     # back (the model's -Y), down
    comb[:, 2] = -0.45 * (1 - legs) * (1 - tail) - 1.0 * legs - 0.9 * tail
    comb -= nr * (comb * nr).sum(1, keepdims=True)
    tri = np.empty(len(me.loop_triangles) * 3, np.int32); me.calc_loop_triangles(); tri = np.empty(len(me.loop_triangles) * 3, np.int32); me.loop_triangles.foreach_get("vertices", tri); tri = tri.reshape(-1, 3)
    tl = np.empty(len(me.loop_triangles) * 3, np.int32); me.loop_triangles.foreach_get("loops", tl); tl = tl.reshape(-1, 3)
    uv = np.empty(len(me.loops) * 2, np.float32); me.uv_layers.active.data.foreach_get("uv", uv); uv = uv.reshape(-1, 2)
    keep = (L[tri] > 0.0022).all(1)
    tri, tl = tri[keep], tl[keep]
    used, inv = np.unique(tri, return_inverse=True); inv = inv.reshape(-1, 3)
    V, F, U, T = [], [], [], []
    for k in range(1, n_layers + 1):
        t = k / n_layers
        p = co[used] + nr[used] * (L[used] * t * (1 - 0.25 * t))[:, None] + comb[used] * (L[used] * 0.75 * t * t)[:, None]
        F.append(inv + len(used) * (k - 1)); V.append(p); U.append(uv[tl].reshape(-1, 2)); T.append(np.full(len(tri) * 3, t, np.float32))
    nm = bpy.data.meshes.new("Fur")
    nm.from_pydata(np.vstack(V).tolist(), [], np.vstack(F).tolist())
    a = nm.uv_layers.new(name="UVMap"); a.data.foreach_set("uv", np.vstack(U).astype(np.float32).ravel())
    b = nm.uv_layers.new(name="Height"); t = np.concatenate(T); b.data.foreach_set("uv", np.column_stack([t, t]).ravel())
    for p in nm.polygons:
        p.use_smooth = True
    nm.normals_split_custom_set_from_vertices(np.tile(nr[used], (n_layers, 1)).tolist())
    f = bpy.data.objects.new("Fur", nm)
    bpy.context.collection.objects.link(f)
    nm.materials.append(bpy.data.materials.new("fur"))
    set_weights(f, names, np.tile(W[used], (n_layers, 1)))
    print("[dogs] fur: %d triangles in %d layers" % (len(nm.polygons), n_layers))
    return f


def slab(o, cuts, lift, thick, mat, side=None):
    """A piece of Bruno's skin between planes (raw point, raw normal that points out of the piece), lifted off him and
    given a thickness: the straps and the vest of the dog house, which therefore sit on him."""
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index != 0], context="FACES")
    for (y, z), (ny, nz) in cuts:
        n = (MAP.to_3x3() @ Vector((0, ny, nz))).normalized()
        bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=P(y, z), plane_no=n, clear_outer=True, dist=1e-5)
    inv = MAP.inverted()
    if side:
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if not side(inv @ f.calc_center_median())], context="FACES")
    bm.normal_update()
    inner = [v for v in bm.verts if not v.is_boundary]
    for _ in range(10):
        bmesh.ops.smooth_vert(bm, verts=inner, factor=0.5, use_axis_x=True, use_axis_y=True, use_axis_z=True)
    bm.normal_update()
    for v in bm.verts:
        v.co += v.normal * lift
    bm.normal_update()
    top = bm.faces[:]
    r = bmesh.ops.extrude_face_region(bm, geom=top, use_keep_orig=True)
    for v in [x for x in r["geom"] if isinstance(x, bmesh.types.BMVert)]:
        v.co += v.normal * thick
    bmesh.ops.delete(bm, geom=top, context="FACES_ONLY")     # (nobody sees the inside)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return make(o, bm, [mat])


def make(o, bm, mats):
    """An object of a bmesh that carries o's vertex groups."""
    me = bpy.data.meshes.new("part")
    bm.to_mesh(me)
    bm.free()
    for m in mats:
        me.materials.append(bpy.data.materials.get(m) or bpy.data.materials.new(m))
    for p in me.polygons:
        p.use_smooth = True
        if p.material_index >= len(mats):
            p.material_index = 0
    x = bpy.data.objects.new("part", me)
    bpy.context.collection.objects.link(x)
    for vg in o.vertex_groups:
        x.vertex_groups.new(name=vg.name)
    return x


def lump(o, shape, mat, bones):
    """A small solid (shape fills a bmesh) held by the bones {name: weight}."""
    bm = bmesh.new()
    shape(bm)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    x = make(o, bm, [mat])
    for n, w in bones.items():
        x.vertex_groups[n].add(list(range(len(x.data.vertices))), w, "REPLACE")
    return x


def joined(parts, name):
    active(parts[0])
    for p in parts:
        p.select_set(True)
    bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    o.name = name
    return o


def copy(o):
    x = o.copy()
    x.data = o.data.copy()
    bpy.context.collection.objects.link(x)
    return x


def gear(o, d):
    """Levels 1 to 4 of the dog house: collar and bell, leather vest, spiked harness, Nachtglas harness."""
    bm = bmesh.new()
    bm.from_mesh(o.data)
    tree = BVHTree.FromBMesh(bm)
    bm.free()
    a, b = Vector(d["neck"][0]), Vector(d["neck"][1])
    u = (b - a).normalized()
    c = a + (b - a) * 0.62
    neck = {"Neck1_0": 0.8, "Neck2_0": 0.2}

    def on(y, z, dx, dy, dz, out=0.0):
        """Where a ray from a raw place inside him leaves the skin."""
        dirv = (MAP.to_3x3() @ Vector((dx, dy, dz))).normalized()
        o0 = P(y, z)
        hit, n, _, _ = tree.ray_cast(o0 + dirv * 0.5, -dirv)
        return (hit if hit else o0) + dirv * out, dirv
    collar = slab(o, [(tuple(c + u * 0.0125), tuple(u)), (tuple(c - u * 0.0125), tuple(-u))], 0.015, 0.007, "leather_red", lambda q: q.z > 0.40)
    throat, dn = on(c.x, c.y, 0, -u.y, u.x * -1 if u.x > 0 else u.x, 0.0)
    down = (MAP.to_3x3() @ Vector((0, -u.y, u.x))).normalized()
    throat, _ = on(c.x, c.y, 0, -u.y, u.x, 0.034)
    bell = lump(o, lambda m: (bmesh.ops.create_uvsphere(m, u_segments=14, v_segments=10, radius=0.0165, matrix=Matrix.Translation(throat))), "metal_brass", neck)
    eye = lump(o, lambda m: (bmesh.ops.create_cone(m, cap_ends=True, segments=10, radius1=0.006, radius2=0.006, depth=0.016, matrix=Matrix.Translation(throat - down * 0.014) @ down.to_track_quat("Z", "X").to_matrix().to_4x4())), "metal_brass", neck)
    lv1 = [collar, bell, eye]
    vest = slab(o, [((-0.165, 0.5), (-1, 0.25)), ((0.10, 0.5), (1, 0)), ((0, 0.335), (0, -1))], 0.010, 0.006, "leather_brown", lambda q: q.z > 0.3)
    straps = [slab(o, [((y0, 0.4), (-1, 0)), ((y0 + 0.026, 0.4), (1, 0))], 0.0135, 0.006, "leather_dark", lambda q: q.y > -0.085) for y0 in (-0.062, 0.050)]
    lv2 = [vest] + straps
    spikes = []
    for i in range(11):
        t = math.tau * i / 11
        h, q = on(c.x, c.y, math.sin(t), -u.y * math.cos(t) * -1, u.x * math.cos(t) * -1, 0.016)
        spikes.append(lump(o, lambda m, h=h, q=q: bmesh.ops.create_cone(m, cap_ends=True, segments=8, radius1=0.0085, radius2=0.0006, depth=0.036, matrix=Matrix.Translation(h + q * 0.016) @ q.to_track_quat("Z", "X").to_matrix().to_4x4()), "metal_steel", neck))
    for s in (-1, 1):
        for i in range(8):
            for dz in (0.30, -0.15):
                h, q = on(-0.145 + 0.033 * i, 0.44, s, 0, dz, 0.0165)
                spikes.append(lump(o, lambda m, h=h: bmesh.ops.create_uvsphere(m, u_segments=8, v_segments=6, radius=0.0065, matrix=Matrix.Translation(h)), "metal_steel", {"Body": 1.0}))
    tubes = []
    for s in (-1, 1):
        ends = [on(y, 0.45, s * 0.42, 0, 1, 0.027)[0] for y in (-0.115, 0.06)]
        ax = (ends[1] - ends[0]); mid = (ends[0] + ends[1]) / 2; rot = ax.to_track_quat("Z", "X").to_matrix().to_4x4()
        tubes.append(lump(o, lambda m: bmesh.ops.create_cone(m, cap_ends=True, segments=14, radius1=0.0145, radius2=0.0145, depth=ax.length * 0.82, matrix=Matrix.Translation(mid) @ rot), "glow_violet", {"Body": 1.0}))
        for e in (-1, 1):
            tubes.append(lump(o, lambda m: bmesh.ops.create_cone(m, cap_ends=True, segments=14, radius1=0.0185, radius2=0.0185, depth=ax.length * 0.13, matrix=Matrix.Translation(mid + ax * 0.44 * e) @ rot), "metal_steel", {"Body": 1.0}))
    out = []
    for lv, parts in enumerate((lv1, lv1 + lv2, lv1 + lv2 + spikes, lv1 + lv2 + spikes + tubes)):
        out.append(joined([copy(x) for x in parts], "Gear%d" % (lv + 1)))
    for x in lv1 + lv2 + spikes + tubes:
        bpy.data.objects.remove(x)
    return out


def three(o, d, name):
    """The hound: the same body with two more heads, each its own neck grown out of the shoulders."""
    x = copy(o)
    x.name = name
    me = x.data
    gs = {g.index: g.name for g in x.vertex_groups}
    hb = ("Neck1_0", "Neck2_0", "Head_0", "Jaw_0", "EarL_0", "EarR_0")
    for h in (1, 2):
        for n in hb:
            x.vertex_groups.new(name=n[:-1] + str(h))
    ids = {g.name: g.index for g in x.vertex_groups}
    nk = P(*d["neck"][0])
    bm = bmesh.new()
    bm.from_mesh(me)
    dl = bm.verts.layers.deform.verify()
    hold = {v: sum(w for g, w in v[dl].items() if gs.get(g) in hb) for v in bm.verts}
    seed = [f for f in bm.faces if min(hold[v] for v in f.verts) > 0.25]
    copies = []
    for h in (1, 2):
        r = bmesh.ops.duplicate(bm, geom=seed)
        copies.append((h, [(r["vert_map"][v], hold[v]) for v in {v for f in seed for v in f.verts}]))

    def xf(h):
        sx, back, yaw, lift = HEADS3[h]
        # (the game's frame: x right, y up, z back; here x right, z up, -y back)
        return Matrix.Translation(nk + Vector((sx, -back, lift))) @ Matrix.Rotation(yaw, 4, "Z") @ Matrix.Translation(-nk)
    sm = lambda a, b, t: (lambda k: k * k * (3 - 2 * k))(min(1.0, max(0.0, (t - a) / (b - a))))
    for v, w in hold.items():
        if w > 0:
            v.co = v.co.lerp(xf(0) @ v.co, sm(0.05, 0.9, w))
    for h, vs in copies:
        m = xf(h)
        for v, w in vs:
            v.co = v.co.lerp(m @ v.co, sm(0.25, 0.85, w))
            row = {ids[gs[g][:-1] + str(h)] if gs.get(g) in hb else g: q for g, q in v[dl].items()}
            v[dl].clear()
            for g, q in row.items():
                v[dl][g] = q
    bm.to_mesh(me)
    bm.free()
    return x


def rig(obs, seg, d, heads):
    """A plain armature with the game's bone names, so the file carries each vertex's bones by name."""
    arm = bpy.data.objects.new("Rig", bpy.data.armatures.new("Rig"))
    bpy.context.collection.objects.link(arm)
    active(arm)
    bpy.ops.object.mode_set(mode="EDIT")
    for n, (a, b) in seg.items():
        for h in range(heads if n.endswith("_0") else 1):
            e = arm.data.edit_bones.new(n[:-1] + str(h) if n.endswith("_0") else n)
            e.head, e.tail = a, b
    bpy.ops.object.mode_set(mode="OBJECT")
    for o in obs:
        o.parent = arm
        m = o.modifiers.new("Armature", "ARMATURE")
        m.object = arm
    return arm


def export(obs, folder, arm):
    os.makedirs(folder, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for x in obs + [arm]:
        x.select_set(True)
        if x is not arm and not x.name.startswith("M_"):   # (no piece may share its name with a bone)
            x.name = "M_" + x.name
    bpy.context.view_layer.objects.active = obs[0]
    bpy.ops.export_scene.gltf(filepath=os.path.join(folder, "model.glb"), export_format="GLB", use_selection=True, export_yup=True, export_apply=False,
                              export_animations=False, export_skins=True, export_materials="EXPORT", export_image_format="NONE", export_normals=True, export_tangents=True)


def look(obs, out):
    """Four views for a check by eye."""
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_EEVEE" if "BLENDER_EEVEE" in [e.identifier for e in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items] else "BLENDER_EEVEE_NEXT"
    for x in bpy.context.scene.objects:
        x.hide_render = x not in obs
    w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (.55, .58, .62, 1); w.node_tree.nodes["Background"].inputs[1].default_value = 0.9
    l = bpy.data.objects.new("s", bpy.data.lights.new("s", "SUN")); l.data.energy = 3.0; l.rotation_euler = (.7, .3, 2.2); sc.collection.objects.link(l)
    cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); cam.data.type = "ORTHO"; cam.data.ortho_scale = 1.35; sc.collection.objects.link(cam); sc.camera = cam
    sc.render.resolution_x = 900; sc.render.resolution_y = 700
    c = Vector((0, 0.0, 0.42))
    for i, v in enumerate([(1, 0, 0), (0.6, 0.75, 0.3), (0, 1, 0.05), (-0.7, -0.6, 0.5)]):
        v = Vector(v).normalized(); cam.location = c + v * 3; cam.rotation_euler = (-v).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = out + "_%d.png" % i
        bpy.ops.render.render(write_still=True)


def skin_for_look(o, folder, name):
    """The baked maps back on the thin mesh, for the check by eye."""
    m = o.data.materials[0]
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial"); b = nt.nodes.new("ShaderNodeBsdfPrincipled"); nt.links.new(b.outputs[0], out.inputs[0])
    def tex(k, cs):
        n = nt.nodes.new("ShaderNodeTexImage"); n.image = bpy.data.images.load(os.path.join(folder, "%s_%s.png" % (name, k))); n.image.colorspace_settings.name = cs
        return n
    nt.links.new(tex("albedo", "sRGB").outputs[0], b.inputs["Base Color"])
    nm = nt.nodes.new("ShaderNodeNormalMap"); nt.links.new(tex("normal", "Non-Color").outputs[0], nm.inputs["Color"]); nt.links.new(nm.outputs[0], b.inputs["Normal"])
    sp = nt.nodes.new("ShaderNodeSeparateColor"); nt.links.new(tex("orm", "Non-Color").outputs[0], sp.inputs[0]); nt.links.new(sp.outputs[1], b.inputs["Roughness"])
    for n, c, r in (("mouth", (.09, .018, .018, 1), .45), ("tongue", (.52, .16, .16, 1), .35), ("bone", (.75, .68, .5, 1), .4), ("glow", (1, .4, .1, 1), .4), ("leather_red", (.3, .03, .025, 1), .6), ("leather_brown", (.16, .08, .04, 1), .6),
                    ("leather_dark", (.07, .035, .02, 1), .6), ("metal_brass", (.7, .5, .2, 1), .3), ("metal_steel", (.5, .5, .5, 1), .3), ("glow_violet", (.5, .2, 1, 1), .3)):
        q = bpy.data.materials.get(n)
        if q:
            q.use_nodes = True
            bs = q.node_tree.nodes["Principled BSDF"]; bs.inputs["Base Color"].default_value = c; bs.inputs["Roughness"].default_value = r
            if n.startswith("metal"):
                bs.inputs["Metallic"].default_value = 1.0


def main():
    jf = os.path.join(ROOT, "data", "gravelight", "dog_models.json")
    table = json.load(open(jf, encoding="utf-8")) if os.path.exists(jf) else {}
    table["_doc"] = "T-644: where the joints of each dog's body are (metres, the model's frame: nose toward -Z, +X its right, the ground at y 0), written by tools_src/blender/characters/dogs/build_dogs.py with the models in assets/ours/characters/dogs. DogMesh and DogRig read it."
    check = os.path.join(ROOT, "build", "dogs")
    for key, d in DOGS.items():
        if WHICH not in ("all", key):
            continue
        reset()
        folder = os.path.join(ROOT, "assets", "ours", "characters", "dogs", d["name"])
        tex = os.path.join(folder, "textures")
        high = load(os.path.join(SRC, "dog%s.glb" % key))
        if d["name"] == "bruno":
            tidy_belly(high)
        low = thin(high, d["tris"])
        unwrap(low)
        maps = bake(high, low, None, d["tex"], d)
        write_maps(maps, d, tex, d["name"])
        bpy.data.objects.remove(high)
        low.data.transform(MAP)
        for n in ("mouth", "tongue", "bone", "glow"):
            low.data.materials.append(bpy.data.materials.new(n))
        seg, joints = skeleton(d)
        names, W, raw = weigh(low, d, seg)
        names, W = jaw_weights(W, names, raw, d)
        set_weights(low, names, W)
        fur_src = copy(low)
        active(fur_src)
        m = fur_src.modifiers.new("d", "DECIMATE")
        m.ratio = d["fur_tris"] / len(fur_src.data.polygons)
        bpy.ops.object.modifier_apply(modifier="d")
        fw = np.zeros((len(fur_src.data.vertices), len(names)), np.float32)
        gi = {g.index: names.index(g.name) for g in fur_src.vertex_groups}
        for v in fur_src.data.vertices:
            for g in v.groups:
                fw[v.index, gi[g.group]] = g.weight
        fur = shells(fur_src, d, fw, names, (np.array(MAP.inverted().to_3x3()) @ verts(fur_src).T).T, d["layers"])
        bpy.data.objects.remove(fur_src)
        extra = []
        if d["name"] == "bruno":
            extra = gear(low, d)
            open_mouth(low, d)
        else:
            part_teeth(low)
            eyes(low, d, seg)
        low.name = "Body"
        seg["Jaw_0"] = (P(*d["jaw"]), P(d["nose"][0], d["nose"][1] - 0.03))
        obs = [low, fur] + extra
        export(obs, folder, rig(obs, seg, d, 1))
        table[d["name"]] = joints
        print("[dogs] %s: body %d triangles, fur %d, gear %s" % (d["name"], len(low.data.polygons), len(fur.data.polygons), [len(x.data.polygons) for x in extra]))
        skin_for_look(low, tex, d["name"])
        look([low] + extra[3:], os.path.join(check, "low_" + d["name"]))
        if d["name"] == "totenhund":
            for x in obs:
                x.parent = None
                for m in list(x.modifiers):
                    x.modifiers.remove(m)
            hb, hf = three(low, d, "Body"), three(fur, d, "Fur")
            bpy.data.objects.remove(low); bpy.data.objects.remove(fur)
            for a in [q for q in bpy.data.objects if q.type == "ARMATURE"]:
                bpy.data.objects.remove(a)
            hb.name, hf.name = "Body", "Fur"
            export([hb, hf], os.path.join(ROOT, "assets", "ours", "characters", "dogs", "hoellenhund"), rig([hb, hf], seg, d, 3))
            look([hb], os.path.join(check, "low_hoellenhund"))
            print("[dogs] hoellenhund: body %d triangles, fur %d" % (len(hb.data.polygons), len(hf.data.polygons)))
    with open(jf, "w", encoding="utf-8", newline="\n") as f:
        json.dump(table, f, indent=1)
        f.write("\n")


main()
