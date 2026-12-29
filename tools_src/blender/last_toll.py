"""Original Last Toll shell study. Run from the repo root in a clean Blender process:
blender -b --factory-startup --python-exit-code 1 -P tools_src/blender/last_toll.py -- /tmp/last_toll.glb
Use a new output path. Front is Godot -Z. Rotate ClapperPivot on local Z to swing.
"""
import math
import sys
from pathlib import Path

import bpy

if not bpy.app.background or bpy.data.filepath:
    raise RuntimeError("Run in a fresh background Blender session.")
out = Path(sys.argv[sys.argv.index("--") + 1]).resolve()
if out.suffix != ".glb" or out.exists():
    raise ValueError("Choose a new .glb output path")

bpy.ops.wm.read_factory_settings(use_empty=True)


def finish(name, rgb, metal, rough, glow=0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get("Principled BSDF")
    for field, value in [("Base Color", (*rgb, 1)), ("Metallic", metal),
                         ("Roughness", rough), ("Emission Color", (*rgb, 1)),
                         ("Emission Strength", glow)]:
        shader.inputs[field].default_value = value
    return mat


bronze = finish("Oxidized bronze", (.23, .119, .055), .77, .46)
edge = finish("Burnished trim", (.49, .28, .105), .86, .33)
iron = finish("Cold iron", (.047, .055, .063), .73, .42)
glass = finish("Nachtglas", (.32, .037, .83), .1, .23, 2.8)


def empty(name, height=0):
    obj = bpy.data.objects.new(name, None)
    bpy.context.collection.objects.link(obj)
    obj.location.z = height
    return obj


root = empty("LastToll")
pivot = empty("ClapperPivot", 1.68)
pivot.parent = root


def lathe(name, profile, mat, parent=root, split=False, steps=64):
    # Closed radial section. The missing wedge widens toward the lip.
    verts, faces = [], []
    n = len(profile)
    for i in range(steps + int(split)):
        for radius, z in profile:
            gap = .12 + .54 * (1 - z / 1.8) ** 2 if split else 0
            angle = math.pi / 2 + gap + (math.tau - 2 * gap) * i / steps
            verts.append((radius * math.cos(angle), radius * math.sin(angle), z))
    for i in range(steps):
        for j in range(n):
            a, b = i*n, ((i+1) % (steps + int(split)))*n
            k = (j+1) % n
            faces.append((a+j, b+j, b+k, a+k))
    if split:
        faces.extend([tuple(range(n)), tuple(reversed(range(steps*n, (steps+1)*n)))])
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.parent = parent
    mesh.materials.append(mat)
    for p in mesh.polygons:
        p.use_smooth = p.index < steps*n
    bevel = obj.modifiers.new("Cast edges", "BEVEL")
    bevel.width = .006
    bevel.segments = 2
    bevel.limit_method = "ANGLE"
    return obj


lathe("Broken mantle", [(1.02, 0), (1.04, .06), (1, .14), (.88, .25),
      (.78, .42), (.68, .71), (.58, 1.36), (.56, 1.53), (.49, 1.66),
      (.32, 1.74), (.09, 1.76), (.09, 1.67), (.3, 1.65), (.47, 1.51),
      (.59, .7), (.69, .38), (.81, .18), (.9, 0)], bronze, split=True)
for i, (r, z, w) in enumerate([(1.04,.06,.036), (.885,.25,.018),
                               (.6,1.29,.018), (.58,1.42,.042)]):
    lathe("Relief_%d" % i, [(r+.018,z-w), (r+.025,z), (r+.018,z+w),
                           (r-.04,z+w), (r-.04,z-w)], edge, split=True)
lathe("Crown", [(.24,1.71), (.24,1.81), (.16,1.88), (.07,1.88), (.07,1.71)], iron)
lathe("Stem", [(.046,-1.48), (.046,.06), (.015,.06), (.015,-1.48)], iron, pivot, steps=24)
lathe("Clapper", [(.05,-1.66), (.2,-1.54), (.25,-1.35), (.17,-1.16),
                  (.06,-1.1), (.035,-1.1), (.035,-1.66)], glass, pivot, steps=12)
for i, (r,z) in enumerate([(.21,-1.53), (.24,-1.3), (.16,-1.15)]):
    lathe("Cage_%d" % i, [(r+.02,z-.02),(r+.02,z+.02),(r-.045,z+.02),
                          (r-.045,z-.02)], iron, pivot, steps=12)

bpy.ops.export_scene.gltf(filepath=str(out), export_format="GLB", export_apply=True)
