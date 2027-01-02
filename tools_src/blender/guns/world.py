"""Build only the world meshes of the retained hero, Type 100 and wonder models.
Keep the original GLB node hierarchy, materials and external atlas references.
"""
import json
from pathlib import Path
import struct
import sys
import bpy
import bmesh
import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
DB = json.loads((ROOT/'data/gravelight/weapons/models.json').read_text())['weapons']


def reduce_glb(path, target):
    raw = path.read_bytes()
    n = struct.unpack_from('<I',raw,12)[0]
    doc = json.loads(raw[20:20+n])
    original = raw[28+n:]
    old_views = doc['bufferViews']
    old_access = doc['accessors']
    output = bytearray()
    doc['bufferViews'] = []
    doc['accessors'] = []
    assert all('uri' in im for im in doc['images']) and 'animations' not in doc

    def read(idx):
        a = old_access[idx]
        view = old_views[a['bufferView']]
        dtype = {5126:'<f4',5125:'<u4',5123:'<u2',5121:'u1'}[a['componentType']]
        shape = (a['count'],{'VEC3':3,'VEC2':2,'SCALAR':1}[a['type']])
        offset = a.get('byteOffset',0)+view.get('byteOffset',0)
        stride = view.get('byteStride',shape[1]*np.dtype(dtype).itemsize)
        return np.ndarray(shape,dtype,original,offset,(stride,np.dtype(dtype).itemsize))

    def write(data, kind):
        data = np.array(data,dtype='<u4' if kind=='SCALAR' else '<f4')
        a = dict(bufferView=len(doc['bufferViews']),componentType=5125 if kind=='SCALAR' else 5126,
                 type=kind,count=len(data))
        if kind=='VEC3':
            a.update(min=data.min(axis=0).tolist(),max=data.max(axis=0).tolist())
        doc['bufferViews'].append(dict(buffer=0,byteOffset=len(output),byteLength=data.nbytes))
        doc['accessors'].append(a)
        output.extend(data.tobytes())
        return len(doc['accessors'])-1

    bpy.ops.wm.read_factory_settings(use_empty=True)
    primitives = [p for mesh in doc['meshes'] for p in mesh['primitives']]
    total = sum(old_access[p['indices']]['count']//3 for p in primitives)
    triangles = 0
    for prim in primitives:
        attrs = prim['attributes']
        vertices = read(attrs['POSITION'])
        faces = read(prim['indices']).reshape(-1,3)
        uv = read(attrs['TEXCOORD_0'])
        mesh = bpy.data.meshes.new('mesh')
        mesh.from_pydata(vertices.tolist(), [], faces.tolist())
        layer = mesh.uv_layers.new()
        layer.data.foreach_set('uv',uv[faces].astype('f').ravel())
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.remove_doubles(bm,verts=list(bm.verts),dist=1e-6)
        bm.to_mesh(mesh)
        bm.free()
        obj = bpy.data.objects.new('world',mesh)
        bpy.context.scene.collection.objects.link(obj)
        mod = obj.modifiers.new('World','DECIMATE')
        mod.ratio = min(1,max(24/len(faces), target/total))
        mod.use_collapse_triangulate = True
        ev = obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
        low = ev.data
        low.calc_loop_triangles()
        assert len(low.loop_triangles)>0
        corners = [j for tri in low.loop_triangles for j in tri.loops]
        indices = {}
        for j in corners:
            v = low.vertices[low.loops[j].vertex_index]
            k = tuple(v.co)+tuple(v.normal)+tuple(low.uv_layers.active.data[j].uv)
            indices.setdefault(k,len(indices))
        data = np.array(list(indices))
        attrs['POSITION'] = write(data[:,:3],'VEC3')
        attrs['NORMAL'] = write(data[:,3:6],'VEC3')
        attrs['TEXCOORD_0'] = write(data[:,6:],'VEC2')
        def index(j):
            v = low.vertices[low.loops[j].vertex_index]
            return indices[tuple(v.co)+tuple(v.normal)+tuple(low.uv_layers.active.data[j].uv)]
        prim['indices'] = write([index(j) for j in corners],'SCALAR')
        triangles += len(corners)//3
        bpy.data.objects.remove(obj,do_unlink=True)
    doc['buffers'] = [dict(byteLength=len(output))]
    result = json.dumps(doc,separators=(',',':')).encode()
    result += b' '*(-len(result)%4)
    assert triangles<=6000,triangles
    path.with_name('world.glb').write_bytes(struct.pack('<4sIII4s',b'glTF',2,len(result)+len(output)+28,len(result),b'JSON')+
                                            result+struct.pack('<I4s',len(output),b'BIN\0')+output)
    return triangles


IDS = ('type100','thompson','m1_garand','kar98k','ashlight','totenglocke','elmsfeuer','lodestone','undertow','moon_sickle','suncatcher')
picked = sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else IDS     # blender ... -- ashlight undertow
file = HERE/'reports/world.json'
report = json.loads(file.read_text()) if file.exists() else {}
for wid in picked:
    report[wid] = reduce_glb(ROOT/DB[wid]['glb'][6:],5200)
    print(wid, report[wid])
file.write_text(json.dumps(report,indent=1)+'\n')
