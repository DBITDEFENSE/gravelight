"""Build the Gravelight first-person service pistol, starting from TastyTony's
CC BY 4.0 model (pack by Pichuliru, see tt-m1911/SOURCE.txt). Keep the donor
coordinates, moving groups and sights. Only visible game art is modelled.

From the repo root:
blender -b --factory-startup --python-exit-code 1 -P tools_src/blender/guns/service_pistol.py -- /tmp/service.glb
godot --headless -s tools_src/blender/guns/pack_service.gd -- /tmp/service.glb
python -I tools/assets_manifest.py
"""
from pathlib import Path
import math
import sys

import bpy
import bmesh
from mathutils import Vector
from mathutils.bvhtree import BVHTree

FOLDER = Path(__file__).resolve().parents[3] / 'assets/third_party/opengameart/tt-m1911'
SLATE = (.112, .128, .149)
BLUE = (.063, .079, .099)
BLACK = (.021, .026, .034)
NICKEL = (.39, .38, .33)
STEEL = (.25, .266, .274)
WALNUT = (.264, .084, .032)
IVORY = (.86, .78, .55)
SCALE = 985.9


def studio(v):
    x, y, z = v
    return Vector((-y*SCALE, (x+.0181)*SCALE+8, (z-.0151)*SCALE-6))


def native(v):
    x, y, z = v
    return Vector(((y-8)/SCALE-.0181, -x/SCALE, (z+6)/SCALE+.0151))


def paint(obj, color):
    mesh = obj.data
    layer = mesh.color_attributes.new(name='Finish', type='FLOAT_COLOR', domain='POINT')
    for vert in mesh.vertices:
        layer.data[vert.index].color = (*color, 1)


def detail(obj, color, radius):
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    if radius:
        mod = obj.modifiers.new('Rounded highlights', 'BEVEL')
        mod.width = radius
        mod.segments = 2
        mod.harden_normals = True
        bpy.ops.object.modifier_apply(modifier=mod.name)
        mod = obj.modifiers.new('Face normals', 'WEIGHTED_NORMAL')
        bpy.ops.object.modifier_apply(modifier=mod.name)
    paint(obj, color)
    pieces.append(obj)


def pad(pos, size, color, radius=.17, tilt=0):
    bpy.ops.mesh.primitive_cube_add(size=1, location=pos, rotation=(tilt, 0, 0))
    obj = bpy.context.object
    obj.scale = size
    detail(obj, color, radius)


def disk(pos, radius, depth, color, axis='X', bevel=.1):
    rot = {'X': (0, math.pi/2, 0), 'Y': (math.pi/2, 0, 0), 'Z': (0, 0, 0)}[axis]
    bpy.ops.mesh.primitive_cylinder_add(vertices=20, radius=radius, depth=depth,
                                       location=pos, rotation=rot)
    detail(bpy.context.object, color, bevel)


def panel(side):
    # Crown and return the walnut into the frame instead of a flat cutout.
    verts, faces = [], []
    for x, inset in [(8.3, 0), (11.5, 0), (13.2, 1.4), (14.2, 4.2), (14.6, 8)]:
        for i in range(48):
            a = math.tau * i / 48
            def curve(t):
                return math.copysign(abs(t)**.39, t)
            z = -37.5 + (43-inset)*curve(math.sin(a))
            y = -38.6 + .365*(z+37.5) + (16.8-inset)*curve(math.cos(a))
            verts.append((x*side, y, z))
    for i in range(48):
        for j in range(4):
            k = j*48+i
            n = j*48+(i+1)%48
            faces.append((k, n, n+48, k+48))
    faces.append(tuple(range(192, 240)))
    mesh = bpy.data.meshes.new('Walnut')
    mesh.from_pydata(verts, [], faces if side > 0 else [f[::-1] for f in faces])
    for poly in mesh.polygons:
        poly.use_smooth = True
    obj = bpy.data.objects.new('Walnut', mesh)
    bpy.context.collection.objects.link(obj)
    paint(obj, WALNUT)
    pieces.append(obj)
    for y, z in [(-26.5, -5), (-50.5, -70)]:
        disk((side*14.25, y, z), 4.55, 1.1, BLACK)
        disk((side*14.8, y, z), 3.65, .54, STEEL)
        pad((side*15.08, y, z), (.17, 6.6, .82), BLACK, .06, .4*side)
    disk((side*14.55, -38.6, -37.5), 5.6, .55, NICKEL)
    disk((side*14.87, -38.6, -37.5), 4.8, .25, BLACK, bevel=.04)
    # The chapel's split bell motif, inlaid on both cheeks.
    pad((side*15.03, -38.6, -36.8), (.21, 3.7, 4.3), NICKEL, .1)
    pad((side*15.03, -38.6, -38.9), (.22, 5.6, .68), NICKEL, .08)
    disk((side*15.03, -38.6, -39.85), .61, .22, NICKEL, bevel=.04)
    pad((side*15.15, -38.45, -37.4), (.09, .65, 3.5), BLACK, 0, -.23)


def refine(obj):
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    for v in bm.verts:
        v.co = studio(v.co)
    if obj.name == 'Body':
        # Remove just the old red slabs and hexagonal fasteners by island.
        bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=.001)
        pending = set(bm.verts)
        while pending:
            stack, island = [pending.pop()], []
            while stack:
                v = stack.pop()
                island.append(v)
                for e in v.link_edges:
                    other = e.other_vert(v)
                    if other in pending:
                        pending.remove(other)
                        stack.append(other)
            if min(abs(v.co.x) for v in island) > 8 and min(v.co.z for v in island) < 0 and max(abs(v.co.x) for v in island) > 12:
                if min(v.co.z for v in island) < -5 or max(v.co.z for v in island) < 8:
                    bmesh.ops.delete(bm, geom=island, context='VERTS')
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.materials.clear()
    paint(obj, {'Slide': SLATE, 'Body': BLUE, 'Mag': SLATE, 'Hammer': STEEL,
                'Trigger': STEEL}[obj.name])
    pieces.clear()
    if obj.name == 'Body':
        for s in (-1, 1):
            panel(s)
            disk((s*9.45, 23.17, 14.5), 2.95, .75, STEEL)
            disk((s*9.86, 23.17, 14.5), 2.28, .21, BLUE, bevel=.04)
            disk((s*9.5, -51.7, 14.5), 2.34, .8, STEEL)
            for j in range(6):
                pad((s*10.08, -42.1-j*1.9, 16.85), (3.35, .75, .66), SLATE, .18)
        # Glints on the hood and the rear grip strap.
        pad((.35, 25, 43.54), (12.9, 37.3, .5), STEEL, .21)
        for i in range(7):
            pad(((i-3)*1.56, -70.8, -54.5), (.68, 1.95, 44), SLATE, .25, -.38)
    elif obj.name == 'Slide':
        for s in (-1, 1):
            # Rolled lips on the sight dots. The notch stays clear.
            pad((s*3.93, -38.93, 47.32), (4.61, 1.82, 4.63), BLUE, .34)
            disk((s*3.93, -39.87, 47.32), 1.73, .42, STEEL, 'Y', .12)
            disk((s*3.93, -40.11, 47.32), 1.51, .29, BLACK, 'Y', .06)
            disk((s*3.93, -40.28, 47.32), 1.17, .19, IVORY, 'Y', .05)
            # Soft shoulders on the rear slide. The step below the sight
            # follows the sloping back plane of the low-detail casting.
            pad((s*6.02, -51.37, 39.26), (4.15, 1.85, 7.36), BLUE, .48, -.39)
            for j in range(6):
                pad((s*6.03, -53.44+j*.386, 36.97+j*.92),
                    (3.39, .34, .38), SLATE, .11, -.39)
            # Recessed side border, roll mark and witness line.
            pad((s*10.34, 66, 22.1), (.13, 113, .43), STEEL, 0)
            pad((s*10.35, 61, 29.9), (.12, 39, .37), BLACK, 0)
            for k in range(3):
                pad((s*10.36, 44+2*k, 32), (.14, 1.1, 2.65), NICKEL, 0, -.36)
        pad((0, 120.68, 46.54), (2.04, 3.34, 3.85), BLUE, .36)
        pad((0, 118.98, 46.98), (1.39, .46, 2.42), IVORY, .11)
        pad((0, -54.2, 29.1), (8.04, 2.75, 11.5), BLACK, .24)
        pad((6.12, -53.24, 31.32), (5.65, 3.67, 8.06), BLUE, .52)
        disk((6.12, -55.1, 32.4), 2.62, .71, BLUE, 'Y')
        disk((6.12, -55.47, 32.4), 2.04, .38, SLATE, 'Y')
        for j in range(5):
            pad((0, -55.61, 26.7+1.83*j), (7.3, .15, .55), SLATE, .05)
    elif obj.name == 'Mag':
        for s in (-1, 1):
            for j in range(6):
                disk((s*6.46, -17.1-4.48*j, .2-12.37*j), 1.92, .29, BLACK, bevel=.06)
        pad((0, -47.5, -85.74), (11.4, 30, .7), BLACK, .32)
    elif obj.name == 'Hammer':
        for i in range(5):
            pad((0, -67.1+i*1.76, 40.05-i*.26), (6.94, .9, 1.28), SLATE, .21, -.21)
    if pieces:
        bpy.ops.object.select_all(action='DESELECT')
        for o in pieces + [obj]:
            o.select_set(True)
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.join()
    obj.data.calc_loop_triangles()


def finish(parts):
    # Short contact shadows stay local to a moving part. No baked lighting.
    for obj in parts:
        mesh = obj.data
        tree = BVHTree.FromPolygons([v.co for v in mesh.vertices], [p.vertices[:] for p in mesh.polygons])
        layer = mesh.color_attributes['Finish']
        for v in mesh.vertices:
            n = v.normal
            p = v.co + .035*n
            obscured = 0
            for i in range(16):
                z = (i+.5)/8-1
                r = math.sqrt(1-z*z)
                ray = Vector((r*math.cos(i*2.4), r*math.sin(i*2.4), z))
                if ray.dot(n) > 0 and tree.ray_cast(p, ray, 5)[0] is not None:
                    obscured += 1
            c = layer.data[v.index]
            c.color = (*[a*(1-.055*min(8, obscured)) for a in c.color[:3]], 1)
        for v in mesh.vertices:
            v.co = native(v.co)
        mesh.update()


if __name__ == '__main__':
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(FOLDER / 'model.glb'))
    pieces = []
    parts = [o for o in bpy.context.scene.objects if o.type == 'MESH']
    for obj in parts:
        refine(obj)
    finish(parts)
    count = sum(len(o.data.loop_triangles) for o in parts)
    print('Triangles:', count)
    assert 0 < count <= 30000
    bpy.ops.export_scene.gltf(filepath=sys.argv[-1], export_format='GLB', export_materials='NONE',
                              export_vertex_color='ACTIVE', export_all_vertex_colors=True)
