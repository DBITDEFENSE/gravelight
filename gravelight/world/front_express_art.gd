extends RefCounted
## The same rolling stock as the Kaltenbrunn shed. The fixed trestle and its sleepers batch by material; each
## open-sided coach is one mesh that carries its own textures.
const Batch := preload("res://gravelight/world/detail_batch.gd")
const Track := preload("res://gravelight/world/front_train_art.gd")
const Ride := preload("res://gravelight/world/ride_mesh.gd")
const Lantern := preload("res://gravelight/world/front_coast_line_art.gd")

## The trestle under `path` from `from` metres along it to its end: deck, rails, girders, sleepers and a pair of
## piers every pier_spacing_m. `clear`: ground no pier stands on ([x0, z0, x1, z1], world). `foot`: the height a
## pier at a place stands on (Callable(Vector3) -> float; the Inn's yard level without one). `dip`: [metres from
## `from`, how far down]: the first stretch of a branch lies a hair under the line it leaves (T-568). `to`: where
## along `path` this trestle ends (T-584: the branch and the ring are two trestles on one curve, so the branch's
## piers stand where they always have).
static func bridge(parent: Node3D, path: Curve3D, cfg: Dictionary, from := 0.0, label := "Viaduct", clear: Array = [], foot := Callable(), dip: Array = [], to := -1.0) -> Node3D:
	var deck := StaticBody3D.new()
	deck.name = label
	parent.add_child(deck)
	var b := Batch.new()
	var length := (path.get_baked_length() if to < 0.0 else to) - from
	var n := ceili(length / float(cfg.span_m))
	var width := float(cfg.track_span_m)
	for i in n:
		var sink := Vector3.UP * (float(dip[1]) if not dip.is_empty() and length * i / n < float(dip[0]) else 0.0)
		var a := path.sample_baked(from + length * i / n) - sink
		var c := path.sample_baked(from + length * (i+1) / n) - sink
		var middle := Track.pose(path, from + length*(i+0.5)/n)
		var z := middle.basis.z
		b.span(a-Vector3.UP*0.31, c-Vector3.UP*0.31, 0.38, width, "beam")
		for sign_z: float in [-1.0,1.0]:
			var rail := z * sign_z * float(cfg.rail_gauge_m) * 0.5
			b.span(a+rail, c+rail, 0.14, 0.095, "steel")
			var girder := z*sign_z*width*0.5 - Vector3.UP*0.51
			b.span(a+girder,c+girder,0.76,0.16,"iron")
			b.span(a+girder-Vector3.UP*0.35,c+girder-Vector3.UP*0.35,0.1,0.28,"steel")
		Track._collision(deck,middle.translated(Vector3.DOWN*0.49),Vector3(a.distance_to(c)+0.1,0.9,width))
	var sleepers := ceili(length / float(cfg.sleeper_spacing_m))
	for i in sleepers:
		var pose := Track.pose(path, from + length*i/sleepers)
		b.box(pose.origin-Vector3.UP*0.09,Vector3(0.24,0.15,width), "beam",pose.basis)
	var piers := ceili(length / float(cfg.pier_spacing_m))
	for i in range(1 if from > 0.0 else 0, piers+1):   # a branch's first pier would stand in the main line's
		var pose := Track.pose(path, from + length*i/piers)
		var at := pose.origin
		var skip := false
		for r: Array in clear:
			if at.x >= float(r[0]) and at.x <= float(r[2]) and at.z >= float(r[1]) and at.z <= float(r[3]):
				skip = true
		if skip:
			continue
		var out := Vector3(pose.basis.z.x, 0, pose.basis.z.z).normalized()
		var low := float(foot.call(at)) if foot.is_valid() else -0.4
		for side: float in [-1.0,1.0]:
			var top := at + out * side - Vector3.UP*0.5
			var base := Vector3(top.x,low,top.z)
			b.span(base,top,0.31,0.31,"beam")
			b.span(base+Vector3.UP*0.4,top-2.0*out*side,0.14,0.14,"iron")
		Track._collision(deck,Transform3D(Basis(out.cross(Vector3.UP).normalized() * -1.0, Vector3.UP, out),Vector3(at.x,(low+at.y)*0.5-0.3,at.z)),Vector3(0.32,at.y-low-0.4,2.32))
	b.emit(deck,float(cfg.bridge_draw_m))
	return deck


## T-568: the buffer stop at the end of a line: two posts, a beam across them at the couplings' height and a red lamp.
static func buffer(parent: Node3D, pose: Transform3D, cfg: Dictionary) -> void:
	var stop := Node3D.new()
	stop.name = "Buffer"
	stop.transform = pose
	parent.add_child(stop)
	var k := Batch.new()
	for side: float in [-1.0, 1.0]:
		k.box(Vector3(0, 0.55, side * 0.72), Vector3(0.22, 1.3, 0.22), "beam")
		k.span(Vector3(-1.1, 0.0, side * 0.72), Vector3(-0.1, 1.0, side * 0.72), 0.16, 0.16, "beam")
		k.pole(Vector3(0.11, 0.78, side * 0.72), Vector3(0.3, 0.78, side * 0.72), 0.34, "iron")
	k.box(Vector3(0, 0.78, 0), Vector3(0.24, 0.3, 1.9), "red_paint")
	k.box(Vector3(0, 1.32, 0), Vector3(0.16, 0.2, 0.16), "iron")
	k.box(Vector3(0.09, 1.32, 0), Vector3(0.03, 0.13, 0.11), str((cfg.branch.buffer as Dictionary).lamp))
	k.emit(stop, float(cfg.bridge_draw_m))


static func locomotive(parent: Node3D, cfg: Dictionary = {}) -> Node3D:
	var engine := Node3D.new()
	engine.name = "ExpressEngine"
	parent.add_child(engine)
	var loco := RailStock.new()
	loco.kind = "locomotive"
	loco.rotation.y = -PI*0.5
	engine.add_child(loco)
	# T-567: the engine is in steam (smoke from its chimney, wherever it stands)
	if cfg.has("smoke"):
		var puff: Dictionary = cfg.smoke
		Props.smoke(engine, ClimbLink._v3(puff.at), float(puff.extent), float(puff.rise), int(puff.amount))
	if cfg.has("headlamp"):
		headlamp(engine, cfg.headlamp)
	return engine


## T-567: one coach as a single mesh whose timber and paint ride with it (RideMesh; the old one took its texture
## from the world, so the boards slid across it as it ran). Boarded to the waist and open above it, a sliding half
## door in the middle of each side (`art.door_leaves`: the leaf, and the end of the line whose platform it faces),
## a bench across each end, a lantern roof on ribs with its ventilators, and buffers.
## +X is the way to Kaltenbrunn; the origin is the rail under the coach's middle.
static func coach(parent: Node3D, i: int, cfg: Dictionary, art: Track = null) -> Node3D:
	var car := Node3D.new()
	car.name = "Coach%d" % (i+1)
	parent.add_child(car)
	var k := Ride.new()
	var top := float(cfg.deck_m)
	var raid: Dictionary = GLData.load_json("res://data/gravelight/front_train.json").express_raid
	var body: Dictionary = cfg.coach
	var half := float(body.half_length_m)      # 2.99
	var wide := float(body.half_width_m)       # 1.455
	var waist := float(body.waist_m)           # 0.98
	var head := float(body.head_m)             # 2.6
	var door := float(body.door_half_m)        # 0.62
	var wall := wide - 0.045
	# the underframe: solebars, headstocks with their buffers and a hook, four wheels with boxes and springs
	k.box(Vector3(0,top-0.36,0),Vector3(half*2.0+0.04,0.22,wide*2.0-0.3),"iron")
	for side: float in [-1.0,1.0]:
		k.box(Vector3(0,top-0.27,side*(wide-0.09)),Vector3(half*2.0,0.3,0.14),"iron")
		k.box(Vector3(side*(half+0.04),top-0.3,0),Vector3(0.16,0.34,wide*2.0-0.1),"red_paint")
		for z: float in [-0.86,0.86]:
			k.tube(Vector3(side*(half+0.12),top-0.3,z),Vector3(side*(half+0.42),top-0.3,z),0.055,"steel",8)
			k.tube(Vector3(side*(half+0.42),top-0.3,z),Vector3(side*(half+0.47),top-0.3,z),0.17,"iron",12)
		k.box(Vector3(side*(half+0.2),top-0.36,0),Vector3(0.26,0.07,0.07),"iron")
		for x: float in [-2.1,2.1]:
			k.tube(Vector3(x,0.45,side*0.66),Vector3(x,0.45,side*0.86),0.42,"loco_black",16)
			k.tube(Vector3(x,0.45,side*0.86),Vector3(x,0.45,side*0.93),0.26,"iron",12)
			k.tube(Vector3(x,0.45,side*0.6),Vector3(x,0.45,side*0.66),0.455,"steel",16)
			k.box(Vector3(x,0.52,side*1.0),Vector3(0.3,0.3,0.14),"iron")
			k.box(Vector3(x,0.78,side*1.0),Vector3(1.1,0.07,0.1),"steel")
			k.box(Vector3(x,0.71,side*1.0),Vector3(0.76,0.05,0.1),"steel")
		for x: float in [-2.1,2.1]:
			k.tube(Vector3(x,0.45,-0.6),Vector3(x,0.45,0.6),0.06,"iron",8)
	# the floor: boards across the coach
	var boards := int(body.floor_boards)
	for j in boards:
		k.box(Vector3(-half+(j+0.5)*half*2.0/boards,top-0.05,0),Vector3(half*2.0/boards-0.012,0.1,wide*2.0),"floorboards")
	# the frame: corner posts, door posts, the cantrail, a rib under the roof at every post
	var posts: Array[float] = [-(half-0.07),-1.72,-(door+0.07),door+0.07,1.72,half-0.07]
	for side: float in [-1.0,1.0]:
		for x: float in posts:
			k.box(Vector3(x,top+head*0.5,side*wall),Vector3(0.12,head,0.12),"beam")
		k.box(Vector3(0,top+head-0.14,side*wall),Vector3(half*2.0-0.06,0.3,0.13),"red_paint")
		k.box(Vector3(0,top+head-0.31,side*(wall+0.01)),Vector3(half*2.0-0.06,0.04,0.15),"cream")
		# the waist: upright boards outside the posts with a lining behind them, a capping rail, an iron strap,
		# on both sides of the door
		for end: float in [-1.0,1.0]:
			var from := door+0.13
			var to := half-0.13
			var n := int(body.wall_boards)
			for j in n:
				var x := end*(from+(j+0.5)*(to-from)/n)
				k.box(Vector3(x,top+waist*0.5,side*(wall+0.05)),Vector3((to-from)/n-0.01,waist,0.03),"red_paint")
			var mid := end*(from+to)*0.5
			k.box(Vector3(mid,top+waist*0.5,side*(wall-0.02)),Vector3(to-from,waist,0.02),"wood_red")
			k.box(Vector3(mid,top+waist+0.03,side*wall),Vector3(to-from+0.12,0.07,0.17),"beam")
			k.box(Vector3(mid,top+waist*0.55,side*(wall+0.07)),Vector3(to-from,0.05,0.012),"iron")
			k.box(Vector3(mid,top+0.06,side*(wall+0.07)),Vector3(to-from,0.1,0.014),"iron")
			# a brace from the door post's foot up to the corner under the capping
			k.span(Vector3(end*(from+0.05),top+0.12,side*(wall+0.075)),Vector3(end*(to-0.05),top+waist-0.08,side*(wall+0.075)),0.05,0.012,"iron")
		# the door's runner over the opening and the sill under it
		k.box(Vector3(door*0.5+0.35,top+waist+0.09,side*(wall-0.1)),Vector3(door*3.0+0.5,0.04,0.03),"steel")
		k.box(Vector3(0,top+0.005,side*(wide-0.02)),Vector3(door*2.0,0.03,0.09),"brass")
		# hand holds on the door posts
		for x: float in [-(door+0.07),door+0.07]:
			k.tube(Vector3(x,top+1.15,side*(wall-0.11)),Vector3(x,top+1.95,side*(wall-0.11)),0.018,"brass",6)
	for end: float in [-1.0,1.0]:
		var x := end*(half-0.07)
		# Open the two facing ends at the centre, keeping the end benches
		# and the outer buffers. A steel plate covers the moving joint.
		var inner := (i == 0 and end < 0) or (i == 1 and end > 0)
		var gap := float(raid.door_in_m) if inner else 0.0
		var span := wall - .08 - gap
		for side: float in [-1,1]:
			var mid := side * (gap + span * .5)
			var n := ceili(float(body.end_boards) * span / (wall * 2.0))
			for j in n:
				k.box(Vector3(end*(half-.02),top+waist*.5,mid-span*.5+(j+.5)*span/n),Vector3(.03,waist,span/n-.01),"red_paint")
			k.box(Vector3(end*(half-.085),top+waist*.5,mid),Vector3(.02,waist,span),"wood_red")
			k.box(Vector3(x,top+waist+.03,mid),Vector3(.17,.07,span),"beam")
			k.box(Vector3(x,top+head*.5,side*gap),Vector3(.1,head,.1),"beam")
			k.box(Vector3(end*(half-.36),top+.46,mid),Vector3(.42,.05,span),"floorboards")
			k.box(Vector3(end*(half-.16),top+.78,mid),Vector3(.04,.36,span),"floorboards")
			k.box(Vector3(end*(half-.5),top+.22,mid),Vector3(.05,.44,.05),"iron")
		if not inner:
			k.box(Vector3(x,top+head-.14,0),Vector3(.13,.3,wall*2.0-.1),"red_paint")
		if inner and i == 0:
			k.box(Vector3(end*half,top+.01,0),Vector3(.6,.04,gap*2),"steel")
	# the roof: ribs on the cantrails, tin over them, a raised lantern strip along the middle, snow that rides on it
	var inset := float(raid.hatch_m)
	var outer := 1.0 if i == 0 else -1.0
	for x: float in posts:
		if x * outer < -half + inset:
			continue
		k.box(Vector3(x,top+head+0.02,0),Vector3(0.09,0.1,wide*2.0+0.2),"beam")
	for x: float in [-0.9,0.0,0.9]:
		k.box(Vector3(x,top+head+0.02,0),Vector3(0.06,0.08,wide*2.0+0.2),"beam")
	k.box(Vector3(outer*inset*.5,top+head+.11,0),Vector3(half*2-inset,.08,wide*2+.3),"loco_black")
	for side: float in [-1,1]:
		k.box(Vector3(-outer*(half-inset*.5),top+head+.11,side*(wide+float(raid.door_in_m))*.5),Vector3(inset,.08,wide-float(raid.door_in_m)),"loco_black")
	k.box(Vector3(outer*inset*.5,top+head+0.25,0),Vector3(half*2.0-inset*2,0.2,1.3),"red_paint")
	k.box(Vector3(outer*inset*.5,top+head+0.37,0),Vector3(half*2.0-inset*2,0.05,1.5),"loco_black")
	k.box(Vector3(outer*inset*.5,top+head+0.42,0),Vector3(half*2.0-inset*2,0.05,1.4),"snow")
	for side: float in [-1.0,1.0]:
		k.box(Vector3(0,top+head+0.17,side*(wide-0.25)),Vector3(half*2.0-0.1,0.05,0.75),"snow")
		k.box(Vector3(0,top+head+0.07,side*(wide+0.15)),Vector3(half*2.0+0.06,0.1,0.03),"iron")
	# a rail under the roof to hold on to
	k.tube(Vector3(-2.2,top+2.08,0),Vector3(2.2,top+2.08,0),0.02,"steel")
	for x: float in [-2.2,-0.75,0.75,2.2]:
		k.tube(Vector3(x,top+2.08,0),Vector3(x,top+head,0),0.012,"iron",6)
	# T-584: three ventilators on the lantern roof, a truss rod each side under the floor, the brake cylinder and a
	# lamp iron at each corner (the tail lamp went with the wagons: an engine is the last thing on the train now)
	for x: float in [-0.95,0.0,0.95]:
		k.tube(Vector3(outer*inset*.5+x,top+head+0.52,-0.2),Vector3(outer*inset*.5+x,top+head+0.52,0.2),0.075,"loco_black",8)
		k.box(Vector3(outer*inset*.5+x,top+head+0.47,0),Vector3(0.08,0.06,0.08),"iron")
	for side: float in [-1.0,1.0]:
		k.span(Vector3(-1.65,top-0.44,side*0.42),Vector3(-0.4,top-0.74,side*0.42),0.04,0.04,"iron")
		k.span(Vector3(0.4,top-0.74,side*0.42),Vector3(1.65,top-0.44,side*0.42),0.04,0.04,"iron")
		k.box(Vector3(0,top-0.74,side*0.42),Vector3(0.84,0.04,0.04),"iron")
		k.box(Vector3(0,top-0.61,side*0.42),Vector3(0.06,0.24,0.06),"iron")
		for end: float in [-1.0,1.0]:
			k.box(Vector3(end*(half+0.03),top+1.5,side*(wall-0.12)),Vector3(0.05,0.16,0.05),"iron")
	k.tube(Vector3(-0.35,top-0.6,0),Vector3(0.35,top-0.6,0),0.13,"loco_black",10)
	k.emit(car,float(cfg.bridge_draw_m))
	for side: float in [-1.0,1.0]:
		var plate := SurfaceText.make(car,"KALTENBRUNN    /    0%d" % (i+1),Vector3(0,top+head-0.14,side*(wall+0.07)),42,Color("ffe1ae"),0.006)
		plate.rotation.y = PI if side < 0 else 0.0
		plate.visibility_range_end = float(cfg.sign_distance_m)
		# the half door: boards in an iron frame, hung from the runner inside the wall; it slides toward +X
		var leaf := Node3D.new()
		leaf.name = "DoorNorth" if side < 0 else "DoorSouth"
		leaf.position = Vector3(0,top,side*(wall-0.1))
		car.add_child(leaf)
		var d := Ride.new()
		var n := 6
		for j in n:
			d.box(Vector3(-door+(j+0.5)*door*2.0/n,waist*0.5,0),Vector3(door*2.0/n-0.008,waist-0.04,0.028),"red_paint")
		for y: float in [0.06,waist-0.05]:
			d.box(Vector3(0,y,side*0.02),Vector3(door*2.0,0.07,0.012),"iron")
		d.span(Vector3(-door+0.04,0.1,side*0.021),Vector3(door-0.04,waist-0.1,side*0.021),0.05,0.01,"iron")
		for x: float in [-door+0.1,door-0.1]:
			d.tube(Vector3(x,waist-0.02,0),Vector3(x,waist+0.11,0),0.02,"steel",6)
		d.box(Vector3(-door+0.14,waist*0.62,side*0.035),Vector3(0.05,0.18,0.04),"brass")
		d.emit(leaf,float(cfg.bridge_draw_m))
		leaf.set_meta("shut",leaf.position)
		leaf.set_meta("slide",Vector3(door*2.0+0.05,0,0))
		if art != null:
			art.door_leaves.append([leaf, 0 if side < 0 else 1])
	# T-566: two storm lanterns under the roof that light the coach (a glowing strip that lit nothing hung here)
	for x: float in cfg.lantern.x:
		Lantern.lantern(car, Vector3(x, top+head-0.31, 0), 0.8, cfg.lantern, float(cfg.bridge_draw_m))
	return car


## T-584: an engine's lamp: a lit lens over the smokebox lamp and the beam it throws up the line (no shadows).
static func headlamp(engine: Node3D, lamp: Dictionary) -> void:
	var at := ClimbLink._v3(lamp.at)
	var lens := MeshInstance3D.new()
	lens.name = "HeadlampLens"
	var disc := CylinderMesh.new()
	disc.top_radius = float(lamp.lens_m)
	disc.bottom_radius = float(lamp.lens_m)
	disc.height = 0.02
	disc.radial_segments = 12
	disc.rings = 1
	lens.mesh = disc
	lens.position = at
	lens.rotation.z = PI * 0.5
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color(str(lamp.color))
	glow.emission_enabled = true
	glow.emission = Color(str(lamp.color))
	glow.emission_energy_multiplier = 3.0
	lens.material_override = glow
	lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	engine.add_child(lens)
	var beam := SpotLight3D.new()
	beam.name = "Headlamp"
	beam.position = at + Vector3(0.1, 0, 0)
	beam.rotation = Vector3(deg_to_rad(float(lamp.tilt)), -PI * 0.5, 0)
	beam.light_color = Color(str(lamp.color))
	beam.light_energy = float(lamp.energy)
	beam.spot_range = float(lamp.range_m)
	beam.spot_angle = float(lamp.angle)
	beam.spot_attenuation = 1.1
	beam.shadow_enabled = false
	beam.distance_fade_enabled = true
	beam.distance_fade_begin = 150.0
	beam.distance_fade_length = 30.0
	engine.add_child(beam)


## T-584: a goods wagon of the Express on the coaches' own underframe: "van" (a boarded mail and goods van with a
## sliding door each side, a tin roof and a stove pipe) or "flat" (a low-sided wagon with a sheeted stack, crates
## and oil drums lashed down). The origin is the rail under its middle; it is the same both ways round. Nobody
## rides in it and nothing collides with it.
static func wagon(parent: Node3D, kind: String, cfg: Dictionary) -> Node3D:
	var car := Node3D.new()
	car.name = "Wagon" + kind.capitalize()
	parent.add_child(car)
	var k := Ride.new()
	var top := float(cfg.deck_m)
	var spec: Dictionary = cfg.wagon
	var half := float(spec.half_length_m)
	var wide := float(spec.half_width_m)
	_underframe(k, top, half, wide, half - 0.8)
	var boards := 14
	for j in boards:
		k.box(Vector3(-half+(j+0.5)*half*2.0/boards,top-0.05,0),Vector3(half*2.0/boards-0.012,0.1,wide*2.0),"floorboards")
	if kind == "van":
		_van(k, top, half, wide, float(spec.side_m))
	else:
		_flat(k, top, half, wide)
	k.emit(car, float(cfg.bridge_draw_m))
	if kind == "van":
		for side: float in [-1.0, 1.0]:
			var plate := SurfaceText.make(car, str(spec.van_text), Vector3(0, top+float(spec.side_m)*0.73, side*(wide+0.024)), 26, Color("ffe1ae"), 0.006)
			plate.rotation.y = PI if side < 0 else 0.0
			plate.visibility_range_end = float(cfg.sign_distance_m)
	return car


## The frame under a wagon: solebars, headstocks with buffers and a hook, four wheels with boxes and springs, the
## axles, a truss rod each side and the brake cylinder.
static func _underframe(k: Ride, top: float, half: float, wide: float, axle: float) -> void:
	k.box(Vector3(0,top-0.36,0),Vector3(half*2.0+0.04,0.22,wide*2.0-0.3),"iron")
	for side: float in [-1.0,1.0]:
		k.box(Vector3(0,top-0.27,side*(wide-0.09)),Vector3(half*2.0,0.3,0.14),"iron")
		k.box(Vector3(side*(half+0.04),top-0.3,0),Vector3(0.16,0.34,wide*2.0-0.1),"red_paint")
		for z: float in [-0.86,0.86]:
			k.tube(Vector3(side*(half+0.12),top-0.3,z),Vector3(side*(half+0.42),top-0.3,z),0.055,"steel",8)
			k.tube(Vector3(side*(half+0.42),top-0.3,z),Vector3(side*(half+0.47),top-0.3,z),0.17,"iron",12)
		k.box(Vector3(side*(half+0.2),top-0.36,0),Vector3(0.26,0.07,0.07),"iron")
		for x: float in [-axle,axle]:
			k.tube(Vector3(x,0.45,side*0.66),Vector3(x,0.45,side*0.86),0.42,"loco_black",16)
			k.tube(Vector3(x,0.45,side*0.86),Vector3(x,0.45,side*0.93),0.26,"iron",12)
			k.tube(Vector3(x,0.45,side*0.6),Vector3(x,0.45,side*0.66),0.455,"steel",16)
			k.box(Vector3(x,0.52,side*1.0),Vector3(0.3,0.3,0.14),"iron")
			k.box(Vector3(x,0.78,side*1.0),Vector3(1.1,0.07,0.1),"steel")
			k.box(Vector3(x,0.71,side*1.0),Vector3(0.76,0.05,0.1),"steel")
		k.span(Vector3(-axle+0.45,top-0.44,side*0.42),Vector3(-0.35,top-0.72,side*0.42),0.04,0.04,"iron")
		k.span(Vector3(0.35,top-0.72,side*0.42),Vector3(axle-0.45,top-0.44,side*0.42),0.04,0.04,"iron")
		k.box(Vector3(0,top-0.72,side*0.42),Vector3(0.74,0.04,0.04),"iron")
		k.box(Vector3(0,top-0.6,side*0.42),Vector3(0.06,0.22,0.06),"iron")
	for x: float in [-axle,axle]:
		k.tube(Vector3(x,0.45,-0.6),Vector3(x,0.45,0.6),0.06,"iron",8)
	k.tube(Vector3(-0.3,top-0.6,0),Vector3(0.3,top-0.6,0),0.13,"loco_black",10)


## The van's body on its floor: posts, boards with a strap across each panel, a sliding door each side, boarded
## ends with a hand rail, a tin roof in five strips with the snow that rides on it, and the stove's pipe.
static func _van(k: Ride, top: float, half: float, wide: float, side_h: float) -> void:
	var wall := wide - 0.045
	var door := 0.78
	for side: float in [-1.0,1.0]:
		for x: float in [-(half-0.07),-(door+0.07),door+0.07,half-0.07]:
			k.box(Vector3(x,top+side_h*0.5,side*wall),Vector3(0.12,side_h,0.12),"beam")
		k.box(Vector3(0,top+side_h+0.04,side*wall),Vector3(half*2.0,0.1,0.14),"beam")
		k.box(Vector3(0,top+0.05,side*wall),Vector3(half*2.0,0.1,0.14),"beam")
		for end: float in [-1.0,1.0]:
			var from := door+0.13
			var to := half-0.13
			var n := 7
			for j in n:
				var x := end*(from+(j+0.5)*(to-from)/n)
				k.box(Vector3(x,top+side_h*0.5,side*(wall-0.02)),Vector3((to-from)/n-0.01,side_h-0.1,0.035),"grey_paint")
			k.span(Vector3(end*(from+0.04),top+0.2,side*(wall+0.012)),Vector3(end*(to-0.04),top+side_h-0.2,side*(wall+0.012)),0.07,0.012,"iron")
		var leaves := 8
		for j in leaves:
			k.box(Vector3(-door+(j+0.5)*door*2.0/leaves,top+side_h*0.5-0.03,side*(wall+0.05)),Vector3(door*2.0/leaves-0.008,side_h-0.2,0.03),"red_paint")
		for y: float in [top+0.14,top+side_h*0.5,top+side_h-0.2]:
			k.box(Vector3(0,y,side*(wall+0.072)),Vector3(door*2.0+0.04,0.07,0.012),"iron")
		k.box(Vector3(0.4,top+side_h-0.06,side*(wall+0.08)),Vector3(door*2.0+1.5,0.05,0.04),"steel")
		k.box(Vector3(door-0.12,top+side_h*0.3,side*(wall+0.085)),Vector3(0.06,0.2,0.03),"brass")
		k.tube(Vector3(-door-0.3,top+0.75,side*(wall+0.045)),Vector3(-door-0.3,top+1.35,side*(wall+0.045)),0.018,"steel",6)
	for end: float in [-1.0,1.0]:
		var across := 9
		for j in across:
			k.box(Vector3(end*(half-0.07),top+side_h*0.5,-wall+(j+0.5)*wall*2.0/across),Vector3(0.035,side_h-0.1,wall*2.0/across-0.01),"grey_paint")
		k.box(Vector3(end*(half-0.045),top+side_h*0.5,0),Vector3(0.012,side_h-0.3,0.07),"iron")
		k.box(Vector3(end*(half-0.045),top+side_h*0.62,0),Vector3(0.012,0.07,wall*2.0-0.2),"iron")
		k.tube(Vector3(end*(half+0.03),top+1.0,-0.9),Vector3(end*(half+0.03),top+1.0,0.9),0.018,"steel",6)
		for z: float in [-0.9,0.9]:
			k.tube(Vector3(end*(half-0.04),top+1.0,z),Vector3(end*(half+0.03),top+1.0,z),0.014,"steel",6)
		k.box(Vector3(end*(half+0.02),top+1.55,wall-0.3),Vector3(0.05,0.16,0.05),"iron")
		k.box(Vector3(end*(half+0.1),top+side_h+0.2,0),Vector3(0.05,0.32,wide*2.0-0.3),"beam")
	var eave := top+side_h+0.09
	var roof := half*2.0+0.3
	for strip: Array in [[0.0,0.0,0.3],[0.6,0.21,0.245],[-0.6,-0.21,0.245],[1.15,0.44,0.11],[-1.15,-0.44,0.11]]:
		var turn := Basis(Vector3.RIGHT,float(strip[1]))
		k.box(Vector3(0,eave+float(strip[2]),float(strip[0])),Vector3(roof,0.05,0.66),"loco_black",turn)
		k.box(Vector3(0,eave+float(strip[2])+0.045,float(strip[0])),Vector3(roof-0.12,0.04,0.6),"snow",turn)
	k.tube(Vector3(-half*0.5,eave+0.25,0.55),Vector3(-half*0.5,eave+0.78,0.55),0.07,"iron",8)
	k.tube(Vector3(-half*0.5,eave+0.78,0.55),Vector3(-half*0.5,eave+0.83,0.55),0.12,"iron",8)


## The flat wagon's low sides and its load.
static func _flat(k: Ride, top: float, half: float, wide: float) -> void:
	var wall := wide - 0.04
	for side: float in [-1.0,1.0]:
		for y: float in [0.12,0.31]:
			k.box(Vector3(0,top+y,side*wall),Vector3(half*2.0-0.1,0.17,0.04),"red_paint")
		for x: float in [-(half-0.06),-half*0.5,0.0,half*0.5,half-0.06]:
			k.box(Vector3(x,top+0.33,side*(wall+0.04)),Vector3(0.09,0.72,0.06),"iron")
		k.box(Vector3(0,top+0.42,side*wall),Vector3(half*2.0,0.05,0.07),"steel")
	for end: float in [-1.0,1.0]:
		for y: float in [0.12,0.31,0.5]:
			k.box(Vector3(end*(half-0.05),top+y,0),Vector3(0.04,0.17,wall*2.0),"red_paint")
		for z: float in [-wall+0.08,wall-0.08]:
			k.box(Vector3(end*(half-0.05),top+0.33,z),Vector3(0.09,0.72,0.09),"iron")
	# a sheeted stack with three lashings over it
	var skew := Basis(Vector3.UP,0.04)
	k.box(Vector3(-1.0,top+0.56,0.04),Vector3(2.3,1.12,1.86),"tarp",skew)
	k.box(Vector3(-1.0,top+1.2,0.04),Vector3(1.75,0.2,1.4),"tarp",skew)
	for x: float in [-1.8,-1.0,-0.2]:
		k.box(Vector3(x,top+1.315,0.04),Vector3(0.04,0.03,1.44),"rope",skew)
		for side: float in [-1.0,1.0]:
			k.span(Vector3(x,top+1.3,0.04+side*0.72),Vector3(x,top+1.12,0.04+side*0.95),0.03,0.04,"rope")
			k.box(Vector3(x,top+0.6,0.04+side*0.95),Vector3(0.04,1.04,0.03),"rope",skew)
	# crates with battens, and three oil drums with their hoops
	for crate: Array in [[0.82,0.4,-0.58,0.8,0.12],[0.9,0.36,0.52,0.72,-0.2],[0.84,1.07,-0.5,0.54,0.3]]:
		var size := float(crate[3])
		var at := Vector3(float(crate[0]),top+float(crate[1]),float(crate[2]))
		var turn := Basis(Vector3.UP,float(crate[4]))
		k.box(at,Vector3(size,size,size),"planks",turn)
		for edge: float in [-1.0,1.0]:
			k.box(at+turn*Vector3(edge*(size*0.5-0.04),0,0),Vector3(0.07,size+0.03,size+0.03),"beam",turn)
			k.box(at+Vector3(0,edge*(size*0.5-0.04),0),Vector3(size+0.03,0.07,size+0.03),"beam",turn)
	for drum: Array in [[1.95,-0.72],[2.02,0.0],[1.95,0.72]]:
		var foot := Vector3(float(drum[0]),top,float(drum[1]))
		k.tube(foot,foot+Vector3.UP*0.88,0.29,"olive_drab",14)
		for y: float in [0.03,0.3,0.58,0.85]:
			k.tube(foot+Vector3.UP*(y-0.02),foot+Vector3.UP*(y+0.02),0.3,"iron",14)
		k.tube(foot+Vector3(0.12,0.88,0),foot+Vector3(0.12,0.91,0),0.04,"steel",6)
