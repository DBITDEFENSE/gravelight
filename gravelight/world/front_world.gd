extends RefCounted
## T-565: the joined map's districts as a list (world_links.json "districts"), resolved once per world.
## Regions are the numbers front_stream.district() answers: 0 the Inn, 1 the first mine, 2 its freight road, and
## from the third district on each place brings its own number and one for its road. Kaltenbrunn's row points at
## the `valley_*` keys older code and its tests read by name, so nothing is stored twice.
## A mounted district carries the meta `front_district` (its id): of(), origin_of() and inside() work from a node
## alone, also before it enters the tree, and answer "no district" on every separate map.

const META := &"front_district"

static var _for: Dictionary = {}
static var _rows: Array[Dictionary] = []
static var _extra: Array = []


## Every district, in list order. An old links block without the list reads as the Inn and Kaltenbrunn.
static func rows(links: Dictionary) -> Array[Dictionary]:
	if links.is_empty():
		return []
	if is_same(_for, links) and not _rows.is_empty():
		return _rows
	var out: Array[Dictionary] = []
	var raw: Array = links.get("districts", [])
	if raw.is_empty():
		raw = [{"id": "inn", "place": "map00_crossroads", "region": 0, "rects": ["inn_rect"]},
			{"id": "valley", "place": str(links.get("valley_map", "map01_kaltenbrunn")), "region": 1, "node": "Kaltenbrunn",
			"scene": "valley_scene", "origin": "valley_origin", "rects": ["valley_rect", "strip_rect"],
			"spawns": "valley_spawns", "road": "road", "road_region": 2}]
	for item: Dictionary in raw:
		var row := item.duplicate(true)
		row["index"] = out.size()
		row["scene"] = str(_named(links, item.get("scene", ""), ""))
		row["origin"] = _v3(_named(links, item.get("origin", [0, 0, 0]), [0, 0, 0]))
		row["spawns"] = _named(links, item.get("spawns", []), [])
		var rects: Array[Rect2] = []
		for r: Variant in item.get("rects", []):
			var a: Array = _named(links, r, [0, 0, 0, 0])
			rects.append(Rect2(a[0], a[1], a[2], a[3]))
		row["rects"] = rects
		row["region"] = int(item.get("region", out.size()))
		row["road_region"] = int(item.get("road_region", -1))
		row["place"] = str(item.get("place", ""))
		row["node"] = str(item.get("node", ""))
		if row.road_region >= 0:
			row["lane"] = _lane(links.get(str(item.get("road", "")), {}))
		out.append(row)
	_for = links
	_rows = out
	_extra = []
	for row: Dictionary in out:
		if row.region <= 2:
			continue
		if row.road_region >= 0 and not (row.get("lane", {}) as Dictionary).is_empty():
			_extra.append([row.road_region, true, row])
		_extra.append([row.region, false, row])
	return out


## A String names a top-level key of the links block (Kaltenbrunn's `valley_*` values).
static func _named(links: Dictionary, value: Variant, fallback: Variant) -> Variant:
	if value is String:
		return links.get(value, fallback) if links.has(value) else (value if fallback is String else fallback)
	return value


static func _v3(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


## A road's walking corridor for the region lookup: its centre line between the two gates and a half width.
## Only roads that carry `corridor_m` get one (the coast road). The freight road keeps its own T-545 test.
static func _lane(road: Dictionary) -> Dictionary:
	if not road.has("corridor_m"):
		return {}
	var line := PackedVector2Array()
	for i: int in range(1, road.points.size()):   # (the first point is the seam inside the Inn's own ground)
		line.append(Vector2(road.points[i][0], road.points[i][2]))
	var box := Rect2(line[0], Vector2.ZERO)
	for at: Vector2 in line:
		box = box.expand(at)
	var half := float(road.corridor_m)
	return {"line": line, "half": half, "box": box.grow(half)}


static func by_id(links: Dictionary, id: String) -> Dictionary:
	for row: Dictionary in rows(links):
		if row.id == id:
			return row
	return {}


static func by_place(links: Dictionary, place: String) -> Dictionary:
	for row: Dictionary in rows(links):
		if row.place == place:
			return row
	return {}


## The district a region number belongs to; a road's region belongs to the district the road leads to.
static func by_region(links: Dictionary, region: int) -> Dictionary:
	for row: Dictionary in rows(links):
		if row.region == region or row.road_region == region:
			return row
	return {}


static func is_road(links: Dictionary, region: int) -> bool:
	for row: Dictionary in rows(links):
		if row.road_region == region:
			return true
	return false


## How many region numbers the world uses (the size of every per-region tally).
static func regions(links: Dictionary) -> int:
	var top := 2
	for row: Dictionary in rows(links):
		top = maxi(top, maxi(row.region, row.road_region))
	return top + 1


## Regions past the first three: [region, is_road, row] in the order district() tests them (a road before the
## place it leads to, since the last metres of a road lie inside that place's survey rectangle).
static func extra_regions(links: Dictionary) -> Array:
	rows(links)
	return _extra


## The region past the first three that holds (x, z), or -1: what front_stream.district() asks after its own tests.
static func extra_region(links: Dictionary, at: Vector2) -> int:
	rows(links)
	for item: Array in _extra:
		var row: Dictionary = item[2]
		if item[1]:
			if on_lane(row.lane, at):
				return item[0]
		elif in_rects(row, at):
			return item[0]
	return -1


static func on_lane(lane: Dictionary, at: Vector2) -> bool:
	if not (lane.box as Rect2).has_point(at):
		return false
	var line: PackedVector2Array = lane.line
	var half: float = lane.half
	# Between the two gates only: beside a gate, the side behind it is the place the road leads to. Only beside it:
	# the road doubles back on the shingle, so a gate's plane says nothing about the road 100 m away.
	var near := half * 1.5
	if at.distance_squared_to(line[0]) <= near * near and (at - line[0]).dot(line[1] - line[0]) < 0.0:
		return false
	if at.distance_squared_to(line[-1]) <= near * near and (at - line[-1]).dot(line[-1] - line[-2]) > 0.0:
		return false
	for i: int in range(1, line.size()):
		if at.distance_squared_to(Geometry2D.get_closest_point_to_segment(at, line[i - 1], line[i])) <= half * half:
			return true
	return false


static func in_rects(row: Dictionary, at: Vector2) -> bool:
	for r: Rect2 in row.rects:
		if r.has_point(at):
			return true
	return false


## The mounted district `node` lives under ("" on a separate map and for the Inn's own nodes).
static func of(node: Node) -> String:
	var n := node
	while n != null:
		if n.has_meta(META):
			return str(n.get_meta(META))
		n = n.get_parent()
	return ""


static func mount_of(node: Node) -> Node3D:
	var n := node
	while n != null:
		if n.has_meta(META):
			return n as Node3D
		n = n.get_parent()
	return null


## Where the district `node` belongs to stands in the world (zero on a separate map): what a script adds to a
## coordinate it reads from its map's own data file.
static func origin_of(node: Node) -> Vector3:
	var mount := mount_of(node)
	return mount.position if mount != null else Vector3.ZERO


## Is `at` inside the district `node` belongs to? Always true on a separate map (there is no other place).
static func inside(node: Node, at: Vector3) -> bool:
	var mount := mount_of(node)
	if mount == null or GameState.world_links.is_empty():
		return true
	var row := by_id(GameState.world_links, str(mount.get_meta(META)))
	return row.is_empty() or in_rects(row, Vector2(at.x, at.z))


## Does this peer's own player stand in the district `node` belongs to? What a banner, a voice line or a 2D
## sound of that place asks before it plays. Always true on a separate map.
static func local_inside(node: Node) -> bool:
	var mount := mount_of(node)
	if mount == null:
		return true
	var map := mount.get_parent()
	var p: Variant = map.get("player") if map != null else null
	if p == null or not is_instance_valid(p):
		return true
	return inside(node, (p as Node3D).global_position)
