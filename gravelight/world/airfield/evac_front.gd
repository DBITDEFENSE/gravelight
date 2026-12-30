class_name EvacFront
extends Node3D
## T-612 (the owner, 30 December: "Fix the exfil hangar currently it looks bad and the doors suck and don't make
## sense"): the front of hangar two. A courier with a 16 m span stood behind a boarded wall with two small doors: it
## could never have got in or out. The wall is now two great sliding leaves the width of the wings, hung on a rail that
## runs out past both corners. Each leaf has a steel wicket where a paid door already was (the same BuyDoors, prices and
## walking lanes). Buy either and both leaves roll apart; a boss who locks a wicket (BuyDoor.boss_lock) rolls them shut.
## The leaves follow the doors on every peer, so nothing here is replicated. World metres; built at load, the map's
## scene is not touched.

const Cuts := preload("res://gravelight/world/rocket/surface_damage.gd")
const X0: float = -115.7
const X1: float = -98.5
const JOINT: float = -107.45
const TOP: float = 5.45
const Z: float = 29.2            # the leaves' middle
const TRAVEL_S: float = 4.2
const WICKETS: Array = ["Door_Hangar2West", "Door_Hangar2"]

var leaves: Array[Node3D] = []
var open_k: float = 0.0          # 0 shut, 1 rolled apart
var _run: PackedFloat32Array = [-8.35, 9.05]
var _doors: Array[BuyDoor] = []
var _shut: Array[CollisionShape3D] = []
var _apart: Array[CollisionShape3D] = []
var _links: Array[NavigationLink3D] = []
var _want: bool = false
var _look: float = 0.0
var _panes: Array[MeshInstance3D] = []
var _lit: bool = false
var _rumble: AudioStreamPlayer3D


static func build(root: Node3D) -> EvacFront:
	var f: EvacFront = EvacFront.new()
	f.name = "EvacFront"
	root.add_child(f)
	for n: String in WICKETS:
		var d: BuyDoor = root.get_node_or_null("Gameplay/" + n) as BuyDoor
		if d != null:
			f._doors.append(d)
	f._take_out(root)
	f._dress_doors()
	f._solids()
	f._rail()
	for i: int in 2:
		f._leaf(i)
	f._pose()
	return f


## The boarded wall between the office and the east corner comes out of the map's meshes and its colliders.
func _take_out(root: Node3D) -> void:
	var hole: AABB = AABB(Vector3(X0, 0.03, 28.58), Vector3(X1 - X0, TOP - 0.03, 1.1))
	cut(root.get_node_or_null("StaticBatches"), hole)
	var geo: Node = root.get_node_or_null("NavigationAirfield/Geometry")
	if geo == null:
		return
	# every piece of the wall that stood in the opening, the one between the two wickets too (most have no name of their
	# own); `_solids` puts back what still stands
	for n: Node in geo.find_children("*", "CollisionShape3D", true, false):
		var cs: CollisionShape3D = n as CollisionShape3D
		var body: StaticBody3D = cs.get_parent() as StaticBody3D
		if body == null or not cs.shape is BoxShape3D:
			continue
		var size: Vector3 = (cs.shape as BoxShape3D).size
		var box: AABB = cs.global_transform * AABB(-size * 0.5, size)
		if box.position.z > 28.0 and box.end.z < 29.6 and box.end.y > 1.0 and box.intersects(hole.grow(0.02)):
			body.collision_layer = 0


## The paid doors' planks and chain go (the wicket is drawn on the leaf); their price plates move out onto it.
func _dress_doors() -> void:
	for d: BuyDoor in _doors:
		for c: Node in d._visual.get_children():
			if c is Label3D:
				var out: float = 0.13 if (c as Label3D).position.z > 0.0 else -0.13
				(c as Label3D).position = Vector3(0, 0.78, Z + out - d.global_position.z)
			elif c is Node3D:
				(c as Node3D).hide()


## Cuts `hole` (world) out of every merged mesh under `holder`. Match-local copies.
static func cut(holder: Node, hole: AABB) -> int:
	var n_cut: int = 0
	if holder == null:
		return 0
	for n: Node in holder.get_children():
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi == null or not mi.mesh is ArrayMesh or mi.mesh.get_surface_count() != 1 or not (mi.global_transform * mi.get_aabb()).intersects(hole):
			continue
		var arrays: Array = mi.mesh.surface_get_arrays(0)
		if not Cuts.cut_triangles(arrays, mi.global_transform, hole):
			continue
		n_cut += 1
		if (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty():
			mi.hide()
			continue
		var kept: ArrayMesh = ArrayMesh.new()
		kept.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		kept.surface_set_material(0, mi.mesh.surface_get_material(0))
		mi.mesh = kept
	return n_cut


func _box(lo: Vector3, hi: Vector3) -> CollisionShape3D:
	var body: StaticBody3D = get_node_or_null("Solid") as StaticBody3D
	if body == null:
		body = StaticBody3D.new()
		body.name = "Solid"
		body.collision_layer = 1
		body.collision_mask = 0
		add_child(body)
	var cs: CollisionShape3D = CollisionShape3D.new()
	var b: BoxShape3D = BoxShape3D.new()
	b.size = hi - lo
	cs.shape = b
	cs.position = (lo + hi) * 0.5
	body.add_child(cs)
	return cs


func _solids() -> void:
	_box(Vector3(-122.0, 0, 28.65), Vector3(X0, 7.0, 29.0))                 # the office's own front stays
	_box(Vector3(X0, TOP, 28.65), Vector3(-98.0, 7.0, 29.0))                # over the opening
	_box(Vector3(X1, 0, 28.65), Vector3(-98.0, TOP, 29.0))
	var at: float = X0
	for d: BuyDoor in _doors:
		var a: float = d.global_position.x - d.size.x * 0.5
		var b: float = d.global_position.x + d.size.x * 0.5
		_shut.append(_box(Vector3(at, 0, 28.65), Vector3(a, TOP, 29.3)))
		_shut.append(_box(Vector3(a, d.size.y, 28.65), Vector3(b, TOP, 29.3)))
		at = b
	_shut.append(_box(Vector3(at, 0, 28.65), Vector3(X1, TOP, 29.3)))
	for i: int in 2:
		var x0: float = (X0 if i == 0 else JOINT) + _run[i]
		var x1: float = (JOINT if i == 0 else X1) + _run[i]
		_apart.append(_box(Vector3(x0, 0, Z - 0.14), Vector3(x1, TOP, Z + 0.14)))
	# the dead cross the wall between the two lanes too, once it is gone
	for x: float in [-110.6, -101.6]:
		var l: NavigationLink3D = NavigationLink3D.new()
		l.start_position = Vector3(x, 0.3, 27.6)
		l.end_position = Vector3(x, 0.3, 30.6)
		l.bidirectional = true
		l.enabled = false
		add_child(l)
		_links.append(l)


## The rail over the opening and out past both corners, on portal frames, and the track in the ground.
func _rail() -> void:
	var g: Node3D = Props.group(self, "Rail", Vector3.ZERO)
	var a: float = X0 + _run[0] - 0.35
	var b: float = X1 + _run[1] + 0.25
	Props.block(g, Vector3(a, TOP + 0.02, Z - 0.2), Vector3(b, TOP + 0.3, Z + 0.24), "iron")
	Props.block(g, Vector3(a, TOP - 0.1, Z + 0.17), Vector3(b, TOP + 0.02, Z + 0.24), "olive_steel")
	Props.block(g, Vector3(a - 0.05, TOP + 0.3, Z - 0.34), Vector3(b + 0.05, TOP + 0.36, Z + 0.46), "zinc")
	Props.block(g, Vector3(a, TOP + 0.36, Z - 0.3), Vector3(b, TOP + 0.44, Z + 0.42), "snow")
	Props.block(g, Vector3(a, -0.02, Z - 0.07), Vector3(b, 0.028, Z + 0.07), "steel")
	Props.block(g, Vector3(X0, -0.02, Z - 0.5), Vector3(X1, 0.021, Z + 0.5), "concrete")
	for x: float in [a + 0.14, b - 0.14]:
		Props.block(g, Vector3(x - 0.13, 0, Z - 0.62), Vector3(x + 0.13, TOP + 0.02, Z - 0.36), "olive_steel")
		Props.strut(g, Vector3(x, 3.6, Z - 0.49), Vector3(x, TOP, Z + 0.1), 0.12, "iron")
		Props.block(g, Vector3(x - 0.26, 0, Z - 0.8), Vector3(x + 0.26, 0.22, Z - 0.2), "concrete")
	# the jambs, striped to the height of a wing
	for x: float in [X0 - 0.13, X1 + 0.13]:
		Props.block(g, Vector3(x - 0.13, 0, 28.6), Vector3(x + 0.13, TOP, 29.03), "olive_steel")
		for i: int in 7:
			Props.obox(g, Vector3(x, 0.3 + i * 0.42, 29.045), Vector3(0.3, 0.13, 0.03), "yellow_paint" if i % 2 == 0 else "black_paint", Vector3(0, 0, 24))
	Props.bake(g)


## One leaf: a steel frame boarded upright, a glazed band under the head, braces, a kick plate, rollers and its wicket.
func _leaf(i: int) -> void:
	var x0: float = X0 if i == 0 else JOINT
	var x1: float = JOINT if i == 0 else X1
	var w: float = x1 - x0
	var d: BuyDoor = _doors[i] if i < _doors.size() else null
	var wx: float = d.global_position.x if d != null else INF
	var ww: float = d.size.x if d != null else 0.0
	var wh: float = d.size.y if d != null else 0.0
	var g: Node3D = Props.group(self, "Leaf%d" % i, Vector3.ZERO)
	leaves.append(g)
	# the boards, round the wicket
	var parts: Array = [[x0 + 0.1, x1 - 0.1, wh, 3.66]] if d != null else [[x0 + 0.1, x1 - 0.1, 0.06, 3.66]]
	if d != null:
		parts.append([x0 + 0.1, wx - ww * 0.5, 0.06, wh])
		parts.append([wx + ww * 0.5, x1 - 0.1, 0.06, wh])
	for p: Array in parts:
		if float(p[1]) - float(p[0]) > 0.02:
			Props.block(g, Vector3(p[0], p[2], Z - 0.035), Vector3(p[1], p[3], Z + 0.035), "board_wood_v")
	# the frame: stiles, rails, mullions
	for x: float in [x0 + 0.07, x1 - 0.07]:
		Props.block(g, Vector3(x - 0.07, 0.05, Z - 0.09), Vector3(x + 0.07, TOP - 0.12, Z + 0.09), "enamel_green")
	for y: float in [3.72, TOP - 0.2]:
		Props.block(g, Vector3(x0, y - 0.08, Z - 0.09), Vector3(x1, y + 0.08, Z + 0.09), "enamel_green")
	for side: Array in [[x0, wx - ww * 0.5], [wx + ww * 0.5, x1]] if d != null else [[x0, x1]]:
		if float(side[1]) - float(side[0]) > 0.3:
			Props.block(g, Vector3(side[0], 0.05, Z - 0.09), Vector3(side[1], 0.34, Z + 0.1), "olive_steel")
			Props.block(g, Vector3(side[0], 2.38, Z - 0.07), Vector3(side[1], 2.5, Z + 0.08), "enamel_green")
	# the glazed band: eight panes a leaf, lit from inside
	for k: int in range(1, 8):
		var x: float = lerpf(x0 + 0.1, x1 - 0.1, k / 8.0)
		Props.block(g, Vector3(x - 0.028, 3.8, Z - 0.05), Vector3(x + 0.028, TOP - 0.28, Z + 0.05), "enamel_green")
	Props.block(g, Vector3(x0 + 0.1, 4.47, Z - 0.05), Vector3(x1 - 0.1, 4.52, Z + 0.05), "enamel_green")
	# braces from the foot to the head of the boards, in the clear bays, both faces
	var bays: Array = [[x0 + 0.2, wx - ww * 0.5 - 0.15], [wx + ww * 0.5 + 0.15, x1 - 0.2]] if d != null else [[x0 + 0.2, x1 - 0.2]]
	for bay: Array in bays:
		if float(bay[1]) - float(bay[0]) > 1.6:
			for z: float in [Z - 0.075, Z + 0.075]:
				Props.strut(g, Vector3(bay[0], 0.4, z), Vector3(bay[1], 2.34, z), 0.085, "enamel_green")
				Props.strut(g, Vector3(bay[0], 2.34, z + 0.012), Vector3(bay[1], 0.4, z + 0.012), 0.085, "enamel_green")
	if d != null:
		_wicket(g, wx, ww, wh)
	for x: float in [x0 + 0.8, (x0 + x1) * 0.5, x1 - 0.8]:   # hangers on the rail, rollers on the track
		Props.block(g, Vector3(x - 0.2, TOP - 0.14, Z - 0.05), Vector3(x + 0.2, TOP + 0.02, Z + 0.05), "iron")
		Props.cyl(g, Vector3(x, 0.07, Z), 0.09, 0.07, "steel", Vector3(90, 0, 0))
	# the pull: a bar at the joint, both faces
	var px: float = x1 - 0.3 if i == 0 else x0 + 0.42
	for z: float in [Z - 0.16, Z + 0.16]:
		if d == null or absf(px - wx) > ww * 0.5:
			Props.pipe(g, Vector3(px, 0.9, z), Vector3(px, 1.9, z), 0.022, "steel")
	Props.stencil(g, Vector3((x0 + x1) * 0.5 if i == 0 else (wx + ww * 0.5 + x1) * 0.5, 3.1, Z + 0.05), 180, "EVAC" if i == 0 else "02", 130, Color(0.93, 0.89, 0.76, 0.95), 0.0085)
	Props.settle(g)
	Props.bake(g)
	# (the panes stay a mesh of their own: dark until the field's generator lights the bays behind them)
	_panes.append(Props.block(g, Vector3(x0 + 0.14, 3.8, Z - 0.012), Vector3(x1 - 0.14, TOP - 0.28, Z + 0.012), "window_dark", false))


func _light_panes() -> void:
	var on: bool = GameState.has_flag(&"airfield_power")
	if on == _lit:
		return
	_lit = on
	for p: MeshInstance3D in _panes:
		p.material_override = Mats.get_mat("window_lit" if on else "window_dark")


## The way in while the leaves are shut: a steel door in its own frame, a porthole, a lamp hood. It is the paid door's
## picture (the BuyDoor keeps its lock, price and prompt).
func _wicket(g: Node3D, x: float, w: float, h: float) -> void:
	var a: float = x - w * 0.5
	var b: float = x + w * 0.5
	for e: float in [a - 0.05, b + 0.05]:
		Props.block(g, Vector3(e - 0.06, 0.03, Z - 0.13), Vector3(e + 0.06, h + 0.1, Z + 0.13), "crane_yellow")
	Props.block(g, Vector3(a - 0.11, h, Z - 0.13), Vector3(b + 0.11, h + 0.12, Z + 0.13), "crane_yellow")
	for s: float in [-1.0, 1.0]:   # a pair, meeting in the middle
		var c: float = x + s * w * 0.25
		Props.block(g, Vector3(c - w * 0.25 + 0.012, 0.05, Z - 0.03), Vector3(c + w * 0.25 - 0.012, h - 0.01, Z + 0.03), "olive_steel")
		for y: float in [0.5, 1.12, h - 0.2]:
			Props.block(g, Vector3(c - w * 0.25 + 0.06, y - 0.035, Z - 0.05), Vector3(c + w * 0.25 - 0.06, y + 0.035, Z + 0.05), "olive_steel")
		Props.cyl(g, Vector3(c, 1.62, Z), 0.2, 0.1, "iron", Vector3(90, 0, 0))
		Props.cyl(g, Vector3(c, 1.62, Z), 0.15, 0.115, "window_lit", Vector3(90, 0, 0))
		for z: float in [Z - 0.09, Z + 0.09]:
			Props.pipe(g, Vector3(x + s * 0.12, 0.95, z), Vector3(x + s * 0.12, 1.3, z), 0.016, "steel")
	Props.obox(g, Vector3(x, h + 0.42, Z + 0.3), Vector3(w * 0.8, 0.05, 0.5), "zinc", Vector3(14, 0, 0))
	Props.block(g, Vector3(x - 0.16, h + 0.2, Z + 0.09), Vector3(x + 0.16, h + 0.3, Z + 0.2), "bulb_warm", false)


func _process(delta: float) -> void:
	_look -= delta
	if _look <= 0.0:
		_look = 0.2
		_light_panes()
		var go: bool = not _doors.is_empty()
		for d: BuyDoor in _doors:
			go = go and is_instance_valid(d) and not d.blocks()
		if go != _want:
			_want = go
			_rolling()
	var to: float = 1.0 if _want else 0.0
	if open_k == to:
		return
	open_k = move_toward(open_k, to, delta / TRAVEL_S)
	_pose()
	if open_k == to and _rumble != null:
		_rumble.stop()


func _rolling() -> void:
	if not is_inside_tree():
		return
	AudioDirector.play_3d("kran_rail_screech", Vector3((X0 + X1) * 0.5, 5.0, Z), 0.0)
	AudioDirector.play_3d("chain_clank", Vector3((X0 + X1) * 0.5, 2.0, Z), 2.0)
	_rumble = AudioDirector.play_3d("ore_cart_rumble", Vector3((X0 + X1) * 0.5, 0.5, Z), 2.0) as AudioStreamPlayer3D


func _pose() -> void:
	var e: float = smoothstep(0.0, 1.0, open_k)
	for i: int in leaves.size():
		leaves[i].position.x = _run[i] * e
	for cs: CollisionShape3D in _shut:
		cs.set_deferred(&"disabled", open_k > 0.12)
	for cs: CollisionShape3D in _apart:
		cs.set_deferred(&"disabled", open_k < 0.95)
	for l: NavigationLink3D in _links:
		l.enabled = open_k > 0.9
