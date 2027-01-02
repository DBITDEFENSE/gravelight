class_name LandscapeTerrain
extends RefCounted
## The land beyond Map 0's play space (Update 02 section 7, DECISIONS T-052): one height function and the mesh
## builders for its three depth layers. Everything here is pure maths and deterministic, so the Landscape node can
## rebuild the same world at load time (nothing is baked into map00.tscn) and the unit tests can probe it.
##
##   near  r < NEAR_R   : the snow slab's surroundings, a low swell that crests about 110 m out (built-in fog,
##                        the slab's own "snow" material, so the seam at the slab edge is invisible)
##   mid   NEAR_R..300  : a valley behind that crest, then rolling hills with the pine forest (custom fog)
##   far   290..345     : two ridge bands of mountain silhouettes, tallest to the south-west (custom fog)
##
## Frame as in gen_map00.gd: +X east, +Z south. Distances are measured from CENTER (the middle of the inn plot).
## The camera's far plane is 400 m, so nothing here is further than ~345 m from CENTER.

const DEFAULT_CENTER: Vector2 = Vector2(12.0, 20.0)
const FrontRelief := preload("res://gravelight/world/landscape/front_relief.gd")
static var front: FrontRelief
## Where bearings and radii are measured from. Map 0's plot by default; Kaltenbrunn's landscape (U10 section 5, T-161)
## moves it to its own yard with use_profile() and the next Landscape.build() on Map 0 puts it back (reset_profile()).
static var CENTER: Vector2 = DEFAULT_CENTER
## Optional replacements for height(x, z) and ridge_crest(band, bearing): Callables, invalid = Map 0's own.
static var height_fn: Callable = Callable()
static var crest_fn: Callable = Callable()
## The collision slab (gen_map00 build_geometry "Ground*"): the terrain starts at its edges at height 0.
const SLAB_MIN: Vector2 = Vector2(-45.0, -40.0)
const SLAB_MAX: Vector2 = Vector2(70.0, 75.0)
## T-276: more flat ground beside the slab (Map 0's rocket site east of the grounds, MapRocketGen.ANNEX): the terrain
## has a hole there too and starts at height 0 round its edges. On the 5 m lattice. Cleared by use_profile (another
## map's landscape keeps its own ground), put back by reset_profile.
const DEFAULT_ANNEX: Array[Rect2] = [Rect2(70.0, 10.0, 65.0, 60.0), Rect2(-475.0, -5.0, 430.0, 90.0), Rect2(-10.0, -60.0, 60.0, 20.0), Rect2(-45.0, 75.0, 80.0, 70.0)]   # (T-411: and the churchyard north of the grounds, MapChurchGen.ANNEX; T-295: and the airfield west, MapAirfieldGen.ANNEX; T-364: grown 300 m west for the long runway; T-606: and the town's ground south, TownGround.ANNEX)
static var ANNEX: Array[Rect2] = DEFAULT_ANNEX
## T-364 (UPDATE 27 section 4): the long runway runs west of the old field out through the valley's rim, so the country
## along it is cut down to a trench: no terrain, ridge or far-country vertex stands above strip_cap(). The cap is the
## airfield's flat ground (STRIP_Z, the annex's span in z) west of STRIP_RAMP_X; it rises 1.5 m a metre to the sides
## (STRIP_SIDE_SLOPE) and 0.04 m a metre past the strip's west end STRIP_END_X (STRIP_END_SLOPE, gentler than the 4
## degree glide path of 0.07 the jet comes in on, so the approach from the west clears it), and 2 m a metre east of
## STRIP_RAMP_X so it joins the old country without a step. Map 0 only (a landscape profile switches it off).
const STRIP_Z: Vector2 = Vector2(-5.0, 85.0)
const STRIP_END_X: float = -475.0
const STRIP_RAMP_X: float = -170.0
const STRIP_SIDE_SLOPE: float = 1.5
const STRIP_END_SLOPE: float = 0.04
static var STRIP_ON: bool = true
const CELL: float = 5.0
## Lattice origin, aligned so the slab edges fall on grid lines.
const GRID_MIN: Vector2 = Vector2(-290.0, -280.0)
const GRID_CELLS: int = 120
const NEAR_R: float = 140.0     # quads nearer than this are "near" (built-in fog), the rest "mid"
const GRID_R: float = 300.0     # quads past this are dropped (the ridge bands take over)
const RIDGE_A: Vector3 = Vector3(288.0, 312.0, 322.0)   # inner, crest, outer radius
const RIDGE_B: Vector3 = Vector3(316.0, 336.0, 346.0)

## Road centre lines beyond the slab (2D, x/z). The crossroads (E-W and N-S) and the carters' road south-east.
const ROADS: Array = [
	[Vector2(-300, -4.0), Vector2(-170, -10.0), Vector2(-45, -7.75)],
	[Vector2(70, -7.75), Vector2(160, -12.0), Vector2(300, -26.0)],
	[Vector2(-10.75, -40), Vector2(-12.0, -120.0), Vector2(-26.0, -210.0), Vector2(-20.0, -300.0)],
	[Vector2(-10.75, 75), Vector2(-6.0, 170.0), Vector2(-24.0, 320.0)],
	[Vector2(50.0, 70.0), Vector2(120.0, 98.0), Vector2(210.0, 150.0), Vector2(300.0, 190.0)],
]
## The frozen stream, west to east, under the stone bridge on the north road.
const STREAM: Array = [Vector2(-300, -84), Vector2(-160, -62), Vector2(-60, -66), Vector2(-11.5, -64.0), Vector2(60, -56),
	Vector2(150, -76), Vector2(300, -70)]
const BRIDGE: Vector2 = Vector2(-11.2, -64.0)

## T-334 (UPDATE 23 §4): the far country beyond the mountains, drawn only while a flight camera looks (FarCountry,
## FlightView): a polar lattice from just under the outer ridge band out to FAR_R1 (geometric rings, FAR_SEGS bearings),
## rolling upland that rises off the ridge band's back, low and open to the east as the near hills are, and a far range
## of mountains round FAR_RANGE_R, tallest to the south-west. Nothing collides; the jet takes its height from
## ground_height(), which interpolates the same lattice the mesh is built from.
const FAR_R0: float = 334.0
const FAR_R1: float = 3400.0
const FAR_RINGS: int = 46
const FAR_SEGS: int = 288
const FAR_RANGE_R: float = 2350.0
const FAR_RANGE_W: float = 750.0
const RIDGE_SEGS: int = 360

static var _n_hill: FastNoiseLite
static var _n_near: FastNoiseLite
static var _n_ridge: FastNoiseLite
static var _n_forest: FastNoiseLite
static var _n_far: FastNoiseLite


static func use_profile(center: Vector2, h: Callable, crest: Callable) -> void:
	front = null
	CENTER = center
	height_fn = h
	crest_fn = crest
	ANNEX = []
	STRIP_ON = false


static func reset_profile(cut: FrontRelief = null) -> void:
	front = cut
	CENTER = DEFAULT_CENTER
	height_fn = Callable()
	crest_fn = Callable()
	ANNEX = DEFAULT_ANNEX
	STRIP_ON = true


static func _noises() -> void:
	if _n_hill != null:
		return
	_n_hill = FastNoiseLite.new()
	_n_hill.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_n_hill.seed = 1944
	_n_hill.frequency = 0.0085
	_n_hill.fractal_octaves = 4
	_n_near = FastNoiseLite.new()
	_n_near.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_n_near.seed = 2312
	_n_near.frequency = 0.02
	_n_near.fractal_octaves = 3
	_n_ridge = FastNoiseLite.new()
	_n_ridge.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_n_ridge.seed = 41
	_n_ridge.frequency = 1.0
	_n_ridge.fractal_octaves = 5
	_n_forest = FastNoiseLite.new()
	_n_forest.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_n_forest.seed = 777
	_n_forest.frequency = 0.012
	_n_forest.fractal_octaves = 2
	_n_far = FastNoiseLite.new()
	_n_far.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_n_far.seed = 1945
	_n_far.frequency = 0.0026
	_n_far.fractal_octaves = 4


static func _u(n: FastNoiseLite, x: float, z: float) -> float:
	return n.get_noise_2d(x, z) * 0.5 + 0.5


## T-364: the highest the ground may stand at (x, z) round the long runway (INF where the cap does not reach: east of
## STRIP_RAMP_X + 20, or on a map with its own profile). `drop` lowers it (the far and ridge meshes lie 0.6 m under
## the airfield's floor, the near terrain 0.05 m like its annex hole).
static func strip_cap(x: float, z: float, drop: float = 0.0) -> float:
	# Both approach corridors extend west of the origin in One Front.
	# Apply the lower cap so neither field can obstruct the other.
	var joined := front.cap(x, z) - drop if front != null else INF
	if not STRIP_ON or x > STRIP_RAMP_X + 20.0:
		return joined
	var across: float = maxf(0.0, maxf(STRIP_Z.x - z, z - STRIP_Z.y))
	var along: float = maxf(0.0, STRIP_END_X - x)
	var inn := -drop + across * STRIP_SIDE_SLOPE + along * STRIP_END_SLOPE + maxf(0.0, x - STRIP_RAMP_X) * 2.0
	return minf(inn, joined)


## Distance from (x, z) to the slab rectangle (0 inside it).
static func slab_distance(x: float, z: float) -> float:
	var dx: float = maxf(maxf(SLAB_MIN.x - x, 0.0), x - SLAB_MAX.x)
	var dz: float = maxf(maxf(SLAB_MIN.y - z, 0.0), z - SLAB_MAX.y)
	var best: float = sqrt(dx * dx + dz * dz)
	for r: Rect2 in ANNEX:
		var ax: float = maxf(maxf(r.position.x - x, 0.0), x - r.end.x)
		var az: float = maxf(maxf(r.position.y - z, 0.0), z - r.end.y)
		best = minf(best, sqrt(ax * ax + az * az))
	return best


## True when (x, z) is on the slab or an annex (the terrain grid drops its quads there).
static func on_flat(x: float, z: float) -> bool:
	if front != null and front.open_shaft(Vector2(x,z)):
		return true  # Do not roof over the lift and maintenance stairwell.
	if x > SLAB_MIN.x and x < SLAB_MAX.x and z > SLAB_MIN.y and z < SLAB_MAX.y:
		return true
	for r: Rect2 in ANNEX:
		if x > r.position.x and x < r.end.x and z > r.position.y and z < r.end.y:
			return true
	return false


static func radius(x: float, z: float) -> float:
	return Vector2(x, z).distance_to(CENTER)


## Compass bearing from CENTER in degrees (0 = north / -Z, 90 = east / +X).
static func bearing(x: float, z: float) -> float:
	return fposmod(rad_to_deg(atan2(x - CENTER.x, -(z - CENTER.y))), 360.0)


## A unit direction (y = 0) toward a compass bearing.
static func dir_of(bearing_deg: float) -> Vector3:
	var a: float = deg_to_rad(bearing_deg)
	return Vector3(sin(a), 0.0, -cos(a))


## The point on the ground plane at bearing/radius from CENTER.
static func at_bearing(bearing_deg: float, r: float) -> Vector3:
	return Vector3(CENTER.x, 0.0, CENTER.y) + dir_of(bearing_deg) * r


static func _seg_distance(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var t: float = clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
	return p.distance_to(a + ab * t)


static func polyline_distance(p: Vector2, pts: Array) -> float:
	var best: float = 1e9
	for i: int in pts.size() - 1:
		best = minf(best, _seg_distance(p, pts[i], pts[i + 1]))
	return best


static func road_distance(x: float, z: float) -> float:
	var p: Vector2 = Vector2(x, z)
	var best: float = 1e9
	for r: Array in ROADS:
		best = minf(best, polyline_distance(p, r))
	return best


static func stream_distance(x: float, z: float) -> float:
	return polyline_distance(Vector2(x, z), STREAM)


## How much bigger the mid hills are on a bearing: low and open to the east (the battle's horizon), rolling
## elsewhere.
static func hill_gain(bearing_deg: float) -> float:
	var east: float = cos(deg_to_rad(bearing_deg - 85.0))
	return 1.0 - 0.55 * smoothstep(0.2, 0.95, east)


## Terrain height at (x, z). 0 at the slab edge (the slab top is y = 0).
static func height(x: float, z: float) -> float:
	if height_fn.is_valid():
		return float(height_fn.call(x, z))
	_noises()
	var d: float = slab_distance(x, z)
	if d <= 0.0:
		return -0.05
	var r: float = radius(x, z)
	var b: float = bearing(x, z)
	# the near swell: rises off the slab edge, crests ~105-120 m out, then a valley
	var swell: float = smoothstep(0.0, 55.0, d) * smoothstep(60.0, 112.0, r) * (1.0 - smoothstep(124.0, 150.0, r))
	var near_h: float = swell * (2.6 + 3.8 * _u(_n_near, x, z)) + smoothstep(0.0, 30.0, d) * 1.4 * (_u(_n_near, x * 2.3, z * 2.3) - 0.35)
	# the valley floor and the mid hills beyond it
	var hills: float = smoothstep(138.0, 215.0, r) * (6.0 + 20.0 * pow(_u(_n_hill, x, z), 1.3)) * hill_gain(b)
	var valley: float = smoothstep(120.0, 150.0, r) * 1.2
	var h: float = near_h + hills + valley
	# roads run in shallow cuts, the stream in a frozen channel
	var rd: float = road_distance(x, z)
	h = lerpf(h * 0.3, h, smoothstep(3.5, 20.0, rd))
	var sd: float = stream_distance(x, z)
	h -= (1.0 - smoothstep(2.5, 8.0, sd)) * 1.4 * smoothstep(4.0, 18.0, d)
	return minf(h, strip_cap(x, z, 0.05))


## Height of the ridge bands' crest on a bearing: band 0 = the nearer ridge (wooded), band 1 = the mountains.
static func ridge_crest(band: int, bearing_deg: float) -> float:
	if crest_fn.is_valid():
		return float(crest_fn.call(band, bearing_deg))
	_noises()
	var a: float = deg_to_rad(bearing_deg)
	var c: Vector2 = Vector2(cos(a), sin(a))
	if band == 0:
		var n: float = _n_ridge.get_noise_2d(c.x * 1.6, c.y * 1.6) * 0.5 + 0.5
		return (16.0 + 22.0 * n) * (1.0 - 0.45 * smoothstep(0.3, 0.95, cos(deg_to_rad(bearing_deg - 80.0))))
	# the mountains: tallest to the south-west (the Sudeten side), jagged, low in the east
	var sw: float = 0.5 + 0.5 * cos(deg_to_rad(bearing_deg - 215.0))
	var jag: float = _n_ridge.get_noise_2d(c.x * 5.0 + 11.0, c.y * 5.0) * 0.5 + 0.5
	var broad: float = _n_ridge.get_noise_2d(c.x * 1.3 + 5.0, c.y * 1.3) * 0.5 + 0.5
	return 18.0 + 52.0 * pow(sw, 1.6) * (0.55 + 0.45 * broad) + 14.0 * pow(jag, 2.0) * (0.4 + sw)


## Forest density 0..1 at (x, z): clumps on the mid hills, a few strays nearer, never on roads, the stream, the
## farmhouse yard or the play space's surroundings.
static func forest_density(x: float, z: float) -> float:
	_noises()
	var r: float = radius(x, z)
	var d: float = slab_distance(x, z)
	if d < 28.0 or r > GRID_R - 4.0 or strip_cap(x, z) < 12.0:
		return 0.0
	var clump: float = smoothstep(0.42, 0.68, _u(_n_forest, x, z))
	var ring: float = smoothstep(150.0, 190.0, r) * 0.9 + smoothstep(60.0, 100.0, r) * (1.0 - smoothstep(110.0, 135.0, r)) * 0.18
	var dens: float = clump * ring * hill_gain(bearing(x, z))
	dens *= smoothstep(9.0, 20.0, road_distance(x, z))
	dens *= smoothstep(6.0, 14.0, stream_distance(x, z))
	return clampf(dens, 0.0, 1.0)


## Vertex colour masks: r = road (trodden), g = ice (the stream), b = forest floor (darker, needle litter).
static func masks(x: float, z: float) -> Color:
	var rd: float = road_distance(x, z)
	var sd: float = stream_distance(x, z)
	var road: float = 1.0 - smoothstep(1.5, 2.9, rd)
	var ice: float = 1.0 - smoothstep(2.6, 4.2, sd)
	return Color(road, ice, forest_density(x, z), 1.0)


static func _grid_point(i: int, j: int) -> Vector3:
	var x: float = GRID_MIN.x + float(i) * CELL
	var z: float = GRID_MIN.y + float(j) * CELL
	return Vector3(x, height(x, z), z)


## The near and mid terrain as one ArrayMesh with two surfaces (0 = near, 1 = mid). Quads inside the slab and
## past GRID_R are dropped; smooth normals from central differences.
static func build_grid() -> ArrayMesh:
	var n: int = GRID_CELLS + 1
	var pos: PackedVector3Array = PackedVector3Array()
	pos.resize(n * n)
	var col: PackedColorArray = PackedColorArray()
	col.resize(n * n)
	for j: int in n:
		for i: int in n:
			var p: Vector3 = _grid_point(i, j)
			pos[j * n + i] = p
			col[j * n + i] = masks(p.x, p.z)
	var nrm: PackedVector3Array = PackedVector3Array()
	nrm.resize(n * n)
	for j: int in n:
		for i: int in n:
			var hl: float = pos[j * n + maxi(i - 1, 0)].y
			var hr: float = pos[j * n + mini(i + 1, n - 1)].y
			var hd: float = pos[maxi(j - 1, 0) * n + i].y
			var hu: float = pos[mini(j + 1, n - 1) * n + i].y
			nrm[j * n + i] = Vector3(hl - hr, 2.0 * CELL, hd - hu).normalized()
	var mesh: ArrayMesh = ArrayMesh.new()
	for surf: int in 2:
		var idx: PackedInt32Array = PackedInt32Array()
		for j: int in GRID_CELLS:
			for i: int in GRID_CELLS:
				var a: Vector3 = pos[j * n + i]
				var c: Vector3 = pos[(j + 1) * n + i + 1]
				var mid: Vector3 = (a + c) * 0.5
				if on_flat(mid.x, mid.z):
					continue
				var r: float = radius(mid.x, mid.z)
				if r > GRID_R:
					continue
				var close := r < NEAR_R or (front != null and front.near(mid.x, mid.z))
				if (surf == 0) != close:
					continue
				var k: int = j * n + i
				idx.append_array([k, k + 1, k + n + 1, k, k + n + 1, k + n])
		if idx.is_empty():
			continue
		var arr: Array = []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = pos
		arr[Mesh.ARRAY_NORMAL] = nrm
		arr[Mesh.ARRAY_COLOR] = col
		arr[Mesh.ARRAY_INDEX] = idx
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh


## One ridge band as a ring strip (rows from the inner radius over the crest to the outer edge). Inner edge
## heights come from height() so band 0 meets the mid hills; band 1 starts low behind band 0.
static func build_ridge(band: int, segments: int = RIDGE_SEGS) -> ArrayMesh:
	var prof: Array = ridge_profile(band)
	var rows: int = prof.size()
	var pos: PackedVector3Array = PackedVector3Array()
	var col: PackedColorArray = PackedColorArray()
	for s: int in segments + 1:
		var b: float = 360.0 * float(s) / float(segments)
		var crest: float = ridge_crest(band, b)
		var d: Vector3 = dir_of(b)
		for k: int in rows:
			var rad: float = float(prof[k][0])
			var f: float = float(prof[k][1])
			var p: Vector3 = Vector3(CENTER.x, 0.0, CENTER.y) + d * rad
			var y: float = _ridge_y(band, k, f, crest, p)
			# snowfields high up, rock and forest lower (r channel = snow cover, b = wooded)
			var snow: float = smoothstep(0.55, 0.95, f) if band == 1 else 0.25 + 0.5 * f
			col.append(Color(snow, 0.0, 1.0 if band == 0 else 0.0, 1.0))
			pos.append(Vector3(p.x, y, p.z))
	var idx: PackedInt32Array = PackedInt32Array()
	for s: int in segments:
		for k: int in rows - 1:
			var a: int = s * rows + k
			var bb: int = (s + 1) * rows + k
			idx.append_array([a, a + 1, bb + 1, a, bb + 1, bb])
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = pos
	arr[Mesh.ARRAY_COLOR] = col
	arr[Mesh.ARRAY_INDEX] = idx
	var tmp: ArrayMesh = ArrayMesh.new()
	tmp.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	st.create_from(tmp, 0)
	st.generate_normals()
	return st.commit()


## Tree placements: [Transform3D] for mesh pines (near enough to read as trees) and impostor cards (further), from
## a jittered lattice over the forest density. `step` = lattice spacing in metres.
static func forest_transforms(step: float, seed_v: int) -> Dictionary:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_v
	var near_t: Array[Transform3D] = []
	var far_t: Array[Transform3D] = []
	var x: float = GRID_MIN.x
	while x < GRID_MIN.x + GRID_CELLS * CELL:
		var z: float = GRID_MIN.y
		while z < GRID_MIN.y + GRID_CELLS * CELL:
			var px: float = x + rng.randf_range(-0.45, 0.45) * step
			var pz: float = z + rng.randf_range(-0.45, 0.45) * step
			var dens: float = forest_density(px, pz)
			if dens > 0.02 and rng.randf() < dens:
				var hgt: float = rng.randf_range(9.0, 17.0) * (0.75 + 0.35 * dens)
				var s: Vector3 = Vector3(hgt * rng.randf_range(0.36, 0.46), hgt, hgt * rng.randf_range(0.36, 0.46))
				var basis: Basis = Basis(Vector3.UP, rng.randf() * TAU).scaled(s)
				var xf: Transform3D = Transform3D(basis, Vector3(px, height(px, pz) - 0.4, pz))
				if radius(px, pz) < 225.0:
					near_t.append(xf)
				else:
					far_t.append(xf)
			z += step
		x += step
	return {"mesh": near_t, "cards": far_t}


## Impostor cards along the wooded ridge (band 0): trees on its flanks up to just under the crest.
static func ridge_tree_transforms(count: int, seed_v: int) -> Array[Transform3D]:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_v
	var out: Array[Transform3D] = []
	var tries: int = 0
	while out.size() < count and tries < count * 4:
		tries += 1
		var b: float = rng.randf() * 360.0
		if _u(_n_forest, b * 7.0, 3.0) < 0.38:
			continue
		var t: float = rng.randf_range(0.1, 0.92)
		var rad: float = lerpf(RIDGE_A.x + 6.0, RIDGE_A.y, t)
		var y: float = ridge_crest(0, b) * lerpf(0.2, 0.97, t)
		var p: Vector3 = at_bearing(b, rad)
		y = maxf(y, height(p.x, p.z))
		if strip_cap(p.x, p.z, 0.6) < y:   # (T-364: no tree on the runway's trench)
			continue
		var hgt: float = rng.randf_range(11.0, 18.0)
		out.append(Transform3D(Basis.from_scale(Vector3(hgt * 0.42, hgt, 1.0)), Vector3(p.x, y - 0.6, p.z)))
	return out


# ================================================================== T-334: the drawn surface and the far country

## The ridge band's profile across it: [radius, fraction of crest height] rows (-1: the terrain's own height).
static func ridge_profile(band: int) -> Array:
	var rr: Vector3 = RIDGE_A if band == 0 else RIDGE_B
	var prof: Array = [[rr.x, -1.0], [lerpf(rr.x, rr.y, 0.45), 0.55], [lerpf(rr.x, rr.y, 0.8), 0.92], [rr.y, 1.0],
		[lerpf(rr.y, rr.z, 0.5), 0.8], [rr.z, 0.45]]
	if band == 1:
		prof[0] = [rr.x, 0.3]
	return prof


## One ridge vertex's height (build_ridge and ridge_surface share it).
static func _ridge_y(band: int, k: int, f: float, crest: float, p: Vector3) -> float:
	var y: float = height(p.x, p.z) if f < 0.0 else crest * f
	if band == 0 and k > 0:
		y = maxf(y, height(p.x, p.z))
	return minf(y, strip_cap(p.x, p.z, 0.6))


## The ridge band's drawn surface at (x, z): the same lattice build_ridge makes (RIDGE_SEGS bearings x the profile's
## rows, two triangles a cell split the same way), interpolated in the cell; -INF off the band.
static func ridge_surface(band: int, x: float, z: float) -> float:
	var prof: Array = ridge_profile(band)
	var r: float = radius(x, z)
	if r < float(prof[0][0]) or r > float(prof[prof.size() - 1][0]):
		return -INF
	var k: int = 0
	while k < prof.size() - 2 and r > float(prof[k + 1][0]):
		k += 1
	var r0: float = float(prof[k][0])
	var r1: float = float(prof[k + 1][0])
	var v: float = clampf((r - r0) / maxf(0.001, r1 - r0), 0.0, 1.0)
	var step: float = 360.0 / float(RIDGE_SEGS)
	var sf: float = bearing(x, z) / step
	var s: int = int(floor(sf))
	var u: float = sf - float(s)
	var h: Array = []
	for ds: int in 2:
		var b: float = float(s + ds) * step
		var crest: float = ridge_crest(band, b)
		var d: Vector3 = dir_of(b)
		for dk: int in 2:
			var row: Array = prof[k + dk]
			var p: Vector3 = Vector3(CENTER.x, 0.0, CENTER.y) + d * float(row[0])
			h.append(_ridge_y(band, k + dk, float(row[1]), crest, p))
	# h: [s k, s k+1, s+1 k, s+1 k+1]; cells split a -> a+1 -> b+1 and a -> b+1 -> b (build_ridge's index order)
	return _cell_lerp(float(h[0]), float(h[1]), float(h[2]), float(h[3]), u, v)


## Height in a lattice cell split along its diagonal: corners (u, v) = (0,0) h00, (0,1) h01, (1,0) h10, (1,1) h11.
static func _cell_lerp(h00: float, h01: float, h10: float, h11: float, u: float, v: float) -> float:
	if v >= u:
		return (1.0 - v) * h00 + (v - u) * h01 + u * h11
	return (1.0 - u) * h00 + (u - v) * h10 + v * h11


## The far range's crest on a bearing (the mountains past the upland): tallest to the south-west, low in the east.
static func far_range_crest(bearing_deg: float) -> float:
	_noises()
	var a: float = deg_to_rad(bearing_deg)
	var c: Vector2 = Vector2(cos(a), sin(a))
	var sw: float = 0.5 + 0.5 * cos(deg_to_rad(bearing_deg - 220.0))
	var broad: float = _n_ridge.get_noise_2d(c.x * 1.1 + 23.0, c.y * 1.1) * 0.5 + 0.5
	var jag: float = _n_ridge.get_noise_2d(c.x * 7.0 - 17.0, c.y * 7.0) * 0.5 + 0.5
	return 55.0 + 170.0 * pow(sw, 1.5) * (0.5 + 0.5 * broad) + 45.0 * pow(jag, 2.0) * (0.4 + sw)


## The far country's height at (x, z) (for r from FAR_R0 out): it starts just under the outer ridge band's back, rolls
## out into an upland (low and open to the east), and rises into the far range round FAR_RANGE_R.
static func far_height(x: float, z: float) -> float:
	_noises()
	var r: float = radius(x, z)
	var b: float = bearing(x, z)
	var east: float = smoothstep(0.2, 0.95, cos(deg_to_rad(b - 85.0)))
	var edge: float = ridge_crest(1, b) * 0.36
	var n: float = _u(_n_far, x, z)
	var upland: float = (12.0 + 56.0 * pow(n, 1.5)) * (1.0 - 0.5 * east)
	var h: float = lerpf(edge, upland, smoothstep(346.0, 640.0, r))
	var t: float = clampf(1.0 - absf(r - FAR_RANGE_R) / FAR_RANGE_W, 0.0, 1.0)
	h += far_range_crest(b) * pow(t, 1.4) * (0.75 + 0.5 * n)
	# the roads run on out in shallow cuts
	h = lerpf(h * 0.6, h, smoothstep(4.0, 30.0, far_road_distance(x, z)))
	return minf(h, strip_cap(x, z, 0.6))


## The radius of far ring i (0..FAR_RINGS): geometric, so the cells grow with the distance.
static func far_ring_r(i: int) -> float:
	return FAR_R0 * pow(FAR_R1 / FAR_R0, float(i) / float(FAR_RINGS))


## The far country's drawn surface at (x, z): the lattice FarCountry builds, interpolated in the cell; -INF off it.
static func far_surface(x: float, z: float) -> float:
	var r: float = radius(x, z)
	if r < FAR_R0 or r > FAR_R1:
		return -INF
	var fi: float = log(r / FAR_R0) / log(FAR_R1 / FAR_R0) * float(FAR_RINGS)
	var k: int = clampi(int(floor(fi)), 0, FAR_RINGS - 1)
	var r0: float = far_ring_r(k)
	var r1: float = far_ring_r(k + 1)
	var v: float = clampf((r - r0) / (r1 - r0), 0.0, 1.0)
	var step: float = 360.0 / float(FAR_SEGS)
	var sf: float = bearing(x, z) / step
	var s: int = int(floor(sf))
	var u: float = sf - float(s)
	var h: Array = []
	for ds: int in 2:
		var d: Vector3 = dir_of(float(s + ds) * step)
		for dk: int in 2:
			var p: Vector3 = Vector3(CENTER.x, 0.0, CENTER.y) + d * (r0 if dk == 0 else r1)
			h.append(far_height(p.x, p.z))
	return _cell_lerp(float(h[0]), float(h[1]), float(h[2]), float(h[3]), u, v)


## Where the ground is drawn at (x, z) as a flight camera sees it: the highest of the near and mid terrain (inside
## GRID_R), the two ridge bands and the far country. What the jet, its bombs, the parachute and the demons take as
## the ground of the open country (JetHub.terrain_height), so a jet never flies through a drawn ridge nor crashes
## into air. Another map's landscape profile (height_fn) answers with its own height.
static func ground_height(x: float, z: float) -> float:
	if height_fn.is_valid():
		return height(x, z)
	var r: float = radius(x, z)
	var h: float = -INF
	if r <= GRID_R + 3.6:
		h = height(x, z)
	if r >= RIDGE_A.x and r <= RIDGE_A.z:
		h = maxf(h, ridge_surface(0, x, z))
	if r >= RIDGE_B.x and r <= RIDGE_B.z:
		h = maxf(h, ridge_surface(1, x, z))
	if r >= FAR_R0:
		h = maxf(h, far_surface(x, z))
	if front != null:
		h = maxf(h, front.solid(x, z))   # T-565: the harbour's roof and the sea's surface
	return h if h > -INF else height(x, z)


## The roads beyond the near country run straight on from their last leg out to FAR_R1.
static func far_road_distance(x: float, z: float) -> float:
	var p: Vector2 = Vector2(x, z)
	var best: float = 1e9
	for rd: Array in ROADS:
		var a: Vector2 = rd[rd.size() - 1]
		var dir: Vector2 = (a - (rd[rd.size() - 2] as Vector2)).normalized()
		best = minf(best, _seg_distance(p, a, a + dir * FAR_R1 * 1.2))
	return best


## The far country's vertex masks: r = road, g = frozen water (a lake in the north-west upland), b = forest.
static func far_masks(x: float, z: float) -> Color:
	_noises()
	var road: float = 1.0 - smoothstep(3.0, 7.0, far_road_distance(x, z))
	var r: float = radius(x, z)
	var b: float = bearing(x, z)
	var east: float = smoothstep(0.2, 0.95, cos(deg_to_rad(b - 85.0)))
	var lake_c: Vector3 = at_bearing(300.0, 980.0)
	var lake: float = 1.0 - smoothstep(120.0, 150.0, Vector2(x - lake_c.x, (z - lake_c.z) * 1.6).length())
	var clump: float = smoothstep(0.38, 0.62, _u(_n_forest, x * 0.45, z * 0.45))
	var high: float = 1.0 - smoothstep(130.0, 210.0, far_height(x, z))
	var wood: float = clump * (1.0 - 0.6 * east) * high * smoothstep(8.0, 22.0, far_road_distance(x, z)) * (1.0 - lake)
	wood *= smoothstep(10.0, 30.0, strip_cap(x, z))   # (T-364: no woods on the runway's trench)
	return Color(road, lake, clampf(wood, 0.0, 1.0) * smoothstep(FAR_R0, FAR_R0 + 40.0, r), 1.0)


## The noise generators made now (they are built lazily; a worker thread must find them made).
static func prime() -> void:
	_noises()


## The far country as one ArrayMesh: the polar lattice, smooth normals (FarCountry builds the same in steps).
static func build_far_mesh() -> ArrayMesh:
	var m: ArrayMesh = ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, far_mesh_arrays())
	return m


## The far country's lattice as surface arrays (vertices, vertex colours, indices; pure).
static func far_mesh_arrays() -> Array:
	var pos: PackedVector3Array = PackedVector3Array()
	var col: PackedColorArray = PackedColorArray()
	pos.resize((FAR_RINGS + 1) * (FAR_SEGS + 1))
	col.resize(pos.size())
	for s: int in FAR_SEGS + 1:
		far_column(s, pos, col)
	var nrm: PackedVector3Array = PackedVector3Array()
	nrm.resize(pos.size())
	far_normals(pos, nrm, 0, pos.size())
	return far_arrays(pos, col, nrm)


## One bearing column s (0..FAR_SEGS) of the far lattice into `pos` / `col` (sized (FAR_RINGS + 1) x (FAR_SEGS + 1)).
static func far_column(s: int, pos: PackedVector3Array, col: PackedColorArray) -> void:
	var nr: int = FAR_RINGS + 1
	var d: Vector3 = dir_of(360.0 * float(s) / float(FAR_SEGS))
	for k: int in nr:
		var p: Vector3 = Vector3(CENTER.x, 0.0, CENTER.y) + d * far_ring_r(k)
		pos[s * nr + k] = Vector3(p.x, far_height(p.x, p.z), p.z)
		col[s * nr + k] = far_masks(p.x, p.z)


## Smooth normals of the far lattice's vertices [from, to) from their neighbours (the seam column wraps).
static func far_normals(pos: PackedVector3Array, nrm: PackedVector3Array, from: int, to: int) -> void:
	var nr: int = FAR_RINGS + 1
	for i: int in range(from, to):
		var s: int = i / nr
		var k: int = i % nr
		var sp: int = s - 1 if s > 0 else FAR_SEGS - 1
		var sn: int = s + 1 if s < FAR_SEGS else 1
		var dk: Vector3 = pos[s * nr + mini(k + 1, nr - 1)] - pos[s * nr + maxi(k - 1, 0)]
		var ds: Vector3 = pos[sn * nr + k] - pos[sp * nr + k]
		var n: Vector3 = ds.cross(dk).normalized()
		nrm[i] = n if n.y >= 0.0 else -n


## The far lattice's surface arrays from its vertices, colours and normals (the indices made here).
static func far_arrays(pos: PackedVector3Array, col: PackedColorArray, nrm: PackedVector3Array) -> Array:
	var nr: int = FAR_RINGS + 1
	var idx: PackedInt32Array = PackedInt32Array()
	for s: int in FAR_SEGS:
		for k: int in FAR_RINGS:
			var a: int = s * nr + k
			var bb: int = (s + 1) * nr + k
			idx.append_array([a, a + 1, bb + 1, a, bb + 1, bb])
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = pos
	arr[Mesh.ARRAY_NORMAL] = nrm
	arr[Mesh.ARRAY_COLOR] = col
	arr[Mesh.ARRAY_INDEX] = idx
	return arr


## Impostor cards on the far country's woods out to `max_r` (past that the terrain's forest tone carries the woods).
static func far_forest_transforms(seed_v: int, max_r: float = 1500.0) -> Array[Transform3D]:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_v
	var out: Array[Transform3D] = []
	var k: int = 1
	while far_forest_ring(k, max_r, rng, out):
		k += 1
	return out


## The cards of far ring k into `out` (rng: the run's generator). False once past max_r (nothing added).
static func far_forest_ring(k: int, max_r: float, rng: RandomNumberGenerator, out: Array[Transform3D]) -> bool:
	if k >= FAR_RINGS or far_ring_r(k) >= max_r:
		return false
	far_forest_part(k, 0, 1 << 30, rng, out)
	return true


## `most` trees of ring `k` from number `from` on; the number to go on with, 0 when the ring is full.
static func far_forest_part(k: int, from: int, most: int, rng: RandomNumberGenerator, out: Array[Transform3D]) -> int:
	var r: float = far_ring_r(k)
	var step: float = clampf(r * 0.016, 7.0, 18.0)
	var n: int = int(TAU * r / step)
	var to: int = mini(n, from + most)
	for i: int in range(from, to):
		var b: float = 360.0 * (float(i) + rng.randf_range(-0.4, 0.4)) / float(n)
		var rr: float = r + rng.randf_range(-0.45, 0.45) * (far_ring_r(k + 1) - r)
		var p: Vector3 = at_bearing(b, rr)
		var w: float = far_masks(p.x, p.z).b
		if w < 0.05 or rng.randf() > w * 0.85:
			continue
		var hgt: float = rng.randf_range(12.0, 19.0) * (1.0 + r / 1500.0)
		out.append(Transform3D(Basis.from_scale(Vector3(hgt * 0.42, hgt, 1.0)), Vector3(p.x, far_surface(p.x, p.z) - 0.8, p.z)))
	return to if to < n else 0


## The highest drawn ground inside `r_max` metres of CENTER (a lattice of `step` metres; the note's number).
static func highest_ground(r_max: float, step: float = 10.0) -> Vector3:
	var best: Vector3 = Vector3(0.0, -INF, 0.0)
	var x: float = CENTER.x - r_max
	while x <= CENTER.x + r_max:
		var z: float = CENTER.y - r_max
		while z <= CENTER.y + r_max:
			if radius(x, z) <= r_max:
				var h: float = ground_height(x, z)
				if h > best.y:
					best = Vector3(x, h, z)
			z += step
		x += step
	return best

## A sector of the actual flight lattice beyond the ridge rings. The joined
## east strip sits over that sector even when a ground camera is active.
static func build_east_approach() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	const ROWS := 25
	const FIRST := 40
	for s: int in range(FIRST, 136):
		var direction := dir_of(360.0 * float(s) / float(FAR_SEGS))
		for k: int in ROWS:
			var p := Vector3(CENTER.x, 0, CENTER.y) + direction * far_ring_r(k)
			p.y = far_height(p.x, p.z)
			surface.set_color(Color.BLACK)
			surface.add_vertex(p)
			if s > FIRST and k > 0:
				var a := (s - FIRST - 1) * ROWS + k - 1
				var b := a + ROWS
				for idx: int in [a, a + 1, b + 1, a, b + 1, b]:
					surface.add_index(idx)
	surface.generate_normals()
	return surface.commit()


## The west strip reaches past both ridge rings. Continue the snow beneath
## the trees and approach lamps while on foot. Flight supplies its own mesh.
static func build_west_approach() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	const COLS := 105
	for j: int in 75:
		for i: int in COLS:
			var x := -800.0 + i * CELL
			var z := -145.0 + j * CELL
			var edge := slab_distance(x, z)
			# Ease the steep flight-mesh cut into rounded snow banks. Keep
			# the approach centreline aligned with the landing light bases.
			var side := absf(z - 40.0) - 45.0
			var slope := smoothstep(4.0, 62.0 + 12.0 * sin(x * 0.05), side)
			var along := maxf(0.0, STRIP_END_X - x)
			var h := minf(maxf(0.0, far_height(x, z)), along * STRIP_END_SLOPE + slope * (10.0 + 3.0 * cos(x * 0.042)))
			h *= smoothstep(5.0, 30.0, edge)
			surface.set_color(Color.BLACK)
			surface.add_vertex(Vector3(x, h - 0.025, z))
			if i > 0 and j > 0:
				var k := j * COLS + i
				for index: int in [k - COLS - 1, k - COLS, k, k - COLS - 1, k, k - 1]:
					surface.add_index(index)
	surface.generate_normals()
	return surface.commit()
