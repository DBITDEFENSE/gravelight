class_name TownHouses
extends RefCounted
## T-606: the houses that make the square a town. Nobody goes in: a solid block, half-timber or brick, lit windows,
## a door with a lamp, a steep snowed roof and a smoking chimney. Where they stand: inn_town.json houses.


static func build(t: InnTown) -> void:
	var rows: Array = InnTown.table()["houses"]
	if not t.map.has_node("Stations"):
		rows = rows + (InnTown.table()["houses_no_station"] as Array)
	for i: int in rows.size():
		var h: Array = rows[i]
		var plot: Node3D = Node3D.new()
		plot.name = "House%d" % i
		plot.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(float(h[5]))), Vector3(float(h[0]), 0, float(h[1])))
		t.add_child(plot)
		t.here = plot
		var g: Node3D = Props.group(plot, "Walls", Vector3.ZERO)
		_house(t, g, float(h[2]), float(h[3]), int(h[4]), str(h[6]), i)
		Props.settle(g)
		Props.bake(g)
	t.here = t


## Local frame: the front on -Z, the middle of the house at the origin.
static func _house(t: InnTown, g: Node3D, w: float, d: float, storeys: int, key: String, n: int) -> void:
	var x: float = w * 0.5
	var z: float = d * 0.5
	var h: float = 2.9 * float(storeys) + 0.3
	t._solid(g, Vector3(-x, 0, -z), Vector3(x, h, z), key)
	Props.block(g, Vector3(-x - 0.06, 0, -z - 0.06), Vector3(x + 0.06, 0.55, z + 0.06), "cellar_stone")
	if key == "stucco":   # the frame shows through the plaster
		for y: float in ([3.05, h - 0.1] if storeys > 1 else [h - 0.1]):
			Props.block(g, Vector3(-x - 0.05, y, -z - 0.05), Vector3(x + 0.05, y + 0.18, z + 0.05), "beam")
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				Props.block(g, Vector3(sx * x - 0.12, 0.5, sz * z - 0.12), Vector3(sx * x + 0.12, h, sz * z + 0.12), "beam")
		if storeys > 1:
			for s: float in [-1.0, 1.0]:
				Props.obox(g, Vector3(s * (x - 0.75), 4.55, -z - 0.037), Vector3(0.13, 2.7, 0.084), "beam", Vector3(0, 0, s * 26.0))
	for s: int in storeys:
		var y0: float = 1.05 + 2.95 * float(s)
		for k: int in 3:
			var u: float = (float(k) - 1.0) * w * 0.31
			if s == 0 and k == (n + 1) % 3:
				_door(g, Vector3(u, 0, -z))
			else:
				_window(g, Vector3(u, y0, -z), 0.0, (n + k + s) % 4 != 0, ["shutter_green", "wood_red", "furniture"][n % 3])
		for side: float in [-1.0, 1.0]:
			_window(g, Vector3(side * x, y0, 0.25), 90.0 if side < 0 else -90.0, (n + s) % 3 != 1, ["shutter_green", "wood_red", "furniture"][n % 3])
	Props.gable_roof(g, Vector3(-x - 0.45, h, -z - 0.45), Vector3(x + 0.45, h, z + 0.45), d * 0.55, true)
	TownDress._chimney(t, g, Vector3(x * 0.45 * (1.0 if n % 2 == 0 else -1.0), h + d * 0.4, 0.5), 0.95)
	TownDress._icicles(g, Vector3(-x - 0.4, h - 0.02, -z - 0.43), Vector3(x + 0.4, h - 0.02, -z - 0.43), 70 + n)
	TownDress._bank_snow(g, Vector3(-x, 0, -z - 0.1), Vector3(-x * 0.1, 0, -z - 0.1), 80 + n, 0.55)
	TownDress._number(g, Vector3(((n + 1) % 3 - 1.0) * w * 0.31 + 0.75, 2.0, -z - 0.012), 0.0, str(5 + n * 2))


static func _door(g: Node3D, at: Vector3) -> void:
	Props.block(g, at + Vector3(-0.5, 0.12, -0.07), at + Vector3(0.5, 2.2, 0.0), "wood_red")
	Props.block(g, at + Vector3(-0.62, 0.12, -0.1), at + Vector3(-0.5, 2.32, 0.0), "beam")
	Props.block(g, at + Vector3(0.5, 0.12, -0.1), at + Vector3(0.62, 2.32, 0.0), "beam")
	Props.block(g, at + Vector3(-0.62, 2.2, -0.1), at + Vector3(0.62, 2.34, 0.0), "beam")
	Props.block(g, at + Vector3(-0.75, 0, -0.65), at + Vector3(0.75, 0.13, 0.0), "stone")
	Props.obox(g, at + Vector3(0, 2.6, -0.36), Vector3(1.5, 0.07, 0.8), "zinc", Vector3(-14, 0, 0))
	Props.ball(g, at + Vector3(0.36, 1.1, -0.1), Vector3(0.06, 0.06, 0.06), "brass")
	TownDress._wreath(g, at + Vector3(0, 1.6, -0.07), 0.0, 0.2)


static func _window(g: Node3D, at: Vector3, yaw: float, lit: bool, shutter: String) -> void:
	var w: Node3D = Props.group(g, "Window", at, yaw)
	Props.block(w, Vector3(-0.42, 0, -0.03), Vector3(0.42, 1.2, 0.0), "window_lit" if lit else "loco_black", false)
	for q: Array in [[-0.5, -0.08, 0.5, 0.0], [-0.5, 1.2, 0.5, 1.3], [-0.5, 0.0, -0.42, 1.2], [0.42, 0.0, 0.5, 1.2], [-0.02, 0.0, 0.02, 1.2], [-0.42, 0.68, 0.42, 0.72]]:
		Props.block(w, Vector3(float(q[0]), float(q[1]), -0.06), Vector3(float(q[2]), float(q[3]), 0.0), "beam", false)
	for s: float in [-1.0, 1.0]:
		Props.block(w, Vector3(s * 0.72 - 0.21, -0.02, -0.05), Vector3(s * 0.72 + 0.21, 1.24, 0.0), shutter, false)
	Props.block(w, Vector3(-0.56, -0.1, -0.17), Vector3(0.56, -0.05, 0.0), "snow", false)
