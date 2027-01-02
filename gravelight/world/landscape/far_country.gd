class_name FarCountry
extends Node3D
## T-334 (UPDATE 23 §4): the country beyond Map 0's mountains, for the view from the air. From the ground the
## Landscape ends at its outer ridge band (~346 m from the centre, behind the fog); a jet 900 m out and 700 m up sees
## past it, so FlightView shows this while a flight camera looks (hidden otherwise: the ground game draws exactly what
## it drew before). Everything is built from LandscapeTerrain's pure functions at the first flight:
##   FarLand        the polar lattice of LandscapeTerrain.far_height (upland, the far range, the roads running on, a
##                  frozen lake, the woods as a darker tone), in the far_land material and the capped far fog
##   FarCards*      impostor pines on the woods out to cards_max_r, by compass sector
##   Villages       a handful of hamlets with a church tower each, the far solid material, one merged mesh
##   TownRuins      the burning town behind the eastern ridge, whose fires (Landscape.town_fires) the ground only sees
##                  peeking over the crest: roofless houses under them (FlightView sets the fires on the roofs)
## Nothing here collides and the navmesh never sees it; the jet's ground is LandscapeTerrain.ground_height, the same
## lattice. Meta "flight_ground" marks the meshes the census's edge rays may land on.

const GROUND_META: StringName = &"flight_ground"
## [bearing, radius, houses, church, burning]
const VILLAGES: Array = [[22.0, 640.0, 10, true, false], [150.0, 900.0, 8, true, false], [252.0, 760.0, 9, false, false],
	[332.0, 1150.0, 12, true, false], [104.0, 1480.0, 11, true, true], [196.0, 1320.0, 7, true, false]]
const TOWN_R: Vector2 = Vector2(334.0, 410.0)
const TOWN_HOUSES: int = 16

var land: Landscape
var fire_spots: Array[Vector3] = []   # roof tops in the burning town (FlightView seats the fires there)
var build_ms: int = 0


## Everything that costs time, as plain arrays and transforms (no node, no server call): {far, skirts, villages:
## surface arrays; cards: [sector arrays of Transform3D]; fire_spots; cloud_images; ms}. All at once (tests, a flight
## that starts before the Builder is done).
static func prepare(cfg: Dictionary = {}) -> Dictionary:
	var b: Builder = Builder.new(cfg)
	b.step(1 << 62)
	return b.data


## T-385: the Builder's two jobs that are one call each and longer than a frame (the ridge skirts ~17 ms, the clouds'
## noise images ~26 ms: hitch_probe saw both as 17 and 29 ms frames ~5 s into Map 0) are made at map load instead
## (HitchWarm, behind the loading screen); the Builder takes them from here. Neither depends on the map.
static var _early: Dictionary = {}


static func prepare_long_jobs() -> void:
	if not _early.has("skirts"):
		_early["skirts"] = _skirt_arrays()
	if not _early.has("cloud_images"):
		_early["cloud_images"] = FlightClouds.make_images()


static func _take_early(key: String) -> Variant:
	var v: Variant = _early[key]
	_early.erase(key)
	return v


## The same work cut into small pieces so FlightView can do it a few milliseconds a frame after the map has loaded
## (~0.7 s in all: no stall at the first take-off, no worker thread). step(budget_us) returns true when done; `data`
## is then prepare()'s result.
class Builder extends RefCounted:
	var cfg: Dictionary = {}
	var data: Dictionary = {}
	var spent_us: int = 0
	var _jobs: Array[Callable] = []
	var _pos: PackedVector3Array = PackedVector3Array()
	var _col: PackedColorArray = PackedColorArray()
	var _nrm: PackedVector3Array = PackedVector3Array()
	var _s: int = 0
	var _n: int = 0
	var _ring: int = 1
	var _tree: int = 0
	var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
	var _cards: Array[Transform3D] = []
	var _vst: SurfaceTool = SurfaceTool.new()
	var _vrng: RandomNumberGenerator = RandomNumberGenerator.new()
	var _vi: int = 0
	var _spots: Array[Vector3] = []

	func _init(c: Dictionary) -> void:
		cfg = c
		_pos.resize((LandscapeTerrain.FAR_RINGS + 1) * (LandscapeTerrain.FAR_SEGS + 1))
		_col.resize(_pos.size())
		_nrm.resize(_pos.size())
		_rng.seed = 31
		_vrng.seed = 1939
		_vst.begin(Mesh.PRIMITIVE_TRIANGLES)
		_jobs = [_job_far, _job_normals, _job_skirts, _job_cards, _job_villages, _job_clouds]

	func done() -> bool:
		return _jobs.is_empty()

	func step(budget_us: int) -> bool:
		var t0: int = Time.get_ticks_usec()
		while not _jobs.is_empty():
			if bool(_jobs[0].call()):
				_jobs.pop_front()
			if Time.get_ticks_usec() - t0 >= budget_us:
				break
		spent_us += Time.get_ticks_usec() - t0
		if _jobs.is_empty():
			data["ms"] = spent_us / 1000
		return _jobs.is_empty()

	func _job_far() -> bool:   # one bearing column a call
		LandscapeTerrain.far_column(_s, _pos, _col)
		_s += 1
		return _s > LandscapeTerrain.FAR_SEGS

	func _job_normals() -> bool:   # 250 vertices a call (T-638: 2,000 were 7 to 10 ms, past any budget)
		var to: int = mini(_n + 250, _pos.size())
		LandscapeTerrain.far_normals(_pos, _nrm, _n, to)
		_n = to
		if _n < _pos.size():
			return false
		data["far"] = LandscapeTerrain.far_arrays(_pos, _col, _nrm)
		return true

	func _job_skirts() -> bool:
		data["skirts"] = FarCountry._take_early("skirts") if FarCountry._early.has("skirts") else FarCountry._skirt_arrays()
		return true

	func _job_cards() -> bool:   # 40 trees of a ring a call (T-638: a whole ring was 7 to 9 ms)
		if _ring < LandscapeTerrain.FAR_RINGS and LandscapeTerrain.far_ring_r(_ring) < float(cfg.get("cards_max_r", 1500.0)):
			_tree = LandscapeTerrain.far_forest_part(_ring, _tree, 40, _rng, _cards)
			if _tree == 0:
				_ring += 1
			return false
		data["cards"] = FarCountry._card_sectors(_cards)
		return true

	func _job_villages() -> bool:   # one village a call, then the burning town
		if _vi < VILLAGES.size():
			FarCountry._village(_vst, VILLAGES[_vi], _vrng, _spots)
			_vi += 1
			return false
		FarCountry._town(_vst, _vrng, _spots)
		_vst.generate_normals()
		data["villages"] = _vst.commit_to_arrays()
		data["fire_spots"] = _spots
		return true

	func _job_clouds() -> bool:
		data["cloud_images"] = FarCountry._take_early("cloud_images") if FarCountry._early.has("cloud_images") else FlightClouds.make_images()
		return true


## The far country's nodes under the Landscape `l` (hidden: FlightView shows it), from `prepared` (prepare()'s
## result; made here and now when it is empty).
static func build_for(l: Landscape, cfg: Dictionary = {}, prepared: Dictionary = {}) -> FarCountry:
	var t0: int = Time.get_ticks_msec()
	var data: Dictionary = prepared if not prepared.is_empty() else prepare(cfg)
	var fc: FarCountry = FarCountry.new()
	fc.name = "FarCountry"
	fc.land = l
	fc.visible = false
	l.add_child(fc)
	var land_mat: ShaderMaterial = l._far_mat("far_land.gdshader", {"fog_max": 0.84, "fog_k": 0.022, "noise_scale": 0.014})
	fc._mesh("FarLand", data["far"], land_mat, true)
	fc._mesh("RidgeSkirts", data["skirts"], land_mat, true)
	fc._cards(data["cards"], l._far_mat("impostor_pine.gdshader"))
	fc._mesh("Villages", data["villages"], l._far_mat("far_solid.gdshader"), false)
	fc.fire_spots = data["fire_spots"]
	fc.build_ms = Time.get_ticks_msec() - t0
	print("[FarCountry] %d ms to make the nodes (%d ms of maths%s), %d fire spots" % [fc.build_ms, int(data.get("ms", 0)),
		" spread over frames" if not prepared.is_empty() else " now", fc.fire_spots.size()])
	return fc


func _mesh(nm: String, arrays: Array, mat: Material, ground: bool) -> void:
	var am: ArrayMesh = ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = nm
	mi.mesh = am
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if ground:
		mi.set_meta(GROUND_META, true)
	add_child(mi)


## The ridge bands end in a lip on their outer side (from the ground nobody sees behind them): seen from out past
## the mountains a low eye looked under band A's lip, past band B, into nothing (the census's edge rays found it).
## A skirt hangs from each band's outer edge down under what lies beyond it (band B, the far country).
static func _skirt_arrays() -> Array:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(Color(0.0, 0.0, 0.0, 1.0))   # (no road, ice or wood: rock and snow by the slope)
	var n: int = LandscapeTerrain.RIDGE_SEGS
	for band: int in 2:
		var prof: Array = LandscapeTerrain.ridge_profile(band)
		var last: Array = prof[prof.size() - 1]
		var rad: float = float(last[0])
		var tops: Array[Vector3] = []
		var bots: Array[Vector3] = []
		for s: int in n + 1:
			var b: float = 360.0 * float(s) / float(n)
			var p: Vector3 = LandscapeTerrain.at_bearing(b, rad)
			var top: float = LandscapeTerrain._ridge_y(band, prof.size() - 1, float(last[1]), LandscapeTerrain.ridge_crest(band, b), p)
			var below: float = LandscapeTerrain.ridge_surface(1, p.x, p.z) if band == 0 else LandscapeTerrain.far_surface(p.x, p.z)
			if not is_finite(below):
				below = top - 6.0
			tops.append(Vector3(p.x, top, p.z))
			bots.append(Vector3(p.x, minf(below, top) - 3.0, p.z))
		for s2: int in n:
			# facing outward (seen from beyond the band): clockwise from outside
			_quad(st, bots[s2 + 1], tops[s2 + 1], tops[s2], bots[s2])
	st.generate_normals()
	return st.commit_to_arrays()


static func _card_sectors(xfs: Array[Transform3D]) -> Array:
	var sectors: int = 8
	var by: Array = []
	for s: int in sectors:
		by.append([] as Array[Transform3D])
	for xf: Transform3D in xfs:
		var sec: int = int(LandscapeTerrain.bearing(xf.origin.x, xf.origin.z) / (360.0 / sectors)) % sectors
		(by[sec] as Array[Transform3D]).append(xf)
	return by


func _cards(by: Array, mat: Material) -> void:
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(1, 1)
	for s2: int in by.size():
		var list: Array[Transform3D] = by[s2]
		if list.is_empty():
			continue
		var mm: MultiMesh = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = quad
		mm.instance_count = list.size()
		for i: int in list.size():
			mm.set_instance_transform(i, list[i])
		var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
		mmi.name = "FarCards%d" % s2
		mmi.multimesh = mm
		mmi.material_override = mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.custom_aabb = mm.get_aabb().grow(30.0)
		add_child(mmi)


## One hamlet (VILLAGES row `v`) into the merged mesh; a burning one adds fire spots.
static func _village(st: SurfaceTool, v: Array, rng: RandomNumberGenerator, fire_spots: Array[Vector3]) -> void:
	var c: Vector3 = LandscapeTerrain.at_bearing(float(v[0]), float(v[1]))
	for i: int in int(v[2]):
		var a: float = rng.randf() * TAU
		var rr: float = sqrt(rng.randf()) * (28.0 + float(v[2]) * 3.0)
		var p: Vector3 = c + Vector3(cos(a), 0.0, sin(a)) * rr
		if LandscapeTerrain.far_road_distance(p.x, p.z) < 7.0:
			p += Vector3(cos(a), 0.0, sin(a)) * 9.0
		_house(st, p, rng, true)
	if bool(v[3]):
		_church(st, c + Vector3(rng.randf_range(-8, 8), 0.0, rng.randf_range(-8, 8)), rng.randf() * TAU)
	if bool(v[4]):
		for k: int in 4:
			fire_spots.append(c + Vector3(rng.randf_range(-30, 30), 0.0, rng.randf_range(-30, 30)))


## The burning town behind the eastern ridge: roofless shells, a few still standing; every other one burns.
static func _town(st: SurfaceTool, rng: RandomNumberGenerator, fire_spots: Array[Vector3]) -> void:
	for i2: int in TOWN_HOUSES:
		var b: float = Landscape.TOWN_BEARING + rng.randf_range(-6.5, 6.5)
		var p2: Vector3 = LandscapeTerrain.at_bearing(b, rng.randf_range(TOWN_R.x, TOWN_R.y))
		var top: Vector3 = _house(st, p2, rng, rng.randf() < 0.3)
		if i2 % 2 == 0:
			fire_spots.append(top)


## One house (walls, and a gable roof when `roofed`) set into the ground at `p`. Returns the top of its walls' middle.
static func _house(st: SurfaceTool, p: Vector3, rng: RandomNumberGenerator, roofed: bool) -> Vector3:
	var w: float = rng.randf_range(6.0, 11.0)
	var d: float = rng.randf_range(5.0, 8.0)
	var h: float = rng.randf_range(3.5, 5.5)
	var yaw: float = rng.randf() * TAU
	var b: Basis = Basis(Vector3.UP, yaw)
	var y: float = INF
	for cx: float in [-0.5, 0.5]:
		for cz: float in [-0.5, 0.5]:
			var q: Vector3 = p + b * Vector3(cx * w, 0.0, cz * d)
			y = minf(y, LandscapeTerrain.ground_height(q.x, q.z))
	var base: Vector3 = Vector3(p.x, y - 0.8, p.z)
	_box(st, base, b, Vector3(w, h + 0.8, d))
	if roofed:
		_gable(st, base + Vector3.UP * (h + 0.8), b, w + 0.6, d + 0.6, rng.randf_range(2.4, 3.6))
	return base + Vector3.UP * (h + 0.8)


static func _church(st: SurfaceTool, p: Vector3, yaw: float) -> void:
	var b: Basis = Basis(Vector3.UP, yaw)
	var y: float = LandscapeTerrain.ground_height(p.x, p.z)
	var base: Vector3 = Vector3(p.x, y - 1.0, p.z)
	_box(st, base, b, Vector3(16.0, 10.0, 9.0))
	_gable(st, base + Vector3.UP * 10.0, b, 16.6, 9.6, 5.0)
	var tw: Vector3 = base + b * Vector3(-10.5, 0.0, 0.0)
	_box(st, tw, b, Vector3(5.5, 24.0, 5.5))
	_gable(st, tw + Vector3.UP * 24.0, b, 6.0, 6.0, 6.5)


## A box `size` (x along the basis, y up, z) standing on `base` (the middle of its floor).
static func _box(st: SurfaceTool, base: Vector3, b: Basis, size: Vector3) -> void:
	var hx: float = size.x * 0.5
	var hz: float = size.z * 0.5
	var c: Array[Vector3] = []
	for yy: float in [0.0, size.y]:
		for k: Vector2 in [Vector2(-hx, -hz), Vector2(hx, -hz), Vector2(hx, hz), Vector2(-hx, hz)]:
			c.append(base + b * Vector3(k.x, yy, k.y))
	for i: int in 4:
		var j: int = (i + 1) % 4
		_quad(st, c[i], c[j], c[j + 4], c[i + 4])
	_quad(st, c[4], c[5], c[6], c[7])   # the top (under the roof, or the open shell's floor of snow)


## A gable roof over a `w` x `d` footprint whose eaves are at `base`, the ridge `rise` higher along the basis x.
static func _gable(st: SurfaceTool, base: Vector3, b: Basis, w: float, d: float, rise: float) -> void:
	var hx: float = w * 0.5
	var hz: float = d * 0.5
	var e0: Vector3 = base + b * Vector3(-hx, 0.0, -hz)
	var e1: Vector3 = base + b * Vector3(hx, 0.0, -hz)
	var e2: Vector3 = base + b * Vector3(hx, 0.0, hz)
	var e3: Vector3 = base + b * Vector3(-hx, 0.0, hz)
	var r0: Vector3 = base + b * Vector3(-hx, rise, 0.0)
	var r1: Vector3 = base + b * Vector3(hx, rise, 0.0)
	_quad(st, e1, r1, r0, e0)
	_quad(st, e3, r0, r1, e2)
	_tri(st, e2, r1, e1)
	_tri(st, e0, r0, e3)


## Clockwise seen from outside (Godot's front faces).
static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	_tri(st, a, b, c)
	_tri(st, a, c, d)


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)
