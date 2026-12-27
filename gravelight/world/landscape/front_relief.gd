extends RefCounted
## One immutable cut for the Inn's terrain, flight height queries, treelines
## and mist. Inputs are copied once so the far-country jobs need no scene tree.
var _road := PackedVector2Array()
var _road_bounds: Rect2
var _shelf: Rect2
var _strip: Rect2
var _shafts: Array[Rect2] = []
var _bank_slope: float
var _approach_slope: float
var _road_cut: float
var _road_props: float
# T-565: the harbour's cove (front_landscape.json "harbour"; every rect below is in world X,Z) and the coast road.
var _cove := false
var _hole: Rect2
var _pad_y: float
var _pad_m: float
var _cove_slope: float
var _shore_z: float
var _shore_slope: float
var _sea_bed: float
var _sea_y: float
var _sea_x: float
var _sea_half: float
var _sea_spread: float
var _basin: Rect2
var _basin_bed: float
var _basin_slope: float
var _roof: Rect2
var _roof_y: float
var _coast := PackedVector2Array()
var _coast_bounds: Rect2
var _coast_cut: float
var _coast_props: float
# How far from a road, a district or a ride the ground is still drawn as near ground, and the rides' ground tracks.
var _near_m := 0.0
var _near_lines: Array[PackedVector2Array] = []
var _tree_lines: Array[PackedVector2Array] = []
var _tree_line_m := 0.0
## T-584: within this of a train's line the far forest's trees are drawn as trees (front_landscape.json tree_mesh_m).
var tree_mesh_m := 0.0


func _init(links: Dictionary, cfg: Dictionary) -> void:
	var offset := Vector2(links.valley_origin[0], links.valley_origin[2])
	_shelf = Rect2(KaltenTerrain.SHELF_MIN + offset, KaltenTerrain.SHELF_MAX - KaltenTerrain.SHELF_MIN).grow(cfg.shelf_pad_m)
	var r: Array = links.strip_rect
	_strip = Rect2(r[0], r[1], r[2], r[3]).grow(cfg.strip_pad_m)
	for s: Array in cfg.shafts:
		_shafts.append(Rect2(Vector2(s[0], s[1]) + offset, Vector2(s[2], s[3])))
	_bank_slope = cfg.bank_slope
	_approach_slope = cfg.approach_slope
	_road_cut = cfg.road_cut_m
	_road_props = cfg.road_props_m
	# The first point is already in the open Inn yard, inside the baked play space.
	for i: int in range(1, links.road.points.size()):
		var pt: Array = links.road.points[i]
		var xz := Vector2(pt[0], pt[2])
		_road_bounds = Rect2(xz, Vector2.ZERO) if _road.is_empty() else _road_bounds.expand(xz)
		_road.append(xz)
	_road_bounds = _road_bounds.grow(_road_cut + 50.0)
	_near_m = float(cfg.get("near_m", 0.0))
	for line: Array in cfg.get("near_lines", []):
		var track := PackedVector2Array()
		for pt: Array in line:
			track.append(Vector2(pt[0], pt[1]))
		_near_lines.append(track)
	_tree_line_m = float(cfg.get("tree_line_m", 0.0))
	tree_mesh_m = float(cfg.get("tree_mesh_m", 0.0))
	for line: Array in cfg.get("tree_lines", []):
		var rails := PackedVector2Array()
		for pt: Array in line:
			rails.append(Vector2(pt[0], pt[1]))
		_tree_lines.append(rails)
	_harbour(links, cfg)


func _harbour(links: Dictionary, cfg: Dictionary) -> void:
	var c: Dictionary = cfg.get("harbour", {})
	var row: Dictionary = {}
	for d: Variant in links.get("districts", []):
		if str((d as Dictionary).get("id", "")) == str(c.get("district", "")):
			row = d
	if c.is_empty() or row.is_empty():
		return
	var at := Vector2(row.origin[0], row.origin[2])
	_cove = true
	_hole = _rect(c.hole, at)
	_pad_y = c.pad_y
	_pad_m = c.pad_m
	_cove_slope = c.bank_slope
	_shore_z = at.y + float(c.shore_z)
	_shore_slope = c.shore_slope
	_sea_bed = c.sea_bed_y
	_sea_y = c.sea_y
	_sea_x = at.x + float(c.sea.centre_x)
	_sea_half = c.sea.half_width_m
	_sea_spread = c.sea.spread
	_basin = _rect(c.basin.rect, at)
	_basin_bed = c.basin.bed_y
	_basin_slope = c.basin.bank_slope
	_roof = _rect(c.roof.rect, at)
	_roof_y = c.roof.y
	var road: Dictionary = links.get(str(row.get("road", "")), {})
	_coast_cut = c.road_cut_m
	_coast_props = c.road_props_m
	for i: int in range(1, (road.get("points", []) as Array).size()):
		var pt: Array = road.points[i]
		var xz := Vector2(pt[0], pt[2])
		_coast_bounds = Rect2(xz, Vector2.ZERO) if _coast.is_empty() else _coast_bounds.expand(xz)
		_coast.append(xz)
	_coast_bounds = _coast_bounds.grow(_coast_cut + 60.0)


## [x0, z0, x1, z1] in a district's own frame, as a world rect.
static func _rect(a: Array, at: Vector2) -> Rect2:
	return Rect2(Vector2(a[0], a[1]) + at, Vector2(float(a[2]) - float(a[0]), float(a[3]) - float(a[1])))


static func _outside(r: Rect2, p: Vector2) -> float:
	var dx := maxf(0.0, maxf(r.position.x - p.x, p.x - r.end.x))
	var dz := maxf(0.0, maxf(r.position.y - p.y, p.y - r.end.y))
	return sqrt(dx * dx + dz * dz)


func _coast_distance(p: Vector2) -> float:
	var distance := INF
	for i: int in range(1, _coast.size()):
		distance = minf(distance, p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p, _coast[i-1], _coast[i])))
	return sqrt(distance)


## How far north of the shore line `p` lies inside the cove's funnel: [metres north, metres outside the funnel].
func _sea(p: Vector2) -> Vector2:
	var north := _shore_z - p.y
	return Vector2(north, absf(p.x - _sea_x) - (_sea_half + maxf(0.0, north) * _sea_spread))


## The highest the ground may stand round the harbour: a level pad round the scene's own ground, the beach and the
## sea bed north of the shore, the dock basin south of the pens, bluffs rising behind all three.
func _cove_cap(p: Vector2) -> float:
	var h := _pad_y + maxf(0.0, _outside(_hole, p) - _pad_m) * _cove_slope
	var sea := _sea(p)
	if sea.x > 0.0:
		h = minf(h, maxf(_sea_bed, _pad_y - sea.x * _shore_slope) + maxf(0.0, sea.y) * _cove_slope)
	return minf(h, _basin_bed + _outside(_basin, p) * _basin_slope)


## Open water at (x, z): the cove north of the shore, where nothing stands and a flyer has sea under it.
func at_sea(x: float, z: float) -> bool:
	if not _cove:
		return false
	var sea := _sea(Vector2(x, z))
	return sea.x > 0.0 and sea.y < 0.0


## What a flyer meets above the terrain: the bunker's roof, the sea's surface (-INF anywhere else).
func solid(x: float, z: float) -> float:
	if not _cove:
		return -INF
	if _roof.has_point(Vector2(x, z)):
		return _roof_y
	return _sea_y if at_sea(x, z) else -INF


func _road_distance(p: Vector2) -> float:
	return _line_distance(_road, p)


static func _line_distance(line: PackedVector2Array, p: Vector2) -> float:
	var distance := INF
	for i: int in range(1, line.size()):
		distance = minf(distance, p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p, line[i-1], line[i])))
	return sqrt(distance)


## Ground a walker or a rider sees from close by takes the Inn's own snow instead of the far hills' flat tone
## (terrain.gd build_grid): the cut ground itself, and everything within near_m of a road, a district or a ride's
## track. The seam between the two then lies out in the haze, as the Inn's own does.
func near(x: float, z: float) -> bool:
	if cap(x, z) < 8.0:
		return true
	if _near_m <= 0.0:
		return false
	var p := Vector2(x, z)
	if _outside(_shelf, p) < _near_m or _line_distance(_road, p) < _near_m:
		return true
	if _cove and (_outside(_hole, p) < _near_m or _line_distance(_coast, p) < _near_m):
		return true
	for track: PackedVector2Array in _near_lines:
		if _line_distance(track, p) < _near_m:
			return true
	return false


## T-568: true where a forest tree would stand in a train's way (the Express's branch runs at tree height).
func on_track(p: Vector3) -> bool:
	var xz := Vector2(p.x, p.z)
	for rails: PackedVector2Array in _tree_lines:
		if _line_distance(rails, xz) < _tree_line_m:
			return true
	return false


## T-584: true within tree_mesh_m of a train's line. Past 225 m from the Inn the forest is impostor cards, which a
## rider on the ring would pass at ten metres; there they are drawn as the trees they stand for.
func beside_track(p: Vector3) -> bool:
	if tree_mesh_m <= 0.0:
		return false
	var xz := Vector2(p.x, p.z)
	for rails: PackedVector2Array in _tree_lines:
		if _line_distance(rails, xz) < tree_mesh_m:
			return true
	return false


func by_road(p: Vector3) -> bool:
	var xz := Vector2(p.x, p.z)
	if _cove and (_outside(_hole, xz) < _pad_m + 4.0 or at_sea(p.x, p.z) \
			or (_coast_bounds.has_point(xz) and _coast_distance(xz) < _coast_props)):
		return true
	return _road_bounds.has_point(xz) and _road_distance(xz) < _road_props


func open_shaft(p: Vector2) -> bool:
	for shaft: Rect2 in _shafts:
		if shaft.has_point(p):
			return true
	return _cove and _hole.has_point(p)   # (T-565: the harbour brings its own ground)


func cap(x: float, z: float) -> float:
	var across := maxf(0.0, maxf(_strip.position.y - z, z - _strip.end.y))
	# The western final crosses the Inn's southwest ridge. Grade both
	# approaches through the mountains, blending back into the distant
	# range beyond the western circuit.
	var west := maxf(0.0, _strip.position.x - x)
	var along := maxf(west, x - _strip.end.x)
	var distant := maxf(0.0, west - _strip.size.x * 2.0)
	var runway := (across + distant) * _bank_slope + (along - distant) * _approach_slope
	var dx := maxf(0.0, maxf(_shelf.position.x - x, x - _shelf.end.x))
	var dz := maxf(0.0, maxf(_shelf.position.y - z, z - _shelf.end.y))
	var h := minf(runway, (dx + dz) * _bank_slope)
	var p := Vector2(x, z)
	if _road_bounds.has_point(p):
		h = minf(h, maxf(0.0, _road_distance(p) - _road_cut) * _bank_slope)
	if _cove:
		h = minf(h, _cove_cap(p))
		if _coast_bounds.has_point(p):
			h = minf(h, maxf(0.0, _coast_distance(p) - _coast_cut) * _cove_slope)
	return h
