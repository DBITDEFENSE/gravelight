extends RefCounted
## The auditorium's chairs (T-640): drawn in batches, one body per block. A block can be clambered over: its solid is a
## low step with sloped edges, in the walk mesh too, so nobody is safe standing on the chairs.
const KINDS := ["Seat_Up", "Seat_Down", "Seat_Torn", "Seat_Bare"]
const FL := -13.6
const PIT := -14.8


static func floor_y(z: float) -> float:
	return FL + (PIT - FL) * clampf((z + 24.0) / 32.0, 0.0, 1.0)


## The solid of one block: bottom ring on the floor, `skirt` wider than the top ring `step` above it.
static func hull(b: Dictionary, step: float, skirt: float) -> PackedVector3Array:
	var out: PackedVector3Array = []
	var x0: float = float(b["x"][0]); var x1: float = float(b["x"][1])
	var z0: float = float(b["z"][0]); var z1: float = float(b["z"][1])
	for c: Vector2 in [Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z1)]:
		var o: Vector2 = Vector2(c.x + (skirt if c.x == x1 else -skirt), c.y + (skirt if c.y == z1 else -skirt))
		out.append(Vector3(o.x, floor_y(o.y) - 0.1, o.y))
		out.append(Vector3(o.x, floor_y(o.y), o.y))
		out.append(Vector3(c.x, floor_y(c.y) + step, c.y))
	return out


## The same solid as triangles (the walk mesh's bake).
static func faces(b: Dictionary, step: float, skirt: float) -> PackedVector3Array:
	var h: PackedVector3Array = hull(b, step, skirt)
	var out: PackedVector3Array = []
	for i: int in 4:
		var a0: Vector3 = h[i * 3 + 1]; var a1: Vector3 = h[((i + 1) % 4) * 3 + 1]
		var b0: Vector3 = h[i * 3 + 2]; var b1: Vector3 = h[((i + 1) % 4) * 3 + 2]
		out.append_array([a0, a1, b1, a0, b1, b0])
	out.append_array([h[2], h[5], h[8], h[2], h[8], h[11]])
	return out


static func build(house: Node3D) -> void:
	var cfg: Dictionary = house.cfg["seats"]
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1926
	var n: int = 0
	for b: Dictionary in cfg["blocks"]:
		n += 1
		_rows(house, house.rooms["House"], "Chairs_%d" % n, b, rng, false)
		if bool(b.get("crushed", false)):
			continue
		var body: StaticBody3D = StaticBody3D.new()
		body.name = "ChairBlock_%d" % n
		body.collision_layer = 1
		body.collision_mask = 0
		var cs: CollisionShape3D = CollisionShape3D.new()
		var shape: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
		shape.points = hull(b, float(cfg["step"]), float(cfg["skirt"]))
		cs.shape = shape
		body.add_child(cs)
		house.add_child(body)
	for b2: Dictionary in cfg["balcony"]:
		n += 1
		_rows(house, house.rooms["Balcony"], "Chairs_%d" % n, b2, rng, true)


static func _rows(house: Node3D, room: Node3D, nm: String, b: Dictionary, rng: RandomNumberGenerator, up: bool) -> void:
	var x0: float = float(b["x"][0]); var x1: float = float(b["x"][1])
	var z0: float = float(b["z"][0]); var z1: float = float(b["z"][1])
	var across: int = int(b["across"]); var rows: int = int(b["rows"])
	var crushed: bool = bool(b.get("crushed", false))
	var places: Dictionary = {}
	for k: String in KINDS:
		places[k] = []
	for r: int in rows:
		for i: int in across:
			var roll: float = rng.randf(); var pick: float = rng.randf()
			var jitter: Vector3 = Vector3(rng.randf() - 0.5, rng.randf() - 0.5, rng.randf() - 0.5)
			if roll < float(b.get("gone", 0.0)):
				continue
			var x: float = lerpf(x0 + 0.28, x1 - 0.28, float(i) / float(maxi(1, across - 1)))
			var z: float = lerpf(z0 + 0.35, z1 - 0.35, float(r) / float(maxi(1, rows - 1)))
			var y: float = -9.2 if up else floor_y(z)
			var basis: Basis = Basis(Vector3.UP, PI + jitter.x * 0.05)
			var kind: String = "Seat_Up" if pick < 0.56 else ("Seat_Down" if pick < 0.84 else ("Seat_Torn" if pick < 0.95 else "Seat_Bare"))
			if crushed:   # what the dome left: thrown about, on their backs, half buried
				basis = Basis(Vector3.UP, jitter.x * TAU) * Basis(Vector3.RIGHT, -PI * 0.5 + jitter.y * 0.9) if pick > 0.35 else Basis(Vector3.UP, PI + jitter.x) * Basis(Vector3.BACK, jitter.y * 0.7)
				y += 0.24 if pick > 0.35 else -0.05
				x += jitter.z * 0.8
				if Vector2(x - 8.6, z + 0.4).length() < 2.6:
					continue   # (the heap itself lies here)
			elif jitter.y > 0.47:
				basis = basis * Basis(Vector3.BACK, 0.12)
			(places[kind] as Array).append(Transform3D(basis, Vector3(x, y, z)))
	for k2: String in KINDS:
		var at: Array = places[k2]
		if at.is_empty():
			continue
		var mm: MultiMesh = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = WorldArt.part_mesh(house.BITS, k2)
		if mm.mesh == null:
			return
		mm.instance_count = at.size()
		for i2: int in at.size():
			mm.set_instance_transform(i2, at[i2])
		var inst: MultiMeshInstance3D = MultiMeshInstance3D.new()
		inst.name = "%s_%s" % [nm, k2]
		inst.multimesh = mm
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if x1 > 0.0 and not up else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # (only the side the dome's light falls on)
		inst.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		room.add_child(inst)
