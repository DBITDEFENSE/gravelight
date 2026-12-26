extends RefCounted
## The solid scenery of a far battle, from the maps' own prop kit (Props, Mats): houses under snow, a sandbagged
## line behind wire, field guns, burnt-out lorries, a warship. Decorative, like every prop: no collision, nothing on
## the navmesh. Each builder works in its parent's space; FrontBattles merges a site's primitives afterwards.
const WALLS: PackedStringArray = ["plaster", "stucco", "limewash", "stone"]


## A village house: a stone plinth, rendered walls, a door and shuttered windows, a snowed gable roof and a chimney.
## `burnt` leaves the walls roofless under charred rafters. Returns where its fire or its chimney smoke starts.
static func house(parent: Node3D, pos: Vector3, yaw: float, rng: RandomNumberGenerator, burnt: bool) -> Vector3:
	var g := Props.group(parent, "House", pos, yaw)
	var w := rng.randf_range(5.4, 7.0)
	var d := rng.randf_range(4.4, 5.4)
	var h := rng.randf_range(2.9, 3.5)
	var rise := rng.randf_range(2.2, 2.9)
	var wall := WALLS[rng.randi() % WALLS.size()]
	var hw := w * 0.5
	var hd := d * 0.5
	Props.block(g, Vector3(-hw - 0.08, -1.2, -hd - 0.08), Vector3(hw + 0.08, 0.45, hd + 0.08), "stone")
	Props.block(g, Vector3(-hw, 0.45, -hd), Vector3(hw, h, hd), "char" if burnt else wall)
	# the door on the long front (+Z), its step and lintel
	var door_x := rng.randf_range(-hw * 0.35, hw * 0.35)
	Props.block(g, Vector3(door_x - 0.48, 0.45, hd - 0.02), Vector3(door_x + 0.48, 2.5, hd + 0.05), "char" if burnt else "pine")
	Props.block(g, Vector3(door_x - 0.62, 2.5, hd - 0.02), Vector3(door_x + 0.62, 2.68, hd + 0.08), "beam")
	Props.block(g, Vector3(door_x - 0.7, 0.2, hd), Vector3(door_x + 0.7, 0.45, hd + 0.55), "stone")
	# windows: two on the front, one in each end, one on the back; one of them is still lit
	var lit := -1 if burnt else rng.randi() % 5
	var spots: Array = [
		[Vector3(-hw * 0.62, 1.75, hd), 0.0], [Vector3(hw * 0.62, 1.75, hd), 0.0],
		[Vector3(hw, 1.75, 0.0), 90.0], [Vector3(-hw, 1.75, 0.0), -90.0], [Vector3(0.0, 1.75, -hd), 180.0]]
	for i in spots.size():
		var at: Vector3 = spots[i][0]
		if absf(at.x - door_x) < 1.1 and absf(float(spots[i][1])) < 1.0:
			continue
		var frame := Props.group(g, "Window", at, float(spots[i][1]))
		Props.block(frame, Vector3(-0.42, -0.55, -0.02), Vector3(0.42, 0.55, 0.05), "candle" if i == lit else "window_dark", false)
		Props.block(frame, Vector3(-0.5, 0.55, -0.02), Vector3(0.5, 0.67, 0.09), "beam", false)
		Props.block(frame, Vector3(-0.5, -0.66, -0.02), Vector3(0.5, -0.55, 0.13), "stone", false)
		Props.block(frame, Vector3(-0.03, -0.55, 0.05), Vector3(0.03, 0.55, 0.07), "beam", false)
		if not burnt:
			for side: float in [-1.0, 1.0]:
				Props.block(frame, Vector3(side * 0.44, -0.55, 0.0), Vector3(side * 0.86, 0.55, 0.05), "shutter_green", false)
	var chimney_x := rng.randf_range(-hw * 0.5, hw * 0.5)
	var top := h + rise
	if burnt:
		# the roof has gone in: rafters at angles, a length of ridge, the gable ends standing
		for i in 6:
			var x := lerpf(-hw + 0.3, hw - 0.3, float(i) / 5.0)
			var lean := rng.randf_range(-0.5, 0.5)
			var reach := rng.randf_range(0.35, 1.0)
			Props.strut(g, Vector3(x, h, -hd), Vector3(x + lean, h + rise * reach, -hd + hd * reach), 0.13, "char")
			if rng.randf() < 0.6:
				Props.strut(g, Vector3(x, h, hd), Vector3(x - lean, h + rise * reach * 0.8, hd - hd * reach * 0.8), 0.13, "char")
		Props.strut(g, Vector3(-hw, top - 0.3, 0.2), Vector3(-hw * 0.2, top - 0.9, -0.3), 0.16, "char")
		for side: float in [-1.0, 1.0]:
			Props.prism(g, Vector3(side * (hw - 0.14), h + rise * 0.32, 0), Vector3(d, rise * 0.64, 0.28), "char", Vector3(0, 90, 0))
	else:
		Props.gable_roof(g, Vector3(-hw - 0.4, h, -hd - 0.45), Vector3(hw + 0.4, h, hd + 0.45), rise, true, "roof", true)
	Props.block(g, Vector3(chimney_x - 0.32, h - 0.2, -0.32), Vector3(chimney_x + 0.32, top + 0.75, 0.32), "brick")
	Props.block(g, Vector3(chimney_x - 0.4, top + 0.75, -0.4), Vector3(chimney_x + 0.4, top + 0.87, 0.4), "char" if burnt else "snow", false)
	Props.snow_drift(g, Vector3(-hw - 0.5, 0.1, hd * 0.4), Vector3(1.8, 0.7, 3.0))
	var start := Vector3(0, h + rise * 0.3, 0) if burnt else Vector3(chimney_x, top + 0.9, 0)
	return pos + start.rotated(Vector3.UP, deg_to_rad(yaw))


## A village round its lane: `count` houses on alternate sides, a cart, split-rail fences and bare trees. Every second
## house is burnt out. `ground` gives the height under a point in the parent's space, `open` says whether a spot of
## a given radius is free of what already stands in the world (a house that would stand in a hangar is left out).
## Returns [[point, burning]] for the fires and the chimneys.
static func village(parent: Node3D, count: int, spacing: float, rng: RandomNumberGenerator, ground: Callable, open: Callable) -> Array:
	var smokes: Array = []
	var pitch := maxf(spacing, 10.5)
	for j in count:
		var side := -1.0 if j % 2 == 0 else 1.0
		var at := Vector3((float(j) - float(count - 1) * 0.5) * pitch + rng.randf_range(-1.2, 1.2), 0, side * rng.randf_range(6.5, 9.0))
		at.y = float(ground.call(at))
		var yaw := (0.0 if side < 0.0 else 180.0) + rng.randf_range(-14.0, 14.0)
		var burnt := j % 2 == 0
		if not bool(open.call(at, 4.2)):
			continue
		smokes.append([house(parent, at, yaw, rng, burnt), burnt])
	var reach := float(count) * pitch * 0.5
	for side: float in [-1.0, 1.0]:
		var a := Vector3(-reach, 0, side * 2.6)
		var b := Vector3(reach * rng.randf_range(0.3, 0.9), 0, side * 2.6)
		a.y = float(ground.call(a))
		b.y = float(ground.call(b))
		Props.fence(parent, a, b, rng.randi())
	var cart_at := Vector3(rng.randf_range(-reach * 0.5, reach * 0.5), 0, rng.randf_range(-1.0, 1.0))
	cart_at.y = float(ground.call(cart_at))
	if bool(open.call(cart_at, 1.8)):
		Props.cart(parent, cart_at, rng.randf_range(60.0, 120.0))
	for i in 4:
		var tree := Vector3(rng.randf_range(-reach, reach), 0, rng.randf_range(11.0, 15.0) * (1.0 if i % 2 == 0 else -1.0))
		tree.y = float(ground.call(tree))
		Props.dead_tree(parent, tree, rng.randi(), rng.randf_range(5.5, 8.0))
	return smokes


## The held line: a sandbag parapet across `width` with gaps, snow lying on it, a wire fence out in front (+Z) and
## the section's crates behind. The bags and their snow are two MultiMeshes.
static func line(parent: Node3D, width: float, rng: RandomNumberGenerator, ground: Callable) -> void:
	var bags: Array[Transform3D] = []
	var caps: Array[Transform3D] = []
	var x := -width * 0.5
	while x < width * 0.5:
		var run := minf(rng.randf_range(5.0, 8.5), width * 0.5 - x)
		# the bags overlap along the wall and up it, so it reads as one lumpy bank and not as separate bags
		var n := maxi(1, int(run / 0.44))
		for i in n:
			var along := x + run * (float(i) + 0.5) / float(n)
			var base := float(ground.call(Vector3(along, 0, 1.2)))
			var high := 4 if rng.randf() < 0.75 else 3
			for row in high:
				var shift := 0.22 if row % 2 == 1 else 0.0
				for deep: float in ([1.0, 1.34] if row == 0 else [1.17]):
					var p := Vector3(along + shift, base + 0.12 + float(row) * 0.2, deep + rng.randf_range(-0.03, 0.03))
					var turn := Basis(Vector3.UP, rng.randf_range(-0.1, 0.1))
					bags.append(Transform3D(turn.scaled_local(Vector3(0.6, 0.31, 0.4)), p))
					if row == high - 1:
						caps.append(Transform3D(turn.scaled_local(Vector3(0.52, 0.12, 0.34)), p + Vector3(0, 0.13, 0)))
		x += run + rng.randf_range(0.9, 1.6)
	for pair: Array in [["Sandbags", bags, "sandbag"], ["SandbagSnow", caps, "snow"]]:
		var rows: Array[Transform3D] = pair[1]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = Props.unit_sphere()
		mm.instance_count = rows.size()
		for i in rows.size():
			mm.set_instance_transform(i, rows[i])
		var wall := MultiMeshInstance3D.new()
		wall.name = str(pair[0])
		wall.multimesh = mm
		wall.material_override = Mats.get_mat(str(pair[2]))
		parent.add_child(wall)
	# the wire: leaning pickets, a brace to each, three strands
	var pickets := maxi(3, int(width / 3.2))
	var last := Vector3.ZERO
	for i in pickets + 1:
		var foot := Vector3(lerpf(-width * 0.5, width * 0.5, float(i) / float(pickets)), 0, 5.4 + rng.randf_range(-0.3, 0.3))
		foot.y = float(ground.call(foot))
		var head := foot + Vector3(rng.randf_range(-0.1, 0.1), 1.05, 0.28)
		Props.strut(parent, foot, head, 0.07, "pine")
		Props.strut(parent, foot + Vector3(0, 0, 1.1), foot + Vector3(0, 0.75, 0.2), 0.05, "pine")
		if i > 0:
			for h: float in [0.35, 0.68, 1.0]:
				Props.strut(parent, last.lerp(last + Vector3(0, 1.05, 0.28), h), foot.lerp(head, h), 0.018, "rust")
		last = foot
	for i in 3:
		var c := Vector3(rng.randf_range(-width * 0.4, width * 0.4), 0, rng.randf_range(-2.6, -1.4))
		c.y = float(ground.call(c))
		Props.crate(parent, c, rng.randf_range(0.55, 0.8), rng.randf_range(0.0, 90.0))


## A field gun on its split trail, the barrel along the group's -Z: wheels, shield, cradle, breech and muzzle brake,
## with its ammunition boxes. `wrecked` tips it onto one wheel with the barrel down.
static func field_gun(parent: Node3D, pos: Vector3, yaw: float, wrecked: bool) -> Node3D:
	var g := Props.group(parent, "FieldGun", pos, yaw)
	var paint := "char" if wrecked else "olive_drab"
	var steel := "char" if wrecked else "olive_steel"
	var body := Props.group(g, "Carriage", Vector3.ZERO)
	if wrecked:
		body.rotation.z = deg_to_rad(24.0)
		body.position.y = 0.12
	for side: float in [-1.0, 1.0]:
		Props.cyl(body, Vector3(side * 0.86, 0.56, 0), 0.56, 0.17, "rubber", Vector3(0, 0, 90))
		Props.cyl(body, Vector3(side * 0.9, 0.56, 0), 0.3, 0.19, paint, Vector3(0, 0, 90))
		Props.strut(body, Vector3(side * 0.22, 0.62, 0.35), Vector3(side * 1.25, 0.14, 3.5), 0.13, paint)
		Props.block(body, Vector3(side * 1.25 - 0.18, 0.0, 3.4), Vector3(side * 1.25 + 0.18, 0.34, 3.56), steel)
	Props.cyl(body, Vector3(0, 0.56, 0), 0.07, 1.72, "iron", Vector3(0, 0, 90))
	Props.block(body, Vector3(-0.24, 0.72, -1.05), Vector3(0.24, 1.02, 0.7), paint)
	var lift := -22.0 if wrecked else 7.0
	var tube := Props.group(body, "Tube", Vector3(0, 1.12, 0.1))
	tube.rotation.x = deg_to_rad(lift)
	Props.cyl(tube, Vector3(0, 0, -1.95), 0.085, 3.9, steel, Vector3(90, 0, 0))
	Props.cyl(tube, Vector3(0, 0, -0.55), 0.12, 1.3, steel, Vector3(90, 0, 0))
	Props.cyl(tube, Vector3(0, 0, -3.95), 0.13, 0.34, steel, Vector3(90, 0, 0))
	Props.block(tube, Vector3(-0.17, -0.17, 0.1), Vector3(0.17, 0.2, 0.62), steel)
	# the shield: two plates raked back, a lower one hinged under each, the sight port cut from the left
	for side: float in [-1.0, 1.0]:
		Props.obox(body, Vector3(side * 0.5, 1.3, -0.5), Vector3(0.74, 0.82, 0.03), paint, Vector3(-16, side * -8.0, 0))
		Props.obox(body, Vector3(side * 0.52, 0.72, -0.4), Vector3(0.7, 0.4, 0.03), paint, Vector3(12, side * -8.0, 0))
		Props.obox(body, Vector3(side * 0.86, 1.3, -0.47), Vector3(0.05, 0.86, 0.05), steel, Vector3(-16, side * -8.0, 0))
	Props.block(body, Vector3(-0.5, 1.32, -0.56), Vector3(-0.36, 1.46, -0.5), "window_dark", false)
	if not wrecked:
		Props.crate(g, Vector3(1.5, 0, 1.4), 0.5, 20.0)
		Props.crate(g, Vector3(1.7, 0, 2.1), 0.5, -8.0)
	return g


## A burnt-out lorry: bonnet, cab with its windscreen gone, a plank bed under the bare hoops of its tilt, on its rims.
static func lorry_wreck(parent: Node3D, pos: Vector3, yaw: float, rng: RandomNumberGenerator) -> Node3D:
	var g := Props.group(parent, "Lorry", pos, yaw)
	g.rotation.z = deg_to_rad(rng.randf_range(-8.0, 8.0))
	Props.block(g, Vector3(-0.42, 0.62, -3.2), Vector3(0.42, 0.8, 3.0), "rust")
	Props.block(g, Vector3(-0.78, 0.8, -3.3), Vector3(0.78, 1.52, -2.1), "rust")
	Props.block(g, Vector3(-0.7, 0.84, -3.36), Vector3(0.7, 1.46, -3.3), "iron", false)
	Props.block(g, Vector3(-1.0, 0.8, -2.1), Vector3(1.0, 1.5, -0.85), "char")
	for side: float in [-1.0, 1.0]:
		Props.block(g, Vector3(side * 0.94, 1.5, -2.06), Vector3(side * 1.0, 2.2, -1.96), "char")
		Props.block(g, Vector3(side * 0.94, 1.5, -0.95), Vector3(side * 1.0, 2.2, -0.85), "char")
		Props.block(g, Vector3(side * 1.02, 0.95, -0.8), Vector3(side * 1.08, 1.5, 3.05), "char")
		for z: float in [-2.55, 1.9]:
			Props.cyl(g, Vector3(side * 0.92, 0.46, z), 0.46, 0.24, "char", Vector3(0, 0, 90))
			Props.cyl(g, Vector3(side * 0.96, 0.46, z), 0.26, 0.26, "rust", Vector3(0, 0, 90))
	Props.block(g, Vector3(-1.0, 2.2, -2.1), Vector3(1.0, 2.28, -0.85), "char")
	Props.block(g, Vector3(-0.98, 1.5, -0.9), Vector3(0.98, 2.2, -0.85), "char")
	Props.block(g, Vector3(-1.08, 0.86, -0.8), Vector3(1.08, 0.96, 3.05), "char")
	Props.block(g, Vector3(-1.08, 0.96, 2.99), Vector3(1.08, 1.5, 3.05), "char")
	for z: float in [-0.5, 0.6, 1.7, 2.8]:
		Props.strut(g, Vector3(-1.05, 1.5, z), Vector3(-0.7, 2.5, z), 0.045, "iron")
		Props.strut(g, Vector3(1.05, 1.5, z), Vector3(0.7, 2.5, z), 0.045, "iron")
		Props.strut(g, Vector3(-0.7, 2.5, z), Vector3(0.7, 2.5, z), 0.045, "iron")
	return g


## A destroyer lying broadside, bow toward the group's -Z: hull and forecastle, bridge, two funnels, masts, a gun
## house fore and aft with its barrels out to starboard (the group's -X), boats and a lit scuttle or two.
static func warship(parent: Node3D, pos: Vector3, yaw: float, length: float) -> Node3D:
	var g := Props.group(parent, "Warship", pos, yaw)
	g.scale = Vector3.ONE * (length / 97.0)
	Props.block(g, Vector3(-3.4, -2.0, -45.0), Vector3(3.4, 2.6, 45.0), "grey_paint")
	Props.block(g, Vector3(-3.45, -2.0, -45.0), Vector3(3.45, -0.6, 45.0), "hull_red", false)
	Props.prism(g, Vector3(0, 0.3, -48.5), Vector3(6.8, 4.6, 7.0), "grey_paint", Vector3(-90, 0, 0))
	Props.block(g, Vector3(-3.3, 2.6, -45.0), Vector3(3.3, 4.2, -14.0), "grey_paint")
	Props.block(g, Vector3(-2.6, 4.2, -24.0), Vector3(2.6, 7.4, -15.0), "grey_paint")
	Props.block(g, Vector3(-2.9, 7.4, -23.0), Vector3(2.9, 9.6, -17.0), "grey_paint")
	Props.block(g, Vector3(-2.95, 8.3, -23.05), Vector3(2.95, 8.9, -22.9), "window_dark", false)
	for z: float in [-6.0, 7.0]:
		Props.cyl(g, Vector3(0, 6.2, z), 1.25, 7.4, "grey_paint", Vector3(-6, 0, 0))
		Props.cyl(g, Vector3(0, 9.7, z + 0.38), 1.3, 0.6, "black_paint", Vector3(-6, 0, 0))
	Props.block(g, Vector3(-2.4, 2.6, 14.0), Vector3(2.4, 4.6, 28.0), "grey_paint")
	Props.cyl(g, Vector3(0, 14.5, -19.5), 0.22, 11.0, "loco_black")
	Props.strut(g, Vector3(-3.0, 16.5, -19.5), Vector3(3.0, 16.5, -19.5), 0.12, "loco_black")
	Props.cyl(g, Vector3(0, 9.0, 21.0), 0.18, 9.0, "loco_black")
	for z: float in [-31.0, 33.0]:
		var deck := 4.2 if z < 0.0 else 2.6
		Props.cyl(g, Vector3(0, deck + 0.9, z), 2.2, 1.8, "grey_paint")
		for off: float in [-0.5, 0.5]:
			Props.cyl(g, Vector3(-4.6, deck + 1.1, z + off), 0.17, 5.4, "loco_black", Vector3(0, 0, 84))
	for side: float in [-1.0, 1.0]:
		Props.ball(g, Vector3(side * 2.7, 4.0, 0.5), Vector3(1.5, 1.2, 6.0), "paint_cream")
		Props.strut(g, Vector3(side * 2.9, 2.6, -1.5), Vector3(side * 2.9, 5.0, -1.5), 0.1, "loco_black")
		Props.strut(g, Vector3(side * 2.9, 2.6, 2.5), Vector3(side * 2.9, 5.0, 2.5), 0.1, "loco_black")
	for z: float in [-38.0, -30.0, -12.0, 2.0, 18.0]:
		Props.block(g, Vector3(-3.44, 1.2, z), Vector3(-3.4, 1.5, z + 0.3), "bulb_warm", false)
	return g
