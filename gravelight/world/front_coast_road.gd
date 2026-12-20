extends Node3D
## T-565: the coast road, the walk from the Inn's churchyard to Totenhafen in the joined map. Built once, before
## the map scans doors, buyers, spawns and navigation, the way front_road.gd builds the freight road (that file is
## Kaltenbrunn's and stays as it is). The centre line, the two gate costs and the zones are world_links.json
## `coast_road`; the build numbers are data/gravelight/front_coast_road.json.
## A gate in the churchyard's north wall, a footbridge over the frozen stream, the old north road through the
## bluffs, down to the shingle, and in through the west gap of the quay's parapet.

const Cuts := preload("res://gravelight/world/rocket/surface_damage.gd")
const Art := preload("res://gravelight/world/front_road_art.gd")
const LANES := [-1.0, -0.68, -0.28, 0.28, 0.68, 1.0]

var centres: Array[Vector3] = []
var axes: Array[Vector3] = []
var widths: Array[float] = []
## Metres from the first gate, per row.
var along: Array[float] = []
var gates: Array[BuyDoor] = []
## Everything that is only drawn (the sail hides it for a viewer on U-1047's deck).
var art: Node3D
var _cfg: Dictionary
var _road: Dictionary
var _harbour: Node3D


static func build(root: Node3D, road: Dictionary, harbour: Node3D) -> Node3D:
	var line = new()
	line.name = "FrontCoastRoad"
	line._assemble(root, road, harbour)
	root.add_child(line)
	GLBus.door_opened.connect(line._gate_opened)
	return line


## A squad that walks in from the harbour finds the churchyard open behind the gate, and the Inn's door as the
## freight road's arrival leaves it.
func _gate_opened(id: StringName, _pid: int) -> void:
	if id != gates[0].door_id or not Net.is_authority() or GameState.is_zone_open(StringName(_road.requires[0])):
		return
	var map := get_parent() as MapRoot
	map.front_arrival(0, false)
	for path: String in _cfg.arrival_doors:
		var door := map.get_node_or_null(path) as BuyDoor
		if door != null and not door.boss_locked:
			door.open()


func _assemble(root: Node3D, road: Dictionary, harbour: Node3D) -> void:
	_road = road
	_cfg = GLData.load_json(str(road.detail))
	_harbour = harbour
	art = Node3D.new()
	art.name = "Art"
	add_child(art)
	_rows()
	var gap: Array = _cfg.wall.aperture
	_open(root, [root.get_node_or_null("Navigation/Geometry"), root.get_node_or_null("Geometry")],
		[root.get_node_or_null("StaticBatches")], _aabb(gap))
	var rail := harbour.get_node_or_null(str(_cfg.quay.rail)) as StaticBody3D
	if rail != null:
		rail.collision_layer = 0
		rail.hide()
	var groups: Array = []
	var batches := harbour.get_node_or_null("StaticBatches")
	if batches != null:
		groups = batches.get_children()
	_open(harbour, [], groups, _aabb(_cfg.quay.aperture))
	_geometry(root)
	_purchases()
	_population()


static func _aabb(a: Array) -> AABB:
	return AABB(Vector3(a[0][0], a[0][1], a[0][2]), Vector3(a[1][0], a[1][1], a[1][2]))


## The centre line cut into rows about row_m apart: every bend of the line is a row.
func _rows() -> void:
	var pts: Array = _road.points
	var half: Array = _cfg.half
	var y: float = _cfg.deck_y
	var total := 0.0
	_row(Vector3(pts[1][0], y, pts[1][2]), half[1], 0.0)
	for i: int in range(2, pts.size()):
		var from := Vector3(pts[i - 1][0], y, pts[i - 1][2])
		var to := Vector3(pts[i][0], y, pts[i][2])
		var length := from.distance_to(to)
		var pieces := maxi(1, ceili(length / float(_cfg.row_m)))
		for k: int in range(1, pieces + 1):
			var t := float(k) / pieces
			_row(from.lerp(to, t), lerpf(half[i - 1], half[i], t), total + length * t)
		total += length
	for i: int in centres.size():
		var before := centres[maxi(i - 1, 0)]
		var after := centres[mini(i + 1, centres.size() - 1)]
		axes.append(Vector3.UP.cross(after - before).normalized())


func _row(at: Vector3, half: float, metres: float) -> void:
	centres.append(at)
	widths.append(half)
	along.append(metres)


func point(row: int, lane: float) -> Vector3:
	return centres[row] + axes[row] * lane * (widths[row] - float(_cfg.nav_margin))


func _edge(row: int, side: int) -> Vector3:
	return centres[row] + axes[row] * widths[row] * side


## The row at or just before `metres` along the road.
func row_at(metres: float) -> int:
	var best := 0
	for i: int in along.size():
		if along[i] <= metres:
			best = i
	return mini(best, centres.size() - 2)


## Opens a gap: every long box collider that crosses it is split round it (a short one inside it is switched
## off), the baked meshes lose their triangles inside it, and loose dressing standing in it is hidden. Positions
## are in `frame`'s own space (the bodies and batches sit under it without a transform of their own).
func _open(frame: Node3D, holders: Array, batches: Array, gap: AABB) -> void:
	for holder: Variant in holders:
		if holder == null:
			continue
		for node: Node in (holder as Node).get_children():
			var wall := node as StaticBody3D
			if wall == null or wall.collision_layer == 0 or not is_zero_approx(wall.rotation.y):
				continue
			for shape: Node in wall.get_children():
				var cs := shape as CollisionShape3D
				if cs == null or cs.disabled or not cs.shape is BoxShape3D:
					continue
				var size: Vector3 = (cs.shape as BoxShape3D).size
				var mid := wall.position + cs.position
				if not AABB(mid - size * 0.5, size).intersects(gap):
					continue
				if size.z > size.x or size.z > 1.2:   # (a wall that runs along X, not the ground slab under it)
					continue
				cs.disabled = true
				var start := mid.x - size.x * 0.5
				var end := mid.x + size.x * 0.5
				for piece: Array in [[start, gap.position.x], [gap.end.x, end]]:
					if piece[1] - piece[0] > 0.05:
						_box(Vector3((piece[0] + piece[1]) * 0.5, mid.y, mid.z) + frame.position,
							Vector3(piece[1] - piece[0], size.y, size.z), 0.0, wall.collision_layer)
	for holder: Variant in batches:
		if holder == null:
			continue
		for child: Node in (holder as Node).get_children():
			var mi := child as MeshInstance3D
			if mi == null or mi.mesh == null or not (mi.transform * mi.get_aabb()).intersects(gap):
				continue
			var changed := false
			var replacement := ArrayMesh.new()
			for surface: int in mi.mesh.get_surface_count():
				var arrays := mi.mesh.surface_get_arrays(surface)
				if arrays[Mesh.ARRAY_INDEX] == null:
					continue
				if Cuts.cut_triangles(arrays, mi.transform, gap):
					changed = true
				if not (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty():
					replacement.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
					replacement.surface_set_material(replacement.get_surface_count() - 1, mi.mesh.surface_get_material(surface))
			if not changed:
				continue
			if replacement.get_surface_count() == 0:
				mi.hide()
			else:
				mi.mesh = replacement
	var dressing := frame.get_node_or_null("Dressing")
	if dressing != null:
		for group: Node in dressing.get_children():
			for prop: Node in group.get_children():
				if prop is Node3D and gap.has_point((group as Node3D).position + (prop as Node3D).position if group is Node3D else (prop as Node3D).position):
					(prop as Node3D).hide()


func _geometry(root: Node3D) -> void:
	var nav := NavigationMesh.new()
	var vertices := PackedVector3Array()
	for i: int in centres.size():
		for lane: float in LANES:
			vertices.append(point(i, lane))
	nav.vertices = vertices
	var blocked := {}
	for spec: Dictionary in _cfg.cover:
		blocked[Vector2i(row_at(spec.at_m), 1 if int(spec.side) < 0 else 3)] = true
	for i: int in centres.size() - 1:
		_deck(i)
		for lane: int in LANES.size() - 1:
			if blocked.has(Vector2i(i, lane)):
				continue
			var a := i * LANES.size() + lane
			var b := a + LANES.size()
			nav.add_polygon(PackedInt32Array([a, a + 1, b + 1, b]))
	# A sill under each gate: the deck ends in the gate's plane, and the ground beyond starts a hand's width on.
	for end: int in [0, centres.size() - 1]:
		var inward := (centres[end] - centres[1 if end == 0 else end - 1]).normalized()
		_box(centres[end] + inward * 0.42 - Vector3.UP * (float(_cfg.deck_y) + 0.146), Vector3(widths[end] * 2.0, 0.3, 1.0), atan2(inward.x, inward.z))
	var region := NavigationRegion3D.new()
	region.name = "CoastNavigation"
	region.navigation_layers = 1 << (int(_cfg.inn_layer) - 1)
	region.navigation_mesh = nav
	add_child(region)
	var from: Array = _cfg.link_from
	var to: Array = _cfg.link_to
	var bits: Dictionary = root.get("nav_zone_bits")
	var quay := 1 << (int(bits.get(StringName(str(_cfg.quay_zone)), int(_cfg.inn_layer))) - 1)
	_seam("YardSeam", Vector3(from[0], from[1], from[2]), centres[0].lerp(centres[1], 0.12), region.navigation_layers)
	_seam("QuaySeam", centres[-1].lerp(centres[-2], 0.25), _harbour.position + Vector3(to[0], to[1], to[2]),
		region.navigation_layers | quay)
	for spec: Dictionary in _cfg.cover:
		_cover(spec)
	for spec: Dictionary in _cfg.boards:
		_board(spec)
	_lamps()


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
	var far_lo := _edge(i + 1, -1)
	var far_hi := _edge(i + 1, 1)
	var hull := PackedVector3Array([lo, hi, far_hi, far_lo])
	var floor_body := StaticBody3D.new()
	floor_body.name = "Deck%d" % i
	var collider := CollisionShape3D.new()
	var slab := ConvexPolygonShape3D.new()
	var corners := PackedVector3Array()
	for pt: Vector3 in hull:
		corners.append(pt)
		corners.append(pt - Vector3.UP * 0.35)
	slab.points = corners
	collider.shape = slab
	floor_body.add_child(collider)
	floor_body.set_meta("surface", "snow")
	add_child(floor_body)
	var shell := Node3D.new()
	shell.name = "Reach%d" % i
	art.add_child(shell)
	Art.deck(shell, hull)
	var mid := (centres[i] + centres[i + 1]) * 0.5
	var bridge := LandscapeTerrain.stream_distance(mid.x, mid.z) < float(_cfg.bridge_m)
	if bridge:   # the footbridge's beams, under the planks
		for side: int in [-1, 1]:
			Props.strut(shell, _edge(i, side) - Vector3.UP * 0.2, _edge(i + 1, side) - Vector3.UP * 0.2, 0.3, "beam")
	for side: int in [-1, 1]:
		var a := _edge(i, side)
		var b := _edge(i + 1, side)
		var yaw := atan2(b.x - a.x, b.z - a.z)
		# The body-only layer of the Inn's own bounds: shots pass above the rails, nobody vaults into the scenery.
		_box((a + b) * 0.5 + Vector3.UP * 2.5, Vector3(0.2, 6, a.distance_to(b) + 0.2), yaw, 1 << 10)
		Art.fence(shell, a, b, bridge)
	Props.bake(shell)
	var zv := ZoneVolume.new()
	zv.name = "Zone_COAST_%d" % i
	var bounds := AABB(lo, Vector3.ZERO).expand(hi).expand(far_lo).expand(far_hi)
	zv.position = bounds.get_center()
	zv.size = bounds.size + Vector3(0.1, 5, 0.1)
	zv.zone_id = StringName(_road.zones[0])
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


## A sandbag wall across one shoulder's lane cell.
func _cover(spec: Dictionary) -> void:
	var i := row_at(spec.at_m)
	var side := int(spec.side)
	var a := point(i, side * 0.48)
	var b := point(i + 1, side * 0.48)
	var centre := (a + b) * 0.5
	var yaw := atan2(b.x - a.x, b.z - a.z)
	var length := minf(5.2, a.distance_to(b) - 0.4)
	var shell := Node3D.new()
	shell.name = "Cover%d" % i
	shell.position = centre
	shell.rotation.y = yaw
	art.add_child(shell)
	Props.sandbags(shell, Vector3(0, 0, -length * 0.5), Vector3(0, 0, length * 0.5), 4)
	_box(centre + Vector3.UP * 0.45, Vector3(0.6, 0.9, length + 0.15), yaw)
	Props.bake(shell)


## A notice board on the shoulder, outside the walking lanes, with a gun chalked on it.
func _board(spec: Dictionary) -> void:
	var i := row_at(spec.at_m)
	var side := int(spec.side)
	var t := clampf((float(spec.at_m) - along[i]) / maxf(0.01, along[i + 1] - along[i]), 0.0, 1.0)
	var foot := _edge(i, side).lerp(_edge(i + 1, side), t) - axes[i] * side * 0.22
	var run := _edge(i + 1, side) - _edge(i, side)
	var yaw := atan2(run.x, run.z)
	var shell := Node3D.new()
	shell.name = "Board%d" % i
	shell.position = foot
	shell.rotation.y = yaw
	art.add_child(shell)
	for z: float in [-0.85, 0.85]:
		Props.obox(shell, Vector3(0, 1.1, z), Vector3(0.12, 2.2, 0.12), "beam")
	Props.obox(shell, Vector3(0, 1.45, 0), Vector3(0.06, 1.0, 1.82), "planks")
	Props.obox(shell, Vector3(0, 2.0, 0), Vector3(0.3, 0.06, 2.0), "snow")
	Props.bake(shell)
	var title := Label3D.new()
	title.text = str(spec.get("text", ""))
	title.font_size = 30
	title.pixel_size = 0.004
	title.modulate = Color(0.86, 0.82, 0.7)
	title.position = Vector3(-side * 0.04, 1.84, 0)
	title.rotation.y = -side * PI * 0.5
	shell.add_child(title)
	var buy := WallBuy.new()
	buy.weapon_id = StringName(str(spec.buy))
	buy.name = "Chalk_%s" % spec.buy
	buy.position = foot + Basis(Vector3.UP, yaw) * Vector3(-side * 0.07, 1.35, 0)
	buy.rotation.y = yaw + side * PI * 0.5
	add_child(buy)


func _lamps() -> void:
	var c: Dictionary = _cfg.lamps
	var n := 0
	for metres: float in c.at_m:
		var i := row_at(metres)
		var side := 1 if n % 2 == 0 else -1
		var t := clampf((metres - along[i]) / maxf(0.01, along[i + 1] - along[i]), 0.0, 1.0)
		var foot := _edge(i, side).lerp(_edge(i + 1, side), t)
		var shell := Node3D.new()
		shell.name = "Lamp%d" % n
		shell.position = foot
		art.add_child(shell)
		Props.obox(shell, Vector3(0, 1.3, 0), Vector3(0.14, 2.6, 0.14), "beam")
		Props.obox(shell, Vector3(-axes[i].x * side * 0.3, 2.52, -axes[i].z * side * 0.3), Vector3(0.7, 0.08, 0.08), "beam",
			Vector3(0, rad_to_deg(atan2(-axes[i].z, axes[i].x)), 0))
		Props.obox(shell, Vector3(-axes[i].x * side * 0.55, 2.3, -axes[i].z * side * 0.55), Vector3(0.18, 0.28, 0.18), "lantern_glass")
		Props.bake(shell)
		var light := OmniLight3D.new()
		light.name = "CoastLamp%d" % n
		light.position = foot + Vector3(-axes[i].x * side * 0.55, 2.25, -axes[i].z * side * 0.55)
		light.light_color = Color(str(c.color))
		light.light_energy = c.energy
		light.omni_range = c.range_m
		light.shadow_enabled = false
		light.distance_fade_enabled = true
		light.distance_fade_begin = c.fade_begin_m
		light.distance_fade_length = c.fade_length_m
		art.add_child(light)
		n += 1


func _purchases() -> void:
	for i: int in _cfg.gates.size():
		var spec: Dictionary = _cfg.gates[i]
		var at := 0 if i == 0 else centres.size() - 1
		var door := BuyDoor.new()
		door.name = spec.id
		door.door_id = StringName(spec.id)
		door.label = spec.label
		door.position = centres[at] - Vector3.UP * float(_cfg.deck_y)
		door.rotation.y = atan2(-axes[at].z, axes[at].x)
		door.cost = _road.costs[i]
		door.opens_zone = StringName(_road.zones[i])
		if i > 0:
			door.also_opens = PackedStringArray([_road.zones[0], _cfg.quay_zone])
			door.art_style = &"steel"
		door.size = Vector3(widths[at] * 2.0 + 0.1, spec.height, 0.42)
		add_child(door)
		gates.append(door)


func _population() -> void:
	var metres := float(_cfg.spawn_first_m)
	var n := 0
	while metres <= float(_cfg.spawn_last_m):
		var i := row_at(metres)
		var marker := ZombieSpawn.new()
		marker.name = "CoastRise%d" % n
		marker.position = point(i, 0.8 if n % 2 == 0 else -0.8)
		marker.zone_id = StringName(_road.zones[0])
		marker.kind = &"ground"
		marker.player_zone_only = true
		marker.hide_from_m = _cfg.spawn_hide_m
		add_child(marker)
		metres += float(_cfg.spawn_every_m)
		n += 1
