class_name ControlTower
extends Node3D
## T-613 (the owner, 30 December: "Add another building. Tall tower for flight controllers"): the airfield's control
## tower, at the east end of the field where the track from the Inn comes out. A concrete guard house, a chequered
## shaft and a glazed cab 13.7 m up with a gallery round it. A caged ladder on the north face goes up (map00.json
## ladders TowerCab_Foot / TowerCab_Head) and the dead come up the same way (climb_links Climb_Cab), so it is a place to
## shoot from, not one to hide in. The cab's sashes are folded back: a rocket fired from inside gets out. In the cab, a
## launcher on the wall (wall_buy_spawns). Built at load on every peer; the scene is not touched.
## Everything here is local to the tower's middle.

const Site := preload("res://gravelight/world/transit_site.gd")
const AT := Vector3(-49.2, 0, 46.5)
const FLOOR: float = 13.7
const DECK: float = 4.6       # the gallery's half width
const CAB: float = 2.8        # the cab's half width
const HEAD: float = 16.75     # the cab's ceiling
const SILL: float = 1.02
const NAV_LIFT: float = 0.28

var beacon: Node3D
var vane: Node3D
var _t: float = 0.0


static func build(root: Node3D) -> ControlTower:
	var t: ControlTower = ControlTower.new()
	t.name = "ControlTower"
	t.position = AT
	root.add_child(t)
	t._guard_house()
	t._shaft()
	t._deck()
	t._cab()
	t._roof()
	t._lamps()
	t._walk()
	return t


func _solid(lo: Vector3, hi: Vector3, nav: bool = false) -> void:
	Site.solid(self, (lo + hi) * 0.5, hi - lo, nav)


func _guard_house() -> void:
	var g: Node3D = Props.group(self, "Base", Vector3.ZERO)
	Props.block(g, Vector3(-3.3, 0, -3.3), Vector3(3.3, 0.5, 3.3), "stone")
	Props.block(g, Vector3(-3.2, 0.5, -3.2), Vector3(3.2, 4.1, 3.2), "bunker_concrete")
	Props.block(g, Vector3(-3.45, 4.1, -3.45), Vector3(3.45, 4.38, 3.45), "concrete")
	Props.block(g, Vector3(-3.4, 4.38, -3.4), Vector3(3.4, 4.46, 3.4), "snow")
	_solid(Vector3(-3.3, 0, -3.3), Vector3(3.3, 4.4, 3.3), true)
	# the crew's steel door (west, toward the field), its step and hood
	Props.block(g, Vector3(-3.27, 0.5, -0.62), Vector3(-3.18, 2.72, 0.62), "iron")
	Props.block(g, Vector3(-3.31, 0.55, -0.52), Vector3(-3.2, 2.62, 0.52), "olive_steel")
	for y: float in [0.95, 1.6, 2.25]:
		Props.block(g, Vector3(-3.35, y - 0.04, -0.46), Vector3(-3.3, y + 0.04, 0.46), "iron")
	Props.valve_wheel(g, Vector3(-3.4, 1.55, 0.28), -90, 0.13)
	Props.block(g, Vector3(-4.1, 0, -0.8), Vector3(-3.3, 0.26, 0.8), "concrete")
	Props.obox(g, Vector3(-3.75, 3.0, 0), Vector3(1.2, 0.1, 1.9), "zinc", Vector3(0, 0, 8))
	Props.bulkhead_lamp(g, Vector3(-3.24, 3.35, 0), -90, "bulb_warm")
	# slit windows, barred, two a face; sandbags to the knee on the field side
	for s: float in [-1.0, 1.0]:
		for x: float in [-1.7, 1.7]:
			for face: int in 2:
				var c: Vector3 = Vector3(x, 2.35, s * 3.21) if face == 0 else Vector3(s * 3.21, 2.35, x)
				if face == 1 and s < 0.0:
					c.z = signf(x) * 2.0
				var size: Vector3 = Vector3(1.0, 0.55, 0.06) if face == 0 else Vector3(0.06, 0.55, 1.0)
				Props.obox(g, c, size, "window_lit")
				Props.obox(g, c + Vector3(0, -0.36, 0), size + Vector3(0.24, -0.43, 0.24), "concrete")
				Props.obox(g, c + Vector3(0, 0.36, 0), size + Vector3(0.24, -0.41, 0.24), "concrete")
				for k: float in [-0.3, 0.0, 0.3]:
					var off: Vector3 = Vector3(k, 0, s * 0.05) if face == 0 else Vector3(s * 0.05, 0, k)
					Props.cyl(g, c + off, 0.014, 0.58, "iron")
	Props.sandbags(g, Vector3(-3.75, 0, 1.0), Vector3(-3.75, 0, 3.2), 3)
	Props.sandbags(g, Vector3(-3.75, 0, -3.2), Vector3(-3.75, 0, -1.0), 3)
	Props.fuse_box(g, Vector3(3.24, 1.6, -0.2), 90)
	Props.pipe(g, Vector3(3.3, 1.9, -0.2), Vector3(3.3, 4.1, -0.2), 0.04, "iron")
	Props.snow_drift(g, Vector3(3.8, 0, 0.6), Vector3(1.5, 0.55, 5.2))
	Props.snow_drift(g, Vector3(0.4, 0, 3.8), Vector3(5.6, 0.5, 1.4))
	Props.settle(g)
	Props.bake(g)


func _shaft() -> void:
	var g: Node3D = Props.group(self, "Shaft", Vector3.ZERO)
	var h: float = 2.15
	Props.block(g, Vector3(-h, 4.3, -h), Vector3(h, FLOOR - 0.5, h), "concrete")
	_solid(Vector3(-h, 4.3, -h), Vector3(h, FLOOR - 0.5, h))
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			Props.block(g, Vector3(sx * h - 0.2, 4.3, sz * h - 0.2), Vector3(sx * h + 0.2, FLOOR - 0.45, sz * h + 0.2), "bunker_concrete")
			# brackets that carry the gallery
			Props.strut(g, Vector3(sx * h, FLOOR - 2.3, sz * h), Vector3(sx * (DECK - 0.4), FLOOR - 0.45, sz * (DECK - 0.4)), 0.26, "olive_steel")
	for y: float in [6.4, 8.7]:
		Props.block(g, Vector3(-h - 0.06, y - 0.09, -h - 0.06), Vector3(h + 0.06, y + 0.09, h + 0.06), "bunker_concrete")
	# the chequered band every pilot looks for: red and white, two rows round the shaft
	var n: int = 6
	var w: float = (h * 2.0 - 0.4) / n
	for row: int in 3:
		for i: int in n:
			var key: String = "red_paint" if (row + i) % 2 == 0 else "enamel_white"
			var u: float = -h + 0.2 + w * (i + 0.5)
			var y: float = 9.35 + row * w
			for s: float in [-1.0, 1.0]:
				Props.obox(g, Vector3(u, y, s * (h + 0.012)), Vector3(w, w, 0.05), key)
				Props.obox(g, Vector3(s * (h + 0.012), y, u), Vector3(0.05, w, w), key)
	# stair windows, one a landing, lit; the field's number toward the runway and the track
	for k: int in 2:
		for s: float in [-1.0, 1.0]:
			Props.obox(g, Vector3(s * (h + 0.02), 5.5 + k * 2.1, 0), Vector3(0.06, 1.1, 0.62), "window_lit")
			Props.obox(g, Vector3(s * (h + 0.05), 5.5 + k * 2.1, 0), Vector3(0.05, 1.14, 0.05), "iron")
			Props.obox(g, Vector3(s * (h + 0.05), 5.5 + k * 2.1, 0), Vector3(0.05, 0.05, 0.66), "iron")
			Props.obox(g, Vector3(s * (h + 0.09), 4.88 + k * 2.1, 0), Vector3(0.2, 0.1, 0.86), "concrete")
	Props.stencil(g, Vector3(0, 7.55, h + 0.03), 180, "27", 190, Color("1c1f22"), 0.0085)
	Props.stencil(g, Vector3(0, 11.75, h + 0.03), 180, "TOWER", 90, Color("1c1f22"), 0.0085)
	Props.stencil(g, Vector3(-h - 0.03, 11.75, 0), -90, "TOWER", 90, Color("1c1f22"), 0.0085)
	Props.pipe(g, Vector3(h + 0.1, 4.4, 1.4), Vector3(h + 0.1, FLOOR - 0.5, 1.4), 0.05, "iron")
	# the ladder up the north face, its stays and its cage above head height
	var z: float = -DECK - 0.05
	for x: float in [-0.24, 0.24]:
		Props.pipe(g, Vector3(x, 0.0, z), Vector3(x, FLOOR + 1.05, z), 0.03, "crane_yellow")
	var y2: float = 0.35
	while y2 < FLOOR + 0.1:
		Props.pipe(g, Vector3(-0.24, y2, z), Vector3(0.24, y2, z), 0.017, "steel")
		y2 += 0.34
	for y: float in [2.2, 5.4, 8.6, 11.8]:
		for x: float in [-0.24, 0.24]:
			Props.pipe(g, Vector3(x, y, z), Vector3(x, y, -h if y > 4.4 else -3.2), 0.022, "iron")
	for k: int in 11:
		var yy: float = 3.0 + k * 1.02
		var last: Vector3 = Vector3(-0.42, yy, z)
		for a: int in range(1, 9):
			var ang: float = PI * a / 8.0
			var p: Vector3 = Vector3(-0.42 * cos(ang), yy, z - 0.86 * sin(ang))
			Props.strut(g, last, p, 0.032, "crane_yellow")
			last = p
	for a: int in [2, 4, 6]:
		var ang2: float = PI * a / 8.0
		Props.pipe(g, Vector3(-0.42 * cos(ang2), 3.0, z - 0.86 * sin(ang2)), Vector3(-0.42 * cos(ang2), 13.2, z - 0.86 * sin(ang2)), 0.013, "crane_yellow")
	Props.settle(g)
	Props.bake(g)


func _deck() -> void:
	var g: Node3D = Props.group(self, "Deck", Vector3.ZERO)
	Props.block(g, Vector3(-DECK, FLOOR - 0.24, -DECK), Vector3(DECK, FLOOR, DECK), "concrete")
	Props.block(g, Vector3(-DECK - 0.06, FLOOR - 0.5, -DECK - 0.06), Vector3(DECK + 0.06, FLOOR - 0.22, DECK + 0.06), "olive_steel")
	_solid(Vector3(-DECK, FLOOR - 0.5, -DECK), Vector3(DECK, FLOOR, DECK))
	# trodden snow on the gallery, deep in the corners
	for r: Array in [[-DECK + 0.1, -DECK + 0.1, DECK - 0.1, -CAB - 0.1], [-DECK + 0.1, CAB + 0.1, DECK - 0.1, DECK - 0.1], [-DECK + 0.1, -CAB, -CAB - 0.1, CAB], [CAB + 0.1, -CAB, DECK - 0.1, CAB]]:
		Props.block(g, Vector3(r[0], FLOOR - 0.02, r[1]), Vector3(r[2], FLOOR + 0.014, r[3]), "snow_trodden", false)
	# the rail, open where the ladder comes up
	var e: float = DECK - 0.07
	for y: float in [0.55, 1.06]:
		for side: Array in [[Vector3(-e, 0, -e), Vector3(-0.55, 0, -e)], [Vector3(0.55, 0, -e), Vector3(e, 0, -e)], [Vector3(-e, 0, e), Vector3(e, 0, e)], [Vector3(-e, 0, -e), Vector3(-e, 0, e)], [Vector3(e, 0, -e), Vector3(e, 0, e)]]:
			Props.pipe(g, side[0] + Vector3.UP * (FLOOR + y), side[1] + Vector3.UP * (FLOOR + y), 0.026, "crane_yellow")
	for i: int in 9:
		var u: float = lerpf(-e, e, i / 8.0)
		for p: Vector3 in [Vector3(u, 0, e), Vector3(-e, 0, u), Vector3(e, 0, u)]:
			Props.cyl(g, p + Vector3.UP * (FLOOR + 0.53), 0.024, 1.06, "crane_yellow")
		if absf(u) > 0.5:
			Props.cyl(g, Vector3(u, FLOOR + 0.53, -e), 0.024, 1.06, "crane_yellow")
	for x: float in [-0.55, 0.55]:
		Props.cyl(g, Vector3(x, FLOOR + 0.53, -e), 0.03, 1.06, "crane_yellow")
	for s: Array in [[Vector3(-DECK, FLOOR, -DECK), Vector3(-0.6, FLOOR + 1.1, -DECK + 0.12)], [Vector3(0.6, FLOOR, -DECK), Vector3(DECK, FLOOR + 1.1, -DECK + 0.12)], [Vector3(-DECK, FLOOR, DECK - 0.12), Vector3(DECK, FLOOR + 1.1, DECK)],
			[Vector3(-DECK, FLOOR, -DECK), Vector3(-DECK + 0.12, FLOOR + 1.1, DECK)], [Vector3(DECK - 0.12, FLOOR, -DECK), Vector3(DECK, FLOOR + 1.1, DECK)]]:
		_rail_solid(s[0], s[1])
	# icicles under the gallery's lip
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 613
	for i: int in 46:
		var u2: float = rng.randf_range(-DECK, DECK)
		var len_: float = rng.randf_range(0.16, 0.6)
		var at: Vector3 = [Vector3(u2, 0, -DECK - 0.03), Vector3(u2, 0, DECK + 0.03), Vector3(-DECK - 0.03, 0, u2), Vector3(DECK + 0.03, 0, u2)][i % 4]
		Props.cone(g, at + Vector3.UP * (FLOOR - 0.5 - len_ * 0.5), 0.032, len_, "glass_pale", Vector3(180, 0, 0))
	Props.settle(g)
	Props.bake(g)


## A rail stops a body, not a shot: the players' and the dead's own layer.
func _rail_solid(lo: Vector3, hi: Vector3) -> void:
	var body: StaticBody3D = get_node_or_null("Rails") as StaticBody3D
	if body == null:
		body = StaticBody3D.new()
		body.name = "Rails"
		body.collision_layer = 1 << 10
		body.collision_mask = 0
		add_child(body)
	var cs: CollisionShape3D = CollisionShape3D.new()
	var b: BoxShape3D = BoxShape3D.new()
	b.size = hi - lo
	cs.shape = b
	cs.position = (lo + hi) * 0.5
	body.add_child(cs)


func _cab() -> void:
	var g: Node3D = Props.group(self, "Cab", Vector3.ZERO)
	var y0: float = FLOOR
	var c: float = CAB
	Props.block(g, Vector3(-c, y0 - 0.01, -c), Vector3(c, y0 + 0.03, c), "floorboards", false)
	# the north wall is whole, with the way in: its inside carries the launcher and the charts
	for x: Array in [[-c, -0.65], [0.65, c]]:
		Props.block(g, Vector3(x[0], y0, -c), Vector3(x[1], HEAD, -c + 0.16), "board_wood_v")
		_solid(Vector3(x[0], y0, -c), Vector3(x[1], HEAD, -c + 0.16))
	Props.block(g, Vector3(-0.65, y0 + 2.2, -c), Vector3(0.65, HEAD, -c + 0.16), "board_wood_v")
	_solid(Vector3(-0.65, y0 + 2.2, -c), Vector3(0.65, HEAD, -c + 0.16))
	for x: float in [-0.71, 0.71]:
		Props.block(g, Vector3(x - 0.06, y0, -c - 0.04), Vector3(x + 0.06, y0 + 2.26, -c + 0.2), "enamel_green")
	Props.block(g, Vector3(-0.77, y0 + 2.2, -c - 0.04), Vector3(0.77, y0 + 2.32, -c + 0.2), "enamel_green")
	# three glazed sides: a boarded sill, leaning mullions, the sashes folded back against them
	for side: int in 3:
		var yaw: float = [0.0, 90.0, -90.0][side]   # south, east, west
		var w: Node3D = Props.group(g, "Side%d" % side, Vector3.ZERO, yaw)
		Props.block(w, Vector3(-c, y0, c - 0.14), Vector3(c, y0 + SILL, c), "board_wood_v")
		Props.block(w, Vector3(-c - 0.08, y0 + SILL, c - 0.2), Vector3(c + 0.08, y0 + SILL + 0.06, c + 0.1), "enamel_green")
		Props.block(w, Vector3(-c - 0.1, HEAD - 0.24, c + 0.02), Vector3(c + 0.1, HEAD, c + 0.3), "enamel_green")
		for i: int in 6:
			var x: float = lerpf(-c + 0.05, c - 0.05, i / 5.0)
			Props.strut(w, Vector3(x, y0 + SILL, c - 0.05), Vector3(x, HEAD - 0.1, c + 0.17), 0.085, "enamel_green")
			if i > 0 and i < 5:
				for s: float in [-1.0, 1.0]:
					Props.obox(w, Vector3(x + s * 0.055, y0 + 1.95, c + 0.32), Vector3(0.018, 1.45, 0.46), "cab_glass", Vector3(-6, s * 9.0, 0))
	for lohi: Array in [[Vector3(-c, y0, c - 0.14), Vector3(c, y0 + SILL, c)], [Vector3(-c, y0, -c), Vector3(-c + 0.14, y0 + SILL, c)], [Vector3(c - 0.14, y0, -c), Vector3(c, y0 + SILL, c)]]:
		_solid(lohi[0], lohi[1])
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_solid(Vector3(sx * c - 0.1, y0, sz * c - 0.1), Vector3(sx * c + 0.1, HEAD, sz * c + 0.1))
	# the controllers' desk along the south side, the plotting table's wing on the east
	Props.block(g, Vector3(-c + 0.16, y0 + 0.74, c - 0.86), Vector3(c - 0.16, y0 + 0.8, c - 0.16), "walnut")
	Props.block(g, Vector3(-c + 0.16, y0 + 0.02, c - 0.8), Vector3(c - 0.16, y0 + 0.72, c - 0.74), "furniture")
	_solid(Vector3(-c + 0.16, y0, c - 0.86), Vector3(c - 0.16, y0 + 0.8, c - 0.16))
	for x: float in [-1.7, 0.1, 1.75]:   # three sets: a radio, dials, a lamp-lit pad, a handset
		Props.obox(g, Vector3(x, y0 + 1.02, c - 0.42), Vector3(0.92, 0.44, 0.36), "machine_green")
		Props.obox(g, Vector3(x, y0 + 1.02, c - 0.61), Vector3(0.84, 0.36, 0.02), "char")
		for k: int in 3:
			Props.cyl(g, Vector3(x - 0.27 + k * 0.27, y0 + 1.1, c - 0.625), 0.075, 0.02, "gauge_lit", Vector3(90, 0, 0))
			Props.cyl(g, Vector3(x - 0.27 + k * 0.27, y0 + 0.92, c - 0.63), 0.026, 0.03, "bakelite", Vector3(90, 0, 0))
		Props.obox(g, Vector3(x + 0.3, y0 + 0.92, c - 0.625), Vector3(0.05, 0.05, 0.02), "lamp_green")
		Props.obox(g, Vector3(x - 0.05, y0 + 0.812, c - 0.74), Vector3(0.3, 0.012, 0.2), "paper", Vector3(0, 8, 0))
		Props.obox(g, Vector3(x + 0.52, y0 + 0.86, c - 0.72), Vector3(0.09, 0.1, 0.2), "bakelite")
	for x: float in [-1.45, 0.5]:
		Props.stool(g, Vector3(x, y0, c - 1.3))
	# charts and a clock on the north wall, a chalked arrivals board, coats
	Props.obox(g, Vector3(-1.75, y0 + 1.55, -c + 0.18), Vector3(1.5, 1.0, 0.03), "walnut")
	Props.obox(g, Vector3(-1.75, y0 + 1.55, -c + 0.2), Vector3(1.38, 0.88, 0.02), "black_paint")
	for row: Array in [["COURIER   02   STANDBY", 0.28], ["WIND   270   12 KN", 0.08], ["RUNWAY   27   CLEAR", -0.12], ["ROUND 35   LEAVE", -0.32]]:
		Props.stencil(g, Vector3(-1.75, y0 + 1.55 + float(row[1]), -c + 0.215), 180, str(row[0]), 22, Color("e9e2cb") if float(row[1]) > -0.3 else Color("ff8a62"), 0.0048)
	Props.cyl(g, Vector3(-0.0, y0 + 2.62, -c + 0.19), 0.2, 0.05, "walnut", Vector3(90, 0, 0))
	Props.cyl(g, Vector3(-0.0, y0 + 2.62, -c + 0.21), 0.17, 0.04, "gauge_lit", Vector3(90, 0, 0))
	# signal lamp on its bracket at the south-east corner, binoculars' stand on the gallery
	Props.cyl(g, Vector3(DECK - 0.6, y0 + 0.55, DECK - 0.6), 0.03, 1.1, "iron")
	Props.cyl(g, Vector3(DECK - 0.6, y0 + 1.28, DECK - 0.6), 0.2, 0.42, "olive_steel", Vector3(90, 40, 0))
	Props.cyl(g, Vector3(DECK - 0.47, y0 + 1.28, DECK - 0.44), 0.17, 0.05, "lamp_green", Vector3(90, 40, 0))
	Props.settle(g)
	Props.bake(g)


func _roof() -> void:
	var g: Node3D = Props.group(self, "Roof", Vector3.ZERO)
	var r: float = CAB + 0.75
	Props.block(g, Vector3(-CAB, HEAD - 0.03, -CAB), Vector3(CAB, HEAD + 0.02, CAB), "board_wood", false)
	Props.block(g, Vector3(-r, HEAD, -r), Vector3(r, HEAD + 0.24, r), "zinc")
	Props.block(g, Vector3(-r + 0.1, HEAD + 0.24, -r + 0.1), Vector3(r - 0.1, HEAD + 0.38, r - 0.1), "snow")
	_solid(Vector3(-r, HEAD, -r), Vector3(r, HEAD + 0.3, r))
	Props.block(g, Vector3(-0.8, HEAD + 0.24, -0.8), Vector3(0.8, HEAD + 0.95, 0.8), "olive_steel")
	Props.block(g, Vector3(-0.85, HEAD + 0.95, -0.85), Vector3(0.85, HEAD + 1.03, 0.85), "zinc")
	for m: Array in [[Vector3(-2.7, 0, -2.6), 5.2], [Vector3(2.6, 0, -2.7), 3.8], [Vector3(2.7, 0, 2.5), 4.4]]:
		var p: Vector3 = (m[0] as Vector3) + Vector3.UP * HEAD
		Props.cyl(g, p + Vector3.UP * float(m[1]) * 0.5, 0.035, float(m[1]), "steel")
		for k: int in 3:
			Props.obox(g, p + Vector3.UP * (float(m[1]) - 0.4 - k * 0.5), Vector3(1.1 - k * 0.24, 0.025, 0.025), "steel", Vector3(0, 35.0 * k, 0))
		Props.cable(g, p + Vector3.UP * (float(m[1]) - 0.2), Vector3(signf(p.x) * r, HEAD + 0.3, 0.0), 0.12, 0.01, 5, "iron")
	Props.ball(g, Vector3(-2.7, HEAD + 5.25, -2.6), Vector3.ONE * 0.2, "emergency_red")
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			Props.ball(g, Vector3(sx * (r - 0.08), HEAD + 0.46, sz * (r - 0.08)), Vector3.ONE * 0.17, "emergency_red")
	Props.settle(g)
	Props.bake(g)
	# the turning beacon (a white and a green face) and the wind cups
	beacon = Props.group(self, "Beacon", Vector3(0, HEAD + 1.03, 0))
	Props.cyl(beacon, Vector3(0, 0.1, 0), 0.34, 0.2, "iron")
	Props.block(beacon, Vector3(-0.3, 0.2, -0.36), Vector3(0.3, 0.86, 0.36), "olive_steel")
	Props.cyl(beacon, Vector3(0, 0.53, -0.4), 0.27, 0.1, "enamel_white", Vector3(90, 0, 0))
	Props.cyl(beacon, Vector3(0, 0.53, 0.4), 0.27, 0.1, "lamp_green", Vector3(90, 0, 0))
	Props.bake(beacon)
	vane = Props.group(self, "Cups", Vector3(-1.9, HEAD + 0.3, 1.9))
	Props.cyl(vane, Vector3(0, 0.6, 0), 0.02, 1.2, "steel")
	for i: int in 3:
		var a: float = TAU * i / 3.0
		Props.strut(vane, Vector3(0, 1.2, 0), Vector3(cos(a) * 0.36, 1.2, sin(a) * 0.36), 0.018, "steel")
		Props.ball(vane, Vector3(cos(a) * 0.38, 1.2, sin(a) * 0.38), Vector3.ONE * 0.13, "red_paint")
	Props.bake(vane)


func _lamps() -> void:
	# [where, colour, energy, reach, gone by]
	for l: Array in [[Vector3(0, HEAD - 0.5, 0.6), "ffc27a", 2.6, 7.5, 70.0], [Vector3(-4.6, 2.7, 0), "ffc27a", 2.4, 8.0, 46.0], [Vector3(0, FLOOR - 1.2, 5.2), "ffd9a0", 2.0, 9.0, 60.0]]:
		var o: OmniLight3D = OmniLight3D.new()
		o.position = l[0]
		o.light_color = Color(str(l[1]))
		o.light_energy = l[2]
		o.omni_range = l[3]
		o.omni_attenuation = 1.2
		o.distance_fade_enabled = true
		o.distance_fade_begin = float(l[4]) * 0.75
		o.distance_fade_length = float(l[4]) * 0.25
		add_child(o)
	var beam: SpotLight3D = SpotLight3D.new()
	beam.position = Vector3(0, 0.53, -0.5)
	beam.rotation_degrees = Vector3(-3, 0, 0)
	beam.light_color = Color("e8f0ff")
	beam.light_energy = 9.0
	beam.spot_range = 75.0
	beam.spot_angle = 7.0
	beam.light_volumetric_fog_energy = 0.7
	beam.distance_fade_enabled = true
	beam.distance_fade_begin = 150.0
	beam.distance_fade_length = 40.0
	beacon.add_child(beam)


## The gallery and the cab as a walk mesh of their own: one lattice, so its pieces share their edges.
func _walk() -> void:
	var at: Array = [-4.15, -3.25, -1.6, -0.35, 0.35, 1.6, 3.25, 4.15]
	var verts: PackedVector3Array = PackedVector3Array()
	for z: float in at:
		for x: float in at:
			verts.append(Vector3(x, FLOOR + NAV_LIFT, z))
	var nav: NavigationMesh = NavigationMesh.new()
	nav.vertices = verts
	var n: int = at.size()
	for i: int in n - 1:
		for j: int in n - 1:
			var cx: float = (float(at[i]) + float(at[i + 1])) * 0.5
			var cz: float = (float(at[j]) + float(at[j + 1])) * 0.5
			var ring: bool = absf(cx) > 3.25 or absf(cz) > 3.25
			var room: bool = absf(cx) < 1.6 and absf(cz) < 1.6
			var door: bool = absf(cx) < 0.35 and cz < 0.0
			if ring or room or door:
				var a: int = j * n + i
				nav.add_polygon(PackedInt32Array([a, a + 1, a + n + 1, a + n]))
	var region: NavigationRegion3D = NavigationRegion3D.new()
	region.name = "CabWalk"
	region.navigation_mesh = nav
	add_child(region)
	var zone: ZoneVolume = ZoneVolume.new()
	zone.zone_id = &"FLUGFELD"
	zone.position = Vector3(0, FLOOR - 1.0, 0)
	zone.size = Vector3(DECK * 2.0 + 1.5, 7.0, DECK * 2.0 + 1.5)
	add_child(zone)


func _process(delta: float) -> void:
	_t += delta
	beacon.rotation.y = fmod(_t * 0.9, TAU)
	vane.rotation.y = fmod(_t * 5.0, TAU)
