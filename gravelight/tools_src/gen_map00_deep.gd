extends RefCounted
const Workshop := preload("res://gravelight/world/deep_workshop.gd")
const Water := preload("res://gravelight/world/cistern.gd")
const Detail := preload("res://gravelight/world/deep_detail.gd")
const Shafts := preload("res://gravelight/world/deep_shafts.gd")
const Atmosphere := preload("res://gravelight/world/deep_atmosphere.gd")
## Claude Zombies · The Deep. Each key is an authored 8 m bay, not a random seed.
## The walking surface is inset by agent clearance. Links join only real portals.
const ROOMS := {
	Vector3(2,-10,10): "The Crawl", Vector3(10,-10,10): "Root Hall",
	Vector3(18,-10,10): "Smugglers' Chapel", Vector3(2,-10,18): "Tally Room",
	Vector3(10,-10,18): "Brine Cistern", Vector3(18,-10,18): "The Collapse",
	Vector3(26,-10,18): "Cache", Vector3(10,-10,42): "Rope Well",
	Vector3(26,-10,-46): "Ossuary", Vector3(2,-19,18): "Lift Shaft",
	Vector3(10,-19,18): "Rail Gallery", Vector3(18,-19,18): "Sidings",
	Vector3(2,-19,10): "Pump Hall", Vector3(10,-19,10): "Switch House",
	Vector3(18,-19,10): "Survey Office", Vector3(26,-19,10): "Winze",
	Vector3(26,-27,10): "The Bottom"
}
const RISES := [Vector3(10,-10,10),Vector3(10,-10,18),Vector3(18,-10,18),
	Vector3(2,-19,10),Vector3(10,-19,18),Vector3(26,-27,10)]
const SEALS := {Vector3(22,-10,18): "cache", Vector3(10,-19,14): "rail", Vector3(22,-19,10): "winze"}
const HEIGHT := 3.15
const DRIFT_HALF := 3.0
var bays := ROOMS.duplicate()
var lamps: Array[OmniLight3D] = []
var links := {}
var groups := {}
var hatches := {}
var cuts := {}
var rng := RandomNumberGenerator.new()
var air := Atmosphere.new()
## T-639: walls with an opening and no bay behind it: {bay centre: [directions]} (the theatre's tunnel).
var mouths := {}
var rail := bool(GLData.load_json("res://data/gravelight/crossroads.json").rail.enabled)

func _init() -> void:
	for z in range(-46,10,8):
		bays[Vector3(18,-10,z)] = "Salt Drift"
	for z in [26,34]:
		bays[Vector3(10,-10,z)] = "Well Drift"
	rng.seed = 3616

static func zone(y: float) -> StringName:
	return &"BOTTOM" if y < -23 else (&"WORKINGS" if y < -14 else &"GALLERIES")

func generate(root: Node3D, routes: Dictionary = {}) -> void:
	for k: String in routes:
		var ends: Array = routes[k]
		var bottom: Vector3 = ends[1]
		# The climb follows the lower end's vertical line. The player's
		# starting spot on the inn floor can be a step away from that line.
		cuts[bottom] = k
		if ends[0].y < -6:
			cuts[Vector3(bottom.x, ends[0].y, bottom.z)] = k
	for centre: Vector3 in bays:
		var cell := Node3D.new()
		cell.name = "Bay_%s_%s_%s" % [centre.x, -centre.y, centre.z]
		cell.position = centre
		root.add_child(cell)
		groups[centre] = cell
		var art := Node3D.new()
		cell.add_child(art)
		var title: String = bays[centre]
		var width := bay_width(centre)
		var zone_box := ZoneVolume.new()
		zone_box.zone_id = zone(centre.y)
		zone_box.size = Vector3(2*width, HEIGHT, 8)
		cell.add_child(zone_box)
		var floor_key := "rock_floor" if centre.y == -10 else "cellar_floor"
		if title in ["Pump Hall","Switch House","The Bottom"]:
			floor_key = "wet_concrete" if centre.y == -19 else "rock_floor"
		var floor_cut := Vector3.INF
		var roof_cut := Vector3.INF
		for at: Vector3 in cuts:
			if at.y != centre.y or absf(at.x-centre.x) >= width or absf(at.z-centre.z) >= 4.0:
				continue
			if at == routes[cuts[at]][1]:
				roof_cut = at - centre
			else:
				floor_cut = at - centre
				hatches[cuts[at]] = hatch(cell, floor_cut)
		if title == "Brine Cistern":
			Water.floor_pan(art)
		else:
			slab(art, width, -0.15, 0.3, floor_key, floor_cut, title == "Rope Well")
		slab(art, width, HEIGHT+0.12, 0.24, "dirt", roof_cut, title == "Rope Well")
		var wall_key := "cellar_stone" if centre.y < -10 or title == "Brine Cistern" else "brick_cellar"
		if title.ends_with("Drift") or title in ["The Collapse","The Bottom","Root Hall","The Crawl"]:
			wall_key = "rock_dark"
		elif title in ["Switch House","Pump Hall"]:
			wall_key = "m2_bunker_wet"
		var shell := Atmosphere.Walls.new()
		for direction in [Vector3.LEFT,Vector3.RIGHT,Vector3.FORWARD,Vector3.BACK]:
			var side := Node3D.new()
			art.add_child(side)
			var d: Vector3 = direction
			side.rotation.y = atan2(d.x,d.z)
			var mouth: bool = (mouths.get(centre, []) as Array).has(d)
			var cut := bays.has(centre+d*8) or mouth
			if rail and title == "Rope Well" and d.z > 0:
				# The south wall opens onto the headframe, which owns this seam.
				continue
			var drift_end := cut and not mouth and d.z != 0 and (width == DRIFT_HALF or bay_width(centre+d*8) == DRIFT_HALF)
			if drift_end and width == DRIFT_HALF and bay_width(centre+d*8) == DRIFT_HALF:
				# One continuous bore. The navigation edges meet at this seam.
				continue
			var span := 4.0 if d.x else width
			var depth := width if d.x else 4.0
			var hole := 2.0 if drift_end else (1.52 if cut else 0.0)
			shell.side(side.transform, span, depth, hole, HEIGHT)
			for sign_x in [-1,1]:
				var offset: float = sign_x*(span+hole)*0.5
				solid(side,Vector3(offset,HEIGHT/2,depth-0.12),Vector3(span-hole,HEIGHT,0.24),wall_key)
				var x: float = sign_x*(hole+0.14 if cut else span-0.45)
				Props.obox(side, Vector3(x,1.53,depth-0.34),Vector3(0.23,3.06,0.25),"beam")
				Props.obox(side, Vector3(x-sign_x*0.27,2.68,depth-0.35),Vector3(0.15,0.98,0.17),"beam",Vector3(0,0,sign_x*-42))
			Props.obox(side, Vector3(0,2.99,depth-0.35),Vector3(span*2,0.28,0.3),"beam")
			if cut and not mouth and (d.x > 0 or d.z > 0):
				connect_bays(root, centre, d)
		shell.attach(cell)
		if centre in RISES:
			var rise := ZombieSpawn.new()
			rise.zone_id = zone_box.zone_id
			rise.kind = &"ground"
			rise.player_zone_only = true
			# The usual southwest patch is under the stair landing in Pump
			# Hall and inside the rock surround at the foot of the last shaft.
			match title:
				"Brine Cistern": rise.position = Vector3(-2.8,0.052,0.7)
				"Pump Hall": rise.position = Vector3(1.85,0,1.75)
				"The Bottom": rise.position = Vector3(1.55,0,0.77)
				_: rise.position = Vector3(-2.3,0,2.35)
			cell.add_child(rise)
			if title != "Brine Cistern":
				Props.cyl(art,rise.position + Vector3.UP * 0.012,0.73,0.03,"dirt")
		dress(art,title,centre)
		Workshop.dress(art,title)
		Atmosphere.dress(art, title)
		var lamp := OmniLight3D.new()
		lamp.position = Vector3(0.83,2.47,0.65)
		if lamp.position.distance_to(Vector3(roof_cut.x, 2.47, roof_cut.z)) < 1.75 or lamp.position.distance_to(Vector3(floor_cut.x, 2.47, floor_cut.z)) < 1.75:
			lamp.position = Vector3(-1.62,2.55,-1.15)
		lamp.light_color = Color("ffbb78") if centre.y >= -10 else Color("a9c5d7")
		if title == "Brine Cistern":
			lamp.light_color = Color("76bbc6")
		elif title == "The Bottom":
			lamp.light_color = Color("d29c86")
		elif title.ends_with("Drift"):
			lamp.position = Vector3(-1.78 if int(centre.z + 46) % 16 == 0 else 1.78, 2.44, -0.7)
		lamp.omni_range = 6.4 if width == 4 else 5.9
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = 13
		lamp.distance_fade_length = 7
		lamp.light_specular = 0.38
		lamp.shadow_enabled = false
		cell.add_child(lamp)
		lamps.append(lamp)
		Props.lantern(art,lamp.position,HEIGHT)
		var solids := preload("res://gravelight/world/deep_solids.gd").collect(cell, art)
		# Interactables are added later by InnDeep. Include their bases in the walk mask.
		if title == "The Bottom":
			solids.append(AABB(Vector3(3.08, 0, -0.52), Vector3(0.21, 1.8, 1.04)))
		if title == "Smugglers' Chapel":
			solids.append(AABB(Vector3(2.6, 0, -2.45), Vector3(1.1, 2, 1.1)))
		if title == "Sidings":
			solids.append(AABB(Vector3(-0.5, 0, 2.97), Vector3(1.0, 0.8, 0.62)))
		if title == "Tally Room":
			solids.append(AABB(Vector3(-0.72, 0, 2.9), AmmoBox.FOOTPRINT))
		if title == "Pump Hall":
			solids.append(AABB(Vector3(-0.41, 0.74, -3.68), Vector3(0.82, 1.12, 0.64)))
		if title in ["Tally Room","Lift Shaft"]:
			# Keep both reinforced landing frames off the through route.
			solids.append(AABB(Vector3(-3.17,0,1.02),Vector3(2.17,2.7,2.04)))
		for shaft: Vector3 in cuts:
			if shaft.y == centre.y and (shaft - centre).length() < 4 and routes[cuts[shaft]][1] == shaft:
				solids.append(AABB(shaft - centre + Vector3(-0.68, 0, 0.43), Vector3(1.36, 2, 0.25)))
		preload("res://gravelight/world/deep_nav.gd").build(cell, width, solids)
		if width == DRIFT_HALF:
			for node: Node in cell.get_children():
				if node is NavigationRegion3D:
					var mesh: NavigationMesh = node.navigation_mesh
					mesh.vertices = _join_drift(centre, mesh.vertices)
		Props.bake(art)
		air.finish_batches(art, centre.y)
		air.install(cell, title, lamp)
		cell.visible = false

func solid(parent: Node3D, at: Vector3, size: Vector3, mat: String) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = at
	parent.add_child(body)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	if not mat.is_empty():
		Props.obox(body, Vector3.ZERO, size, mat)
	return body


## Keep solid walkable covers for ordinary movement. Split only the visible
## slab so the climbing camera sees the next room through a real opening.
func slab(a: Node3D, w: float, y: float, thick: float, mat: String, cut: Vector3, well := false) -> void:
	var slab_body := solid(a, Vector3(0,y,0), Vector3(2*w,thick,8), mat if not cut.is_finite() else "")
	if well or w == DRIFT_HALF:
		var extend := rail and well
		# Cover the Well threshold and shared drift vertices. A vertical ray
		# exactly at a shared box edge can otherwise miss both floor faces.
		var hit := slab_body.get_child(0) as CollisionShape3D
		hit.position.z = 0.5 if extend else 0.0
		(hit.shape as BoxShape3D).size = Vector3(2*w,thick,9.06 if extend else 8.06)
	if not cut.is_finite():
		return
	var lo := y - thick * 0.5
	var hi := y + thick * 0.5
	Shafts.surround(a,Vector3(-w,lo,-4),Vector3(w,hi,4),cut,mat)
	for side: float in [-1,1]:
		Props.obox(a, cut + Vector3(side*0.86,y,0), Vector3(0.15,thick+0.08,1.86), "beam")
		Props.obox(a, cut + Vector3(0,y,side*0.86), Vector3(1.58,thick+0.07,0.15), "beam")


func hatch(cell: Node3D, cut: Vector3) -> Node3D:
	var lid := Node3D.new()
	cell.add_child(lid)
	lid.position = cut
	for i in 8:
		Props.obox(lid, Vector3(-0.7 + 0.2*i,-0.05,0), Vector3(0.197,0.1,1.58), "planks")
	for side: float in [-1,1]:
		Props.obox(lid, Vector3(0,0.012,side*0.57), Vector3(1.55,0.024,0.09), "iron")
	Workshop.hatch_detail(lid)
	Props.bake(lid)
	return lid

## Six metres at the shell, four clear for passing. Keep the full-width
## elbow in the north, where the Salt Drift turns east into the Ossuary.
func bay_width(centre: Vector3) -> float:
	return DRIFT_HALF if str(bays[centre]).ends_with("Drift") and centre.z != -46 else 4.0

## Extend only internal drift ends to their shared boundary. Room mouths
## and blast seals retain their explicit navigation links.
func _join_drift(centre: Vector3, verts: PackedVector3Array) -> PackedVector3Array:
	for side: float in [-1,1]:
		var other := centre + Vector3.BACK * side * 8
		if bays.has(other) and bay_width(other) == DRIFT_HALF:
			for i in verts.size():
				if verts[i].z == side*3:
					verts[i].z = side*4
	return verts

static func nav_quad(width: float) -> PackedVector3Array:
	var x := width - 1.0
	return PackedVector3Array([Vector3(-x,0,-3),Vector3(x,0,-3),Vector3(x,0,3),Vector3(-x,0,3)])

## The walking surface the Deep builds at runtime, in world space (tests: the baked scene does not carry it).
func nav_rings() -> Array:
	var out: Array = []
	for centre: Vector3 in bays:
		var ring := PackedVector3Array()
		var width := bay_width(centre)
		var quad := nav_quad(width)
		if width == DRIFT_HALF:
			quad = _join_drift(centre,quad)
		for v: Vector3 in quad:
			ring.append(v + centre)
		out.append(ring)
	return out

func connect_bays(root: Node3D, centre: Vector3, d: Vector3) -> void:
	var mid := centre + d*4
	var portal := NavigationLink3D.new()
	portal.start_position = mid - d*1.1
	portal.end_position = mid + d*1.1
	portal.bidirectional = true
	if SEALS.has(mid):
		portal.enabled = false
		links[SEALS[mid]] = portal
	root.add_child(portal)

func dress(a: Node3D, title: String, centre: Vector3) -> void:
	# Leave the shaft mouths and the centre of each doorway clear.
	if not title.ends_with("Drift") and not cuts.has(centre) and title not in ["The Crawl","Ossuary","Lift Shaft","Tally Room"]:
		Props.cable(a,Vector3(-1.3,2.95,-3.7),Vector3(1.25,2.98,3.7),0.39)
	if title.ends_with("Drift"):
		Detail.drift(a,centre,bay_width(centre),title=="Salt Drift",rng)
		var edge := bay_width(centre)-0.33
		for side: float in [-1.0,1.0]:
			if side>0 and bays.has(centre+Vector3.RIGHT*8):
				continue
			Props.pipe(a,Vector3(side*edge,0.42,-4),Vector3(side*edge,0.42,4),0.078,"iron")
			for j in 11:
				var z := rng.randf_range(-3.38,3.38)
				var h := rng.randf_range(0.28,0.84)
				var x := side * edge
				Props.obox(a, Vector3(x,h*0.32,z),Vector3(0.32,h,0.53),"stone",Vector3(j*23,(j%3-1)*4,side*6))
				if title == "Salt Drift" and j % 3 == 0:
					Props.hexcol(a,Vector3(x-side*0.045,h*0.67,z),0.08,h,"salt_crystal",Vector3(j*2,0,side*10))
		return
	if not title.ends_with("Drift"):
		for i in 9:
			var angle := rng.randf_range(-25,25)
			Props.obox(a,Vector3(3.2-rng.randf()*1.1,0.06,2.05+rng.randf()*1.25),Vector3(0.32,0.2,0.46),"stone",Vector3(angle,angle*3,angle))
	match title:
		"Ossuary":
			Detail.niches(a,Vector3(0,0,-3.74),0,5)
			Detail.niches(a,Vector3(0,0,3.74),180,4)
			Props.cobweb(a,Vector3(-3.42,3,-3.53),0,1.45)
		"Rope Well":
			for z: float in [-2.5,2.5]:
				Props.rope_coil(a,Vector3(-2.68,0.04,z),0.57)
				Props.barrel(a,Vector3(3,0,z),0)
			Water.grate(a,Vector3.ZERO,1.2,.78)
			Props.ladder_stowed(a,Vector3(-3.58,1.61,0),-90,3.96)
		"Root Hall","The Bottom":
			var bottom := centre.y < -23
			if bottom:
				Detail.candles(a,Vector3(0,1.16,-2.53),6)
				Detail.niches(a,Vector3(0,0,-3.73),0,3)
			else:
				for k in 12:
					var t := TAU*k/12
					Props.obox(a,Vector3(1.46*sin(t),0.026,1.46*cos(t)),Vector3(0.71,0.052,0.26),"stone",Vector3(0,rad_to_deg(t),0))
				Props.cyl(a,Vector3.ZERO,1.34,.024,"dirt")
			for i in 26:
				var radial := Vector3.RIGHT.rotated(Vector3.UP,i*2.4)
				var elbow := radial*rng.randf_range(0.8,2.8)+Vector3.UP*rng.randf_range(2.15,2.91)
				var radius := 1.42 if bottom else 0.0
				if bottom:
					elbow = radial * 2.18 + Vector3.UP * 2.63
				Props.pipe(a,radial*radius + Vector3.UP*3.18,elbow,0.17 if bottom else 0.108,"bark")
				var across_door := not bottom and minf(absf(radial.x),absf(radial.z)) < 0.51
				var tip := 2.76 if across_door else rng.randf_range(0.3,2.6)
				Props.pipe(a,elbow,radial*3.5+Vector3.UP*tip,0.063,"bark")
				if bottom:
					# Let the roots disappear into broken rock. Keep the survey
					# page and the dig spot on the east wall unobstructed.
					var east := radial.x > 0.74
					var edge := 4.23 if east else rng.randf_range(3.76,4.16)
					Props.obox(a, radial*edge + Vector3.UP*1.35, Vector3(0.94,3.52,1.03), "stone", radial*16)
					if not east and i%3 == 0:
						for j in 3:
							var h := rng.randf_range(0.3,0.88)
							Props.hexcol(a,radial*(2.69+j*0.17)+Vector3.UP*h*0.42,0.12,h,"deep_halite",Vector3(i,0,j*12-9))
			if bottom:
				Props.cyl(a,Vector3(0,0.58,-2),0.89,1.16,"stone")
		"Brine Cistern":
			for i in 19:
				Props.obox(a,Vector3(-3.04,0.026,-3.6+i*0.4),Vector3(1.31,0.052,0.38),"planks")
			# Keep the eastern passage clear. Previously six tipped casks
			# overlapped one another and partly blocked the doorway.
			Props.barrel(a,Vector3(3.02,0,-3.08),0.34,0.31,0.92)
			Props.barrel(a,Vector3(2.37,0,-2.84),-0.44,0.28,0.79)
			Props.barrel(a,Vector3(3.0,0.02,2.65),1.2,0.29,0.85,true)
			# Pump riser and a brass depth gauge beside the dry planks.
			Props.pipe(a, Vector3(-2.32,0,-3.44), Vector3(-2.32,3.12,-3.44), 0.16)
			for y: float in [0.38, 1.11, 2.23, 2.8]:
				Props.cyl(a, Vector3(-2.32,y,-3.44), 0.2, 0.075, "rust")
			Props.valve_wheel(a,Vector3(-2.32,1.47,-3.2),PI,0.28)
			Props.obox(a,Vector3(-2.89,1.15,-3.714),Vector3(0.19,1.8,0.06),"iron")
			for i in 16:
				Props.obox(a,Vector3(-2.89,0.35+i*0.1,-3.675),Vector3(0.15 if i%4==0 else 0.08,0.025,0.03),"brass")
			Props.railing(a,Vector3(-2.49,0.052,-3.12),Vector3(-2.49,0.052,-1.42),0.82)
			Props.railing(a,Vector3(-2.49,0.052,1.42),Vector3(-2.49,0.052,3.12),0.82)
		"Smugglers' Chapel":
			# T-418: the altar on the solid east wall (the north wall is the Salt Drift's doorway); Mole Rat Rum stands
			# flush beside it on the north (inn_deep.gd chapel_spot). A plank table, two candles, a cut cross over it.
			Props.obox(a,Vector3(3.66,1.95,0.9),Vector3(0.16,2.1,0.2),"beam")
			Props.obox(a,Vector3(3.65,2.35,0.9),Vector3(0.18,0.19,1.3),"beam")
			Props.obox(a,Vector3(3.3,0.86,0.9),Vector3(0.62,0.08,1.6),"planks")
			for z in [0.25,1.55]:
				Props.obox(a,Vector3(3.3,0.41,z),Vector3(0.5,0.82,0.1),"beam")
				Props.cyl(a,Vector3(3.36,0.99,z+0.05),0.035,0.18,"paper")
				Props.ball(a,Vector3(3.36,1.12,z+0.05),Vector3(0.042,0.095,0.042),"candle")
			# Pews facing the altar, clear of the three doorways' lanes (west, north and south: x or z within 0.8).
			# Leave an aisle in front of the altar for both the player and escort.
			for x: float in [-2.3,0.98]:
				for z: float in ([-1.55,1.55] if x < 0 else [1.55]): # Leave the approach to the chapel perk machine open.
					Props.obox(a,Vector3(x,0.54,z),Vector3(0.44,0.14,1.5),"planks")
					Props.obox(a,Vector3(x-0.2,0.86,z),Vector3(0.06,0.5,1.5),"planks")
					for leg in [-0.6,0.6]:
						Props.obox(a,Vector3(x,0.25,z+leg),Vector3(0.32,0.5,0.1),"beam")
		"Tally Room","Survey Office":
			Props.crate(a,Vector3(2.86,0,-2.7),1.32,0.15,"17")
			Props.crate(a,Vector3(2.81,1.32,-2.71),0.75,-0.28)
			# Keep the original top height and support the desk all the way to the floor.
			Props.obox(a,Vector3(-2.4,0.515,-3),Vector3(2,1.03,0.9),"beam")
			for i in 8:
				Props.obox(a,Vector3(-2.61,1.036+i*0.012,-3),Vector3(0.49,0.012,0.33),"paper",Vector3(0,i*4,0))
			Props.obox(a,Vector3(-2.4,1.98,-3.72),Vector3(1.73,1.12,0.045),"paper")
			for i in 6:
				Props.obox(a,Vector3(-2.5,1.65+i*0.127,-3.69),Vector3(1.09-i*0.09,0.014,0.02),"iron",Vector3(0,0,i*3))
		"The Crawl":
			# A low side passage with an open route along the posts for standing bodies.
			for side: float in [-1, 1]:
				solid(a,Vector3(2.37,1.92,side*1.89),Vector3(1.84,2.04,1.12),"dirt")
		"The Collapse","Cache":
			if title=="Cache":
				Props.shelves(a,Vector3(3.42,0,0.64),90,2.42,2.19,0.49,4,216)
				Props.crate(a,Vector3(1.42,0,2.94),0.91,0,"07")
			else:
				Props.strut(a,Vector3(-3.3,0,-2.2),Vector3(-2.13,3,-3.02),0.34,"beam")
			for i in 20:
				Props.obox(a,Vector3(2.94,0.32+i*0.044,-2.8)+Vector3(rng.randf()-0.5,0,rng.randf()-0.5),Vector3(0.74,0.46,0.63),"stone",Vector3(i*8,i*13,33))
			Props.obox(a,Vector3(2.3,1.21,-2.54),Vector3(0.24,3.53,0.24),"beam",Vector3(0,0,39))
		"Rail Gallery","Lift Shaft","Sidings":
			for i in 12:
				Props.obox(a,Vector3(-3.63+i*0.66,0.025,0),Vector3(0.22,0.05,2.06),"beam")
			for z in [-0.64,0.64]:
				Props.obox(a,Vector3(0,0.08,z),Vector3(8,0.08,0.1),"iron")
			for i in 12:
				for z: float in [-0.76,0.76]:
					Props.obox(a,Vector3(-3.63+i*0.66,0.062,z),Vector3(0.092,0.045,0.106),"rust")
			for side: float in [-1,1]:
				Props.cable(a,Vector3(-3.7,2.9,side*2.79),Vector3(3.7,2.9,side*2.79),0.47,0.046)
			if title == "Rail Gallery":
				# A cable tray with offset hangers leads toward the sidings.
				for y: float in [2.08, 2.39]:
					Props.pipe(a,Vector3(-3.74,y,3.42),Vector3(3.74,y,3.42),0.094,"rust")
				for x: float in [-3.1, -1.5, 0.1, 1.7, 3.3]:
					Props.obox(a,Vector3(x,2.24,3.57),Vector3(0.12,0.72,0.32),"iron")
					Props.obox(a,Vector3(x,2.24,3.29),Vector3(0.06,0.57,0.07),"brass")
			if title == "Sidings":
				Props.ore_cart(a,Vector3(2.2,0.09,0),90,"ore_salt")

		"Pump Hall","Switch House":
			for x: float in [-3,-2]:
				Props.gauge(a,Vector3(x,1.63,-2.34),180,0.139)
				Props.valve_wheel(a,Vector3(x,0.95,-2.21),180,0.25)
			if title == "Pump Hall":
				solid(a,Vector3(-2.86,1.49,0.43),Vector3(1.78,0.14,4.33),"planks")
				Props.railing(a,Vector3(-2,1.55,-1.7),Vector3(-2,1.55,1.84),0.83)
				for i in 8:
					solid(a,Vector3(-2.86,0.095+i*0.19,3.42-i*0.21),Vector3(1.34,0.19,0.25),"planks")
			for x in [-3,-2]:
				Props.cyl(a,Vector3(x,1.28,-2.83),0.46,2.56,"iron")
				for y in [0.22,1.83,2.47]:
					Props.cyl(a,Vector3(x,y,-2.83),0.53,0.11,"iron")
				Props.pipe(a,Vector3(x,2.66,-2.83),Vector3(x,2.66,3.4),0.125)
		_:
			Props.rope_coil(a,Vector3(-1.1,0.04,-2.66))
			Props.barrel(a,Vector3(1.2,0,-2.76),0.25)
