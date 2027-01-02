extends Node3D
## Twin galleries. Each rectangle has an exclusive max corner. The shared
## footprint drives collision, room openings, navigation and minimap pixels.
const Y := -10.0
const LOW := -13.85
const Shafts := preload("res://gravelight/world/deep_shafts.gd")
const BAYS := [
	# x0, z0, x1, z1, clear height. Leave clear pads at each surface shaft.
	[-69,42,-61,53,3.15], [-61,47,-6,53,3.75], [-6,47,26,54,8.4],
	[26,47,33,53,3.75], [33,44,40,53,3.15], [40,47,50,53,3.15],
	[50,47,92,53,3.75], [92,42,100,53,3.15],
	[-69,53,-61,69,4.5], [-39,53,-29,69,6.6], [62,53,72,69,5.6], [92,53,100,69,4.5],
	[-69,69,-6,75,3.75], [-6,68,26,75,8.4], [26,69,100,75,3.75],
	[6,46,14,47,3.15], [7,54,13,68,8.4],
	# T-622: the way south out of the Loading, and the Moon Gate's chamber
	[6,75,14,81,3.75], [-2,81,22,99,8.4],
	# T-639: the mouth of the theatre's old stage tunnel, off the west end
	[-60,45,-57,47,3.15],
	# Open pits on either side of the central trestle.
	[-6,54,7,68,8.4], [13,54,26,68,8.4],
]
const HOLES := {0:Vector2(-65,46),4:Vector2(36.55,46),5:Vector2(45,50),7:Vector2(96,46)}
const PITS := 20
## What stands on the chamber's floor (x, z, width, depth): the gate's coil towers and its desk (MoonGate), the
## condensers and the booth (gate_chamber.gd).
const STANDING := [[9.3,93.7,1.5,1.5],[13.1,87.0,1.5,1.5],[5.4,87.0,1.5,1.5],[8.9,85.4,2.2,1.0],
	[-1.1,90.05,1.5,5.8],[21.1,90.05,1.5,5.8],[18.5,82.6,4.3,2.5]]
const RISES := [Vector2(0,97),Vector2(20,97),Vector2(-66,56),Vector2(-37,62),Vector2(-18,49),Vector2(4,73),
	Vector2(18,49),Vector2(40,73),Vector2(69,64),Vector2(98,56)]
var deep: Node
var shell: StaticBody3D
var upper: Array[Rect2] = []
var lower: Array[Rect2] = []
var cfg: Dictionary
var art: Node3D
var lift_gate: StaticBody3D
var fixtures: Array[OmniLight3D] = []
var levels := PackedFloat32Array()
var shafts: Array[SpotLight3D] = []

# Test scenes exercise opt-outs without changing a developer's saved config.
static var test_override: Dictionary = {}


static func config() -> Dictionary:
	var settings: Dictionary = GLData.load_json("res://data/gravelight/crossroads.json").rail
	if OS.is_debug_build() and not test_override.is_empty():
		return settings.merged(test_override, true)
	return settings

func build(owner_deep: Node) -> void:
	cfg = config()
	if not cfg.enabled:
		return
	deep = owner_deep
	add_to_group(&"gallery_surfaces")
	shell = StaticBody3D.new()
	shell.name = "Headframe"
	add_child(shell)
	art = Props.group(shell,"Masonry",Vector3.ZERO)
	for id in BAYS.size():
		var b: Array = BAYS[id]
		var r := Rect2(b[0], b[1], b[2]-b[0], b[3]-b[1])
		var h := float(b[4])
		if id < PITS:
			upper.append(r)
			if id == 15:
				# Rope Well's slab covers this threshold in a single span.
				Props.block(art,Vector3(6,Y-0.3,46),Vector3(14,Y,47),"rock_floor")
				Props.block(art,Vector3(6,Y+h,46),Vector3(14,Y+h+0.25,47),"rock_dark")
			else:
				_slab(r,Y-0.3,Y,"rock_floor" if h < 5 else "cellar_floor")
			if id != 15:
				_zone(r,Y,h)
		if id != 15:
			_roof(r,h,id)
		for axis in 2:
			_edge(r,h,axis,false)
			_edge(r,h,axis,true)
	_basement()
	_walk_surface(upper,Y,"Galleries")
	_walk_surface(lower,LOW,"WinchFloor")
	_link(Vector3(10,Y,44.85),Vector3(10,Y,47.25))
	for p: Vector2 in RISES:
		var sp := ZombieSpawn.new()
		sp.zone_id = &"GALLERIES"
		sp.kind = &"ground"
		sp.player_zone_only = true
		sp.position = Vector3(p.x,Y,p.y)
		add_child(sp)
	Props.bake(art)
	preload("res://gravelight/world/headframe.gd").build(self)
	preload("res://gravelight/world/gallery_branches.gd").build(self)
	preload("res://gravelight/world/gate_chamber.gd").build(self)   # T-622
	if cfg.cart:
		var cart := preload("res://gravelight/world/rail_cart.gd").new()
		cart.name = "Shuttle"
		add_child(cart)
		cart.build(deep)
	if cfg.lift:
		var cage := preload("res://gravelight/world/haul_lift.gd").new()
		cage.name = "Winder"
		add_child(cage)
		cage.build(self)
	_air()
	visible = false

func _process(_delta: float) -> void:
	if deep == null or not is_instance_valid(deep.map.player):
		return
	var p: Player = deep.map.player
	var show_line := p.global_position.y < -5.1 or p.carry is LadderClimb
	if show_line and deep.theater != null and deep.theater.holds(p.global_position):
		show_line = deep.theater.sees_out(p.global_position)
	if show_line != visible:
		visible = show_line

func _zone(r: Rect2, level: float, height: float) -> void:
	var volume := ZoneVolume.new()
	volume.zone_id = &"GALLERIES"
	volume.size = Vector3(r.size.x,height,r.size.y)
	volume.position = Vector3(r.get_center().x,level,r.get_center().y)
	add_child(volume)

func _box(center: Vector3, size: Vector3, material: String, angle := 0.0) -> void:
	var hit := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	# A ray exactly on a boundary between adjacent boxes can miss both.
	# Overlap only coplanar collision skins, keeping rendered edges flush.
	shape.size = size + (Vector3(0.06,0,0.06) if angle == 0 and size.y <= 0.32 else Vector3.ZERO)
	hit.shape = shape
	hit.position = center
	hit.rotation.x = angle
	shell.add_child(hit)
	if material != "":
		Props.obox(art,center,size,material,Vector3(rad_to_deg(angle),0,0))

func _slab(r: Rect2, a: float, b: float, mat: String) -> void:
	var mid := r.get_center()
	_box(Vector3(mid.x,(a+b)/2,mid.y),Vector3(r.size.x,b-a,r.size.y),mat)

func _roof(r: Rect2, height: float, id: int) -> void:
	var y := Y+height
	if not HOLES.has(id) or (id == 4 and not deep.map.has_node("Navigation/Geometry/DynTunnelPanel")):
		_slab(r,y,y+0.25,"rock_dark")
		return
	_slab(r,y,y+0.25,"")
	var c: Vector2 = HOLES[id]
	Shafts.surround(art,Vector3(r.position.x,y,r.position.y),Vector3(r.end.x,y+0.25,r.end.y),Vector3(c.x,y,c.y),"rock_dark")

# Split a wall at the exact edges of each neighbouring room. Shared edges
# only need the strip above a lower vault. The Well owns its northern wall.
func _edge(r: Rect2,h: float,axis: int,positive: bool) -> void:
	var cross := 1-axis
	var line := r.end[axis] if positive else r.position[axis]
	if axis == 1 and line == 46 and not positive:
		return
	if axis == 1 and line == 45 and not positive and not HollowTheater.mouths().is_empty():
		return   # (the tunnel's own door stands here)
	var segments := [r.position[cross],r.end[cross]]
	var adjacent: Array = []
	for b: Array in BAYS:
		if float(b[axis if positive else axis+2]) != line:
			continue
		var a := maxf(r.position[cross],b[cross])
		var end := minf(r.end[cross],b[cross+2])
		if a < end:
			adjacent.append([a,end,b[4]])
			segments.append(a)
			segments.append(end)
	segments.sort()
	for i in range(1,segments.size()):
		var length := float(segments[i])-float(segments[i-1])
		if length <= 0:
			continue
		var mid := float(segments[i])-length*0.5
		var sill := 0.0
		for near: Array in adjacent:
			if mid > near[0] and mid < near[1]:
				sill = near[2]
		if sill >= h:
			continue
		var depth := line+(0.115 if positive else -0.115)
		var pos := Vector3(depth,Y+(sill+h)/2,mid) if axis == 0 else Vector3(mid,Y+(sill+h)/2,depth)
		var size := Vector3(0.23,h-sill,length) if axis == 0 else Vector3(length,h-sill,0.23)
		_box(pos,size,"m2_bunker_wet" if pos.x > 52 else "rock_dark")
		# Only full-height, static walls can hide rooms. Never cap an
		# opening, bridge, lift or cart lane with an occlusion volume.
		if sill == 0 and length >= 4.0 and not GLSettings.is_compat():
			var occluder := OccluderInstance3D.new()
			var shape := BoxOccluder3D.new()
			shape.size = size * 0.995
			occluder.occluder = shape
			occluder.position = pos
			shell.add_child(occluder)

func _basement() -> void:
	var pit := Rect2(-6,54,32,14)
	_slab(pit,LOW-0.32,LOW,"wet_concrete")
	_zone(pit,LOW,3.5)
	var depth := Y-LOW
	for z: float in [53.9,68.1]:
		_box(Vector3(10,Y-depth/2,z),Vector3(32,depth,0.2),"cellar_stone")
	for x: float in [-6.1,26.1]:
		_box(Vector3(x,Y-depth/2,61),Vector3(0.2,depth,14),"cellar_stone")
	# Offset two parallel inclined haulways. Smooth collision spans every tread.
	for x: float in [-3,23]:
		var length := Vector2(9,depth).length()
		var tilt := atan2(depth,9)
		_box(Vector3(x,Y-depth/2-0.12/cos(tilt),58.5),Vector3(6,0.24,length),"planks",tilt)
		var verts := PackedVector3Array([Vector3(x-2,Y,54),Vector3(x+2,Y,54),Vector3(x+2,LOW,63),Vector3(x-2,LOW,63)])
		_region(verts,[PackedInt32Array([0,1,2,3])],"Incline")
		_link(Vector3(x,Y,52.95),Vector3(x,Y-0.08,54.2))
		_link(Vector3(x,LOW+0.08,62.8),Vector3(x,LOW,64.05))
		var side := x + (2.91 if x < 10 else -2.91)
		_box(Vector3(side,Y-depth/2+0.49,58.5),Vector3(0.16,1.05,length),"beam",tilt)
		_box(Vector3(side,Y-depth/2-0.52,58.5),Vector3(0.16,1.0,length),"iron",tilt)
	for x: float in [7.1,12.9]:
		_box(Vector3(x,Y+0.54,61),Vector3(0.2,1.08,14),"beam")
	_box(Vector3(16.5,Y+0.54,53.9),Vector3(7,1.08,0.2),"beam")
	for x: float in [1,6]:
		_box(Vector3(x,Y+0.54,53.9),Vector3(2,1.08,0.2),"beam")
	lift_gate = StaticBody3D.new()
	lift_gate.name = "LandingRail"
	lift_gate.position = Vector3(3.5,Y+0.54,53.9)
	shell.add_child(lift_gate)
	var gate := CollisionShape3D.new()
	var plate := BoxShape3D.new()
	plate.size = Vector3(3,1.08,0.2)
	gate.shape = plate
	lift_gate.add_child(gate)
	Props.obox(lift_gate,Vector3.ZERO,plate.size,"iron")
	for i in range(-5,6):
		Props.obox(lift_gate,Vector3(i*0.25,0.21,-0.104),Vector3(0.13,0.52,0.01),"yellow_paint",Vector3(0,0,-32))
	Props.bake(lift_gate)
	for x: float in [0.5,19.5]:
		_box(Vector3(x,Y+0.54,68.1),Vector3(13,1.08,0.2),"beam")
	lower.assign([Rect2(0,54,20,9), Rect2(-6,63,32,5)])

func _link(a: Vector3,b: Vector3) -> void:
	var link := NavigationLink3D.new()
	link.start_position = a
	link.end_position = b
	link.bidirectional = true
	add_child(link)

# Erode the union of floor tiles once. Split at changes in a row or column
# so adjacent polygons share both vertices even at T-junctions.
func _walk_surface(rects: Array[Rect2],level: float,label: String) -> void:
	var floor_cells := {}
	for r in rects:
		for z in range(int(r.position.y),int(r.end.y)):
			for x in range(int(r.position.x),int(r.end.x)):
				floor_cells[Vector2i(x,z)] = true
	if level == Y:
		# Continue across the open north threshold of the Rope Well.
		for x in range(6,14):
			floor_cells[Vector2i(x,45)] = true
	else:
		# Caged lift, winch room and the two pairs of trestle piles.
		for cell: Vector2i in floor_cells.keys():
			if (cfg.lift and cell.x >= 2 and cell.x < 5 and cell.y < 58) or (cell.x >= 14 and cell.x < 19 and cell.y < 59):
				floor_cells.erase(cell)
			elif cell.x in [7,12] and cell.y in [57,61]:
				floor_cells.erase(cell)
	var open := {}
	for at: Vector2i in floor_cells:
		var ok := true
		for dx in range(-1,2):
			for dz in range(-1,2):
				if not floor_cells.has(at+Vector2i(dx,dz)):
					ok = false
		if level == Y:
			if cfg.cart and at.y in [71,72] and (at.x <= -64 or at.x >= 94):
				ok = false
			for s: Array in STANDING:
				if Rect2(s[0],s[1],s[2],s[3]).intersects(Rect2(at.x,at.y,1,1)):
					ok = false
			for c: Vector2 in HOLES.values():
				var check := Vector2(at)+Vector2(0.5,0.5)-c
				if absf(check.x) < 1.4 and check.y > 0 and check.y < 1.7:
					ok = false
		if ok:
			open[at] = true
	var cuts := [{},{}]
	for at: Vector2i in open:
		for axis in 2:
			for sign_dir: int in [-1,1]:
				var step := at
				step[axis] += sign_dir
				if not open.has(step):
					cuts[axis][maxi(at[axis],step[axis])] = true
	var xs: Array = cuts[0].keys()
	var zs: Array = cuts[1].keys()
	xs.sort()
	zs.sort()
	var indices := {}
	var verts := PackedVector3Array()
	var faces: Array = []
	for j in zs.size()-1:
		for i in xs.size()-1:
			if not open.has(Vector2i(xs[i],zs[j])):
				continue
			var face := PackedInt32Array()
			for corner: Vector2i in [Vector2i(xs[i],zs[j]),Vector2i(xs[i+1],zs[j]),Vector2i(xs[i+1],zs[j+1]),Vector2i(xs[i],zs[j+1])]:
				if not indices.has(corner):
					indices[corner] = verts.size()
					verts.append(Vector3(corner.x, level,corner.y))
				face.append(indices[corner])
			faces.append(face)
	_region(verts,faces,label)

func _region(vertices: PackedVector3Array,faces: Array,label: String) -> void:
	var nav := NavigationMesh.new()
	nav.vertices = vertices
	for face: PackedInt32Array in faces:
		nav.add_polygon(face)
	var nr := NavigationRegion3D.new()
	nr.name = label
	nr.navigation_mesh = nav
	add_child(nr,true)

func paint(md: MapData) -> void:
	if not cfg.get("enabled",false):
		return
	var idx := md.floor_at(Vector3(10,Y,61))
	if idx < 0 or not md._textures.has(idx):
		return
	var img: Image = md._textures[idx].get_image()
	for group in [lower,upper]:
		for r: Rect2 in group:
			var a := Vector2i(md.world_to_pixel(Vector3(r.position.x,Y,r.position.y)))
			var b := Vector2i(md.world_to_pixel(Vector3(r.end.x,Y,r.end.y)))
			img.fill_rect(Rect2i(a,b-a).abs(),Color("806348") if r in lower else Color("c9b590"))
			var poly := PackedVector2Array([r.position,Vector2(r.end.x,r.position.y),r.end,Vector2(r.position.x,r.end.y)])
			var polys: Array[PackedVector2Array] = [poly]
			md.zones.append({"id":"TWIN_GALLERIES","name":"Twin Galleries","polys":polys,"y_min":LOW-0.3,"y_max":Y+3.15})
	md._textures[idx] = ImageTexture.create_from_image(img)

## The private acoustic tag leaves the gameplay zone and objective checks intact.
func acoustic_zone(pos: Vector3) -> StringName:
	return &"TWIN_GALLERIES" if _inside_line(pos) else &""


func _inside_line(pos: Vector3) -> bool:
	if pos.y > -5 or pos.y < LOW-0.5 or pos.z < 42 or pos.z > 99:
		return false
	var p := Vector2(pos.x,pos.z)
	for r in lower:
		if r.has_point(p):
			return true
	if pos.y >= Y-0.5:
		for r in upper:
			if r.has_point(p):
				return true
	return false


## The shared Headframe collider carries several finishes. Use the foot
## position, including height where the bridge crosses the winch floor.
func surface_at(pos: Vector3) -> String:
	if not _inside_line(pos):
		return ""
	var p := Vector2(pos.x,pos.z)
	if cfg.lift and Rect2(2.08,54,2.84,3.3).has_point(p):
		return "metal" if pos.z < 54.7 else "wood"
	if Rect2(7,54,6,14).has_point(p) and pos.y >= Y-0.5:
		return "wood"
	if pos.z >= 54 and pos.z < 63 and (absf(pos.x+3) <= 3 or absf(pos.x-23) <= 3):
		var ramp_y := lerpf(Y,LOW,(pos.z-54)/9.0)
		if absf(pos.y-ramp_y) < 0.45:
			return "wood"
	if Rect2(-39,53,10,16).has_point(p):
		return "metal" if absf(pos.x+34) <= 1.33 else "water"
	if absf(absf(pos.x-67)-2.91) <= 0.325 and absf(absf(pos.z-61)-5.3) <= 1.525:
		return "metal"  # Bunker floor grilles
	if cfg.cart and pos.x >= -68 and pos.x <= 99:
		# The tread plate is higher than the rail heads. Count the clamps
		# with the steel, the rest of the sleeper strip as timber.
		var offset := absf(pos.z-72)
		if offset <= 0.825:
			return "metal" if absf(offset-0.48) <= 0.155 or pos.y > Y+0.2 else "wood"
	return "stone"

func _air() -> void:
	var settings: Dictionary = cfg.air
	for lamp in fixtures:
		levels.append(lamp.light_energy)
	# The old bay controller handles quality, photosensitivity and distance.
	for site: Vector3 in [Vector3(10,-8,54),Vector3(10,-8,66),Vector3(4,-11,63),Vector3(14,-11,64),
			Vector3(-34,-8,60), Vector3(67,-8,64), Vector3(-65,-8,71),Vector3(96,-8,71)]:
		var vent := Props.group(shell,"Air",site)
		deep.gen.air._emitter(vent,&"LampDust",Vector3.ZERO,int(settings.motes),float(settings.dust_life_s),Vector2(0.022,0.022))
	for site: Vector3 in [Vector3(-37,-7.4,61),Vector3(-31,-7.35,58),Vector3(9,-11,60),Vector3(4,-11,65)]:
		var pipe := Props.group(shell,"Condensation",site)
		deep.gen.air._emitter(pipe,&"PipeDrips",Vector3.ZERO,2,float(settings.drip_s),Vector2(0.018,0.08))
	for x: float in [-2.8,22.8]:
		var shaft := SpotLight3D.new()
		shaft.position = Vector3(x,-2.12,60)
		shaft.rotation_degrees = Vector3(-90,0,-14 if x<0 else 14)
		shaft.spot_range = 11.2
		shaft.spot_angle = settings.shaft_angle
		shaft.light_energy = settings.shaft_energy
		shaft.light_color = Color(cfg.cold)
		shaft.light_volumetric_fog_energy = settings.scatter
		shaft.distance_fade_enabled = true
		shaft.distance_fade_begin = cfg.lamp_fade_m
		shaft.distance_fade_length = float(cfg.lamp_end_m)-float(cfg.lamp_fade_m)
		shell.add_child(shaft)
		shafts.append(shaft)

func refresh_air(eye: Vector3, clock: float, powered: bool, steady: bool) -> void:
	if not visible:
		return
	var radius := float(cfg.air.flutter_m)
	var gain := float(cfg.air.power_boost) if powered else 1.0
	for i in fixtures.size():
		var lamp := fixtures[i]
		var target := levels[i] * gain
		if not steady and lamp.position.distance_squared_to(eye) < radius*radius:
			target *= preload("res://gravelight/world/deep_atmosphere.gd").wobble(clock,lamp.position,false)
		if not is_equal_approx(lamp.light_energy,target):
			lamp.light_energy = target
	for s in shafts:
		s.visible = not GLSettings.is_compat() and eye.distance_squared_to(s.position)<radius*radius*4

func sound_at(at: Vector3,index: int) -> bool:
	if not cfg.audio.enabled or acoustic_zone(at) == &"":
		return false
	var bank: Array = cfg.audio.samples
	var key := str(bank[index%bank.size()])
	var origin := Vector3(at.x,-7.5,at.z)
	if key == "cellar_drip" and absf(at.x+34) < 8:
		origin = Vector3(-37,-8.8,61)
	else:
		# Timber above, a distant collapse along the seam, and the return pulleys.
		origin.y = minf(-6,at.y+2.6)
		var side := -1.0 if index%2 else 1.0
		origin.x += side*(12.0 if key=="blast_rumble_far" else 3.7)
	AudioDirector.play_3d(key,origin,float(cfg.audio.db))
	return true
