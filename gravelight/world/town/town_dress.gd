class_name TownDress
extends RefCounted
## T-605 (the owner, 29 December: "make sure to add little details in the city"): what makes the square lived in, two
## days before Christmas 1944. Hand placed, clear of every doorway and of the ways between them; big pieces are solid
## and cut from the walk mesh with the town's walls. No scripts run here: it is all one baked mesh a material, four
## chimneys' smoke and six lamps. World metres on Map 0.

const F: String = "serif"
const P: String = "plate"


static func build(t: InnTown) -> void:
	for part: Array in [["", _square], ["", _meadow], ["store", _store], ["guns", _guns], ["hall", _hall], ["", _barn], ["bank", _bank], ["wait", _station]]:
		if part[0] != "" and not t.plots.has(part[0]):
			continue
		t.here = t.plots.get(part[0], t)
		var g: Node3D = Props.group(t.here, "Dress", Vector3.ZERO)
		(part[1] as Callable).call(t, g)
		Props.settle(g)
		Props.bake(g)
	t.here = t


# ---------------------------------------------------------------- the pieces

static func _solid(t: InnTown, c: Vector3, size: Vector3) -> void:
	t._solid(t, c - size * 0.5, c + size * 0.5, "")


static func _post_lamp(t: InnTown, g: Node3D, at: Vector3, yaw: float, lit: float = 1.0) -> void:
	var l: Node3D = Props.group(g, "PostLamp", at, yaw)
	Props.cyl(l, Vector3(0, 0.12, 0), 0.16, 0.24, "loco_black")
	Props.cyl(l, Vector3(0, 0.34, 0), 0.1, 0.24, "loco_black")
	Props.cyl(l, Vector3(0, 1.75, 0), 0.045, 2.7, "loco_black")
	Props.cyl(l, Vector3(0, 2.62, 0), 0.075, 0.06, "loco_black")
	Props.strut(l, Vector3(-0.32, 2.72, 0), Vector3(0.32, 2.72, 0), 0.03, "loco_black", true)
	Props.block(l, Vector3(-0.13, 3.1, -0.13), Vector3(0.13, 3.14, 0.13), "loco_black")
	Props.block(l, Vector3(-0.1, 3.14, -0.1), Vector3(0.1, 3.44, 0.1), "lantern_glass", false)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			Props.strut(l, Vector3(sx * 0.11, 3.12, sz * 0.11), Vector3(sx * 0.14, 3.46, sz * 0.14), 0.018, "loco_black")
	Props.cone(l, Vector3(0, 3.55, 0), 0.23, 0.2, "loco_black")
	Props.cone(l, Vector3(0, 3.62, 0), 0.17, 0.12, "snow")
	Props.ball(l, Vector3(0, 3.7, 0), Vector3(0.06, 0.1, 0.06), "loco_black")
	Props.ball(l, Vector3(0, 0.02, 0), Vector3(0.9, 0.16, 0.8), "snow")
	t._light(at + Vector3(0, 3.0, 0), lit, 8.5)
	_solid(t, at + Vector3(0, 1.4, 0), Vector3(0.3, 2.8, 0.3))


static func _fir(g: Node3D, at: Vector3, h: float, tiers: int = 5) -> void:
	var th: float = h * 0.84 / float(tiers)
	for i: int in tiers:
		var k: float = float(i) / float(tiers)
		var r: float = h * 0.25 * (1.0 - k * 0.84)
		var y: float = at.y + h * 0.15 + th * float(i)
		Props.cone(g, Vector3(at.x, y + th * 0.75, at.z), r * 0.72, th * 1.7, "fir", Vector3(0, 31.0 * float(i), 0))
		var n: int = 11 if h > 3.0 else 7
		for b: int in n:   # the boughs, hanging out over the skirt below; snow lies on every other one
			var a: float = TAU * (float(b) + 0.5 * float(i % 2)) / float(n)
			var out: Vector3 = Vector3(sin(a), 0, cos(a))
			var l: float = r * (0.92 + 0.13 * float((b * 5 + i * 3) % 4) / 3.0)
			var bough: Node3D = Props.group(g, "Bough", Vector3(at.x, y + th * 0.5, at.z), rad_to_deg(a))
			Props.cone(bough, Vector3(0, -l * 0.2, l * 0.55), l * 0.2, l, "fir", Vector3(112, 0, 0))
			if (b + i) % 2 == 0:
				Props.ball(bough, Vector3(0, -l * 0.12, l * 0.6), Vector3(l * 0.27, l * 0.13, l * 0.62), "snow")
	Props.cyl(g, Vector3(at.x, at.y + h * 0.08, at.z), h * 0.03, h * 0.2, "beam")


static func _wreath(g: Node3D, at: Vector3, yaw: float, r: float = 0.24) -> void:
	var w: Node3D = Props.group(g, "Wreath", at, yaw)
	for i: int in 12:
		var a: float = TAU * float(i) / 12.0
		Props.ball(w, Vector3(cos(a) * r, sin(a) * r, -0.05), Vector3(0.17, 0.17, 0.11), "fir")
		if i % 3 == 0:
			Props.ball(w, Vector3(cos(a + 0.2) * r, sin(a + 0.2) * r, -0.11), Vector3(0.05, 0.05, 0.05), "red_paint")
	for s: float in [-1.0, 1.0]:
		Props.obox(w, Vector3(s * 0.06, -r - 0.05, -0.1), Vector3(0.05, 0.2, 0.012), "ribbon_red", Vector3(0, 0, s * 22.0))
	Props.ball(w, Vector3(0, -r + 0.03, -0.11), Vector3(0.09, 0.07, 0.05), "ribbon_red")


## Icicles under an eave from a to b.
static func _icicles(g: Node3D, a: Vector3, b: Vector3, seed_v: int) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_v
	var n: int = int(a.distance_to(b) / 0.22)
	for i: int in n:
		if rng.randf() < 0.35:
			continue
		var l: float = rng.randf_range(0.08, 0.36)
		Props.cone(g, a.lerp(b, (float(i) + rng.randf()) / float(n)) - Vector3(0, l * 0.5, 0), 0.018 + l * 0.05, l, "enamel_white", Vector3(180, 0, 0))


## Snow swept or blown against the foot of a wall from a to b.
static func _bank_snow(g: Node3D, a: Vector3, b: Vector3, seed_v: int, size: float = 1.0) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_v
	var n: int = maxi(2, int(a.distance_to(b) / 0.7))
	for i: int in n:
		var p: Vector3 = a.lerp(b, (float(i) + 0.5) / float(n))
		Props.ball(g, p, Vector3(rng.randf_range(0.9, 1.5), rng.randf_range(0.18, 0.46), rng.randf_range(0.6, 0.95)) * size, "snow")


static func _chimney(t: InnTown, g: Node3D, at: Vector3, h: float) -> void:
	Props.block(g, at + Vector3(-0.32, -0.8, -0.32), at + Vector3(0.32, h, 0.32), "brick")
	Props.block(g, at + Vector3(-0.4, h, -0.4), at + Vector3(0.4, h + 0.12, 0.4), "cellar_stone")
	Props.cyl(g, at + Vector3(0, h + 0.26, 0), 0.13, 0.3, "rust")
	Props.block(g, at + Vector3(-0.38, h + 0.12, -0.38), at + Vector3(0.38, h + 0.17, 0.2), "snow", false)
	Props.smoke(t.here, at + Vector3(0, h + 0.5, 0), 0.1, 1.1, 14)


## A row of split logs under a little snow, along local X.
static func _logs(g: Node3D, at: Vector3, yaw: float, w: float, rows: int) -> void:
	var l: Node3D = Props.group(g, "Logs", at, yaw)
	var n: int = int(w / 0.2)
	for r: int in rows:
		for i: int in n - (r % 2):
			var x: float = -w * 0.5 + 0.1 + 0.2 * (float(i) + 0.5 * float(r % 2))
			Props.cyl(l, Vector3(x, 0.1 + 0.17 * float(r), 0), 0.098, 0.62 + 0.05 * float((i * 7 + r * 3) % 3), "pine", Vector3(90, 0, 0))
	for s: float in [-1.0, 1.0]:
		Props.block(l, Vector3(s * (w * 0.5 + 0.04) - 0.04, 0, -0.06), Vector3(s * (w * 0.5 + 0.04) + 0.04, 0.25 + 0.17 * float(rows), 0.06), "beam")
	Props.ball(l, Vector3(0, 0.1 + 0.17 * float(rows), 0), Vector3(w * 0.95, 0.16, 0.6), "snow")


static func _milk_can(g: Node3D, at: Vector3) -> void:
	Props.cyl(g, at + Vector3(0, 0.24, 0), 0.16, 0.48, "tin")
	Props.cone(g, at + Vector3(0, 0.54, 0), 0.16, 0.14, "tin")
	Props.cyl(g, at + Vector3(0, 0.62, 0), 0.085, 0.12, "tin")
	Props.cyl(g, at + Vector3(0, 0.69, 0), 0.1, 0.03, "tin")


static func _bicycle(g: Node3D, at: Vector3, yaw: float, lean: float) -> void:
	var b: Node3D = Props.group(g, "Bicycle", at, yaw)
	b.rotation.z = deg_to_rad(lean)
	for c: float in [-0.52, 0.52]:
		for i: int in 16:
			var a: float = TAU * float(i) / 16.0
			var a2: float = a + TAU / 16.0
			Props.strut(b, Vector3(c + cos(a) * 0.33, 0.34 + sin(a) * 0.33, 0), Vector3(c + cos(a2) * 0.33, 0.34 + sin(a2) * 0.33, 0), 0.03, "rubber")
			if i % 2 == 0:
				Props.strut(b, Vector3(c, 0.34, 0), Vector3(c + cos(a) * 0.32, 0.34 + sin(a) * 0.32, 0), 0.005, "steel")
		Props.cyl(b, Vector3(c, 0.34, 0), 0.03, 0.09, "steel", Vector3(90, 0, 0))
	var seat: Vector3 = Vector3(-0.2, 0.84, 0)
	var pedal: Vector3 = Vector3(-0.06, 0.32, 0)
	var head: Vector3 = Vector3(0.36, 0.82, 0)
	for s: Array in [[seat, pedal], [seat, head], [pedal, Vector3(0.38, 0.72, 0)], [pedal, Vector3(-0.52, 0.34, 0)], [seat, Vector3(-0.52, 0.34, 0)], [Vector3(0.34, 0.95, 0), Vector3(0.52, 0.34, 0)]]:
		Props.strut(b, s[0], s[1], 0.028, "loco_black", true)
	Props.block(b, Vector3(-0.32, 0.88, -0.07), Vector3(-0.08, 0.93, 0.07), "leather")
	Props.strut(b, Vector3(0.33, 0.97, -0.27), Vector3(0.33, 0.97, 0.27), 0.025, "steel", true)
	Props.cyl(b, pedal, 0.1, 0.02, "steel", Vector3(90, 0, 0))
	Props.ball(b, Vector3(0.43, 0.86, 0), Vector3(0.12, 0.12, 0.12), "chrome_worn")
	Props.block(b, Vector3(-0.72, 0.7, -0.08), Vector3(-0.36, 0.73, 0.08), "loco_black")


## A flower box under a window, planted with fir for the winter.
static func _window_box(g: Node3D, at: Vector3, yaw: float, w: float) -> void:
	var b: Node3D = Props.group(g, "WindowBox", at, yaw)
	Props.block(b, Vector3(-w * 0.5, -0.11, -0.24), Vector3(w * 0.5, 0.09, -0.02), "furniture")
	for i: int in int(w / 0.15):
		var x: float = -w * 0.5 + 0.1 + 0.15 * float(i)
		Props.cone(b, Vector3(x, 0.17 + 0.03 * float(i % 3), -0.13), 0.085, 0.24, "fir", Vector3(8.0 * float(i % 3 - 1), 0, 6.0 * float(i % 2)))
		if i % 3 == 1:
			Props.ball(b, Vector3(x, 0.2, -0.2), Vector3(0.05, 0.05, 0.05), "red_paint")
	Props.ball(b, Vector3(0, 0.1, -0.13), Vector3(w * 0.9, 0.07, 0.18), "snow")


static func _boardwalk(g: Node3D, x0: float, x1: float, z0: float, z1: float) -> void:
	var n: int = int((x1 - x0) / 0.24)
	for i: int in n:
		var x: float = x0 + 0.24 * float(i)
		Props.block(g, Vector3(x, 0.0, z0 + 0.03 * float(i % 2)), Vector3(x + 0.22, 0.045 + 0.004 * float(i % 3), z1), "planks", false)


# ---------------------------------------------------------------- the square

static func _square(t: InnTown, g: Node3D) -> void:
	# the town's Christmas tree, on a stone ring
	var c: Vector3 = Vector3(10.2, 0, 101.4)
	Props.hexcol(g, c + Vector3(0, 0.14, 0), 1.05, 0.28, "cellar_stone")
	Props.ball(g, c + Vector3(0, 0.26, 0), Vector3(1.9, 0.26, 1.9), "snow")
	_fir(g, c + Vector3(0, 0.2, 0), 5.6, 8)
	for i: int in 60:
		var k: float = float(i) / 60.0
		var a: float = float(i) * 2.4
		var r: float = 1.3 * (1.0 - k * 0.88)
		var p: Vector3 = c + Vector3(cos(a) * r, 1.12 + 4.2 * k, sin(a) * r)
		if i % 3 == 2:
			Props.ball(g, p - Vector3(0, 0.05, 0), Vector3(0.13, 0.13, 0.13), ["red_paint", "gilt"][i % 2])
		else:
			Props.cyl(g, p, 0.014, 0.1, "wax")
			Props.ball(g, p + Vector3(0, 0.08, 0), Vector3(0.035, 0.06, 0.035), "candle")
	for i: int in 5:   # the star
		var sa: float = TAU * float(i) / 5.0
		Props.cone(g, c + Vector3(-sin(sa) * 0.17, 6.05 + cos(sa) * 0.17, 0), 0.085, 0.3, "lantern_glass", Vector3(0, 0, rad_to_deg(sa)))
	Props.ball(g, c + Vector3(0, 6.05, 0), Vector3(0.2, 0.2, 0.12), "lantern_glass")
	for q: Array in [[0.75, 0.5, "red_paint", 20.0], [-0.55, 0.85, "paper_old", -15.0], [0.95, -0.15, "shutter_green", 40.0]]:   # parcels at its foot
		var pc: Vector3 = c + Vector3(float(q[0]) * 1.25, 0.12, float(q[1]) * 1.25)
		Props.obox(g, pc, Vector3(0.36, 0.24, 0.28), q[2], Vector3(0, q[3], 0))
		Props.obox(g, pc, Vector3(0.05, 0.25, 0.29), "ribbon_red", Vector3(0, q[3], 0))
	t._light(c + Vector3(0, 2.6, -1.6), 1.3, 8.0)
	_solid(t, c + Vector3(0, 1.0, 0), Vector3(1.9, 2.0, 1.9))
	for s: float in [-1.0, 1.0]:   # two benches facing it
		var b: Vector3 = c + Vector3(s * 3.2, 0, 0.6)
		Props.bench(g, b, 90.0, 1.7)
		Props.block(g, b + Vector3(-0.15, 0.47, -0.8), b + Vector3(0.15, 0.52, 0.5), "snow", false)
		_solid(t, b + Vector3(0, 0.3, 0), Vector3(0.36, 0.6, 1.7))
	# the advertising column
	var a0: Vector3 = Vector3(4.6, 0, 120.4)
	Props.cyl(g, a0 + Vector3(0, 0.15, 0), 0.68, 0.3, "cellar_stone")
	Props.cyl(g, a0 + Vector3(0, 1.5, 0), 0.58, 2.5, "paper_old")
	Props.cyl(g, a0 + Vector3(0, 2.8, 0), 0.7, 0.14, "verdigris")
	Props.cone(g, a0 + Vector3(0, 3.12, 0), 0.7, 0.5, "verdigris")
	Props.ball(g, a0 + Vector3(0, 3.42, 0), Vector3(0.14, 0.2, 0.14), "gilt")
	Props.cone(g, a0 + Vector3(0, 3.18, 0), 0.52, 0.4, "snow")
	_solid(t, a0 + Vector3(0, 1.4, 0), Vector3(1.2, 2.8, 1.2))
	var bills: Array = [
		[0.0, 1.62, 0.6, 0.86, "cream", [["TANZ", 0.13, 0.24, F, "red_paint"], ["im Gasthaus", 0.05, 0.07, "italic", "loco_black"], ["zum Kreuzweg", 0.05, -0.03, "italic", "loco_black"], ["SAMSTAG", 0.07, -0.18, P, "loco_black"], ["8 Uhr", 0.06, -0.3, P, "loco_black"]]],
		[72.0, 1.7, 0.56, 0.8, "red_paint", [["LICHTSPIELE", 0.075, 0.24, P, "cream"], ["Der Mann", 0.07, 0.06, F, "cream"], ["im Eis", 0.07, -0.06, F, "cream"], ["täglich 7 Uhr", 0.04, -0.27, P, "cream"]]],
		[144.0, 1.55, 0.54, 0.74, "enamel_white", [["VERMISST", 0.08, 0.24, P, "loco_black"], ["MISSING", 0.055, 0.12, P, "loco_black"], ["9 Bergleute", 0.05, -0.05, F, "loco_black"], ["Schacht II", 0.05, -0.15, F, "loco_black"], ["seit 9. Nov.", 0.04, -0.27, "italic", "loco_black"]]],
		[216.0, 1.68, 0.58, 0.84, "shutter_green", [["WINTER-", 0.08, 0.25, F, "cream"], ["MARKT", 0.12, 0.09, F, "cream"], ["Marktplatz", 0.05, -0.09, P, "cream"], ["20.–24. Dezember", 0.04, -0.24, P, "cream"]]],
		[288.0, 1.6, 0.54, 0.7, "cream", [["SALZ", 0.13, 0.17, F, "loco_black"], ["aus Kaltenbrunn", 0.045, 0.0, "italic", "loco_black"], ["Krämer am Markt", 0.045, -0.2, P, "loco_black"]]]]
	for b: Array in bills:
		var bg: Node3D = Props.group(g, "Bill", a0 + Vector3(0, float(b[1]), 0), float(b[0]))
		Props.block(bg, Vector3(-float(b[2]) * 0.5, -float(b[3]) * 0.5, -0.605), Vector3(float(b[2]) * 0.5, float(b[3]) * 0.5, -0.55), b[4], false)
		for r: Array in b[5]:
			TownSign.line(bg, str(r[0]), Vector3(0, float(r[2]), -0.605), float(r[1]), str(r[4]), str(r[3]), float(b[2]) - 0.08, 0.002)
	# the street's lamps, and a string of bulbs from shop to shop
	_post_lamp(t, g, Vector3(11.6, 0, 66.6), 90.0)
	_post_lamp(t, g, Vector3(18.4, 0, 75.0), -90.0)
	_post_lamp(t, g, Vector3(11.6, 0, 83.4), 90.0)
	_post_lamp(t, g, Vector3(18.4, 0, 90.6), -90.0)
	_post_lamp(t, g, Vector3(14.6, 0, 95.4), 0.0)
	_post_lamp(t, g, Vector3(23.6, 0, 100.9), 90.0)
	_post_lamp(t, g, Vector3(3.0, 0, 93.4), 45.0)
	_post_lamp(t, g, Vector3(14.6, 0, 114.8), 0.0)
	var wa: Vector3 = Vector3(24.8, 5.0, 95.4)
	var wb: Vector3 = Vector3(1.6, 5.4, 99.6)
	Props.cable(g, wa, wb, 1.0, 0.012, 14)
	for i: int in range(1, 14):
		var k: float = float(i) / 14.0
		var p: Vector3 = wa.lerp(wb, k) - Vector3(0, 4.0 * 1.0 * k * (1.0 - k), 0)
		Props.cyl(g, p - Vector3(0, 0.05, 0), 0.025, 0.07, "bakelite")
		Props.ball(g, p - Vector3(0, 0.13, 0), Vector3(0.09, 0.12, 0.09), "bulb_warm")
	# the pump and its trough, and the children's snowman near Bruno's house
	var w: Vector3 = Vector3(19.0, 0, 108.6)
	Props.block(g, w + Vector3(-0.42, 0.0, -0.95), w + Vector3(0.42, 0.52, 0.95), "cellar_stone")
	Props.block(g, w + Vector3(-0.33, 0.5, -0.86), w + Vector3(0.33, 0.535, 0.86), "enamel_white", false)
	Props.cyl(g, w + Vector3(0, 0.7, -1.2), 0.1, 1.4, "loco_black")
	Props.ball(g, w + Vector3(0, 1.45, -1.2), Vector3(0.22, 0.2, 0.22), "loco_black")
	Props.strut(g, w + Vector3(0, 1.05, -1.15), w + Vector3(0, 0.95, -0.78), 0.06, "loco_black", true)
	Props.strut(g, w + Vector3(0, 1.38, -1.25), w + Vector3(0.1, 0.75, -1.6), 0.035, "iron", true)
	Props.cyl(g, w + Vector3(0.7, 0.16, -0.7), 0.15, 0.32, "zinc")
	_icicles(g, w + Vector3(0, 0.95, -0.82), w + Vector3(0, 0.93, -0.72), 3)
	_solid(t, w + Vector3(0, 0.5, -0.2), Vector3(0.86, 1.0, 2.3))
	var s: Vector3 = Vector3(8.0, 0, 70.2)
	Props.ball(g, s + Vector3(0, 0.33, 0), Vector3(0.86, 0.78, 0.86), "snow")
	Props.ball(g, s + Vector3(0, 0.88, 0), Vector3(0.6, 0.56, 0.6), "snow")
	Props.ball(g, s + Vector3(0, 1.28, 0), Vector3(0.4, 0.4, 0.4), "snow")
	Props.cyl(g, s + Vector3(0, 1.46, 0), 0.24, 0.03, "loco_black")
	Props.cyl(g, s + Vector3(0.02, 1.58, 0), 0.15, 0.24, "loco_black", Vector3(0, 0, -6))
	Props.cyl(g, s + Vector3(0, 1.1, 0), 0.19, 0.09, "ribbon_red")
	Props.obox(g, s + Vector3(0.2, 0.93, 0.14), Vector3(0.1, 0.34, 0.03), "ribbon_red", Vector3(0, 60, 8))
	Props.cone(g, s + Vector3(0.28, 1.28, 0.05), 0.03, 0.2, "yellow_paint", Vector3(0, 0, -90))
	for e: float in [-0.07, 0.07]:
		Props.ball(g, s + Vector3(0.18, 1.34, e), Vector3(0.04, 0.04, 0.04), "coal")
	for i: int in 3:
		Props.ball(g, s + Vector3(0.29, 0.98 - 0.11 * float(i), 0), Vector3(0.04, 0.04, 0.04), "coal")
	Props.strut(g, s + Vector3(0, 0.95, 0.25), s + Vector3(0.12, 1.3, 0.72), 0.025, "beam", true)
	Props.strut(g, s + Vector3(0, 0.95, -0.25), s + Vector3(0.2, 0.85, -0.74), 0.025, "beam", true)


# ---------------------------------------------------------------- the open ground

## T-609: the field between the yard's old fence and the town (z 64 to 91), with the way through it. Little stands
## here on purpose: a finger post, a hay cart left in the snow, firs at the sides.
static func _meadow(t: InnTown, g: Node3D) -> void:
	Props.signpost(g, Vector3(19.4, 0, 66.9), [["KREUZWEG", 0.0], ["BAHNHOF", 0.0], ["GASTHAUS", 180.0]])
	_solid(t, Vector3(19.4, 1.4, 66.9), Vector3(0.3, 2.8, 0.3))
	Props.cart(g, Vector3(25.5, 0, 79.5), 60.0)
	_solid(t, Vector3(25.5, 0.6, 79.5), Vector3(3.0, 1.2, 3.0))
	for tr: Array in [[30.5, 72.0, 6.2, 5], [30.0, 87.5, 5.0, 4], [-3.5, 72.0, 5.6, 5], [-4.0, 87.5, 6.4, 5], [3.0, 80.5, 4.4, 4]]:
		var at: Vector3 = Vector3(float(tr[0]), 0, float(tr[1]))
		_fir(g, at, float(tr[2]), int(tr[3]))
		Props.ball(g, at, Vector3(1.5, 0.24, 1.5), "snow")
		_solid(t, at + Vector3(0, 1.4, 0), Vector3(0.6, 2.8, 0.6))


# ---------------------------------------------------------------- the shops

static func _store(t: InnTown, g: Node3D) -> void:
	var st: Rect2 = InnTown.STORE
	# the store: its board, the sugar loaf over the street, plates, wares at the door
	TownSign.painted(g, Vector3(43.0, 4.42, st.position.y - 0.12), 0.0, 5.0, 1.06, "enamel_green",
		[["J. KRÄMER", 0.42, 0.13, F, "gold_leaf"], ["Kolonialwaren  ·  General Store  ·  gegr. 1887", 0.125, -0.32, F, "cream"]])
	for x: float in [41.4, 44.6]:
		TownSign.gooseneck(g, Vector3(x, 5.1, st.position.y - 0.14), 0.0)
	t._light(Vector3(43.0, 5.0, st.position.y - 1.5), 0.9, 4.5)
	TownSign.hung(g, Vector3(45.95, 3.55, st.position.y - 0.02), 0.0, 0.62, 0.44, "enamel_green", [["TEE", 0.1, 0.1, F, "gold_leaf"], ["KAFFEE", 0.1, -0.09, F, "gold_leaf"]])
	TownSign.enamel(g, Vector3(41.75, 1.75, st.position.y - 0.055), 0.0, 0.2, 0.3, "enamel_white", "enamel_blue", [["OFFEN", 0.034, 0.075, P, "enamel_blue"], ["8–12", 0.034, 0.0, P, "loco_black"], ["2–6 Uhr", 0.03, -0.07, P, "loco_black"]])
	TownSign.enamel(g, Vector3(40.42, 1.7, st.position.y - 0.01), 0.0, 0.3, 0.5, "red_paint", "cream", [["SEIFE", 0.06, 0.09, P, "cream"], ["SOAP", 0.045, -0.06, P, "cream"]])
	TownSign.enamel(g, Vector3(45.6, 1.7, st.position.y - 0.01), 0.0, 0.3, 0.5, "enamel_blue", "enamel_white", [["SALZ", 0.075, 0.09, P, "enamel_white"], ["SALT", 0.045, -0.06, P, "enamel_white"]])
	_number(g, Vector3(44.25, 2.3, st.position.y - 0.055), 0.0, "3")
	_wreath(g, Vector3(43.0, 2.82, st.position.y - 0.06), 0.0)
	_boardwalk(g, 40.3, 45.8, st.position.y - 1.5, st.position.y)
	for i: int in 3:   # the crates on their slant: apples, potatoes, cabbages
		var c: Vector3 = Vector3(40.6 + 0.52 * float(i), 0.5, st.position.y - 0.42)
		Props.obox(g, c, Vector3(0.48, 0.2, 0.5), "board_wood", Vector3(-22, 0, 0))
		Props.block(g, Vector3(c.x - 0.22, 0, c.z - 0.12), Vector3(c.x + 0.22, 0.4, c.z + 0.2), "planks")
		for k: int in 9:
			Props.ball(g, c + Vector3(-0.15 + 0.15 * float(k % 3), 0.1 + 0.055 * float(k / 3), -0.14 + 0.14 * float(k / 3)), Vector3(0.13, 0.12, 0.13), ["red_paint", "leather", "shutter_green"][i])
	_solid(t, Vector3(41.12, 0.4, st.position.y - 0.42), Vector3(1.6, 0.8, 0.5))
	Props.barrel(g, Vector3(45.3, 0.05, st.position.y - 0.5), 20.0)
	_solid(t, Vector3(45.3, 0.45, st.position.y - 0.5), Vector3(0.6, 0.9, 0.6))
	Props.obox(g, Vector3(45.3, 0.99, st.position.y - 0.5), Vector3(0.5, 0.07, 0.3), "bread", Vector3(0, 25, 0))
	_bicycle(g, Vector3(46.15, 0, 43.4), 90.0, -9.0)
	_logs(g, Vector3(39.85, 0, 45.6), 90.0, 2.6, 5)
	_solid(t, Vector3(39.85, 0.5, 45.6), Vector3(0.66, 1.0, 2.7))
	_icicles(g, Vector3(40.1, 2.72, st.position.y - 1.72), Vector3(45.9, 2.72, st.position.y - 1.72), 11)
	_bank_snow(g, Vector3(46.05, 0, 44.6), Vector3(46.05, 0, 47.4), 12, 0.8)
	_chimney(t, g, Vector3(44.7, 4.6, 46.2), 1.5)


static func _guns(t: InnTown, g: Node3D) -> void:
	var gu: Rect2 = InnTown.GUNS
	# the gunsmith: his board, the rifle over the street, the wood pile
	TownSign.painted(g, Vector3(43.35, 4.42, gu.end.y + 0.12), 180.0, 5.5, 1.06, "loco_black",
		[["F. HUBER & SOHN", 0.38, 0.13, F, "gold_leaf"], ["Büchsenmacher  ·  Gunsmith  ·  Reparaturen", 0.125, -0.32, F, "cream"]])
	for x: float in [41.6, 45.1]:
		TownSign.gooseneck(g, Vector3(x, 5.1, gu.end.y + 0.14), 180.0)
	t._light(Vector3(43.35, 5.0, gu.end.y + 1.5), 0.9, 4.5)
	var h: Node3D = TownSign.hung(g, Vector3(40.35, 3.55, gu.end.y + 0.02), 180.0, 1.1, 0.42, "wood_red", [["WAFFEN", 0.12, -0.07, F, "gold_leaf"]])
	for s: float in [-1.0, 1.0]:   # a carved rifle over the word, on both sides
		for q: Array in [[Vector3(0, 0, 0.1), Vector3(0.012, 0.022, 0.62), 0.0], [Vector3(0, -0.018, 0.0), Vector3(0.014, 0.03, 0.36), 0.0], [Vector3(0, -0.04, -0.3), Vector3(0.016, 0.07, 0.26), -14.0]]:
			Props.obox(h, Vector3(s * 0.03, -0.155, -0.77) + (q[0] as Vector3), q[1], "gilt", Vector3(q[2], 0, 0))
	TownSign.enamel(g, Vector3(44.5, 1.75, gu.end.y + 0.055), 180.0, 0.24, 0.3, "enamel_white", "loco_black", [["Waffen bitte", 0.026, 0.07, P, "loco_black"], ["ENTLADEN", 0.032, 0.01, P, "red_paint"], ["Unload first", 0.024, -0.065, P, "loco_black"]])
	_number(g, Vector3(41.95, 2.3, gu.end.y + 0.055), 180.0, "4")
	_wreath(g, Vector3(43.2, 2.82, gu.end.y + 0.06), 180.0)
	_boardwalk(g, 40.3, 46.5, gu.end.y, gu.end.y + 1.5)
	_logs(g, Vector3(47.0, 0, 24.7), 90.0, 1.8, 6)
	_solid(t, Vector3(47.0, 0.55, 24.7), Vector3(0.66, 1.1, 1.9))
	Props.crate(g, Vector3(45.75, 0.05, gu.end.y + 0.5), 0.5, 8.0)
	Props.crate(g, Vector3(45.72, 0.55, gu.end.y + 0.48), 0.36, 31.0)
	_solid(t, Vector3(45.75, 0.45, gu.end.y + 0.5), Vector3(0.6, 0.9, 0.6))
	Props.cyl(g, Vector3(40.75, 0.32, gu.end.y + 0.5), 0.3, 0.64, "pine")   # the chopping block and its axe
	Props.obox(g, Vector3(40.78, 0.86, gu.end.y + 0.44), Vector3(0.035, 0.62, 0.035), "furniture", Vector3(18, 0, 24))
	Props.obox(g, Vector3(40.66, 0.66, gu.end.y + 0.52), Vector3(0.2, 0.1, 0.04), "steel", Vector3(0, 20, 24))
	_icicles(g, Vector3(40.1, 2.72, gu.end.y + 1.72), Vector3(46.6, 2.72, gu.end.y + 1.72), 21)
	_chimney(t, g, Vector3(41.4, 4.6, 21.6), 1.5)


static func _number(g: Node3D, at: Vector3, yaw: float, n: String) -> void:
	TownSign.enamel(g, at, yaw, 0.17, 0.17, "enamel_blue", "enamel_white", [[n, 0.085, 0.0, P, "enamel_white"]])


# ---------------------------------------------------------------- the town hall

static func _hall(t: InnTown, g: Node3D) -> void:
	var r: Rect2 = InnTown.HALL
	var cx: float = r.get_center().x
	var z: float = r.position.y
	# iron letters straight on the plaster, the year under the gable, the plates by the door
	TownSign.line(g, "RATHAUS", Vector3(cx, 5.13, z), 0.36, "loco_black", F, 3.3, 0.05)
	TownSign.line(g, "ANNO 1611", Vector3(cx, 7.6, z), 0.13, "loco_black", F, 2.0, 0.03)
	t._light(Vector3(cx, 5.3, z - 1.9), 0.9, 4.5)
	TownSign.enamel(g, Vector3(51.75, 1.95, z - 0.012), 0.0, 0.62, 0.42, "enamel_white", "loco_black", [["Bürgermeisteramt", 0.052, 0.1, P, "loco_black"], ["Town Hall", 0.042, 0.0, P, "loco_black"], ["Eintritt frei", 0.034, -0.1, "italic", "loco_black"]])
	TownSign.enamel(g, Vector3(49.95, 3.75, z - 0.012), 0.0, 1.1, 0.27, "enamel_blue", "enamel_white", [["Marktplatz", 0.1, 0.0, P, "enamel_white"]])
	_number(g, Vector3(55.25, 2.3, z - 0.012), 0.0, "1")
	for s: float in [-1.0, 1.0]:
		_wreath(g, Vector3(cx + s * 1.9, 2.3, z - 0.96), 0.0, 0.2)
		_window_box(g, Vector3(cx + s * 2.95, 1.02, z - 0.02), 0.0, 1.3)
		_window_box(g, Vector3(cx + s * 2.95, 5.42, z - 0.02), 0.0, 1.2)
		_fir(g, Vector3(cx + s * 2.55, 0.3, z - 0.72), 1.3, 4)
		Props.cyl(g, Vector3(cx + s * 2.55, 0.17, z - 0.72), 0.24, 0.34, "oak_stave")
		_solid(t, Vector3(cx + s * 2.55, 0.5, z - 0.72), Vector3(0.5, 1.0, 0.5))
	Props.cable(g, Vector3(cx - 1.9, 3.15, z - 0.97), Vector3(cx + 1.9, 3.15, z - 0.97), 0.32, 0.05, 10, "fir")
	# the letter box and the case of notices
	Props.block(g, Vector3(56.95, 1.0, z - 0.24), Vector3(57.4, 1.62, z), "red_paint")
	Props.obox(g, Vector3(57.175, 1.65, z - 0.13), Vector3(0.5, 0.05, 0.32), "red_paint", Vector3(-10, 0, 0))
	Props.block(g, Vector3(57.02, 1.42, z - 0.25), Vector3(57.33, 1.45, z - 0.23), "loco_black", false)
	TownSign.enamel(g, Vector3(57.175, 1.2, z - 0.24), 0.0, 0.32, 0.17, "enamel_white", "loco_black", [["BRIEFE", 0.042, 0.03, P, "loco_black"], ["Letters", 0.028, -0.035, P, "loco_black"]])
	_icicles(g, Vector3(r.position.x - 0.5, 7.75, z - 0.58), Vector3(r.end.x + 0.5, 7.75, z - 0.58), 31)
	_bank_snow(g, Vector3(49.0, 0, 41.8), Vector3(49.0, 0, 44.8), 32, 0.8)
	_bank_snow(g, Vector3(58.1, 0, 41.8), Vector3(58.1, 0, 44.8), 33, 0.8)
	_chimney(t, g, Vector3(56.4, 9.2, 46.8), 2.2)


# ---------------------------------------------------------------- the great barn

static func _barn(t: InnTown, g: Node3D) -> void:
	var r: Rect2 = InnTown.BARN
	# painted straight on the boards, long ago; the carter's shoe over the door
	for q: Array in [[Vector3(r.end.x, 4.55, 28.4), -90.0], [Vector3(32.2, 4.2, r.position.y), 0.0]]:
		var s: Node3D = Props.group(g, "BarnSign", q[0], q[1])
		TownSign.line(s, "STALLUNG", Vector3(0, 0.18, 0), 0.46, "paint_cream", "stencil", 4.0, 0.006)
		TownSign.line(s, "Fuhrhalterei  ·  Stables", Vector3(0, -0.32, 0), 0.17, "paint_cream", F, 3.4, 0.006)
		var last: Vector3 = Vector3.INF
		for i: int in 13:   # the horseshoe, open end up
			var a: float = deg_to_rad(-222.0 + 264.0 * float(i) / 12.0)
			var p: Vector3 = Vector3(cos(a) * 0.27, 0.98 + sin(a) * 0.3, -0.03)
			if last != Vector3.INF:
				Props.strut(s, last, p, 0.075, "gilt")
			last = p
	t._light(Vector3(r.end.x + 1.8, 4.9, 28.4), 0.9, 4.8)
	TownSign.enamel(g, Vector3(r.end.x + 0.012, 3.0, 31.6), -90.0, 1.1, 0.27, "enamel_blue", "enamel_white", [["Stallgasse", 0.1, 0.0, P, "enamel_white"]])
	for i: int in 3:
		_milk_can(g, Vector3(r.end.x + 0.35, 0, 25.0 + 0.4 * float(i)))
	Props.wagon_wheel(g, Vector3(r.end.x + 0.14, 0.62, 24.0), 0.6)
	Props.hay_bale(g, Vector3(r.end.x + 0.55, 0, 23.0), 90.0)
	Props.hay_bale(g, Vector3(r.end.x + 0.55, 0.4, 23.05), 84.0)
	_solid(t, Vector3(r.end.x + 0.45, 0.4, 23.9), Vector3(0.9, 0.8, 3.0))
	for s: Array in [[Vector3(r.end.x + 0.1, 1.25, 30.95), 8.0], [Vector3(r.end.x + 0.1, 1.25, 31.15), -6.0]]:   # a fork and a shovel
		Props.obox(g, s[0], Vector3(0.035, 1.7, 0.035), "furniture", Vector3(s[1], 0, 6))
		Props.obox(g, (s[0] as Vector3) + Vector3(0.06, -0.98, 0), Vector3(0.03, 0.34, 0.24), "iron", Vector3(0, 0, 6))
	_bank_snow(g, Vector3(r.end.x + 0.15, 0, 32.0), Vector3(r.end.x + 0.15, 0, 33.8), 41, 0.7)


# ---------------------------------------------------------------- the bank

static func _bank(t: InnTown, g: Node3D) -> void:
	var r: Rect2 = InnTown.BANK
	var z: float = r.position.y - 1.15
	# the name cut in bronze on the frieze; the savings bank's plate by the door
	TownSign.line(g, "DARLEHENSKASSE  KREUZWEG", Vector3(-4.3, 4.35, z), 0.27, "loco_black", F, 6.3, 0.04)
	TownSign.line(g, "1898", Vector3(-4.3, 5.1, z), 0.2, "loco_black", F, 1.0, 0.03)
	TownSign.painted(g, Vector3(-4.3, 3.5, r.position.y - 0.12), 0.0, 2.3, 0.78, "loco_black", [["BANK", 0.44, -0.01, F, "gold_leaf"]], "walnut", "gold_leaf", false)   # (T-627: a bank one can read from across the square)
	t._light(Vector3(-4.3, 4.8, z - 1.6), 0.9, 4.8)
	var p: Node3D = Props.group(g, "BankPlate", Vector3(-2.35, 1.7, r.position.y - 0.09), 0.0)
	Props.block(p, Vector3(-0.3, -0.2, -0.02), Vector3(0.3, 0.2, 0.0), "brass_plate")
	for q: Array in [["SPAR- UND", 0.045, 0.12], ["DARLEHENSKASSE", 0.045, 0.045], ["Savings & Loan", 0.034, -0.04], ["Mo–Fr  9–12", 0.03, -0.12]]:
		TownSign.line(p, q[0], Vector3(0, q[2], -0.02), q[1], "loco_black", F, 0.52, 0.002)
	TownSign.painted(g, Vector3(-4.3, 2.42, 57.6), 0.0, 1.7, 0.6, "loco_black", [["KASSE", 0.17, 0.07, F, "gold_leaf"], ["Cashier", 0.06, -0.12, "italic", "cream"]], "walnut", "gold_leaf", false)
	for x: float in [-7.6, -1.0]:
		Props.cyl(g, Vector3(x, 0.2, z + 0.2), 0.28, 0.4, "cellar_stone")
		_fir(g, Vector3(x, 0.35, z + 0.2), 1.5, 4)
		_solid(t, Vector3(x, 0.5, z + 0.2), Vector3(0.56, 1.0, 0.56))
	for s: float in [-1.0, 1.0]:
		_wreath(g, Vector3(-4.3 + s * 1.65, 2.6, z + 0.12), 0.0, 0.17)
	_icicles(g, Vector3(-7.8, 4.1, z + 0.02), Vector3(-0.8, 4.1, z + 0.02), 51)
	_bank_snow(g, Vector3(-7.95, 0, 50.0), Vector3(-7.95, 0, 55.0), 52, 0.8)


# ---------------------------------------------------------------- the station

static func _station(t: InnTown, g: Node3D) -> void:
	var r: Rect2 = InnTown.WAIT
	var z: float = r.position.y
	TownSign.enamel(g, Vector3(13.0, 4.12, z - 0.09), 0.0, 4.6, 0.62, "enamel_white", "loco_black", [["KREUZWEG", 0.32, 0.03, P, "loco_black"]])
	TownSign.enamel(g, Vector3(9.75, 3.75, z - 0.05), 0.0, 1.3, 0.27, "enamel_blue", "enamel_white", [["Bahnhofstraße", 0.095, 0.0, P, "enamel_white"]])
	TownSign.enamel(g, Vector3(11.05, 2.05, z - 0.012), 0.0, 0.62, 0.4, "enamel_white", "loco_black", [["Wartesaal", 0.062, 0.075, P, "loco_black"], ["Waiting hall", 0.042, -0.02, P, "loco_black"], ["612 m ü. d. M.", 0.034, -0.11, F, "loco_black"]])
	_number(g, Vector3(14.95, 2.3, z - 0.012), 0.0, "9")
	t._light(Vector3(13.0, 4.9, z - 1.9), 0.9, 4.8)
	TownSign.enamel(g, Vector3(15.29, 2.38, 60.4), 90.0, 1.7, 0.19, "enamel_white", "loco_black", [["FAHRKARTEN  ·  TICKETS", 0.075, 0.0, P, "loco_black"]])
	# the board of departures
	var b: Node3D = Props.group(g, "Departures", Vector3(12.7, 2.3, 62.85), 0.0)
	TownSign.line(b, "ABFAHRT  ·  DEPARTURES", Vector3(0, 0.56, 0), 0.11, "cream", P, 2.5, 0.003)
	Props.block(b, Vector3(-1.28, 0.44, -0.004), Vector3(1.28, 0.452, 0.0), "cream", false)
	var rows: Array = [["6.12", "KALTENBRUNN", "1"], ["9.40", "TOTENHAFEN", "2"], ["13.05", "FLUGPLATZ", "1"], ["17.30", "HARZ-OST", "2"], ["0.00", "ENDSTATION", "–"]]
	for i: int in rows.size():
		var y: float = 0.31 - 0.2 * float(i)
		TownSign.line(b, rows[i][0], Vector3(1.0, y, 0), 0.085, "cream", P, 0.45, 0.003)
		TownSign.line(b, rows[i][1], Vector3(0.05, y, 0), 0.085, "cream" if i < 4 else "red_paint", P, 1.3, 0.003)
		TownSign.line(b, rows[i][2], Vector3(-1.1, y, 0), 0.085, "cream", P, 0.2, 0.003)
	# a porter's trolley with the bags somebody left
	var c: Vector3 = Vector3(16.1, 0, z - 0.75)
	Props.block(g, c + Vector3(-0.7, 0.3, -0.36), c + Vector3(0.7, 0.36, 0.36), "planks")
	for sx: float in [-0.48, 0.48]:
		for sz: float in [-0.36, 0.36]:
			Props.cyl(g, c + Vector3(sx, 0.16, sz), 0.16, 0.05, "iron", Vector3(90, 0, 0))
	Props.strut(g, c + Vector3(0.7, 0.33, -0.3), c + Vector3(0.82, 1.05, -0.3), 0.03, "iron")
	Props.strut(g, c + Vector3(0.7, 0.33, 0.3), c + Vector3(0.82, 1.05, 0.3), 0.03, "iron")
	Props.strut(g, c + Vector3(0.82, 1.05, -0.3), c + Vector3(0.82, 1.05, 0.3), 0.03, "iron")
	for q: Array in [[Vector3(-0.3, 0.55, 0.0), Vector3(0.6, 0.38, 0.24), "leather", 6.0], [Vector3(0.3, 0.5, 0.05), Vector3(0.46, 0.28, 0.5), "walnut", -8.0], [Vector3(0.28, 0.74, 0.02), Vector3(0.4, 0.2, 0.3), "oak_stave", 14.0]]:
		Props.obox(g, c + (q[0] as Vector3), q[1], q[2], Vector3(0, q[3], 0))
		for s: float in [-1.0, 1.0]:
			Props.obox(g, c + (q[0] as Vector3) + Vector3(s * (q[1] as Vector3).x * 0.28, 0, 0), Vector3(0.035, (q[1] as Vector3).y + 0.012, (q[1] as Vector3).z + 0.012), "loco_black", Vector3(0, q[3], 0))
	_solid(t, c + Vector3(0, 0.45, 0), Vector3(1.5, 0.9, 0.8))
	_post_lamp(t, g, Vector3(9.4, 0, z - 2.4), 0.0)
	_wreath(g, Vector3(13.0, 3.38, z - 0.06), 0.0)
	_icicles(g, Vector3(10.95, 3.62, z - 1.5), Vector3(15.05, 3.62, z - 1.5), 61)
	_bank_snow(g, Vector3(9.0, 0, z - 0.1), Vector3(10.9, 0, z - 0.1), 62, 0.7)
