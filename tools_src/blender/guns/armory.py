"""Original display meshes, game coordinates in metres. Run with Blender -b -P armory.py -- id.
Each silhouette is a separate recipe. The lower mesh keeps the same objects and UVs.
"""
import json
import math
from pathlib import Path
import sys

import bpy
HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
sys.path.insert(0, str(HERE.parent / 'wonder'))
import wonder_lib as W
sys.path.insert(0,str(HERE))
from stock_atlas import SheetModel

W.REPORTS = str(HERE / 'reports')
W.family("blue", W.r_metal, base=(.052,.06,.075), tarnish=(.029,.035,.041), polish=(.33,.35,.39),
         patina=(.16,.08,.04), rough=.38, rough_tarnish=.56, tarnish_amt=.48, patina_cav=.24, patina_patch=.02,
         rough_patina=.85, scratch_amt=.25, polish_amt=.6)
B, S, P, O, G = 'Body', 'steel', 'blue', 'paint_fieldgrey', 'wood_handle'
sides = (-1, 1)
LENGTH_REFERENCES = {
    "luger_p08": "https://www.americanhistory.si.edu/collections/object/nmah_414865",
    "m1919": "https://royalarmouries.org/collection/object/object-49394",
    "ptrs41": "https://en.wikipedia.org/wiki/PTRS-41",
    "panzerschreck": "https://www.dday-overlord.com/en/material/weaponry/panzerschreck",
    "flamethrower": "https://www.gutenberg.org/files/53669/53669-h/53669-h.htm"
}


def box(size, at, part=B, mat=P, bevel=.0013, rot=(0,0,0)):
    return m.box(part, mat, size, at, rot=rot, bevel=bevel, segs=3)


def round_bar(r, length, at, part=B, mat=P, axis='z', segs=28):
    return m.cyl(part, mat, r, r, length, at, axis=axis, segs=segs, bevel=min(.00065, r*.15))


def plate(pts, half, part=B, mat=P, x=0, bevel=.0013):
    return m.prism(part, mat, pts, x-half,x+half, bevel=bevel, segs=3)


def barrel(front, back, y, radius, bore, part=B, x=0, mat=P):
    m.tube(part, mat, bore, radius, back-front, (x,y,(front+back)/2), segs=40)
    round_bar(bore,.002,(x,y,front+.018),part,'rubber')
    m.torus(part,S,radius-.0008,.0007,(x,y,front+.001),segs=40,rsegs=8)


def fasteners(x, positions, part=B, r=.0026):
    for s in sides:
        for y,z in positions:
            round_bar(r,.002,(s*x,y,z),part,S,'x',16)
            box((.00045,r*.27,r*1.55),(s*(x+.001),y,z),part,'rubber',.00009,(37,0,0))


def trigger(z, y=0, scale=1):
    def path(pts):
        return [(0,y+dy*scale,z+dz*scale) for dz,dy in pts]
    m.sweep(B,P,path([(-.029,.002),(-.026,-.02),(-.016,-.027),(.012,-.028),(.021,-.021),(.022,.004)]),
            (.005*scale,.0019*scale),segs=12,smooth_per=5)
    m.sweep('Trigger',S,path([(0,.005),(-.003,-.007),(-.002,-.014),(.005,-.021)]),
            (.003,.0018),segs=12,smooth_per=6)


def irons(row, base, rear=B, front=B, width=.016):
    x,y,z = row['sight_rear']
    h = max(.002,y-base-.003)
    box((width,h,.012),(x,y-.003-h/2,z),rear)
    for s in sides:
        box((width*.32,.005,.008),(x+s*width*.34,y-.0005,z),rear,bevel=.0006)
    x,y,z = row['sight_front']
    h = max(.004,y-base)
    box((.003,h,.006),(x,y-h/2,z),front,S,.0004)
    box((.012,.003,.013),(x,y-h,z),front)


def luger(row):
    y=.034
    barrel(-.183,-.076,y,.0074,.0044)
    m.lathe(B,P,[(.0075,-.136),(.009,-.089),(.011,-.083),(.011,-.072)],(0,y,0),segs=40,bevel=.0006)
    plate([(-.088,.023),(-.08,.012),(-.032,.009),(.004,.003),(.04,.014),(.04,.025)],.011)
    for s in sides:
        box((.004,.016,.115),(s*.01,.03,-.024))
        round_bar(.008,.008,(s*.013,.038,.006),'Slide',P,'x',36)
        for j in range(18):
            a=j*math.tau/18
            round_bar(.00075,.006,(s*.013,.038+.0077*math.cos(a),.006+.0077*math.sin(a)),'Slide',S,'x',8)
        round_bar(.004,.001,(s*.017,.038,.006),'Slide',S,'x')
        box((.0015,.004,.022),(s*.012,.017,-.036),mat=S)
    plate([(-.08,.021),(-.08,.043),(-.059,.045),(-.055,.036),(-.032,.036),(-.032,.045),
           (.027,.047),(.036,.042),(.035,.024)],.0085,'Slide')
    box((.016,.001,.021),(0,.037,-.044),'Slide','rubber')
    box((.011,.003,.034),(0,.046,-.013),'Slide',S)
    plate([(-.001,.012),(.035,.014),(.073,-.078),(.039,-.078)],.011)
    for s in sides:
        plate([(.005,.002),(.034,.003),(.067,-.074),(.042,-.074)],.003,B,G,s*.012)
        for i in range(17):
            box((.0006,.001,.021),(s*.015,-.009-i*.0034,.025+i*.00145),B,'wood_dark',.00024,(21,0,0))
    fasteners(.015, [(-.065,.056),(-.004,.022)])
    fasteners(.012, [(.017,-.006),(.018,.025),(.017,-.065)])
    round_bar(.004,.004,(-.013,.005,.012),B,P,'x')
    plate([(.009,0),(.031,0),(.07,-.082),(.04,-.082)],.008,'Mag')
    box((.024,.01,.035),(0,-.082,.056),'Mag','wood_dark',.002)
    trigger(-.014,.005,.88)
    irons(dict(row,sight_front=[0,row['sight_front'][1],-.177]),.041,'Slide')
    m.torus(B,P,.005,.0012,(0,-.074,.073),axis='x')
    # Keep the rear notch fixed. Compress depth to the museum example and
    # place the new front blade on the same eye ray.
    scale = .219075 / .2627
    for p in m.parts:
        for v in p.obj.data.vertices:
            v.co.z = .026 + (v.co.z - .026)*scale
    return .219075


def furniture(row):
    """Rear windage adjuster and dovetail, action screws and barrel band hardware."""
    x,y,z = row['sight_rear']
    if key not in ('springfield','sawed_off'):
        round_bar(.0038,.024,(x,y-.006,z),B,S,'x',24)
        for i in range(3):
            m.torus(B,P,.004,.00063,(x+.011+.0015*i,y-.006,z),axis='x',segs=20,rsegs=6)
        box((.012,.006,.034),(x,y-.01,z-.01),mat='iron')
        for i in range(5):
            box((.004,.0005,.00085),(x-.003,y-.0069,z-.008-i*.003),mat=S,bevel=.0001)
    if key in ('walther_p38','m1911','webley'):
        for s in sides:
            for i in range(10):
                box((.0007,.0013,.029),(s*.015,-.025-.004*i,.025+.0014*i),mat='rubber',bevel=.00027,rot=(16,0,0))
    elif key in LENGTHS:
        _,bore,mouth = row['muzzle']
        for z0 in (() if key=='sawed_off' else (mouth+.046,mouth+.052)):
            m.torus(B,'iron',.0105,.001,(0,bore,z0),segs=24,rsegs=8)
        box((.042,.026,.026),(0,.009,-.193),bevel=.004)
        for s in sides:
            box((.004,.01,.022),(s*.02,.001,-.193))
            m.torus(B,S,.008,.0015,(s*.021,-.009,-.193),axis='x',segs=22,rsegs=8)
        if key not in ('mg42','ppsh41','bellwether','sawed_off'):
            fasteners(.019,[(.004,-.023),(.008,-.041),(.011,.032)])
        if key in ('lamplighter','bellwether'):
            for i in range(3):
                m.torus(B,'brass',.012,.001,(0,bore,mouth+.061+.006*i),segs=26,rsegs=8)
        if key in ('gewehr43','m1_carbine','lamplighter','springfield','mosin_nagant'):
            for s in sides:
                plate([(-.37,bore-.019),(-.36,bore-.014),(-.245,bore-.014),(-.236,bore-.019),(-.25,bore-.024),
                       (-.36,bore-.024)],.001,B,'wood_handle',s*.02,.0008)
        if key=='trench_gun':
            for i in range(10):
                round_bar(.014,.005,(0,bore,mouth+.071+.023*i),B,'iron')
    elif key=='panzerschreck':
        for z0 in (-.825,.178):
            for s in sides:
                box((.01,.026,.035),(s*.048,.066,z0),'Body',O)
            fasteners(.054,[(.066,z0+.01),(.066,z0-.01)],r=.004)


def build(wid, row):
    global m
    model = W.Model if wid in ("m1919","ptrs41") else SheetModel
    m = model(wid, tex=2048)
    m.ao_samples, m.curvature_samples = 10, 3
    folder = ROOT / 'assets/ours/weapons' / wid
    length = RECIPES[wid](row)
    if wid in LENGTHS or wid == "panzerschreck":
        furniture(row)
    m._apply_modifiers()
    for piece in m.parts:
        if not piece.obj.data.polygons:
            raise ValueError(piece.part)
    report = m.finish(str(folder))
    budget = 5600
    for p in m.parts:
        count = sum(len(f.vertices)-2 for f in p.obj.data.polygons)
        if count > 80:
            mod = p.obj.modifiers.new("World", "DECIMATE")
            mod.ratio = max(48/count, min(1,budget/report['tris']))
            mod.use_collapse_triangulate = True
    m._apply_modifiers()
    # Edge collapse can leave a zero-area triangle on the gauge and hammer.
    # Run the same cleanup as the exporter before measuring the world mesh.
    for part in m.parts:
        part.obj.data.validate()
        part.obj.data.update()
    small = m._report()
    if small['tris'] > 6000:
        raise ValueError(small['tris'])
    m._export(str(folder/'world.glb'),str(folder))
    report.update(world_tris=small['tris'],length=length)
    (Path(W.REPORTS)/(wid+'.json')).write_text(json.dumps(report,indent=1)+'\n')
    for sub in ([folder] if model is SheetModel else [folder,folder/'textures']):
        (sub/'LICENSE.txt').write_text("Original GRAVELIGHT artwork. All rights reserved.\n")
        (sub/'SOURCE.txt').write_text(f"License: Ours (original in-house work)\n{wid} | Original Blender meshes and procedural material bakes.\nGenerated with tools_src/blender/guns/armory.py and wonder/wonder_lib.py. No third party meshes or images.\n")
    if wid in LENGTH_REFERENCES:
        with (folder/'SOURCE.txt').open('a') as source:
            source.write("Overall length reference: "+LENGTH_REFERENCES[wid]+"\n")
    (folder/'import_preset.txt').write_text('weapon\n')
    print('BUILT',wid,report['tris'],small['tris'])


def handle(z, y, part=B, mat=G):
    plate([(z-.02,y),(z+.02,y),(z+.052,y-.092),(z+.009,y-.094)],.015,part,mat,bevel=.005)
    box((.033,.006,.045),(0,y-.093,z+.03),part,P)
    fasteners(.015,[(y-.076,z+.024),(y-.018,z+.006)],part)


def bolt(at):
    x,y,z = at
    box((.004,.012,.095),(x,y,z-.026),mat='rubber')
    round_bar(.005,.036,(x+.014,y,z),'Bolt',S,'x')
    round_bar(.011,.018,(x+.033,y,z),'Bolt',P,'x')
    for i in range(4):
        m.torus('Bolt',S,.0108,.00065,(x+.027+.003*i,y,z),axis='x',segs=16,rsegs=6)


def bipod(z,y,width=.024):
    for s in sides:
        x=s*width
        round_bar(.012,.014,(x,y,z),B,S,'x')
        round_bar(.006,.295,(x,y-.007,z+.145))
        round_bar(.008,.087,(x,y-.007,z+.047),B,S)
        box((.019,.006,.037),(x,y-.014,z+.28),rot=(-12,0,0))


def stock(end,y):
    plate([(.063,y+.012),(.17,y+.011),(end-.008,y-.015),(end,y-.118),(end-.04,y-.119),
           (.155,y-.034),(.065,y-.028)],.021,B,'wood_dark',bevel=.008)
    box((.043,.108,.006),(0,y-.066,end),rot=(-4,0,0))
    m.torus(B,S,.01,.0018,(0,y-.101,end-.066),axis='x')
    fasteners(.021,[(y-.019,.155),(y-.06,end-.032)])


def heavy(row):
    belt = key == 'm1919'
    front = row['muzzle'][2]
    end = .36 if belt else .426
    stock(end,.017)
    handle(.014,-.01)
    trigger(-.013,-.01,1.25)
    box((.059,.077,.352),(0,.025,-.077),bevel=.004)
    box((.059,.011,.29),(0,.066,-.05),'Cover' if belt else B)
    box((.06,.009,.071),(0,.069,-.226))
    for s in sides:
        box((.002,.026,.085),(s*.03,.026,-.134),mat='rubber')
    fasteners(.03,[(y,.079-i*.062) for i in range(6) for y in (.0,.051)],r=.0032)
    bolt((.031,.032,.007))
    barrel(front,-.225,.035,.016 if belt else .019,.005 if belt else .008)
    for z in (-.257,-.278,-.306):
        round_bar(.025,.015,(0,.035,z),mat=S)
    if belt:
        for i in range(13):
            round_bar(.022,.006,(0,.035,-.3-.027*i))
        for i in range(8):
            a=i*math.tau/8
            box((.007,.003,.333),(.020*math.sin(a),.035+.020*math.cos(a),-.464),rot=(0,0,-45*i))
        box((.081,.125,.153),(-.081,-.032,-.112),'Mag',O,.004)
        for z in (-.152,-.071):
            box((.004,.094,.011),(-.122,-.032,z),'Mag',O)
        for i in range(7):
            round_bar(.006,.077,(-.038-i*.012,.044+.013*math.sin(i*.5),-.141),'Mag','brass',segs=14)
        bipod(-.55,.009,.032)
    else:
        box((.042,.088,.15),(0,-.05,-.133),'Mag',bevel=.007)
        for s in sides:
            for i in range(4):
                box((.003,.069,.009),(s*.021,-.05,-.092-.028*i),'Mag')
        box((.02,.024,.012),(0,-.015,-.046),mat=S)
        for z in (front+.01,front+.049,front+.088):
            round_bar(.036,.013,(0,.035,z))
        for s in sides:
            box((.067,.007,.098),(0,.035+s*.03,front+.049))
        bipod(-1.04,.008,.03)
    irons(row,.056,width=.024)
    return 1.044 if belt else 2.11


def launcher(row):
    barrel(-1.12,.519,.07,.048,.044,mat=O)
    for z in [-1.106,-.78,-.46,-.19,.065,.291,.498]:
        m.tube(B,P,.047,.052,.018,(0,.07,z))
    # Four sections leave a genuine sight window.
    for x,w in ((-.146,.068),(.07,.22)):
        box((w,.43,.006),(x,.064,-.16),'Shield',O)
    for y,h in ((-.016,.27),(.231,.096)):
        box((.072,h,.006),(-.076,y,-.16),'Shield',O)
    for s in sides:
        box((.009,.43,.02),(s*.178,.064,-.159),'Shield',O)
        box((.36,.009,.02),(0,.064+s*.212,-.159),'Shield',O)
        for i in range(8):
            round_bar(.005,.013,(s*.164,-.13+.055*i,-.16),'Shield',S,segs=12)
    # Open the lower edge of the window below the eye.
    handle(.013,.019,mat='wood_dark')
    handle(-.45,.019,mat='wood_dark')
    trigger(-.02,.024)
    for z in (-.204,-.75):
        box((.08,.014,.016),(-.049,.093,z),'Sights',O)
        box((.008,.05,.012),(-.075,.12,z),'Sights',O)
    irons(row,.138,'Sights','Sights',.024)
    round_bar(.041,.1,(0,.07,.459),'Rocket',O)
    for z in (.43,.493):
        m.tube('Rocket',P,.04,.043,.014,(0,.07,z))
    for z in (-.3,.34):
        m.torus(B,S,.016,.003,(.048,.043,z),axis='x')
    return 1.64


def flame(row):
    barrel(-.58,.123,.03,.019,.009,mat=O)
    for z in (-.534,-.431,-.365,-.31,-.164,-.032,.077,.115):
        round_bar(.024,.012,(0,.03,z),mat=S)
    for i in range(13):
        round_bar(.031,.004,(0,.03,-.564+i*.007),mat='paint_black')
    for z in (-.31,.019):
        handle(z,.013,mat='rubber')
        trigger(z-.032,.011)
        box((.037,.019,.082),(0,.006,z),mat=O)
    m.sweep('Mag','rubber',[(0,.03,.119),(0,.03,.155),(0,.003,.168),(0,-.055,.157),(.04,-.131,.117)],
            .011,segs=16,smooth_per=6)
    for s in sides:
        m.sweep(B,'copper',[(s*.01,.006,.068),(s*.022,.032,.038),(s*.022,.035,-.391),(s*.013,.04,-.502)],.003,segs=10)
    m.torus('Valve',P,.024,.003,(.041,.03,.082),axis='x')
    round_bar(.005,.048,(.025,.03,.082),'Valve','brass','x')
    for i in range(3):
        box((.005,.004,.05),(.041,.03,.082),'Valve',P,rot=(i*60,0,0))
    irons(row,.046)
    return .762


def sidearm(row):
    x,y,front = row['muzzle']
    revolver = key=='webley'
    short = key=='walther_p38'
    upper = 'Barrels' if revolver else 'Slide'
    end = .09 if revolver else .079
    handle(.012,.007,mat='rubber' if short else G)
    trigger(-.01,.004)
    plate([(end-.015,y+.004),(end,.015),(.034,-.004),(-.058,.006),(-.073,y-.006),(-.057,y)],.012)
    hammer_y = min(y,row['sight_rear'][1]-.019)
    box((.009,.025,.008),(0,hammer_y+.002,end-.008),'Hammer',S,rot=(26,0,0))
    for i in range(6):
        box((.01,.0007,.002),(0,hammer_y+.011+.001*i,end-.009+.002*i),'Hammer')
    if revolver:
        barrel(front,-.064,y,.009,.0045,upper)
        box((.019,.016,.073),(0,y-.006,-.099),upper)
        round_bar(.023,.06,(0,y-.019,-.024),'Cylinder')
        for i in range(6):
            a=i*math.tau/6
            xx=.015*math.sin(a)
            yy=y-.019+.015*math.cos(a)
            round_bar(.0086,.04,(xx,yy,-.022),'Cylinder',S)
            round_bar(.006,.0015,(xx,yy,.006),'Cylinder','brass')
            round_bar(.002,.002,(xx,yy,.006),'Cylinder',S)
        box((.015,.006,.087),(0,y+.001,-.02),upper)
        plate([(-.074,.04),(-.055,.014),(-.053,.062),(-.057,.068)],.014,upper)
        round_bar(.009,.033,(0,.018,-.048),upper,S,'x')
        m.torus(B,S,.01,.002,(0,-.09,.048),axis='x')
    else:
        barrel(front,-.037,y,.008,.0045,B if short else upper)
        nose = -.072 if short else front+.001
        top = min(row['sight_front'][1],row['sight_rear'][1])-.005
        box((.024,.012,end-nose),(0,y-.013,(end+nose)/2),upper)
        for s in sides:
            box((.005,.021,end-nose),(s*.01,top-.011,(end+nose)/2),upper)
            for i in range(11):
                box((.001,.017,.0013),(s*.0128,top-.011,.034+i*.0032),upper,S,.0003,(12,0,0))
        for lo,hi in [(nose,-.037),(-.004,end-.006)]:
            box((.019,.011,hi-lo),(0,top-.006,(lo+hi)/2),upper,bevel=.003)
        round_bar(.008,.032,(0,y,-.02),B,S)
        box((.017,.096,.026),(0,-.038,.027),'Mag',P,rot=(-18,0,0))
        box((.031,.006,.045),(0,-.09,.042),'Mag',S)
        for i in range(7):
            round_bar(.002,.019,(0,-.075+.01*i,.042-.003*i),'Mag','rubber','x',10)
        round_bar(.004,.034,(0,-.002,.014),axis='x')
        box((.005,.006,.037),(-.014,.01,-.001))
    fasteners(.013,[(.009,-.034),(.014,.046),(.016,.025)])
    irons(row,row['sight_front'][1]-.007,upper,upper)
    return LENGTHS[key]


def magazine(z,y,depth,height,curve=0):
    pts=[(z+curve*t*t+sign*depth/2,y-height*t) for sign in (-1,1) for t in
         ([0,.25,.5,.75,1] if sign<0 else [1,.75,.5,.25,0])]
    plate(pts,.014,'Mag',P,bevel=.003)
    for s in sides:
        for a in (-.26,0,.26):
            m.sweep('Mag','iron',[(s*.014,y-height*t,z+a*depth+curve*t*t) for t in (.03,.25,.5,.75,.97)],
                    (.001,.0025),segs=8,smooth_per=2)
    box((.032,.005,depth+.004),(0,y-height,z+curve),'Mag',S)
    if key == 'bren':
        # Narrow the top feed housing so the left-offset sight lane stays clear.
        for piece in m.parts:
            if piece.part=='Mag':
                for v in piece.obj.data.vertices:
                    v.co.x *= .81
    box((.017,.019,.008),(0,y-.006,z+depth/2+.007),mat=S,rot=(13,0,0))


def rifle_stock(end, y, auto):
    """Separate high-comb, service-rifle, short and straight-line stock outlines."""
    rear = end-.008
    if key=='sawed_off':
        points=[(.025,.018),(.074,.028),(.126,.018),(.152,.022),(rear,-.004),(rear,-.094),
                (rear-.022,-.098),(.142,-.052),(.105,-.056),(.079,-.077),(.047,-.067),(.051,-.04),(.028,-.009)]
    elif auto:
        lift = {'fg42':.026,'stg44':.028,'mg42':.004,'bren':.009}.get(key,0)
        points=[(.066,.035+lift),(.145,.034+lift),(.191,.047+lift),(rear-.015,.036+lift),
                (rear,.027+lift),(rear,-.074+lift),(rear-.03,-.077+lift),(.193,-.028+lift),
                (.16,-.026+lift),(.116,-.015+lift),(.065,-.012+lift)]
        box((.043,.048,.025),(0,.014+lift,.114),bevel=.004)
    else:
        wrist={'bar':.018,'trench_gun':.013,'ppsh41':.006,'bellwether':.006}.get(key,.01)
        comb=min(y-.011,wrist+.017)
        points=[(.021,wrist+.009),(.078,wrist+.011),(.109,wrist+.008),
                (.133,wrist+.001),(.164,comb-.004),(.177,comb),(rear-.012,comb-.015),
                (rear,comb-.024),(rear,-.109),(rear-.03,-.106),(.21,-.055),(.167,-.048),
                (.119,-.043),(.087,-.046),(.063,-.059),(.046,-.055),(.051,-.035),(.027,-.008)]
    plate(points,.020,mat='wood_dark',bevel=.006)
    bottom=min(t for z,t in points if z==rear)
    top=max(t for z,t in points if z==rear)
    box((.041,top-bottom,.006),(0,(top+bottom)*.5,rear))
    fasteners(.020, [((top+bottom)*.5,rear-.026)])
    if key!='sawed_off':
        # A bracket for the loop, anchored into the wood instead of a fixed world height.
        box((.008,.02,.029),(-.019,bottom+.037,rear-.054),mat='iron')
        m.torus(B,S,.009,.0017,(-.024,bottom+.029,rear-.054),axis='x',segs=22,rsegs=8)


def long_gun(row):
    x,y,front = row['muzzle']
    end = LENGTHS[key] + front
    auto = key in ['stg44','mp40','sten','mg42','bren','fg42']
    twin = key=='sawed_off'
    shotgun = twin or key=='trench_gun'
    smg = key in ['sten','mp40','ppsh41','bellwether']
    boltgun = key in ['mosin_nagant','springfield']
    side = key in ['sten','fg42']
    drum = key in ['ppsh41','bellwether']
    feed = -.206 if smg else -.13
    alloy = O if key in ['bellwether','lamplighter','bar'] else P
    if key not in ['sten','mp40']:
        rifle_stock(end,y,auto)
    elif key=='mp40':
        for s in sides:
            round_bar(.005,end-.04,(s*.024,.006,(end+.04)/2),'Stock')
            round_bar(.014,.014,(s*.023,.006,.04),'Stock',S,'x')
        box((.055,.115,.009),(0,-.038,end-.005),'Stock',rot=(4,0,0))
    else:
        round_bar(.012,end-.064,(0,y-.027,(end+.06)/2))
        m.sweep(B,P,[(0,y-.03,.107),(0,y-.114,end-.041),(0,y-.103,end),(0,y-.005,end),(0,y+.003,end-.091)],.006,segs=10)
    if auto and key!='sten':
        handle(.019,-.004,mat='rubber' if key=='mp40' else G)
    elif key=='sten':
        box((.025,.028,.16),(0,.003,.028),mat='paint_black')
    else:
        plate([(-.094,y-.018),(.083,y-.023),(.074,-.019),(.042,-.033),(.012,-.013),(-.094,-.008)],.018,mat='wood_dark',bevel=.005)
    trigger(-.011,-.006,1.12)
    top = min(row['sight_front'][1],row['sight_rear'][1])-.008
    receiver = min(y+.018,top)
    if smg or boltgun:
        round_bar(.018,.347,(0,receiver-.018,-.068),mat=alloy)
        round_bar(.019,.023,(0,receiver-.019,.103),mat=S)
    # Contoured stamped receiver sides and lower trigger housing.
    low = .003 if not auto else .012
    plate([(-.195,receiver-.01),(-.18,receiver),(.069,receiver),(.099,receiver-.011),
           (.092,low+.014),(.057,low),(-.056,low),(-.073,low+.008),(-.171,low+.006),(-.196,low+.018)],
          .0185,mat=alloy,bevel=.003)
    box((.032,.026,.178),(0,.007,-.008),mat=alloy,bevel=.004)
    if not auto and not twin:
        plate([(-.198,.02),(.078,.021),(.088,-.013),(.063,-.022),(-.044,-.006),(-.186,-.009)],
              .019,mat='wood_dark',bevel=.004)
    if auto:
        for s in sides:
            box((.004,.013,.178),(s*.019,receiver*.53,-.044),mat='iron',bevel=.002)
        box((.046,.02,.045),(0,.008,-.173))
    if key=='bar':
        box((.023,.026,.097),(0,.041,.127),bevel=.004)
        box((.028,.04,.024),(0,.042,.165),bevel=.002)
    if key=='bren':
        box((.042,.022,.071),(-.016,.092,.032))
        box((.017,.036,.031),(-.026,.108,.033))
        box((.045,.018,.026),(-.016,.092,-.745))
        box((.032,.042,.136),(0,.021,-.27),mat=G,bevel=.007)
    if key in ('fg42','mg42'):
        box((.044,.026,.234),(0,receiver-.014,-.045),bevel=.006)
        box((.016,.024,.034),(0,receiver+.006,row['sight_rear'][2]))
    if key=='mp40':
        box((.038,.045,.059),(0,.017,feed),bevel=.003)
    fasteners(.019,[(.009,-.156),(.013,-.087),(.007,.062),(receiver-.009,.076)])
    if not shotgun:
        bolt((.019,receiver-.014,-.006))
    if boltgun:
        round_bar(.011,.154,(0,receiver-.012,.005),'Bolt',S)
        round_bar(.009,.035,(.054,receiver-.031,-.004),'Bolt',P,'y')
        box((.031,.007,.127),(0,-.008,-.108))
    elif side:
        box((.109,.032,.066),(-.058,y-.006,feed),'Mag',P,.003)
        for j in range(4):
            box((.102,.004,.003),(-.058,y+.009,feed-.023+j*.015),'Mag',S)
        box((.043,.045,.081),(-.022,y-.005,feed))
    elif drum or key=='mg42':
        round_bar(.073,.065,(-.056 if not drum else 0,-.04,feed),'Mag',P,segs=48)
        for r in (.021,.052,.068):
            m.torus('Mag',alloy,r,.003,(-.056 if not drum else 0,-.04,feed+.032),segs=36,rsegs=8)
        for j in range(12):
            a=j*math.tau/12
            box((.006,.024,.005),((-.056 if not drum else 0)+.037*math.sin(a),-.04+.037*math.cos(a),feed+.033),'Mag',P,rot=(0,0,-30*j))
    elif key=='bren':
        magazine(-.185,y,.067,-.182,-.068)
    elif not shotgun:
        magazine(feed,.007,.048 if smg else .071,.165 if auto else .093,-.041 if key=='stg44' else 0)
    if twin:
        for s in sides:
            barrel(front,-.054,y,.011,.009,'Barrels',s*.011)
            round_bar(.009,.053,(s*.011,y,-.074),'Shells','paint_oxide')
            round_bar(.01,.009,(s*.011,y,-.051),'Shells','brass')
        box((.038,.028,.138),(0,.023,-.166),'Barrels','wood_dark',.006)
        round_bar(.011,.046,(0,.02,-.064),'Barrels',S,'x')
    else:
        bore = .009 if shotgun else .004
        radius = .012 if shotgun else .009
        barrel(front,-.169,y,radius,bore)
        for z in (front+.018,front+.035,-.202):
            round_bar(.013,.01,(0,y,z),mat=alloy)
        if shotgun:
            round_bar(.009,.321,(0,y-.022,-.303))
            round_bar(.019,.159,(0,y-.024,-.288),'Pump','wood_dark')
            for i in range(13):
                m.torus('Pump',G,.019,.0016,(0,y-.024,-.35+i*.01),segs=22,rsegs=6)
            round_bar(.008,.016,(0,y+.009,.08),'Hammer',S,'x')
        elif drum or key in ['mg42','sten','stg44']:
            start = front+.042
            n = 10 if key=='mg42' else 7
            for i in range(n+1):
                round_bar(.018,.009,(0,y,start+i*(-.198-start)/n),mat=alloy)
            for j in range(6):
                a=j*math.tau/6
                box((.007,.002,-.198-start),(.016*math.sin(a),y+.016*math.cos(a),(start-.198)/2),mat=alloy,rot=(0,0,-j*60))
        elif key=='mp40':
            box((.011,.008,.204),(0,y-.012,-.344))
            box((.039,.019,.152),(0,.002,-.082),mat='rubber')
        else:
            tip = front+.082 if boltgun else min(-.39,(front-.19)*.5)
            plate([(tip,y-.004),(-.165,y-.004),(-.157,y-.046),(tip+.045,y-.04)],.02,mat='wood_dark',bevel=.007)
            if key in ('gewehr43','m1_carbine','lamplighter','springfield','mosin_nagant'):
                box((.032,.021,-.183-tip),(0,y-.002,(tip-.183)*.5),mat=G,bevel=.007)
            for z in (tip+.036,-.214):
                box((.043,.052,.013),(0,y-.02,z),bevel=.004)
    if key in ('mg42','stg44'):
        box((.039,.015,.214),(0,receiver-.002,-.059),'Cover',alloy,.005)
        for s in sides:
            box((.006,.011,.151),(s*.017,receiver-.004,-.053),'Cover','iron',.003)
    if key=='mg42':
        box((.065,.052,.076),(-.015,.017,feed),mat='iron')
        round_bar(.024,.095,(0,y,front+.047))
        for i in range(3):
            m.torus(B,'iron',.024,.002,(0,y,front+.016+.021*i),segs=22,rsegs=6)
    if key=='stg44':
        round_bar(.009,.256,(0,y+.014,-.341))
        round_bar(.012,.087,(0,y+.013,-.433))
        for i in range(5):
            box((.04,.008,.012),(0,y-.016,-.29-.022*i),mat='iron')
    if key in ('mg42','bren','fg42','bar'):
        box((.053,.029,.024),(0,y-.015,front+.135),bevel=.004)
        bipod(front+.135,y-.026,.029)
    if key=='fg42':
        box((.029,.043,.122),(0,y-.041,-.307),mat='wood_dark')
    # The two front loops are already on the steel band made by furniture().
    if key=='sten':
        box((.014,.035,.02),(0,.013,end-.088))
    if key=='trench_gun':
        box((.041,.008,.22),(0,y+.015,front+.176),bevel=.003)
    if key!='springfield':
        irons(row,min(top,y+.009),front='Barrels' if twin else B)
    return LENGTHS[key]


def undertow(row):
    # A fictional salvage winch. Keep all six named animation groups.
    stock(.286,.006)
    handle(.024,-.04,mat='leather')
    trigger(-.012,-.043)
    round_bar(.045,.373,(0,0,-.135),mat='brass',segs=48)
    for z in (.054,.025,-.322,-.343):
        round_bar(.048,.015,(0,0,z),mat='paint_fieldgrey',segs=40)
        m.torus(B,'brass',.047,.002,(0,0,z),segs=40)
    for z in (-.29,-.17,-.05):
        m.torus('Glow','copper',.046,.003,(0,0,z),segs=36)
    for s in sides:
        m.sweep(B,'copper',[(s*.031,.012,.057),(s*.051,.013,.015),(s*.051,.012,-.294),(s*.035,0,-.34)],.004,segs=12)
    barrel(-.58,-.29,-.004,.024,.014,mat='brass')
    round_bar(.009,.21,(0,-.004,-.529),'Harpoon',S)
    m.cyl('Harpoon','copper',.0001,.015,.055,(0,-.004,-.626),segs=16)
    for s in sides:
        plate([(-.635,.002),(-.595,.02),(-.6,-.002)],.003,'Harpoon',S,x=s*.008)
    round_bar(.009,.217,(0,-.052,-.437),mat=S)
    round_bar(.018,.117,(0,-.055,-.423),'Pump','wood_dark')
    for i in range(9):
        m.torus('Pump','brass',.018,.0016,(0,-.055,-.47+.012*i),segs=20,rsegs=6)
    for i in range(14):
        m.torus('Chain',P,.008,.002,(0,-.047+.018*math.sin(i*.5),-.509-.007*i),axis='x' if i%2 else 'y',segs=18,rsegs=6)
    round_bar(.026,.02,(.052,.012,-.12),'Gauge','brass','x')
    round_bar(.022,.002,(.062,.012,-.12),'Gauge','wood','x')
    for i in range(13):
        a=(i-6)*.35
        box((.001,.004,.001),(.063,.012+.018*math.cos(a),-.12+.018*math.sin(a)),'Gauge',P,rot=(math.degrees(a),0,0))
    box((.002,.017,.002),(.065,.02,-.12),'Needle','paint_oxide')
    irons(row,.024,width=.024)
    return .94


LENGTHS = {'m1911': 0.216, 'walther_p38': 0.216, 'webley': 0.286, 'gewehr43': 1.13, 'm1_carbine': 0.9, 'lamplighter': 0.9, 'mp40': 0.83, 'stg44': 0.94, 'trench_gun': 1.0, 'bar': 1.21, 'ppsh41': 0.84, 'bellwether': 0.84, 'mg42': 1.22, 'sawed_off': 0.6, 'springfield': 1.1, 'fg42': 0.975, 'mosin_nagant': 1.23, 'bren': 1.156, 'sten': 0.762}
RECIPES = {'undertow':undertow,'luger_p08':luger,'m1919':heavy,'ptrs41':heavy,'panzerschreck':launcher,'flamethrower':flame}
for wid in LENGTHS:
    RECIPES[wid] = sidearm if wid in ('m1911','walther_p38','webley') else long_gun

if __name__ == '__main__':
    anchors = json.loads((HERE/'anchors.json').read_text())
    for key in sys.argv[sys.argv.index('--')+1:]:
        print('Building', key, flush=True)
        build(key, anchors[key])
