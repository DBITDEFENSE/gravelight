extends RefCounted
## The coast ropeway as you see it from a seat: a boarded cabin under a tin roof with a storm lantern that lights
## it, hung from the rope by a carriage on one side, and portal towers the cabins pass through. Built once per car
## as one mesh whose textures ride with it (RideMesh); the towers and the rope stand still and batch by finish.
## Sizes that the service also reads (the seats, the rope's height) are in data/gravelight/front_coast_line.json.
const RideMesh := preload("res://gravelight/world/ride_mesh.gd")
const Batch := preload("res://gravelight/world/detail_batch.gd")

## Half the cabin's length and width, the planks' top, the wall's top, the eaves, the ridge.
const HALF_L := 1.6
const HALF_W := 1.05
const FLOOR := 0.1
const WALL := 1.05
const EAVE := 2.34
const RIDGE := 2.6


## One cabin. Its origin is the point of the path it rides (the service seats riders a little above the planks);
## +X is the way the rope runs, the carriage holds the rope from the -Z side.
## T-567: the -Z wall has a doorway in its middle (both platforms stand on that side) with a half door that slides
## along the wall outside the boards (`art.door_leaves`), and a slatted bench runs along the +Z wall.
static func car(parent: Node3D, cfg: Dictionary, index: int, art: RefCounted = null) -> Node3D:
	var root := Node3D.new()
	root.name = "Car%d" % (index + 1)
	parent.add_child(root)
	var k := RideMesh.new()
	var rope := float(cfg.rope_m)
	# the underframe and the deck: boards across, on two channels and five bearers
	for side: float in [-1.0, 1.0]:
		k.box(Vector3(0, -0.1, side * 0.8), Vector3(HALF_L * 2.0, 0.16, 0.08), "iron")
	for x: float in [-1.4, -0.7, 0.0, 0.7, 1.4]:
		k.box(Vector3(x, -0.08, 0), Vector3(0.08, 0.12, HALF_W * 2.0 - 0.1), "iron")
	var boards := 13
	for i in boards:
		var x := -HALF_L + (i + 0.5) * HALF_L * 2.0 / boards
		k.box(Vector3(x, FLOOR - 0.03, 0), Vector3(HALF_L * 2.0 / boards - 0.012, 0.06, HALF_W * 2.0 - 0.04), "floorboards")
	# the frame: corner and middle posts, the wall plate and the head rail
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			k.box(Vector3(sx * (HALF_L - 0.05), EAVE * 0.5 + 0.02, sz * (HALF_W - 0.05)), Vector3(0.1, EAVE, 0.1), "beam")
			# a knee brace under the head rail at every corner
			k.span(Vector3(sx * (HALF_L - 0.1), EAVE - 0.42, sz * (HALF_W - 0.05)), Vector3(sx * (HALF_L - 0.5), EAVE - 0.06, sz * (HALF_W - 0.05)), 0.06, 0.06, "beam")
	var door := float(cfg.door.half_m)
	for sz: float in [-1.0, 1.0]:
		var z := sz * (HALF_W - 0.05)
		# where this wall's boards start, from the cabin's middle: at the door post on the door's side
		var gap := door + 0.04 if sz < 0.0 else 0.0
		if sz < 0.0:
			for x: float in [-(door + 0.04), door + 0.04]:
				k.box(Vector3(x, EAVE * 0.5 + 0.02, z), Vector3(0.08, EAVE, 0.08), "beam")
				k.tube(Vector3(x, 1.2, z + 0.07), Vector3(x, 1.9, z + 0.07), 0.016, "brass", 6)
			k.box(Vector3(0, FLOOR + 0.035, sz * (HALF_W - 0.02)), Vector3(door * 2.0, 0.03, 0.1), "brass")
			k.box(Vector3(door * 0.5 + 0.28, WALL + 0.12, sz * (HALF_W + 0.05)), Vector3(door * 3.0 + 0.5, 0.035, 0.03), "steel")
		else:
			k.box(Vector3(0, EAVE * 0.5 + 0.02, z), Vector3(0.08, EAVE, 0.08), "beam")
			# the bench: slats on three brackets
			for slat in 3:
				k.box(Vector3(0, 0.5, z - 0.11 - slat * 0.085), Vector3(2.1, 0.03, 0.07), "floorboards")
			for x: float in [-0.95, 0.0, 0.95]:
				k.box(Vector3(x, 0.38, z - 0.19), Vector3(0.04, 0.2, 0.26), "iron")
				k.span(Vector3(x, FLOOR + 0.04, z - 0.04), Vector3(x, 0.44, z - 0.3), 0.03, 0.03, "iron")
		k.box(Vector3(0, EAVE, z), Vector3(HALF_L * 2.0, 0.1, 0.1), "beam")
		# the boarded half wall: upright boards outside the posts, an iron strap and two flat braces over them
		for half: float in [-1.0, 1.0]:
			if gap > 0.0 or half > 0.0:
				var from := gap if gap > 0.0 else -(HALF_L - 0.1)
				var to := HALF_L - 0.1
				var mid := half * (from + to) * 0.5 if gap > 0.0 else 0.0
				var n := 7 if gap > 0.0 else 15
				for i in n:
					var x := mid - (to - from) * 0.5 + (i + 0.5) * (to - from) / n
					k.box(Vector3(x, (FLOOR + WALL) * 0.5, sz * (HALF_W + 0.012)), Vector3((to - from) / n - 0.008, WALL - FLOOR, 0.028), "wood_red")
				# (a lining behind the boards: the joints between them are shadow lines, not slits the snow shows through)
				k.box(Vector3(mid, (FLOOR + WALL) * 0.5, sz * (HALF_W - 0.006)), Vector3(to - from, WALL - FLOOR, 0.012), "wood_red")
				k.box(Vector3(mid, 0.62, sz * (HALF_W + 0.03)), Vector3(to - from - 0.04, 0.05, 0.012), "iron")
				k.box(Vector3(mid, WALL + 0.035, z), Vector3(to - from, 0.07, 0.13), "beam")
			k.span(Vector3(half * (gap + 0.08), FLOOR + 0.08, sz * (HALF_W + 0.034)), Vector3(half * (HALF_L - 0.18), WALL - 0.08, sz * (HALF_W + 0.034)), 0.045, 0.01, "iron")
		k.box(Vector3(0, FLOOR + 0.02, sz * (HALF_W + 0.02)), Vector3(HALF_L * 2.0, 0.07, 0.05), "iron")
	for sx: float in [-1.0, 1.0]:
		var x := sx * (HALF_L - 0.05)
		k.box(Vector3(x, EAVE, 0), Vector3(0.1, 0.1, HALF_W * 2.0 - 0.2), "beam")
		k.box(Vector3(x, WALL + 0.035, 0), Vector3(0.13, 0.07, HALF_W * 2.0 - 0.2), "beam")
		var n := 10
		for i in n:
			var z := -(HALF_W - 0.1) + (i + 0.5) * (HALF_W * 2.0 - 0.2) / n
			k.box(Vector3(sx * (HALF_L + 0.012), (FLOOR + WALL) * 0.5, z), Vector3(0.028, WALL - FLOOR, (HALF_W * 2.0 - 0.2) / n - 0.008), "wood_red")
		k.box(Vector3(sx * (HALF_L - 0.006), (FLOOR + WALL) * 0.5, 0), Vector3(0.012, WALL - FLOOR, HALF_W * 2.0 - 0.2), "wood_red")
		k.box(Vector3(sx * (HALF_L + 0.03), 0.62, 0), Vector3(0.012, 0.05, HALF_W * 2.0 - 0.24), "iron")
	# the roof: a ridge board, four pairs of rafters, tin over them with the snow that rides on it
	var run := HALF_W + 0.17
	var pitch := atan2(RIDGE - EAVE, run)
	var slope := sqrt(run * run + (RIDGE - EAVE) * (RIDGE - EAVE))
	k.box(Vector3(0, RIDGE - 0.03, 0), Vector3(HALF_L * 2.0 + 0.2, 0.1, 0.07), "beam")
	for sz: float in [-1.0, 1.0]:
		var tilt := Basis(Vector3.RIGHT, sz * pitch)
		var mid := Vector3(0, (RIDGE + EAVE) * 0.5 + 0.07, sz * run * 0.5)
		k.box(mid + Vector3.UP * 0.045, Vector3(HALF_L * 2.0 + 0.36, 0.02, slope + 0.04), "m2_corrugated", tilt)
		for x: float in [-1.5, -0.5, 0.5, 1.5]:
			k.box(mid + Vector3(x, 0, 0), Vector3(0.06, 0.07, slope), "beam", tilt)
		k.box(Vector3(0, EAVE + 0.1, sz * (run - 0.01)), Vector3(HALF_L * 2.0 + 0.36, 0.09, 0.03), "beam")
	# a grab bar along each side of the lantern, hung from the rafters
	for sz: float in [-1.0, 1.0]:
		var z := sz * 0.5
		var under := RIDGE - (RIDGE - EAVE) * 0.5 / run + 0.06
		k.tube(Vector3(-1.2, 2.05, z), Vector3(1.2, 2.05, z), 0.02, "steel")
		for x: float in [-0.5, 0.5]:
			k.tube(Vector3(x, 2.05, z), Vector3(x, under, z), 0.012, "iron", 6)
	# the carriage: two sheaves ride the rope, a side plate joins their axles, the hanger comes down beside the
	# rope on the -Z side (the towers carry the rope from +Z) and bolts to the ridge
	var axle := rope + 0.17
	for x: float in [-0.34, 0.34]:
		k.tube(Vector3(x, axle, -0.035), Vector3(x, axle, 0.035), 0.14, "steel", 12)
		k.tube(Vector3(x, axle, -0.2), Vector3(x, axle, 0.05), 0.025, "iron", 6)
	k.box(Vector3(0, axle, -0.17), Vector3(1.0, 0.2, 0.03), "iron")
	k.box(Vector3(0, axle + 0.19, -0.03), Vector3(1.0, 0.03, 0.32), "iron")
	k.span(Vector3(0, axle - 0.08, -0.19), Vector3(0, RIDGE + 0.2, -0.19), 0.09, 0.05, "iron")
	k.span(Vector3(0, RIDGE + 0.24, -0.21), Vector3(0, RIDGE + 0.02, 0.0), 0.09, 0.05, "iron")
	for x: float in [-0.5, 0.5]:
		k.span(Vector3(x, RIDGE + 0.02, 0), Vector3(0, RIDGE + 0.22, -0.19), 0.035, 0.035, "iron")
	k.emit(root, float(cfg.draw_m), {"m2_corrugated": {"frost": 0.9, "frost_up": 0.2}, "wood_red": {}})
	_lantern(root, cfg)
	_door(root, cfg, index, art)
	return root


## The half door in the -Z wall: boards in an iron frame, hung from the runner over the opening. It slides toward
## +X along the outside of the wall, and wears the cabin's number.
static func _door(root: Node3D, cfg: Dictionary, index: int, art: RefCounted) -> void:
	var half := float(cfg.door.half_m)
	var leaf := Node3D.new()
	leaf.name = "Door"
	leaf.position = Vector3(0, FLOOR, -(HALF_W + 0.05))
	root.add_child(leaf)
	var d := RideMesh.new()
	var tall := WALL - FLOOR
	var n := 5
	for i in n:
		d.box(Vector3(-half + (i + 0.5) * half * 2.0 / n, tall * 0.5 + 0.02, 0), Vector3(half * 2.0 / n - 0.008, tall - 0.02, 0.026), "wood_red")
	for y: float in [0.08, tall - 0.04]:
		d.box(Vector3(0, y, -0.018), Vector3(half * 2.0, 0.06, 0.01), "iron")
	d.span(Vector3(-half + 0.04, 0.12, -0.019), Vector3(half - 0.04, tall - 0.09, -0.019), 0.045, 0.008, "iron")
	for x: float in [-half + 0.09, half - 0.09]:
		d.tube(Vector3(x, tall - 0.02, 0), Vector3(x, tall + 0.1, 0), 0.016, "steel", 6)
	d.box(Vector3(-half + 0.12, tall * 0.62, -0.03), Vector3(0.045, 0.16, 0.035), "brass")
	d.box(Vector3(half * 0.3, tall * 0.62, -0.02), Vector3(0.22, 0.22, 0.008), "brass_plate")
	d.emit(leaf, float(cfg.draw_m), {"wood_red": {}})
	var number := SurfaceText.make(leaf, str(index + 1), Vector3(half * 0.3, tall * 0.62, -0.026), 44, Color("2a1c12"), 0.004, SurfaceText.PRINT)
	number.visibility_range_end = float(cfg.door.number_m)
	leaf.set_meta("shut", leaf.position)
	leaf.set_meta("slide", Vector3(half * 2.0 + 0.04, 0, 0))
	if art != null:
		art.door_leaves.append([leaf, -1])


## The storm lantern on its hook under the ridge, and the light it gives the cabin.
static func _lantern(root: Node3D, cfg: Dictionary) -> void:
	var at := Vector3(0, RIDGE - 0.42, 0)
	var k := RideMesh.new()
	k.tube(Vector3(at.x, RIDGE - 0.08, 0), at + Vector3.UP * 0.22, 0.008, "iron", 5)
	k.emit(root, float(cfg.draw_m)).name = "LanternHook"
	lantern(root, at, 0.8, cfg.lantern, float(cfg.draw_m))


## A lantern under a tower's head beam: the towers are landmarks at night, and the snow under them is lit.
static func tower_lamp(parent: Node3D, at: Vector3, cfg: Dictionary) -> void:
	var holder := Node3D.new()
	holder.name = "TowerLamp"
	holder.position = at
	parent.add_child(holder)
	lantern(holder, Vector3.ZERO, 1.0, cfg.tower_lamp, float(cfg.draw_m))


## A storm lantern's body at `at` and the light it gives (no shadows: it hangs in the open). `lamp`: {color, energy,
## range_m, fade_begin_m, fade_length_m}. The Express's coaches hang the same lantern.
static func lantern(root: Node3D, at: Vector3, size: float, lamp: Dictionary, draw_m: float) -> void:
	var body := MeshInstance3D.new()
	body.name = "Lantern"
	body.mesh = Props.lantern_body()
	body.position = at
	body.scale = Vector3.ONE * size
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.visibility_range_end = draw_m
	root.add_child(body)
	var glow := OmniLight3D.new()
	glow.name = "LanternLight"
	glow.position = at + Vector3.DOWN * 0.05
	glow.light_color = Color(str(lamp.color))
	glow.light_energy = float(lamp.energy)
	glow.omni_range = float(lamp.range_m)
	glow.omni_attenuation = 1.2
	glow.shadow_enabled = false
	glow.distance_fade_enabled = true
	glow.distance_fade_begin = float(lamp.fade_begin_m)
	glow.distance_fade_length = float(lamp.fade_length_m)
	root.add_child(glow)


## One portal tower: two timber legs wide enough for a cabin, a head beam over the rope, and the sheave arm that
## carries the rope from the +across side. `foot` is the ground under the rope, `head` the rope there.
static func tower(b: Batch, foot: Vector3, head: Vector3, across: Vector3, along: Vector3) -> void:
	var top := head + Vector3.UP * 1.05
	var height := top.y - foot.y
	var spread := 2.05 + height * 0.045
	for side: float in [-1.0, 1.0]:
		var base := Vector3(foot.x, foot.y, foot.z) + across * side * spread
		var crown := top + across * side * 2.05
		b.span(base, crown, 0.32, 0.32, "beam")
		# a raking strut along the rope on both sides of every leg
		for way: float in [-1.0, 1.0]:
			b.span(base.lerp(crown, 0.35) + along * way * (height * 0.16), base.lerp(crown, 0.9), 0.16, 0.16, "beam")
	b.span(top - across * 2.5, top + across * 2.5, 0.3, 0.3, "beam")
	b.span(top - across * 2.5 + Vector3.UP * 0.19, top + across * 2.5 + Vector3.UP * 0.19, 0.08, 0.42, "snow")
	# ties and crossed braces between the legs, all of them under the cabins' floor
	var clear := head.y - 4.3
	var bays := maxi(1, int((clear - foot.y - 2.0) / 5.5))
	for i in bays + 1:
		var y := lerpf(foot.y + 2.0, clear, float(i) / bays)
		var half := lerpf(spread, 2.05, (y - foot.y) / height)
		b.span(Vector3(foot.x, y, foot.z) - across * half, Vector3(foot.x, y, foot.z) + across * half, 0.18, 0.18, "beam")
		if i < bays:
			var y2 := lerpf(foot.y + 2.0, clear, float(i + 1) / bays)
			var half2 := lerpf(spread, 2.05, (y2 - foot.y) / height)
			b.span(Vector3(foot.x, y, foot.z) - across * half, Vector3(foot.x, y2, foot.z) + across * half2, 0.07, 0.07, "iron")
			b.span(Vector3(foot.x, y, foot.z) + across * half, Vector3(foot.x, y2, foot.z) - across * half2, 0.07, 0.07, "iron")
	# the sheave arm: down from the head beam beside the rope, an axle under it, two sheaves the rope lies on
	var arm := head + across * 0.42
	b.span(arm + Vector3.UP * 0.9, arm - Vector3.UP * 0.32, 0.12, 0.12, "iron")
	b.span(arm - Vector3.UP * 0.26 - along * 0.55, arm - Vector3.UP * 0.26 + along * 0.55, 0.1, 0.08, "iron")
	for way: float in [-1.0, 1.0]:
		var hub := head - Vector3.UP * 0.2 + along * way * 0.45
		b.pole(hub + across * 0.36, hub - across * 0.05, 0.05, "iron")
		b.pole(hub + across * 0.045, hub - across * 0.045, 0.3, "steel")


## An end mast: the post the rope is anchored to, its jib and strut, and the return wheel the rope turns on under
## a tin cap. One post, because one post is all the mast's collider covers.
static func mast(b: Batch, foot: Vector3, end: Vector3) -> void:
	var tip := Vector3(foot.x, end.y + 0.9, foot.z)
	b.span(foot - Vector3.UP * 0.4, tip, 0.34, 0.34, "beam")
	b.span(tip - Vector3.UP * 0.5, end + Vector3.UP * 0.25, 0.2, 0.2, "beam")
	b.span(Vector3(foot.x, end.y - 2.4, foot.z), end.lerp(tip, 0.25), 0.12, 0.12, "iron")
	for y: float in [0.5, 1.1, 1.7]:
		b.box(foot + Vector3.UP * y, Vector3(0.4, 0.05, 0.4), "iron")
	b.pole(end - Vector3.UP * 0.07, end + Vector3.UP * 0.07, 1.5, "iron")
	b.pole(end - Vector3.UP * 0.2, end + Vector3.UP * 0.32, 0.16, "steel")
	b.box(end + Vector3.UP * 0.42, Vector3(1.9, 0.05, 1.9), "m2_corrugated")
	b.box(end + Vector3.UP * 0.47, Vector3(1.94, 0.05, 1.94), "snow")
