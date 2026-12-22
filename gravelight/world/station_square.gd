extends Node3D
## The Express's station plots: the paved forecourt, the KREUZWEG canopy, the timetable and the staffed parcels
## office with its clock tower. The express service owns tickets, travel time, docking and replication, and since
## T-567 the stairs and the raised platform too (front_express.json `stages`, built by transit_stage.gd).
const Site := preload("res://gravelight/world/transit_site.gd")
const Batch := preload("res://gravelight/world/detail_batch.gd")
const Train := preload("res://gravelight/world/front_train.gd")
var line: Train
var boards: Array[Label3D] = []
var cfg: Dictionary
var next_tick := 0.0


static func build(root: MapRoot) -> void:
	var halls = new()
	halls.name = "Stations"
	halls.line = root.get_node("FrontExpress")
	halls.cfg = GLData.load_json(Site.DATA)
	root.add_child(halls)
	for i in halls.cfg.sites.size():
		halls._stop(i, halls.cfg.sites[i])
	halls._process(0.0)


func _process(delta: float) -> void:
	next_tick -= delta
	if next_tick > 0.0:
		return
	next_tick = cfg.board_refresh_s
	for i in boards.size():
		var notice: String = line.board_text(i)
		if boards[i].text != notice:
			boards[i].text = notice


func _letter(host: Node3D, title: String, at: Vector3, px: int, unit: float, tint := Color("ffe4a6")) -> Label3D:
	var words := SurfaceText.make(host,title,at,px,tint,unit,SurfaceText.PRINT)
	words.visibility_range_end = cfg.reading_range_m
	return words


func _stop(i: int, site: Dictionary) -> void:
	var host := Props.group(self, "InnStation" if i==0 else "MineheadStation",ClimbLink._v3(site.center),site.yaw)
	var b := Batch.new()
	var paving: Array = site.paving
	var square := Vector3(paving[0]+paving[2]*0.5,0,paving[1]+paving[3]*0.5)
	# Thin paving on existing level collision. Keep the arrivals lane flush.
	b.box(square+Vector3.DOWN*0.032,Vector3(paving[2],0.139,paving[3]),"stone")
	for j in int(paving[2]):
		b.box(Vector3(paving[0]+j+0.5,0.016,paving[1]),Vector3(0.98,0.064,0.22),"concrete")
	# (T-567: the lift cage, its two posts and the slab over them stood here; the stairs and the platform the
	# express raises have taken their place)
	if float(site.canopy_span) > 0.0:
		_canopy(host,b,site,i)
	_timetable(host,b,site,i)
	_light(host, Vector3(0,2.95,-2.3))
	if i == 0:
		_office(host,ClimbLink._v3(site.office))
		_forecourt(host,b)
	b.emit(host,cfg.detail_range_m)


func _canopy(host: Node3D,b: Batch,site: Dictionary,i: int) -> void:
	var width := float(site.canopy_span)
	var paint: String = site.paint
	var edge := -float(site.canopy_depth)
	# canopy_back: where the roof starts, in front of the stair that climbs behind it
	var back := -float(site.get("canopy_back",0.0))
	var d := back-edge
	var rise := 0.72
	var roof := Vector3(0,4.07+rise*0.5,(edge+back)*0.5)
	var slope := atan2(rise,d)
	var slant := sqrt(d*d+rise*rise)
	var tilt := Basis(Vector3.RIGHT,-slope)
	b.box(roof,Vector3(width*2.0,0.16,slant+0.1),"iron",tilt)
	b.box(roof+Vector3.UP*0.123,Vector3(width*2.0,0.116,slant+0.15),"snow",tilt)
	for j in range(-7,8):
		b.box(roof+Vector3(width*j/7.0,-0.13,0),Vector3(0.09,0.13,slant),"beam",tilt)
	# Girder, cornice and timber fretwork on the public side.
	b.box(Vector3(0,3.91,edge),Vector3(width*2.0,0.29,0.25),paint)
	b.box(Vector3(0,3.77,edge-0.03),Vector3(width*2.0,0.07,0.28),"cream")
	for j in range(-15,16):
		var x := (width-0.14)*j/15.0
		b.box(Vector3(x,3.64,edge),Vector3(0.12,0.26,0.09),"beam",Basis(Vector3.FORWARD,0.61 if j%2 else -0.61))
	b.box(Vector3(0,3.485,edge),Vector3(width*2.0,0.085,0.15),"beam")
	for side: float in [-1.0,1.0]:
		var x := (width-0.46)*side
		var post_z := edge+0.22 if i==0 else -0.07
		if i==0 and side<0:
			x = -3.68
		b.box(Vector3(x,1.93,post_z),Vector3(0.22,3.86,0.22),"iron")
		b.box(Vector3(x,0.33,post_z),Vector3(0.39,0.66,0.39),"cellar_stone")
		for h in [0.62,0.76,2.86,3.52]:
			b.box(Vector3(x,h,post_z),Vector3(0.3,0.075,0.3),"brass")
		b.span(Vector3(x,2.75,post_z),Vector3(x-side*0.96,3.83,post_z),0.15,0.16,"beam")
		b.span(Vector3(x,2.73,post_z),Vector3(x,3.9,edge if i==1 else back-0.17),0.15,0.16,"beam")
		Site.solid(host,Vector3(x,1.95,post_z),Vector3(0.36,3.9,0.36))
		_pendant(b,Vector3(side*1.63,3.12,edge+0.47))
	var long := 4.18 if i==0 else 4.06
	b.box(Vector3(0,3.29,edge-0.05),Vector3(long,0.72,0.15),"nameplate")
	for sign_y: float in [-1.0,1.0]:
		b.box(Vector3(0,3.29+sign_y*0.319,edge-0.14),Vector3(long-0.07,0.041,0.05),"brass_plate")
	_letter(host,site.title,Vector3(0,3.29,edge-0.15),78,0.0058 if i==0 else 0.0049)
	Site.solid(host,Vector3(0,4.2,(edge+back)*0.5),Vector3(width*2.0,0.64,d),false)
	Site.solid(host,Vector3(0,3.29,edge-0.05),Vector3(long,0.72,0.16),false)


func _pendant(b: Batch, at: Vector3) -> void:
	b.pole(at,at+Vector3.UP*1.02,0.04,"iron")
	b.pole(at+Vector3.DOWN*0.09,at+Vector3.UP*0.1,0.27,"lantern_glass")
	b.pole(at+Vector3.UP*0.1,at+Vector3.UP*0.15,0.55,"tin")
	b.pole(at+Vector3.UP*0.15,at+Vector3.UP*0.22,0.3,"iron")


func _light(host: Node3D, at: Vector3) -> void:
	var lamp := OmniLight3D.new()
	lamp.position = at
	lamp.light_color = Color(cfg.lamp.colour)
	lamp.light_energy = cfg.lamp.energy
	lamp.omni_range = cfg.lamp.radius_m
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = cfg.lamp.range_m
	lamp.light_cull_mask &= ~WeaponHolder.VM_LAYER
	lamp.shadow_enabled = false
	host.add_child(lamp)


func _timetable(host: Node3D, b: Batch, site: Dictionary, i: int) -> void:
	# T-567: the board stands against the side of the stair (site `timetable`: its middle); the Minehead's hangs
	# from the stair's stringer
	var center := ClimbLink._v3(site.timetable)
	var x := center.x
	var w := 2.31 if i==0 else 1.91
	b.box(center,Vector3(w,1.73,0.17),"beam")
	b.box(center+Vector3.FORWARD*0.1,Vector3(w-0.13,1.61,0.055),"nameplate")
	for y in [-0.31,0.36]:
		b.box(center+Vector3(0,y,-0.133),Vector3(w-0.2,0.018,0.016),"brass_plate")
	for side: float in [-1,1]:
		b.box(center+Vector3(side*w*0.33,0.4,0.13),Vector3(0.11,3.7 if i==0 else 1.9,0.1),"beam")
	if i==0:
		Site.solid(host,Vector3(x,1.89,center.z+0.108),Vector3(w,3.76,0.34))
	else:
		Site.solid(host,center,Vector3(w,1.76,0.32),false)
	var px := 0.0038 if i==0 else 0.0026
	_letter(host,"EXPRESS   /   "+str(site.number),center+Vector3(0,0.554,-0.15),54,px)
	_letter(host,line.cfg.names[1-i].to_upper(),center+Vector3(0,0.195,-0.15),52,px)
	_letter(host,"%d SCRIP   /   SQUAD" % int(line.link.cost),center+Vector3(0,-0.109,-0.15),41,px)
	var reading := _letter(host,"BOARD NOW",center+Vector3(0,-0.535,-0.15),56,px,Color("ffbe62"))
	reading.shaded = false
	reading.visibility_range_end = cfg.timetable_range_m
	boards.append(reading)


func _office(host: Node3D, pos: Vector3) -> void:
	var g := Props.group(host,"ParcelsOffice",pos)
	var b := Batch.new()
	var roof := 3.61
	b.box(Vector3(0,1.8,0),Vector3(4.68,3.6,3.9),"brick")
	b.box(Vector3(0,0.44,0),Vector3(4.79,0.88,4.03),"cellar_stone")
	b.box(Vector3(0,0.92,0),Vector3(4.86,0.13,4.08),"concrete")
	Site.solid(g,Vector3(0,1.83,0),Vector3(4.86,3.66,4.05),true,Vector2(1.1,0.62))
	for side: float in [-1,1]:
		for z: float in [-1.89,1.89]:
			b.box(Vector3(side*2.29,1.84,z),Vector3(0.22,3.68,0.22),"beam")
		b.box(Vector3(2.34*side,3.21,0),Vector3(0.18,0.13,4.42),"beam")
		b.box(Vector3(0,3.38,1.98*side),Vector3(5,0.14,0.19),"beam")
		b.box(Vector3(0,3.55,2.05*side),Vector3(5.44,0.14,0.32),"wood_red")
		var flank := Props.group(g,"Bay",Vector3(2.36*side,0,0),-side*90.0)
		_window(flank,1.37)
	for s in [-1.0,1.0]:
		var bay := Props.group(g,"Window",Vector3(s*1.37,0,-1.975))
		_window(bay,1.22)
		for j in range(4):
			b.box(Vector3(1.37*s-0.37+j*0.23,1.58,-2.065),Vector3(0.04,1.33,0.052),"iron")
	b.box(Vector3(0,1.18,-2.05),Vector3(1.2,2.36,0.21),"beam")
	b.box(Vector3(0,1.12,-2.17),Vector3(1.04,2.2,0.075),"wood_red")
	for y in [0.2,1.01,2.06]:
		b.box(Vector3(0,y,-2.23),Vector3(1.12,0.105,0.06),"iron")
	b.box(Vector3(0.37,1.18,-2.26),Vector3(0.09,0.23,0.11),"brass")
	b.box(Vector3(0,2.853,-2.025),Vector3(3.45,0.56,0.145),"nameplate")
	_letter(g,"PARCELS   /   GEP\u00c4CK",Vector3(0,2.86,-2.12),63,0.00385)
	b.box(Vector3(-1.64,4.62,0.76),Vector3(0.46,2.6,0.59),"brick")
	b.box(Vector3(-1.64,5.89,0.76),Vector3(0.6,0.18,0.7),"stone")
	Props.gable_roof(g,Vector3(-2.76,roof,-2.36),Vector3(2.76,roof,2.36),1.03,true)
	var tower := Props.group(g,"ClockTower",Vector3(0,0,-0.47))
	b.box(Vector3(0,5.12,-0.47),Vector3(2.1,3.12,2.12),"wood_red")
	for h in [4.68,6.49]:
		b.box(Vector3(0,h,-0.47),Vector3(2.38,0.14,2.42),"loco_black")
		b.box(Vector3(0,h+0.12,-0.47),Vector3(2.34,0.08,2.4),"cream")
	for side in [-1.0,1.0]:
		for z in [-1.05,1.05]:
			b.box(Vector3(side*1.04,5.56,z-0.47),Vector3(0.12,1.88,0.12),"beam")
	_clock(tower,Vector3(0,5.63,-1.1),1)
	var side_face := Props.group(tower,"EastDial",Vector3(1.075,0,0),-90)
	_clock(side_face,Vector3(0,5.63,0),1)
	Props.gable_roof(tower,Vector3(-1.38,6.65,-1.4),Vector3(1.38,6.65,1.4),1.32,false,"copper")
	b.pole(Vector3(0,7.93,-0.47),Vector3(0,8.87,-0.47),0.08,"brass")
	b.box(Vector3(0,8.4,-0.47),Vector3(0.82,0.05,0.05),"brass")
	Site.solid(tower,Vector3(0,5.55,0),Vector3(2.15,3.29,2.2),false)
	_light(g,Vector3(0,2.45,-3.02))
	b.emit(g,cfg.landmark_range_m)


func _window(g: Node3D, w: float) -> void:
	var b := Batch.new()
	b.box(Vector3(0,1.76,0),Vector3(w+0.17,1.59,0.13),"loco_black")
	for col in 3:
		for row in 3:
			b.box(Vector3((col-1)*w/3,1.73+0.46*(row-1),-0.072),Vector3(w/3-0.05,0.395,0.025),"lantern_glass" if row==2 else "paper_old")
	b.box(Vector3(0,0.97,-0.065),Vector3(w+0.32,0.11,0.32),"beam")
	b.box(Vector3(0,2.61,-0.035),Vector3(w+0.34,0.13,0.27),"concrete")
	b.emit(g,cfg.detail_range_m)


func _clock(g: Node3D, center: Vector3, ratio: float) -> void:
	var face := Props.group(g,"Clock",center)
	face.scale *= ratio
	Props.cyl(face,Vector3.ZERO,0.85,0.16,"iron",Vector3(90,0,0))
	Props.cyl(face,Vector3.FORWARD*0.09,0.79,0.06,"brass",Vector3(90,0,0))
	Props.cyl(face,Vector3.FORWARD*0.13,0.724,0.035,"lantern_glass",Vector3(90,0,0))
	var b := Batch.new()
	for j in 12:
		var rot := Basis(Vector3.BACK,TAU*j/12.0)
		b.box(rot*Vector3(0,0.59,-0.17),Vector3(0.064,0.19 if j%3==0 else 0.1,0.04),"loco_black",rot)
	for tip: Vector3 in [Vector3(-0.21,0.28,-0.19),Vector3(0.5,0.21,-0.19)]:
		b.span(Vector3(0,0,-0.19),tip,0.05,0.045,"iron")
	b.pole(Vector3(0,0,-0.15),Vector3(0,0,-0.24),0.146,"iron")
	b.emit(face,cfg.landmark_range_m)


func _prop(g: Node3D,key: String,at: Vector3,yaw: float) -> void:
	var item := PropLibrary.instance(key)
	if item == null:
		return
	g.add_child(item)
	item.position = at
	item.rotation_degrees.y = yaw
	for part in PropLibrary.meshes(item):
		part.visibility_range_end = cfg.detail_range_m


func _forecourt(host: Node3D,b: Batch) -> void:
	# Keep the sightline to the gate and the full four-person exit fan clear.
	for side: float in [-1,1]:
		var seat := ClimbLink._v3(cfg.sites[0].office) + Vector3(1.39*side,0.02,-2.67)
		_prop(host,"bench_painted",seat,180)
		Site.solid(host,seat+Vector3.UP*0.44,Vector3(1.19,0.89,0.53),false)
	_prop(host,"suitcase_set",Vector3(-8.8,0.02,-5.72),-8)
	Site.solid(host,Vector3(-8.8,0.3,-5.72),Vector3(1.59,0.58,0.51))
	for j in 3:
		_prop(host,"crate_wood_a",Vector3(4.91,0.02+j*0.35,-1.9),90+j*4)
	Site.solid(host,Vector3(4.91,0.54,-1.9),Vector3(0.55,1.05,0.89))
	var post := Vector3(4.73,0,-6.26)
	b.pole(post,post+Vector3.UP*3.12,0.15,"iron")
	b.pole(post,post+Vector3.UP*0.46,0.33,"stone")
	b.pole(post+Vector3.UP*3.06,post+Vector3.UP*3.46,0.3,"lantern_glass")
	b.pole(post+Vector3.UP*3.46,post+Vector3.UP*3.54,0.52,"iron")
	Site.solid(host,post+Vector3.UP*1.72,Vector3(0.31,3.44,0.31))
	for j in 2:
		var at := post+Vector3(0,2.72-j*0.443,-0.12)
		b.box(at,Vector3(2.32,0.39,0.12),"enamel_green" if j==1 else "wood_red")
		_letter(host,"<  FREIGHT ROAD" if j==0 else "<  SHAFT  02",at+Vector3.FORWARD*0.074,47,0.004)
	Props.cable(host,post+Vector3.UP*3.03,Vector3(4.76,3.78,-3.51),0.23,0.02,7)
