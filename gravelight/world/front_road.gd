extends Node3D
## Built once, before the map scans doors, buyers, spawns and navigation.
## Every station has the same five lanes. Omit a complete cell wherever
## solid cover stands so a horde can take either shoulder around it.

const Cuts := preload("res://gravelight/world/rocket/surface_damage.gd")
const Art := preload("res://gravelight/world/front_road_art.gd")
const LANES := [-1.0, -0.68, -0.28, 0.28, 0.68, 1.0]

var centres: Array[Vector3] = []
var axes: Array[Vector3] = []
var widths: Array[float] = []
var route: TrainingRoute
var gates: Array[BuyDoor] = []
var _cfg: Dictionary
var _road: Dictionary
var _bell_time := 0.0
var _bell_at: Vector3
var _step := 0.0


static func build(root: Node3D, road: Dictionary, valley: Node3D) -> Node3D:
	var line = new()
	line.name = "FrontRoad"
	line._assemble(root, road, valley)
	root.add_child(line)
	GLBus.door_opened.connect(line._gate_opened)
	return line


func _gate_opened(id: StringName, _pid: int) -> void:
	# Opening a zone alone leaves the taproom door physically barred.
	if id == gates[0].door_id and not GameState.is_zone_open(StringName(_road.requires[0])):
		(get_parent() as MapRoot).front_arrival(0, false)


func _assemble(root: Node3D, road: Dictionary, valley: Node3D) -> void:
	_road = road
	_cfg = GLData.load_json("res://data/gravelight/front_road.json")
	var rows: Array = _cfg.rows
	for row: Array in rows:
		var pt: Array = row[0] if row[0] is Array else road.points[int(row[0])]
		centres.append(Vector3(pt[0], _cfg.deck_y, pt[-1]))
		widths.append(row[1])
	for i: int in rows.size():
		var axis: Vector3
		if rows[i].size() > 3:
			axis = Vector3(rows[i][3][0], 0, rows[i][3][1])
		else:
			axis = Vector3.UP.cross(centres[i+1] - centres[i-1])
		axes.append(axis.normalized())
	_cut_inn(root)
	# The classic mine gate has a permanent invisible blocker and two
	# independently animated leaves. Replace both with a normal paid door.
	var old := valley.get_node("Geometry/Gate") as StaticBody3D
	old.collision_layer = 0
	old.hide()
	var leaves := valley.get_node("Gameplay/YardGate") as Node3D
	leaves.hide()
	leaves.process_mode = Node.PROCESS_MODE_DISABLED
	_geometry()
	_purchases()
	_population()
	_bell_at = centres[int(_cfg.crossing_row)] + Vector3.UP


func _ready() -> void:
	# Register only for the lifetime of this map. Never add to classic data.
	var spec: Dictionary = _cfg.training.duplicate(true)
	spec.points = []
	for pair: Array in spec.samples:
		var index := int(pair[0])
		var pt := point(index, pair[1]).lerp(point(index+1, pair[1]), float(pair[0])-index)
		spec.points.append([pt.x, pt.y, pt.z])
	route = TrainingRoute.from_dict(spec, "map00")
	TrainingRoute.add_live("map00", route)   # (T-587: all_for_map answers a list of its own on the joined map)


func _exit_tree() -> void:
	if route:
		TrainingRoute.remove_live("map00", route)


func _process(dt: float) -> void:
	_step -= dt
	if _step > 0:
		return
	_step = 0.25
	var p := get_viewport().get_camera_3d()
	if p and p.global_position.distance_to(_bell_at) <= float(_cfg.bell_range_m):
		if _bell_time <= 0:
			AudioDirector.play_3d("cart_bell", _bell_at)
			_bell_time = float(_cfg.bell_cooldown_s)
	else:
		_bell_time = maxf(0, _bell_time - _step)


func point(row: int, lane: float) -> Vector3:
	return centres[row] + axes[row] * lane * (widths[row] - float(_cfg.nav_margin))


func _edge(row: int, side: int) -> Vector3:
	return centres[row] + axes[row] * widths[row] * side


## Split only the edge collider containing the old southern barricade.
## Mesh clipping works on private arrays, never on a classic-map resource.
func _cut_inn(root: Node3D) -> void:
	var geo := root.get_node("Navigation/Geometry")
	var barrier := geo.get_node("BarrierS") as StaticBody3D
	barrier.collision_layer = 0
	barrier.hide()
	var centre := centres[0]
	var split := false
	for node in geo.get_children():
		var wall := node as StaticBody3D
		if wall == null or wall.collision_layer != (1 << 10) or absf(wall.position.z - centre.z) > 0.25:
			continue
		for shape in wall.get_children():
			if not shape is CollisionShape3D or not shape.shape is BoxShape3D:
				continue
			var size: Vector3 = shape.shape.size
			var start := wall.position.x - size.x * 0.5
			var end := wall.position.x + size.x * 0.5
			if start >= centre.x - widths[0] or end <= centre.x + widths[0]:
				continue
			shape.disabled = true
			for side: int in [-1, 1]:
				var x: float = start if side < 0 else end
				var cut := centre.x + widths[0] * side
				var mid := Vector3((x + cut) * 0.5, wall.position.y, wall.position.z)
				_box(mid, Vector3(absf(x-cut), size.y, size.z), 0.0, wall.collision_layer)
			split = true
	assert(split, "Carters' road must meet the south edge")
	for prop in root.get_node("Dressing/Grounds").get_children():
		if prop is Node3D and prop.position.distance_to(barrier.position - Vector3.UP * 0.5) < 0.05:
			prop.hide()
	var aperture := AABB(barrier.position - Vector3(2.6, 0.51, 0.45), Vector3(5.2, 1.15, 0.9))
	for child in root.get_node("StaticBatches").get_children():
		var mi := child as MeshInstance3D
		if not mi or not mi.mesh or not (mi.transform * mi.get_aabb()).intersects(aperture):
			continue
		var arrays := mi.mesh.surface_get_arrays(0)
		if not Cuts.cut_triangles(arrays, mi.transform, aperture):
			continue
		if arrays[Mesh.ARRAY_INDEX].is_empty():
			mi.hide()
		else:
			var replacement := ArrayMesh.new()
			replacement.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			mi.mesh = replacement


func _geometry() -> void:
	var nav := NavigationMesh.new()
	var vertices := PackedVector3Array()
	for i in centres.size():
		for lane: float in LANES:
			vertices.append(point(i, lane))
	nav.vertices = vertices
	var occupied := {}
	for row: Dictionary in _cfg.cover:
		occupied[Vector2i(row.row, 1 if row.side < 0 else 3)] = true
	for i in centres.size() - 1:
		_deck(i)
		for lane in LANES.size() - 1:
			if occupied.has(Vector2i(i, lane)):
				continue
			var a := i * LANES.size() + lane
			var b := a + LANES.size()
			nav.add_polygon(PackedInt32Array([a, a+1, b+1, b]))
	var region := NavigationRegion3D.new()
	region.name = "RoadNavigation"
	region.navigation_layers = 1 << (int(_cfg.inn_layer) - 1)
	region.navigation_mesh = nav
	add_child(region)
	var from: Array = _cfg.link_from
	var to: Array = _cfg.link_to
	_seam("SwitchSeam", Vector3(from[0],from[1],from[2]), centres[0].lerp(centres[1], 0.1), region.navigation_layers)
	_seam("MineSeam", centres[-2].lerp(centres[-3], 0.2), Vector3(to[0],to[1],to[2]), region.navigation_layers | (1 << (int(_cfg.mine_layer)-1)))
	for row: Dictionary in _cfg.cover:
		_cover(row)
	Art.track(self, _cfg)


func _seam(label: String, a: Vector3, b: Vector3, layers: int) -> void:
	var link := NavigationLink3D.new()
	link.name = label
	link.start_position = a
	link.end_position = b
	link.navigation_layers = layers
	link.bidirectional = true
	add_child(link)


func _deck(i: int) -> void:
	var lo := _edge(i, -1)
	var hi := _edge(i, 1)
	var far_lo := _edge(i+1, -1)
	var far_hi := _edge(i+1, 1)
	var hull := PackedVector3Array([lo, hi, far_hi, far_lo])
	var floor_body := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var slab := ConvexPolygonShape3D.new()
	var corners := PackedVector3Array()
	for pt in hull:
		corners.append(pt)
		corners.append(pt - Vector3.UP * 0.35)
	slab.points = corners
	collider.shape = slab
	floor_body.add_child(collider)
	add_child(floor_body)
	var shell := Node3D.new()
	shell.name = "Reach%d" % i
	add_child(shell)
	Art.deck(shell, hull)
	for side: int in [-1, 1]:
		var a := _edge(i, side)
		var b := _edge(i+1, side)
		var yaw := atan2(b.x - a.x, b.z - a.z)
		# The same body-only layer as the classic bounds. Shots can pass
		# above the rails without letting a vault escape into scenery.
		_box((a+b)*0.5 + Vector3.UP * 2.5, Vector3(0.2,6,a.distance_to(b)+0.2), yaw, 1 << 10)
		Art.fence(shell, a, b, i >= 15)
	Props.bake(shell)
	# Axis-aligned zones follow each bend. They are ordered from the Inn
	# out, so a sliver of overlap never shadows an original interior.
	var zv := ZoneVolume.new()
	var bounds := AABB(lo, Vector3.ZERO).expand(hi).expand(far_lo).expand(far_hi)
	zv.position = bounds.get_center()
	zv.size = bounds.size + Vector3(0.1, 5, 0.1)
	zv.zone_id = StringName(_road.requires[0] if i < int(_cfg.gates[0].row) else _road.zones[0])
	zv.roam = true
	add_child(zv)


func _box(at: Vector3, size: Vector3, yaw: float, layer := 1) -> void:
	var body := StaticBody3D.new()
	body.position = at
	body.rotation.y = yaw
	body.collision_layer = layer
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	body.add_child(cs)
	add_child(body)


func _cover(spec: Dictionary) -> void:
	var i := int(spec.row)
	var side := int(spec.side)
	var a := point(i, side * 0.48)
	var b := point(i+1, side * 0.48)
	var centre := (a + b) * 0.5
	var yaw := atan2(b.x - a.x, b.z - a.z)
	var shell := Node3D.new()
	shell.name = "Cover%d" % i
	shell.position = centre
	shell.rotation.y = yaw
	add_child(shell)
	var size := Art.cover(shell, spec)
	_box(centre + Vector3.UP * 0.5 * size.y, size, yaw)
	Props.bake(shell)
	if str(spec.type) == "hut" and _cfg.has("hut_lamp"):
		# T-566: a storm lantern under each eave: the cabin stood as a black box with glowing panes
		var lamp: Dictionary = _cfg.hut_lamp
		for x: float in [-1.0, 1.0]:
			preload("res://gravelight/world/front_coast_line_art.gd").lantern(shell,
				Vector3(x * (size.x * 0.5 + float(lamp.out_m)), float(lamp.height_m), x * float(lamp.along_m)), 0.8, lamp, float(lamp.draw_m))
	if spec.has("buy"):
		var wb := WallBuy.new()
		wb.weapon_id = StringName(spec.buy)
		wb.name = "Chalk_%s" % spec.buy
		wb.position = Vector3(-side * (size.x * 0.5 + 0.04), 1.35, 0)
		wb.rotation.y = side * PI * 0.5
		shell.add_child(wb)


func _purchases() -> void:
	for i in _cfg.gates.size():
		var spec: Dictionary = _cfg.gates[i]
		var at := int(spec.row)
		var door := BuyDoor.new()
		door.name = spec.id
		door.door_id = StringName(spec.id)
		door.label = spec.label
		door.position = centres[at]
		door.rotation.y = atan2(-axes[at].z, axes[at].x)
		door.cost = _road.costs[i]
		door.opens_zone = StringName(_road.zones[i])
		if i > 0:
			door.also_opens = PackedStringArray([_road.zones[0], _cfg.mine_zone])
			door.art_style = &"steel"
		door.size = Vector3(widths[at] * 2.0 + 0.1, spec.height, 0.42)
		add_child(door)
		gates.append(door)


func _population() -> void:
	for slot: Array in _cfg.spawn_rows:
		var marker := ZombieSpawn.new()
		marker.name = "Rise%d" % int(slot[0])
		marker.position = point(int(slot[0]), slot[1])
		marker.zone_id = StringName(_road.zones[0])
		marker.kind = &"ground"
		marker.player_zone_only = true
		marker.hide_from_m = _cfg.spawn_hide_m
		add_child(marker)
