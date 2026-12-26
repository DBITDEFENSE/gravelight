"""A reusable 2048 square trim sheet for the production guns. Directional wood and scuffed bevels.
Project across an entire part, choosing axes per face so endgrain never stretches around a corner.
"""
from pathlib import Path
import math
import shutil
import numpy as np
import bpy
import wonder_lib as W

# display RGB, perceptual roughness, metallic fraction
TILES = {
    'blue': ((52,60,69),.39,.94), 'steel': ((133,134,132),.33,.95),
    'wood_dark': ((106,62,36),.45,.01), 'wood_handle': ((75,41,27),.38,.01),
    'brass': ((201,155,91),.34,.86), 'iron': ((84,79,76),.51,.92),
    'rubber': ((33,30,26),.77,.01), 'paint_fieldgrey': ((80,85,65),.57,.16),
    'paint_oxide': ((145,53,33),.56,.09), 'copper': ((171,93,58),.31,.95),
    'paint_black': ((38,37,38),.6,.1), 'leather': ((91,57,34),.67,.01),
    'edge': ((104,106,109),.28,.96), 'grain_end': ((75,46,34),.52,.01),
    'wood': ((131,77,39),.39,.01), 'wear': ((157,149,137),.42,.68)
}


def paint(directory):
    directory.mkdir(parents=True,exist_ok=True)
    n = 512
    y,x = np.mgrid[:n,:n].astype('f')/n
    rng = np.random.default_rng(481)
    pages = {i:np.empty((4*n,4*n,4),dtype='f') for i in ('albedo','normal','orm')}
    for j,(name,(rgb,rough,metal)) in enumerate(TILES.items()):
        grain = rng.standard_normal(x.shape).astype('f')
        warp = y + .011*np.sin(7*x+3*y) + .004*np.sin(17*x+7*y)
        wood = name.startswith('wood') or name=='grain_end'
        if name=='grain_end':
            warp = np.hypot((x-.4)*.5,y-.58)
        if wood:
            pores = np.sin(warp*248+np.sin(warp*65)) + .45*np.sin(warp*593+np.cos(4*x))
            stain = np.exp(-((x-.43)**2+(y-.65)**2)*11) if name=='wood_handle' else 0
            value = .13*pores+.041*grain-.27*stain
            height = .21*pores+.031*grain
        else:
            streaks = (np.sin(570*warp+128*x)>.994)*(np.sin(x*27+y*116)>.63)
            value = grain*.048 + .05*np.cos(17*warp+6*x) + streaks*.22
            height = .025*grain-streaks*.12
        v,u = np.gradient(height)
        sl = np.s_[j//4*n:(j//4+1)*n,j%4*n:(j%4+1)*n]
        pages['albedo'][sl][:,:,:3] = (1+value[:,:,None])*np.array(rgb)/255
        pages['normal'][sl][:,:,:3] = np.stack([.5-u,.5-v,1-(u*u+v*v)],axis=2)
        pages['orm'][sl][:,:,:3] = np.stack([.98+value*.1,rough-value*.33,x*0+metal],axis=2)
    for name,data in pages.items():
        data[:,:,3]=1
        im = bpy.data.images.new('sheet',4*n,4*n,alpha=False)
        if name!='albedo':
            im.colorspace_settings.name='Non-Color'
        im.pixels.foreach_set(data.clip(0,1).ravel())
        im.file_format='PNG'
        im.filepath_raw=str(directory/(name+'.png'))
        im.save()
        bpy.data.images.remove(im)


class SheetModel(W.Model):
    def _uv(self,baked,special):
        assert not special
        for obj in baked:
            mesh = obj.obj.data
            uv = mesh.uv_layers.new()
            pts = np.array([v.co[:] for v in mesh.vertices])
            lo = pts.min(axis=0)
            pts = .035 + .93*(pts-lo)/np.maximum(.001,pts.max(axis=0)-lo)
            idx = [v.vertex_index for v in mesh.loops]
            out = np.zeros((len(idx),2),dtype='f')
            for face in mesh.polygons:
                fam = mesh.materials[face.material_index].name[4:]
                normal = [abs(v) for v in face.normal]
                axis = normal.index(max(normal))
                wood = fam.startswith('wood')
                grain = 1 if fam=='wood_handle' else 2
                if wood and axis==grain:
                    fam='grain_end'
                if fam in ('blue','iron','paint_fieldgrey') and .6<normal[axis]<.97 and face.area<.000075:
                    fam='edge'
                axes = [i for i in (2,1,0) if i!=axis]
                if wood and axes[1]==grain:
                    axes.reverse()
                j = list(TILES).index(fam)
                for loop in face.loop_indices:
                    p = pts[idx[loop]]
                    out[loop] = ((j%4+p[axes[0]])*.25,(j//4+p[axes[1]])*.25)
            uv.data.foreach_set('uv',out.ravel())

    def _bake(self,baked,tex,out_dir,fast):
        cache = Path(__file__).resolve().parents[3]/'.smoke_logs/u48/atlas'
        if not all((cache/(k+'.png')).exists() for k in ['albedo','normal','orm']):
            paint(cache)
        tex_dir = Path(out_dir).parent/'armory_finish'
        self.sheet_uri = '../armory_finish/'
        tex_dir.mkdir(exist_ok=True)
        (tex_dir/"LICENSE.txt").write_text("Original GRAVELIGHT artwork. All rights reserved.\n")
        (tex_dir/"SOURCE.txt").write_text("License: Ours (original in-house work)\nProcedurally painted by tools_src/blender/guns/stock_atlas.py. No external images.\n")
        paths = {}
        for k in ('albedo','normal','orm'):
            path = tex_dir/(k+'.png')
            if not path.exists():
                shutil.copyfile(cache/(k+'.png'),path)
            paths[k]=str(path)
        return paths
