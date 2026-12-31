class_name MoonGround
extends Node3D
## T-618 (the owner, 30 December: "Re work the moon map it's really bad right now"): the Moon under Mondlicht. The yard
## was a flat slab of 80 by 50 m with boxes for rocks and tilted boards for a horizon. Now it is a height field: a plain
## with real craters in it, a rim to climb to, mountains all round, and five times the ground to fight on.
##
## Everything about the ground's shape is height(x, z), pure and the same on every peer: the picture, the collider, the
## walk mesh, the rocks and whatever stands on it (MoonPlaces, the launch plates, the meteors) all ask it. Built at load;
## the map's scene is not touched. World metres; +Z is north, away from the base.

const PLAY := Rect2(-162, 60, 256, 120)         # where a man can walk outside (x, z); the base's front is its south edge (T-623: 80 m more to the west)
const FRONT_W: float = -42.0                     # the base's front runs from here ...
const FRONT_E: float = 44.0                      # ... to here; beyond it the rim closes the south side
const SUN_AZ := Vector2(0.95, -0.1)              # the rim is low toward the Sun, or the plain would lie in its shadow all day
const CELL: float = 2.5                          # the walk mesh

## Craters: x, z, rim radius, depth, rim height.
const CRATERS: Array = [
	[-31.0, 79.0, 7.5, 1.7, 0.55], [34.0, 131.0, 20.0, 6.2, 1.1], [-20.0, 113.0, 10.5, 2.5, 0.7], [71.0, 91.0, 12.0, 2.9, 0.8],
	[-60.0, 82.0, 9.0, 2.1, 0.6], [4.0, 158.0, 8.5, 1.9, 0.5], [82.0, 160.0, 13.5, 5.4, 1.0], [9.0, 88.0, 4.4, 0.8, 0.25],
	[-46.0, 98.0, 4.0, 0.7, 0.22], [50.0, 76.0, 4.6, 0.8, 0.25], [-8.0, 137.0, 5.0, 0.9, 0.3], [60.0, 171.0, 5.0, 0.9, 0.3],
	[14.0, 107.0, 3.4, 0.55, 0.2], [-70.0, 134.0, 5.5, 1.0, 0.3], [88.0, 119.0, 4.8, 0.8, 0.25], [-3.0, 73.0, 2.8, 0.4, 0.15],
	[-100.0, 60.0, 14.0, 3.0, 1.0], [118.0, 60.0, 17.0, 3.4, 1.0], [70.0, -30.0, 13.0, 2.6, 0.8], [-44.0, 10.0, 12.0, 2.4, 0.8],
	[-60.0, -50.0, 20.0, 4.0, 1.2], [30.0, -90.0, 18.0, 3.4, 1.0], [95.0, 20.0, 9.0, 1.8, 0.6], [-36.0, 38.0, 6.0, 1.0, 0.3], [62.0, 34.0, 7.0, 1.2, 0.4],
	[-150.0, 100.0, 6.5, 1.2, 0.35], [-126.0, 172.0, 5.0, 0.9, 0.3], [-86.0, 72.0, 6.0, 1.1, 0.3], [-156.0, 140.0, 5.5, 1.0, 0.3], [-122.0, 66.0, 5.0, 0.8, 0.25]]

## Level places: x, z, half width, half depth, how far they run out into the plain, height.
const LEVEL: Array = [
	[0.0, 104.0, 1.8, 1.8, 2.8, 0.0],   # the missing patrol log and its stand
	[2.0, 60.0, 44.0, 3.5, 7.0, 0.0], [0.0, 60.0, 7.0, 6.0, 6.0, 0.0], [28.0, 60.0, 6.0, 6.0, 6.0, 0.0], [-24.0, 84.0, 3.0, 3.0, 3.0, 0.0], [24.0, 84.0, 3.0, 3.0, 3.0, 0.0],
	[35.0, 101.0, 5.0, 5.0, 4.0, 0.0], [-45.0, 162.0, 36.0, 11.0, 6.0, 0.6], [73.0, 124.0, 10.5, 10.5, 5.0, 0.4], [-60.0, 113.0, 17.0, 11.0, 6.0, 0.3],
	[-34.0, 139.0, 7.0, 7.0, 4.0, 0.5], [64.0, 146.0, 6.0, 6.0, 5.0, 1.4], [5.5, 64.5, 2.0, 2.0, 3.0, 0.0], [-6.0, 101.5, 3.4, 2.8, 3.0, 0.0],
	[-41.2, 80.0, 3.4, 4.2, 3.0, 0.0], [9.0, 71.0, 2.6, 3.0, 3.0, 0.0],
	[-108.0, 148.0, 6.4, 6.4, 2.4, -8.0], [-138.0, 120.0, 13.5, 13.5, 5.0, 0.9], [-141.0, 157.0, 10.0, 10.0, 5.0, 1.6], [-139.0, 84.0, 7.0, 4.0, 5.0, 0.5],
	[-85.0, 112.0, 3.2, 3.6, 4.0, 0.4], [-121.5, 112.0, 3.2, 3.6, 4.0, 0.4], [-31.0, 70.0, 1.8, 1.8, 2.0, 0.1], [-27.0, 89.5, 1.8, 1.8, 2.0, 0.2],
	[80.0, 154.4, 6.6, 2.1, 2.6, -4.4], [-127.4, 87.6, 1.6, 1.6, 2.4, -0.1]]
## Small level places that keep the plain's own height there: x, z, half width (the air posts, the plates, MoonPlaces).
const PADS: Array = [
	[56.0, 106.0, 2.6], [-38.0, 108.0, 2.6], [6.0, 132.0, 2.6], [84.0, 142.0, 2.6], [-70.0, 98.0, 2.6], [44.0, 160.0, 2.6],
	[-10.0, 98.0, 1.8], [-20.0, 154.0, 1.8], [12.0, 118.0, 1.8], [54.0, 146.0, 1.8], [41.0, 92.0, 1.8], [62.0, 133.0, 1.8], [-36.0, 100.0, 1.8],
	[14.4, 138.6, 1.8], [3.4, 72.0, 1.0], [-124.0, 98.0, 2.6], [-124.0, 144.0, 2.6], [-92.0, 122.0, 2.6], [-105.0, 100.0, 2.6], [-72.0, 113.5, 1.8], [-127.0, 131.0, 1.8], [-77.0, 118.0, 2.4]]

## Where boots and wheels have been: polylines on the plain (x, z), a little darker.
const TRACKS: Array = [
	[[0, 60], [2, 76], [-12, 92], [-26, 104], [-34, 128], [-36, 150]], [[28, 60], [27, 80], [44, 98], [58, 112], [68, 120]],
	[[-56, 104], [-72, 111], [-90, 112]], [[-117, 112], [-126, 114], [-138, 120], [-141, 150]], [[-138, 108], [-139, 92]], [[-36, 150], [-60, 152], [-82, 157], [-97, 153], [-108, 148], [-119, 141], [-128, 138]],
	[[56, 154], [70, 156], [80, 158]],
	[[2, 76], [18, 98], [22, 112]], [[-12, 92], [-40, 104], [-56, 104]], [[27, 80], [34, 96]], [[-34, 128], [-10, 146], [20, 158], [56, 154], [66, 136]]]

const NEAR := Rect2(-184, 44, 300, 160)          # drawn at NEAR_M a quad, and solid
const NEAR_M: float = 1.25
const MID := Rect2(-194, -104, 320, 152)         # round the base
const MID_M: float = 4.0
const FAR_R: float = 460.0
const FAR_M: float = 11.5
const OLD_PAINT: PackedStringArray = ["m4d_regolith", "m4d_regolith_far", "m4d_rim_rock", "lib_m1_rock"]

## T-623: the Rille, a lava channel whose roof fell in: its middle line (x, z), how wide its floor is at each point (half),
## its floor's height, how far its walls run out, and where they came down flat enough to walk (x, z).
const RILLE: Array = [[-98.0, 52.0, 5.0], [-107.0, 82.0, 5.5], [-102.0, 104.0, 5.0], [-105.0, 124.0, 5.5], [-108.0, 148.0, 9.5], [-101.0, 172.0, 5.0], [-92.0, 192.0, 4.0]]
const RILLE_Y: float = -8.0
const RILLE_WALL: float = 5.2
const RAMPS: Array = [[-89.0, 156.0], [-126.0, 141.0], [-88.0, 86.0], [-124.0, 78.0]]
const RAMP_M: float = 9.0

static var _roll: FastNoiseLite
static var _ridge: FastNoiseLite
static var _built: bool = false
static var _flat: Array = []                      # LEVEL, and PADS with the height each keeps

var map: MapRoot
var blocks: Array = []                           # [x, z, half x, half z] the walk mesh goes round
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


## The height of the ground at a place if the rebuilt Moon stands, else `other` (the old level yard).
static func at(p: Vector3, other: float = 0.0) -> float:
	return height(p.x, p.z) if _built else other


## `p` put down on the ground (left as it is without the rebuilt Moon).
static func lie(p: Vector3) -> Vector3:
	return Vector3(p.x, at(p, p.y), p.z)


static func _noise() -> void:
	if _roll != null:
		return
	_roll = FastNoiseLite.new()
	_roll.seed = 1969
	_roll.frequency = 0.021
	_roll.fractal_octaves = 3
	_roll.fractal_gain = 0.42
	_ridge = FastNoiseLite.new()
	_ridge.seed = 405
	_ridge.frequency = 0.0062
	_ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_ridge.fractal_octaves = 5


## Metres outside the ground one can walk (0 inside it).
static func outside(x: float, z: float) -> float:
	var d: float = maxf(maxf(PLAY.position.x - x, x - PLAY.end.x), z - PLAY.end.y)
	if z < 63.0 and (x < FRONT_W - 1.0 or x > FRONT_E + 1.0):
		d = maxf(d, 63.0 - z)
	return maxf(0.0, d)


## The plain and its craters, before anything is levelled.
static func _plain(x: float, z: float) -> float:
	var h: float = _roll.get_noise_2d(x, z) * 1.5 + _roll.get_noise_2d(x * 3.1 + 700.0, z * 3.1) * 0.22
	for c: Array in CRATERS:
		var dx: float = x - float(c[0])
		var dz: float = z - float(c[1])
		var r: float = float(c[2])
		var d2: float = dx * dx + dz * dz
		if d2 > r * r * 5.3:
			continue
		var t: float = sqrt(d2) / r
		if t < 1.0:
			var k: float = 1.0 - t * t
			h += -float(c[3]) * k * (0.55 + 0.45 * k) * 1.05
		var e: float = (t - 1.0) / 0.3
		h += float(c[4]) * exp(-e * e)
	if x < -64.0 and x > -146.0:
		var cut: float = rille(x, z)
		if cut > 0.0:
			h = lerpf(h, RILLE_Y + _roll.get_noise_2d(x * 3.0, z * 3.0 + 90.0) * 0.5, cut)
	return h


## How far a place is let into the Rille: 0 on the plain, 1 on its floor.
static func rille(x: float, z: float) -> float:
	var p: Vector2 = Vector2(x, z)
	var best: float = 1.0e6
	var wide: float = 5.0
	for i: int in RILLE.size() - 1:
		var a: Vector2 = Vector2(RILLE[i][0], RILLE[i][1])
		var b: Vector2 = Vector2(RILLE[i + 1][0], RILLE[i + 1][1])
		var t: float = clampf((p - a).dot(b - a) / (b - a).length_squared(), 0.0, 1.0)
		var d: float = p.distance_to(a.lerp(b, t))
		if d < best:
			best = d
			wide = lerpf(float(RILLE[i][2]), float(RILLE[i + 1][2]), smoothstep(0.0, 1.0, t))
	if best > wide + 34.0:
		return 0.0
	var run: float = RILLE_WALL + _roll.get_noise_2d(x * 1.7 - 60.0, z * 1.7) * 2.2
	for r: Array in RAMPS:
		var q: float = p.distance_squared_to(Vector2(r[0], r[1])) / (RAMP_M * RAMP_M)
		run = maxf(run, lerpf(run, 21.0, exp(-q * 0.9)))
	return 1.0 - smoothstep(wide, wide + maxf(3.4, run), best)


static func height(x: float, z: float) -> float:
	_noise()
	if _flat.is_empty():
		_flat = LEVEL.duplicate()
		for p: Array in PADS:
			_flat.append([p[0], p[1], p[2], p[2], 2.4, _plain(p[0], p[1])])
	var h: float = _plain(x, z)
	for l: Array in _flat:
		var out: float = maxf(absf(x - float(l[0])) - float(l[2]), absf(z - float(l[1])) - float(l[3]))
		if out < float(l[4]):
			h = lerpf(float(l[5]), h, smoothstep(0.0, float(l[4]), maxf(0.0, out)))
	# the rim round the ground, a scramble no boot gets up
	var o: float = outside(x, z)
	if o > 0.0:
		h += minf(o, 13.0) * 0.62 + _roll.get_noise_2d(x * 2.0, z * 2.0 + 300.0) * minf(o, 10.0) * 0.55
		h -= clampf(o - 13.0, 0.0, 40.0) * 0.2
		# Beyond the north boundary two observation posts stand below the searchlight patrol.
		# The cuts end on rows of the near terrain mesh, clear of the playable ground.
		if z > PLAY.end.y and z < 197.0 and absf(x) < 48.0:
			var posts := 1.0 - smoothstep(21.5, 27.0, absf(x))
			var track := 1.0 - smoothstep(42.0, 48.0, absf(x))
			h = lerpf(h, 2.4, posts * smoothstep(180.0, 181.25, z) * (1.0 - smoothstep(189.0, 190.25, z)))
			h = lerpf(h, 6.0, track * smoothstep(189.0, 190.25, z) * (1.0 - smoothstep(193.0, 197.0, z)))
	# the mountains
	var mx: float = (x - 6.0) * (1.0 if x > -60.0 else lerpf(1.0, 0.8, smoothstep(-60.0, -160.0, x)))   # (they stand further off in the west)
	var mz: float = z - 70.0
	var far: float = sqrt(mx * mx + mz * mz)
	if far > 150.0:
		var az: float = (mx * SUN_AZ.x + mz * SUN_AZ.y) / far
		var low: float = 1.0 - 0.86 * smoothstep(0.45, 0.86, az)
		h += smoothstep(150.0, 330.0, far) * low * (26.0 + 74.0 * maxf(0.0, _ridge.get_noise_2d(x, z) * 0.5 + 0.5))
	# under the base and its hatches: below its floor; round it: banked against the hull
	if z < 60.2:
		var bx: float = minf(maxf(maxf(-12.4 - x, x - 12.4), -0.4 - z), maxf(maxf(11.0 - x, x - 44.4), -44.4 - z))   # (its two wings)
		if bx <= 0.0:
			return -0.07
		h = lerpf(0.04, h, maxf(smoothstep(0.0, 12.0, bx), smoothstep(57.5, 60.2, z)))
	return h


static func normal(x: float, z: float) -> Vector3:
	return Vector3(height(x - 0.5, z) - height(x + 0.5, z), 1.0, height(x, z - 0.5) - height(x, z + 0.5)).normalized()


static func on(x: float, z: float, up: float = 0.0) -> Vector3:
	return Vector3(x, height(x, z) + up, z)


# ---------------------------------------------------------------- building

static func build(root: MapRoot) -> MoonGround:
	var g: MoonGround = MoonGround.new()
	g.name = "MoonGround"
	g.map = root
	g._rng.seed = 618
	g.add_to_group(&"moon_ground")
	root.add_child(g)
	_built = true
	g._clear_old()
	var t0: int = Time.get_ticks_msec()
	g._draw_all()
	g._rocks()
	LoadPump.tick(&"moon rocks")
	g._smile()
	print("[MoonGround] drawn in %d ms" % (Time.get_ticks_msec() - t0))
	return g


func _exit_tree() -> void:
	_built = false


## The slab, its boxes, the boards that stood for a horizon, the boot-print strips laid flat on it, the haze.
func _clear_old() -> void:
	var gone: int = 0
	for holder: String in ["StaticBatches", "ZoneBatches"]:
		var h: Node = map.get_node_or_null(holder)
		if h == null:
			continue
		for n: Node in h.find_children("*", "MeshInstance3D", true, false):
			var mi: MeshInstance3D = n as MeshInstance3D
			if mi.mesh == null or mi.mesh.get_surface_count() == 0:
				continue
			var mt: Material = mi.get_active_material(0)
			if mt != null and OLD_PAINT.has(mt.resource_name):
				mi.free()
				gone += 1
	var dress: Node = map.get_node_or_null("Dressing")
	if dress != null:
		for n: Node in dress.get_children():
			var mi: MeshInstance3D = n as MeshInstance3D
			if mi != null and (mi.global_transform * mi.get_aabb()).size.y < 0.05 and mi.global_position.z > 58.0:
				mi.free()
				gone += 1
	for n: Node in map.get_node("Geometry").get_children():
		var body: StaticBody3D = n as StaticBody3D
		if body == null or String(body.name) == "Rim_DishBase":
			continue
		for c: Node in body.get_children():
			var cs: CollisionShape3D = c as CollisionShape3D
			if cs == null or not cs.shape is BoxShape3D:
				continue
			var s: Vector3 = (cs.shape as BoxShape3D).size
			var b: AABB = cs.global_transform * AABB(-s * 0.5, s)
			if b.position.z > 60.5 or String(body.name) == "Regolith" or String(body.name).begins_with("Rim_") \
					or (b.end.z > 61.0 and (b.position.x < -42.3 or b.position.x > 41.9 and b.position.y > 2.0)):
				body.collision_layer = 0
	EvacFront.cut(map.get_node("ZoneBatches"), AABB(Vector3(-33.9, -0.2, 76.0), Vector3(5.8, 0.5, 6.0)))   # (the old crater's floor)
	for n: Node in map.get_node("ZoneBatches").get_children():   # (the grin that hung on a board: _smile draws it on the mountain)
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi != null and mi.mesh != null and String(mi.name).begins_with("ZB_C_YARD") and (mi.global_transform * mi.get_aabb()).position.z > 205.0:
			mi.free()
			gone += 1
	var dust: Node3D = map.get_node_or_null("YardDust") as Node3D
	if dust != null:
		dust.hide()
	print("[MoonGround] %d old pieces taken away" % gone)


func _draw_all() -> void:
	var mat: StandardMaterial3D = ground_material()
	var near: ArrayMesh = _sheet(NEAR, NEAR_M, Rect2(), true)
	_add("Near", near, mat, true)
	LoadPump.tick(&"moon plain")
	_add("Mid", _sheet(MID, MID_M, Rect2(), false), mat, true)
	var far: StandardMaterial3D = mat.duplicate() as StandardMaterial3D   # (seen from far off: broad grain, or it swims)
	far.uv1_scale = Vector3.ONE * 0.045
	far.normal_scale = 0.8
	_add("Far", _far_sheet(), far, false)
	LoadPump.tick(&"moon mountains")
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "Solid"
	body.collision_layer = 1
	body.collision_mask = 0
	body.set_meta("surface", "stone")
	add_child(body)
	var cs: CollisionShape3D = CollisionShape3D.new()
	cs.shape = near.create_trimesh_shape()
	body.add_child(cs)
	# the walls nobody sees: past the foot of the rim, as high as a launch plate throws
	for w: Array in [[PLAY.position.x - 5.0, 120.0, 1.0, 130.0], [PLAY.end.x + 5.0, 120.0, 1.0, 130.0], [PLAY.get_center().x, PLAY.end.y + 5.0, PLAY.size.x + 14.0, 1.0],
			[(PLAY.position.x + FRONT_W) * 0.5 - 2.0, 59.0, absf(PLAY.position.x - FRONT_W) + 10.0, 1.0], [(PLAY.end.x + FRONT_E) * 0.5 + 2.0, 59.0, PLAY.end.x - FRONT_E + 10.0, 1.0]]:
		var wall: StaticBody3D = StaticBody3D.new()
		wall.name = "Edge%d" % get_child_count()
		wall.collision_layer = 1 << 10
		wall.collision_mask = 0
		var ws: CollisionShape3D = CollisionShape3D.new()
		var box: BoxShape3D = BoxShape3D.new()
		box.size = Vector3(float(w[2]), 90.0, float(w[3]))
		ws.shape = box
		wall.add_child(ws)
		wall.position = Vector3(float(w[0]), 38.0, float(w[1]))
		add_child(wall)


## The far sheet's own height at a place (its flats between its points, not the true shape).
static func far_height(x: float, z: float) -> float:
	var ox: float = 6.0 - FAR_R
	var oz: float = 70.0 - FAR_R
	var i: float = floorf((x - ox) / FAR_M)
	var j: float = floorf((z - oz) / FAR_M)
	var u: float = (x - ox) / FAR_M - i
	var v: float = (z - oz) / FAR_M - j
	var a: float = height(ox + i * FAR_M, oz + j * FAR_M)
	var c: float = height(ox + (i + 1.0) * FAR_M, oz + (j + 1.0) * FAR_M)
	if u > v:
		var b: float = height(ox + (i + 1.0) * FAR_M, oz + j * FAR_M)
		return a + (b - a) * u + (c - b) * v
	var d: float = height(ox + i * FAR_M, oz + (j + 1.0) * FAR_M)
	return a + (d - a) * v + (c - d) * u


## The smile (docs/MAP4_FERNFLUG.md 9.2): a glowing crack across the mountain to the north, laid on its slope where the
## eye of somebody at the rim's marker finds it.
func _smile() -> void:
	var eye: Vector3 = Vector3(0, 3.0, 104.0)
	var lines: Array = []
	for i: int in 73:
		var u: float = -1.0 + i / 36.0
		var az: float = u * 0.29
		var el: float = 0.168 - 0.085 * (1.0 - u * u) + sin(i * 2.3) * 0.0022 + sin(i * 0.9 + 1.0) * 0.003
		var thick: float = (0.005 + 0.0125 * (1.0 - u * u)) * (0.75 + 0.35 * absf(sin(i * 1.7)))
		var row: Array = []
		for e: float in [el + thick, el - thick]:
			var dir: Vector3 = Vector3(sin(az) * cos(e), sin(e), cos(az) * cos(e))
			var hit: Vector3 = Vector3.ZERO
			var d: float = 90.0
			while d < 440.0:
				var p: Vector3 = eye + dir * d
				if far_height(p.x, p.z) > p.y:
					hit = p - dir * 2.2
					break
				d += 1.5
			row.append(hit)
		lines.append(row)
	for layer: Array in [["glow_violet", 0.0, 1.0], ["glow_warm", -0.4, 0.22]]:
		var st: SurfaceTool = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var any: bool = false
		for i: int in lines.size() - 1:
			var q: Array = [lines[i][0], lines[i][1], lines[i + 1][1], lines[i + 1][0]]
			if q.has(Vector3.ZERO):
				continue
			var k: float = float(layer[2])
			var m0: Vector3 = ((q[0] as Vector3) + (q[1] as Vector3)) * 0.5
			var m1: Vector3 = ((q[2] as Vector3) + (q[3] as Vector3)) * 0.5
			var to: Vector3 = (eye - m0).normalized() * -float(layer[1])
			q = [m0.lerp(q[0], k) + to, m0.lerp(q[1], k) + to, m1.lerp(q[2], k) + to, m1.lerp(q[3], k) + to]
			for t: int in [0, 1, 2, 0, 2, 3]:
				st.set_normal(Vector3.FORWARD)
				st.add_vertex(q[t])
			any = true
		if any:
			var mat: StandardMaterial3D = MoonKit.mat(str(layer[0])).duplicate() as StandardMaterial3D
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			_add("Smile", st.commit(), mat, false)
	var lamp: OmniLight3D = map.get_node_or_null("Lamp_C_Smile") as OmniLight3D
	if lamp != null and lines[36][0] != Vector3.ZERO:
		lamp.global_position = (lines[36][0] as Vector3) + Vector3(0, 9, -14)


func _add(n: String, mesh: Mesh, mat: Material, shadow: bool) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = n
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


static func ground_material() -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.resource_name = "moon_regolith"
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color(0.93, 0.965, 1.04)
	m.albedo_texture = load("res://assets/third_party/polyhaven/moon-dusted-01/textures/moon_dusted_01_albedo.png") as Texture2D
	m.normal_enabled = true
	m.normal_texture = load("res://assets/third_party/polyhaven/moon-dusted-01/textures/moon_dusted_01_normal.png") as Texture2D
	m.normal_scale = 1.5
	m.roughness = 1.0
	m.metallic_specular = 0.12
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * 0.31
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


## How bright the dust is at a place: fresh throw-out round the young craters, dark floors, boot tracks, broad patches.
static func shade(x: float, z: float, near: bool) -> float:
	var v: float = 0.76 + _roll.get_noise_2d(x * 0.45 + 90.0, z * 0.45 - 40.0) * 0.2 + _roll.get_noise_2d(x * 4.0, z * 4.0) * 0.07
	for c: Array in CRATERS:
		var dx: float = x - float(c[0])
		var dz: float = z - float(c[1])
		var r: float = float(c[2])
		var d2: float = dx * dx + dz * dz
		if d2 > r * r * 6.0:
			continue
		var t: float = sqrt(d2) / r
		v += 0.13 * exp(-pow((t - 1.05) / 0.3, 2.0)) - (0.1 * (1.0 - t) if t < 1.0 else 0.0)
		if t > 1.1:
			v += 0.08 * maxf(0.0, sin(atan2(dz, dx) * 9.0 + r)) * (1.0 - smoothstep(1.1, 2.3, t))
	if near:
		var best: float = track_distance(Vector2(x, z))
		v -= 0.2 * (1.0 - smoothstep(0.9, 2.3, best + _roll.get_noise_2d(x * 5.0, z * 5.0) * 0.8))
	return clampf(v, 0.32, 1.0)


static func track_distance(p: Vector2) -> float:
	var best: float = 99.0
	for line: Array in TRACKS:
		for i: int in line.size() - 1:
			var a: Vector2 = Vector2(line[i][0], line[i][1])
			var b: Vector2 = Vector2(line[i + 1][0], line[i + 1][1])
			best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)))
	return best


## A sheet of ground over `area`, a vertex every `step` metres; `hole` (the base) is left out.
func _sheet(area: Rect2, step: float, hole: Rect2, near: bool) -> ArrayMesh:
	var nx: int = int(area.size.x / step) + 1
	var nz: int = int(area.size.y / step) + 1
	var hs: PackedFloat32Array = PackedFloat32Array()
	hs.resize((nx + 2) * (nz + 2))
	for j: int in nz + 2:
		for i: int in nx + 2:
			hs[j * (nx + 2) + i] = height(area.position.x + (i - 1) * step, area.position.y + (j - 1) * step)
	var verts: PackedVector3Array = PackedVector3Array()
	var norms: PackedVector3Array = PackedVector3Array()
	var cols: PackedColorArray = PackedColorArray()
	verts.resize(nx * nz)
	norms.resize(nx * nz)
	cols.resize(nx * nz)
	for j: int in nz:
		for i: int in nx:
			var k: int = (j + 1) * (nx + 2) + i + 1
			var x: float = area.position.x + i * step
			var z: float = area.position.y + j * step
			var n: int = j * nx + i
			# (the middle sheet dips under the fine one where they overlap)
			var y: float = hs[k] - (0.0 if near or not NEAR.grow(-step * 1.2).has_point(Vector2(x, z)) else 1.6)
			verts[n] = Vector3(x, y, z)
			norms[n] = Vector3(hs[k - 1] - hs[k + 1], 2.0 * step, hs[k - nx - 2] - hs[k + nx + 2]).normalized()
			var s: float = shade(x, z, near)
			cols[n] = Color(s, s, s)
	var idx: PackedInt32Array = PackedInt32Array()
	for j: int in nz - 1:
		for i: int in nx - 1:
			if hole.has_area() and hole.has_point(Vector2(area.position.x + (i + 0.5) * step, area.position.y + (j + 0.5) * step)):
				continue
			var a: int = j * nx + i
			if (i + j) % 2 == 0:
				idx.append_array([a, a + 1, a + nx + 1, a, a + nx + 1, a + nx])
			else:
				idx.append_array([a, a + 1, a + nx, a + 1, a + nx + 1, a + nx])
	return _mesh(verts, norms, cols, idx)


## The country round about, out to the mountains.
func _far_sheet() -> ArrayMesh:
	var n: int = int(FAR_R * 2.0 / FAR_M) + 1
	var o: Vector2 = Vector2(6.0 - FAR_R, 70.0 - FAR_R)
	var verts: PackedVector3Array = PackedVector3Array()
	var cols: PackedColorArray = PackedColorArray()
	verts.resize(n * n)
	cols.resize(n * n)
	for j: int in n:
		for i: int in n:
			var x: float = o.x + i * FAR_M
			var z: float = o.y + j * FAR_M
			var under: bool = NEAR.grow(-FAR_M * 1.1).has_point(Vector2(x, z)) or MID.grow(-FAR_M * 1.1).has_point(Vector2(x, z))
			verts[j * n + i] = Vector3(x, height(x, z) - (3.0 if under else 0.0), z)
			var s: float = shade(x, z, false)
			cols[j * n + i] = Color(s, s, s)
	var norms: PackedVector3Array = PackedVector3Array()
	norms.resize(n * n)
	for j: int in n:
		for i: int in n:
			var l: int = j * n + maxi(0, i - 1)
			var r: int = j * n + mini(n - 1, i + 1)
			var u: int = maxi(0, j - 1) * n + i
			var d: int = mini(n - 1, j + 1) * n + i
			norms[j * n + i] = Vector3(verts[l].y - verts[r].y, 2.0 * FAR_M, verts[u].y - verts[d].y).normalized()
	var idx: PackedInt32Array = PackedInt32Array()
	for j: int in n - 1:
		for i: int in n - 1:
			var c: Vector2 = Vector2(o.x + (i + 0.5) * FAR_M, o.y + (j + 0.5) * FAR_M)
			if NEAR.grow(-FAR_M).has_point(c) or MID.grow(-FAR_M).has_point(c) or c.distance_to(Vector2(6, 70)) > FAR_R:
				continue
			var a: int = j * n + i
			idx.append_array([a, a + 1, a + n + 1, a, a + n + 1, a + n])
	return _mesh(verts, norms, cols, idx)


static func _mesh(verts: PackedVector3Array, norms: PackedVector3Array, cols: PackedColorArray, idx: PackedInt32Array) -> ArrayMesh:
	var a: Array = []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = verts
	a[Mesh.ARRAY_NORMAL] = norms
	a[Mesh.ARRAY_COLOR] = cols
	a[Mesh.ARRAY_INDEX] = idx
	var m: ArrayMesh = ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return m


# ---------------------------------------------------------------- rocks

## A rock: a ball pushed about by noise and cut flat here and there.
static func rock_mesh(seed_: int, fine: bool) -> ArrayMesh:
	var sm: SphereMesh = SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 16 if fine else 9
	sm.rings = 9 if fine else 5
	var arr: Array = sm.get_mesh_arrays()
	var n: FastNoiseLite = FastNoiseLite.new()
	n.seed = seed_
	n.frequency = 1.15
	n.fractal_octaves = 3
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_
	var cuts: Array = []
	for i: int in 7:
		cuts.append([Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.5, 1), rng.randf_range(-1, 1)).normalized(), rng.randf_range(0.3, 0.42)])
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	for i: int in v.size():
		var p: Vector3 = v[i]
		p *= 1.0 + n.get_noise_3dv(p * 2.2) * 0.5
		for c: Array in cuts:
			var over: float = p.dot(c[0]) - float(c[1])
			if over > 0.0:
				p -= (c[0] as Vector3) * over * 0.88
		p.y *= 0.8
		v[i] = p
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var norm: PackedVector3Array = PackedVector3Array()
	norm.resize(v.size())
	var sum: Dictionary = {}   # (the ball's seam and poles are several points in one place)
	for t: int in idx.size() / 3:
		var a: Vector3 = v[idx[t * 3]]
		var f: Vector3 = (v[idx[t * 3 + 2]] - a).cross(v[idx[t * 3 + 1]] - a)
		for k: int in 3:
			var key: Vector3 = v[idx[t * 3 + k]].snapped(Vector3.ONE * 0.001)
			sum[key] = (sum.get(key, Vector3.ZERO) as Vector3) + f
	for i: int in v.size():
		norm[i] = (sum.get(v[i].snapped(Vector3.ONE * 0.001), v[i]) as Vector3).normalized()
	var out: Array = []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = v
	out[Mesh.ARRAY_NORMAL] = norm
	out[Mesh.ARRAY_INDEX] = idx
	var m: ArrayMesh = ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	return m


static func rock_material() -> StandardMaterial3D:
	var m: StandardMaterial3D = ground_material()
	m.resource_name = "moon_rock"
	m.vertex_color_use_as_albedo = false
	m.albedo_color = Color(0.56, 0.585, 0.63)
	m.uv1_world_triplanar = false
	m.uv1_scale = Vector3.ONE * 0.9
	m.normal_scale = 2.0
	return m


## True where a rock may lie: clear of what stands on the plain, the tracks and the level places.
static func free_ground(x: float, z: float, r: float) -> bool:
	height(x, z)
	for l: Array in _flat:
		if absf(x - float(l[0])) < float(l[2]) + r + 1.0 and absf(z - float(l[1])) < float(l[3]) + r + 1.0:
			return false
	if x < -60.0 and x > -146.0 and rille(x, z) > 0.0:
		return false
	for s: Array in MoonPlaces.SPAWNS:   # (a rock on the spot the dead rise from is a rock they rise inside)
		if Vector2(x - float(s[0]), z - float(s[1])).length() < r + 2.6:
			return false
	return track_distance(Vector2(x, z)) > r + 1.8 and Vector2(x - 34.0, z - 131.0).length() > r + 9.0 \
			and Vector2(x - 82.0, z - 160.0).length() > r + 14.0   # (the drill, the ice works)


func _rocks() -> void:
	var mat: StandardMaterial3D = rock_material()
	var big: Array[ArrayMesh] = [rock_mesh(11, true), rock_mesh(23, true), rock_mesh(37, true), rock_mesh(58, true)]
	var small: Array[ArrayMesh] = [rock_mesh(71, false), rock_mesh(83, false), rock_mesh(97, false)]
	# --- the boulders one takes cover behind
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "Boulders"
	body.collision_layer = 1
	body.collision_mask = 0
	body.set_meta("surface", "stone")
	add_child(body)
	var xfs: Array = [[], [], [], []]
	var placed: Array = []
	var tries: int = 0
	while placed.size() < 62 and tries < 1500:
		tries += 1
		var r: float = _rng.randf_range(1.0, 2.9) if placed.size() > 8 else _rng.randf_range(2.6, 3.8)
		var x: float = _rng.randf_range(PLAY.position.x + 4.0, PLAY.end.x - 4.0)
		var z: float = _rng.randf_range(70.0, PLAY.end.y - 4.0)
		var ok: bool = free_ground(x, z, r)
		for q: Vector3 in placed:
			ok = ok and Vector2(x - q.x, z - q.z).length() > r + q.y + 5.0
		if not ok:
			continue
		placed.append(Vector3(x, r, z))
		var k: int = _rng.randi_range(0, 3)
		var b: Basis = Basis(Vector3.UP, _rng.randf_range(0, TAU)) * Basis(Vector3.RIGHT, _rng.randf_range(-0.3, 0.3)) * Basis.from_scale(Vector3(r * 2.1, r * _rng.randf_range(1.5, 2.2), r * _rng.randf_range(1.7, 2.3)))
		var xf: Transform3D = Transform3D(b, on(x, z, r * 0.38))
		(xfs[k] as Array).append(xf)
		var cs: CollisionShape3D = CollisionShape3D.new()
		var hull: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
		var pts: PackedVector3Array = PackedVector3Array()
		for v: Vector3 in (big[k].surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array):
			pts.append(b * v)
		hull.points = pts
		cs.shape = hull
		cs.position = xf.origin
		body.add_child(cs)
		blocks.append([x, z, r * 0.95, r * 0.95])
	for k: int in 4:
		_scatter("Boulders%d" % k, big[k], mat, xfs[k], 0.0)
	# --- stones: thickest round the young craters, never in the way
	var quads: Dictionary = {}
	for i: int in 1900:
		var x: float
		var z: float
		if i < 900:
			var c: Array = CRATERS[_rng.randi_range(25, 29) if i % 5 == 0 else _rng.randi_range(0, 15)]
			var a: float = _rng.randf_range(0, TAU)
			var d: float = float(c[2]) * _rng.randf_range(0.85, 2.2)
			x = float(c[0]) + cos(a) * d
			z = float(c[1]) + sin(a) * d
		else:
			x = _rng.randf_range(NEAR.position.x, NEAR.end.x)
			z = _rng.randf_range(62.0, NEAR.end.y)
		var s: float = pow(_rng.randf(), 3.0) * 0.8 + 0.1
		if z < 62.5 or not free_ground(x, z, s - 1.4):
			continue
		var b: Basis = Basis(Vector3.UP, _rng.randf_range(0, TAU)) * Basis.from_scale(Vector3(s, s * _rng.randf_range(0.6, 1.0), s * _rng.randf_range(0.7, 1.3)))
		var key: Vector3i = Vector3i(int(x / 50.0) + 9, int(z / 50.0), i % 3)
		if not quads.has(key):
			quads[key] = []
		(quads[key] as Array).append(Transform3D(b, on(x, z, s * 0.18)))
	for key: Vector3i in quads:
		_scatter("Stones_%d_%d_%d" % [key.x, key.y, key.z], small[key.z], mat, quads[key], 85.0)
	# --- broken ground on the rim, and what fell from it
	var rim: Array = [[], [], [], []]
	for i: int in 330:
		var x: float
		var z: float
		match i % 5:
			0:
				x = PLAY.position.x - _rng.randf_range(2.0, 20.0)
				z = _rng.randf_range(62.0, 190.0)
			1:
				x = PLAY.end.x + _rng.randf_range(2.0, 20.0)
				z = _rng.randf_range(62.0, 190.0)
			2, 3:
				x = _rng.randf_range(PLAY.position.x - 10.0, 104.0)
				z = PLAY.end.y + _rng.randf_range(2.0, 20.0)
			_:
				x = _rng.randf_range(PLAY.position.x - 10.0, FRONT_W - 6.0) if _rng.randf() < 0.5 else _rng.randf_range(FRONT_E + 6.0, 104.0)
				z = _rng.randf_range(47.0, 60.0)
		var s: float = _rng.randf_range(1.4, 7.0) * _rng.randf_range(0.5, 1.0)
		var b: Basis = Basis(Vector3.UP, _rng.randf_range(0, TAU)) * Basis(Vector3.RIGHT, _rng.randf_range(-0.5, 0.5)) * Basis.from_scale(Vector3(s, s * _rng.randf_range(0.7, 1.4), s * _rng.randf_range(0.8, 1.3)))
		(rim[_rng.randi_range(0, 3)] as Array).append(Transform3D(b, on(x, z, s * 0.15)))
	for k: int in 4:
		_scatter("Rim%d" % k, big[k], mat, rim[k], 0.0)


func _scatter(n: String, mesh: Mesh, mat: Material, xfs: Array, gone: float) -> void:
	if xfs.is_empty():
		return
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for i: int in xfs.size():
		mm.set_instance_transform(i, xfs[i])
	var mi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mi.name = n
	mi.multimesh = mm
	mi.material_override = mat
	if gone > 0.0:
		mi.visibility_range_end = gone
		mi.visibility_range_end_margin = 8.0
	add_child(mi)


# ---------------------------------------------------------------- the walk mesh

## The yard's own region gets a lattice over the new ground: CELL metres a tile, none too steep, none under what
## stands in the way (`blocks`, which MoonPlaces adds to). After everything is placed. Returns the tiles laid.
func walk() -> int:
	var region: NavigationRegion3D = null
	for n: Node in map.get_node("Navigation").get_children():
		if String(n.name).begins_with("Nav_C_YARD"):
			region = n as NavigationRegion3D
			break
	if region == null:
		return 0
	var x0: float = PLAY.position.x + 1.0
	var z0: float = 60.25
	var nx: int = int((PLAY.size.x - 2.0) / CELL) + 1
	var nz: int = int((PLAY.end.y - 1.0 - z0) / CELL) + 1
	var verts: PackedVector3Array = PackedVector3Array()
	for j: int in nz:
		for i: int in nx:
			var x: float = x0 + i * CELL
			var z: float = z0 + j * CELL
			verts.append(Vector3(x, height(x, z) + 0.25, z))
	var nav: NavigationMesh = region.navigation_mesh.duplicate() as NavigationMesh
	nav.clear_polygons()
	nav.vertices = verts
	var made: int = 0
	for j: int in nz - 1:
		for i: int in nx - 1:
			var c: Vector2 = Vector2(x0 + (i + 0.5) * CELL, z0 + (j + 0.5) * CELL)
			if outside(c.x, c.y) > 0.0 or normal(c.x, c.y).y < 0.74:
				continue
			var free: bool = true
			for b: Array in blocks:
				if absf(c.x - float(b[0])) < float(b[2]) + 0.85 and absf(c.y - float(b[1])) < float(b[3]) + 0.85:
					free = false
					break
			if not free:
				continue
			var a: int = j * nx + i
			nav.add_polygon(PackedInt32Array([a, a + 1, a + nx + 1, a + nx]))
			made += 1
	region.navigation_mesh = nav
	return made
