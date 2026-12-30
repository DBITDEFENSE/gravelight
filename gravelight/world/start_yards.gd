class_name StartYards
extends Node3D
## T-614 (the owner, 30 December: "The starting area in Kaltenbrunn and toten need to be expanded and larger"), One
## Front only (all three places start there):
##   Kaltenbrunn: the yard's west wall comes down north of the offices, and behind it lies the timber yard, round two
##   sides of the office building: 1,010 m2 more beside the old yard's 1,280.
##   Totenhafen: the quay's parapet comes away along its whole open front, and a timber wharf runs out over the shingle
##   to the moored trawler, under the Express: 900 m2 more beside the old quay's 930.
## The zombies' windows that stood in what came down move out to the new edge. The walk mesh of each is a region of its
## own on the start zone's layer, laid against the old one's border (the navigation server joins them), before
## TransitSite.finish cuts the solid things out of it. The districts' scenes are not touched.
## Everything is written in world metres.

const Site := preload("res://gravelight/world/transit_site.gd")
const YARD := Rect2(152.5, 150.3, 37.4, 45.2)          # all of it; the offices stand in its south-east
const YARD_ARM := Rect2(152.5, 150.3, 37.4, 7.4)       # the way in, north of the offices
const YARD_BODY := Rect2(152.5, 157.7, 21.0, 37.8)     # west of them
const WHARF := Rect2(33.6, -266.6, 60.4, 16.6)
const TILE: float = 3.0
const NAV_Y: float = 0.3

var map: MapRoot
var art: Node3D              # the district's own dressing holds it, so it streams with the district
var _g: Node3D
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


static func build(root: MapRoot) -> void:
	for id: String in ["Kaltenbrunn", "Totenhafen"]:
		var d: Node3D = root.get_node_or_null(id) as Node3D
		if d == null:
			continue
		var y: StartYards = StartYards.new()
		y.name = "StartYard" + id
		y.map = root
		root.add_child(y)
		y.art = Node3D.new()
		y.art.name = "StartYard"
		(d.get_node_or_null("Dressing") if d.has_node("Dressing") else d).add_child(y.art)
		y.art.global_transform = Transform3D.IDENTITY
		y._rng.seed = 614 + id.length()
		if id == "Kaltenbrunn":
			y._timber_yard(d)
			mind_piers(root, YARD)
		else:
			y._wharf(d)
			mind_piers(root, WHARF)


# ---------------------------------------------------------------- taking down

## Takes `hole` out of the district: its merged meshes are cut, its box colliders keep what lies outside it.
static func open_up(d: Node3D, hole: AABB) -> void:
	var holders: Array = [d.get_node_or_null("StaticBatches"), d.get_node_or_null("Dressing")]
	if holders[0] != null:
		holders.append_array((holders[0] as Node).get_children().filter(func(n: Node) -> bool: return String(n.name).begins_with("VisGroup")))
	for h: Variant in holders:
		if h != null:
			EvacFront.cut(h as Node, hole)
	var geo: Node = d.get_node_or_null("Geometry")
	if geo == null:
		return
	for n: Node in geo.get_children():
		var body: StaticBody3D = n as StaticBody3D
		if body == null or body.collision_layer & 1 == 0:
			continue
		for c: Node in body.get_children():
			var cs: CollisionShape3D = c as CollisionShape3D
			if cs == null or cs.disabled or not cs.shape is BoxShape3D:
				continue
			var size: Vector3 = (cs.shape as BoxShape3D).size
			var box: AABB = cs.global_transform * AABB(-size * 0.5, size)
			if box.position.y < -0.4 or not box.intersects(hole):
				continue
			cs.disabled = true
			for part: AABB in rest(box, hole):
				var keep: CollisionShape3D = CollisionShape3D.new()
				var b: BoxShape3D = BoxShape3D.new()
				b.size = part.size
				keep.shape = b
				body.add_child(keep)
				keep.global_transform = Transform3D(Basis.IDENTITY, part.get_center())


## What is left of `box` beside `hole` along its longer side (pure): none, one or two boxes.
static func rest(box: AABB, hole: AABB) -> Array[AABB]:
	var out: Array[AABB] = []
	var axis: int = Vector3.AXIS_X if box.size.x >= box.size.z else Vector3.AXIS_Z
	var before: float = hole.position[axis] - box.position[axis]
	var after: float = box.end[axis] - hole.end[axis]
	if before > 0.05:
		var a: AABB = box
		a.size[axis] = before
		out.append(a)
	if after > 0.05:
		var b: AABB = box
		b.position[axis] = hole.end[axis]
		b.size[axis] = after
		out.append(b)
	return out


## The train's piers that stand on new ground: the walk mesh goes round them too (they stood in the sea or the wood).
static func mind_piers(root: Node3D, ground: Rect2) -> int:
	var line: Node = root.get_node_or_null("FrontExpress")
	if line == null:
		return 0
	var n_piers: int = 0
	for n: Node in line.find_children("*", "CollisionShape3D", true, false):
		var cs: CollisionShape3D = n as CollisionShape3D
		if cs.disabled or not cs.shape is BoxShape3D or cs.is_in_group(Site.GROUP):
			continue
		var size: Vector3 = (cs.shape as BoxShape3D).size
		var box: AABB = cs.global_transform * AABB(-size * 0.5, size)
		if box.position.y > 1.6 or box.end.y < 0.6 or not ground.intersects(Rect2(box.position.x, box.position.z, box.size.x, box.size.z)):
			continue
		# (its outline on the mesh is square to the world, on the navigation server's lattice, from the ground up: T-606)
		var mark: CollisionShape3D = CollisionShape3D.new()
		var square: BoxShape3D = BoxShape3D.new()
		square.size = Vector3(snappedf(box.size.x + 0.9, 0.5) - 0.9, 2.0, snappedf(box.size.z + 0.9, 0.5) - 0.9)
		mark.shape = square
		mark.disabled = true
		mark.set_meta("aprons", Vector2.ZERO)
		mark.set_meta("stage", true)
		mark.add_to_group(Site.GROUP)
		cs.add_sibling(mark)
		mark.global_transform = Transform3D(Basis.IDENTITY, Vector3(snappedf(box.get_center().x, 0.25), 1.0, snappedf(box.get_center().z, 0.25)))
		n_piers += 1
	return n_piers


## A window the dead come in by, with its boards and its spawn place, moved as one.
static func move_window(d: Node3D, id: String, by: Vector3) -> void:
	for p: String in ["Gameplay/" + id, "Gameplay/Spawn_" + id]:
		var n: Node3D = d.get_node_or_null(p) as Node3D
		if n != null:
			n.global_position += by


# ---------------------------------------------------------------- the carpenter

func _part(n: String) -> Node3D:
	_g = Props.group(art, n, Vector3.ZERO)
	return _g


func _done() -> void:
	Props.settle(_g)
	Props.bake(_g)


func _solid(lo: Vector3, hi: Vector3, nav: bool = true) -> void:
	Site.solid(self, (lo + hi) * 0.5, hi - lo, nav)
	if nav:
		var s: Node = get_node("Structure")
		s.get_child(s.get_child_count() - 1).set_meta("stage", true)


func _wall(lo: Vector3, hi: Vector3, key: String) -> void:
	Props.block(_g, lo, hi, key)
	_solid(lo, hi, false)


## The wall nobody sees over a fence or a kerb: it stops a body, not a shot.
func _edge(a: Vector2, b: Vector2) -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.collision_layer = 1 << 10
	body.collision_mask = 0
	var cs: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(maxf(absf(b.x - a.x), 0.3), 7.0, maxf(absf(b.y - a.y), 0.3))
	cs.shape = box
	body.add_child(cs)
	body.position = Vector3((a.x + b.x) * 0.5, 3.0, (a.y + b.y) * 0.5)
	add_child(body)


func _lamp(at: Vector3, energy: float, reach: float, tint: String = "ffc27a", gone: float = 60.0) -> void:
	var l: OmniLight3D = OmniLight3D.new()
	l.position = at
	l.light_color = Color(tint)
	l.light_energy = energy
	l.omni_range = reach
	l.omni_attenuation = 1.15
	l.distance_fade_enabled = true
	l.distance_fade_begin = gone * 0.75
	l.distance_fade_length = gone * 0.25
	art.add_child(l)


## A mast with a shaded lamp each way it is asked for.
func _mast(at: Vector3, h: float, arms: Array, energy: float = 3.0) -> void:
	Props.cyl(_g, at + Vector3.UP * h * 0.5, 0.085, h, "beam")
	Props.cyl(_g, at + Vector3.UP * 0.2, 0.16, 0.4, "iron")
	for a: Vector3 in arms:
		var tip: Vector3 = at + Vector3(a.x, h - 0.25, a.z)
		Props.strut(_g, at + Vector3.UP * (h - 0.1), tip, 0.045, "iron", true)
		Props.strut(_g, at + Vector3.UP * (h - 0.9), at.lerp(tip, 0.6) * Vector3(1, 0, 1) + Vector3.UP * (h - 0.2), 0.03, "iron", true)
		Props.cone(_g, tip + Vector3.DOWN * 0.1, 0.27, 0.2, "enamel_green")
		Props.ball(_g, tip + Vector3.DOWN * 0.2, Vector3.ONE * 0.15, "bulb_warm")
		_lamp(tip + Vector3.DOWN * 0.45, energy, 10.5)
	_solid(at - Vector3(0.14, 0, 0.14), at + Vector3(0.14, h, 0.14))


## The zone's own walk mesh nearest this ground: whose layer the new one takes.
static func _region_of(d: Node3D, at: Vector3) -> NavigationRegion3D:
	var best: NavigationRegion3D = null
	var best_d: float = INF
	for n: Node in d.get_node("Navigation").get_children():
		var r: NavigationRegion3D = n as NavigationRegion3D
		if r == null or r.navigation_mesh == null:
			continue
		for v: Vector3 in r.navigation_mesh.get_vertices():
			var dd: float = (r.global_transform * v).distance_squared_to(at)
			if dd < best_d:
				best_d = dd
				best = r
	return best


## Where the old mesh ends on this side: the extreme x or z of its points inside `area` (world).
static func _border(r: NavigationRegion3D, area: Rect2, axis: int, lowest: bool) -> float:
	var out: float = INF if lowest else -INF
	for v: Vector3 in r.navigation_mesh.get_vertices():
		var w: Vector3 = r.global_transform * v
		if absf(w.y - NAV_Y) < 0.6 and area.has_point(Vector2(w.x, w.z)):
			out = minf(out, w[axis]) if lowest else maxf(out, w[axis])
	return out


## Level ground as a lattice of small tiles (a wall cut out of one great tile leaves slivers).
func _walk(n: String, rects: Array, layers: int, xs: Array, zs: Array) -> void:
	var verts: PackedVector3Array = PackedVector3Array()
	for z: float in zs:
		for x: float in xs:
			verts.append(Vector3(x, NAV_Y, z))
	var nav: NavigationMesh = NavigationMesh.new()
	nav.vertices = verts
	for j: int in zs.size() - 1:
		for i: int in xs.size() - 1:
			var c: Vector2 = Vector2((float(xs[i]) + float(xs[i + 1])) * 0.5, (float(zs[j]) + float(zs[j + 1])) * 0.5)
			if rects.any(func(r: Rect2) -> bool: return r.has_point(c)):
				var a: int = j * xs.size() + i
				nav.add_polygon(PackedInt32Array([a, a + 1, a + xs.size() + 1, a + xs.size()]))
	var region: NavigationRegion3D = NavigationRegion3D.new()
	region.name = n
	region.navigation_mesh = nav
	region.navigation_layers = layers
	map.add_child(region)   # (a child of the map: TransitSite.finish looks there)


## Lines from a to b, `must` among them, none further apart than TILE.
static func _lines(must: Array) -> Array:
	var out: Array = [must[0]]
	for i: int in range(1, must.size()):
		var n: int = ceili((float(must[i]) - float(must[i - 1])) / TILE)
		for k: int in range(1, n):
			out.append(snappedf(lerpf(float(must[i - 1]), float(must[i]), float(k) / n), 0.25))
		out.append(must[i])
	return out


func _zone(d: Node3D, id: StringName, r: Rect2) -> void:
	var like: ZoneVolume = null
	for n: Node in d.find_children("*", "ZoneVolume", true, false):
		if (n as ZoneVolume).zone_id == id:
			like = n as ZoneVolume
			break
	var z: ZoneVolume = ZoneVolume.new()
	z.zone_id = id
	z.roam = true if like == null else like.roam
	z.position = Vector3(r.get_center().x, 0, r.get_center().y)
	z.size = Vector3(r.size.x, 8.0, r.size.y)
	add_child(z)


func _risers(d: Node3D, id: StringName, at: Array) -> void:
	for i: int in at.size():
		var s: ZombieSpawn = ZombieSpawn.new()
		s.name = "Riser%d" % i
		s.zone_id = id
		s.kind = &"ground"
		s.position = at[i]
		add_child(s)


# ---------------------------------------------------------------- Kaltenbrunn: the timber yard

func _timber_yard(d: Node3D) -> void:
	open_up(d, AABB(Vector3(189.55, 0.02, 150.35), Vector3(0.9, 7.0, 7.45)))
	open_up(d, AABB(Vector3(153.0, 0.04, 150.4), Vector3(22.0, 5.0, 6.0)))   # (a snow heap's foot where the yard's north side is)
	move_window(d, "W_A_W", Vector3(152.5 - 190.0, 0, 6.5))
	_zone(d, &"A_MINEHEAD", YARD_ARM)
	_zone(d, &"A_MINEHEAD", YARD_BODY)
	_risers(d, &"A_MINEHEAD", [Vector3(164.0, 0, 176.0), Vector3(158.5, 0, 191.5), Vector3(178.0, 0, 152.6)])
	var old: NavigationRegion3D = _region_of(d, Vector3(192.0, NAV_Y, 154.0))
	var east: float = _border(old, Rect2(189.0, 150.5, 4.0, 7.2), Vector3.AXIS_X, true)
	if not is_finite(east):
		east = 190.5
	var w: float = YARD.position.x + 0.65
	_walk("TimberYardWalk", [Rect2(w, 150.95, east - w, 6.1), Rect2(w, 157.05, 172.75 - w, 37.8)], old.navigation_layers,
		_lines([w, 172.75, east]), _lines([150.95, 157.05, 194.85]))
	# --- the ground: trodden where the squad and the tubs go, the old wall's line, sleepers
	_part("Ground")
	for r: Array in [[153, 150.6, 190.6, 157.6], [155.5, 157.0, 171.0, 194.8]]:
		Props.block(_g, Vector3(r[0], -0.1, r[1]), Vector3(r[2], 0.012, r[3]), "snow_trodden", false)
	for t: Array in [[156.8, 151.5, 156.8, 195.0]]:
		for s: float in [-0.3, 0.3]:
			Props.block(_g, Vector3(float(t[0]) + s - 0.03, 0.0, t[1]), Vector3(float(t[0]) + s + 0.03, 0.085, t[3]), "steel", false)
		for i: int in 60:
			Props.obox(_g, Vector3(t[0], 0.02, float(t[1]) + 0.35 + i * 0.72), Vector3(1.05, 0.06, 0.2), "beam", Vector3(0, _rng.randf_range(-3, 3), 0))
	for i: int in 26:   # bark, chips and boot-black slush
		Props.ball(_g, Vector3(_rng.randf_range(155, 171), 0.0, _rng.randf_range(152, 194)), Vector3(_rng.randf_range(0.5, 1.7), 0.03, _rng.randf_range(0.4, 1.3)), "dirt" if i % 3 else "coal")
	_done()
	# --- the walls: brick like the old yard's, capped, with the window that moved
	_part("Walls")
	var h: float = 3.3
	var x0: float = YARD.position.x
	var wz: float = 160.5   # the window
	_wall(Vector3(x0 - 0.3, 0, 150.0), Vector3(x0, h, wz - 0.8), "brick")
	_wall(Vector3(x0 - 0.3, 0, wz + 0.8), Vector3(x0, h, 195.8), "brick")
	_wall(Vector3(x0 - 0.3, 0, wz - 0.8), Vector3(x0, 0.9, wz + 0.8), "brick")
	_wall(Vector3(x0 - 0.3, 2.2, wz - 0.8), Vector3(x0, h, wz + 0.8), "brick")
	_wall(Vector3(x0, 0, 150.0), Vector3(189.86, h, 150.3), "brick")
	_wall(Vector3(x0, 0, 195.5), Vector3(174.0, h, 195.8), "brick")
	for c: Array in [[x0 - 0.38, 149.92, x0 + 0.08, 195.88], [x0 - 0.38, 149.92, 189.9, 150.38], [x0 - 0.38, 195.42, 174.0, 195.88]]:
		Props.block(_g, Vector3(c[0], h, c[1]), Vector3(c[2], h + 0.14, c[3]), "concrete")
		Props.block(_g, Vector3(float(c[0]) + 0.03, h + 0.14, float(c[1]) + 0.03), Vector3(float(c[2]) - 0.03, h + 0.24, float(c[3]) - 0.03), "snow")
	for z: float in [153.2, 157.6, 165.0, 171.0, 177.0, 183.0, 189.0, 194.6]:
		Props.block(_g, Vector3(x0, 0, z - 0.24), Vector3(x0 + 0.14, h, z + 0.24), "brick")
	for x: float in [158.0, 164.0, 170.0, 176.0, 182.0, 188.0]:
		Props.block(_g, Vector3(x - 0.24, 0, 150.3), Vector3(x + 0.24, h, 150.44), "brick")
	for y: Array in [[0.82, 0.92], [2.2, 2.32]]:
		Props.block(_g, Vector3(x0 - 0.36, y[0], wz - 0.95), Vector3(x0 + 0.06, y[1], wz + 0.95), "concrete")
	for s: Array in [[Vector3(x0 - 0.15, h + 0.2, 150.2), Vector3(x0 - 0.15, h + 0.2, 195.6)], [Vector3(x0, h + 0.2, 150.15), Vector3(189.6, h + 0.2, 150.15)], [Vector3(x0, h + 0.2, 195.65), Vector3(173.8, h + 0.2, 195.65)]]:
		var n: int = int((s[0] as Vector3).distance_to(s[1]) / 6.0)
		for i: int in n:
			Props.barbed_wire(_g, (s[0] as Vector3).lerp(s[1], float(i) / n), (s[0] as Vector3).lerp(s[1], float(i + 1) / n), Vector3.ZERO, 0.55)
	# what is left of the wall that came down: two gate piers and the painted arm between them, up
	for z: float in [150.75, 157.35]:
		Props.block(_g, Vector3(189.62, 0, z - 0.33), Vector3(190.38, 3.5, z + 0.33), "brick")
		Props.block(_g, Vector3(189.54, 3.5, z - 0.41), Vector3(190.46, 3.66, z + 0.41), "concrete")
		Props.ball(_g, Vector3(190.0, 3.72, z), Vector3(0.8, 0.22, 0.7), "snow")
		_solid(Vector3(189.62, 0, z - 0.33), Vector3(190.38, 3.5, z + 0.33))
	Props.strut(_g, Vector3(190.0, 1.0, 151.25), Vector3(190.0, 5.6, 151.7), 0.11, "enamel_white", true)
	for k: float in [0.2, 0.5, 0.8]:
		Props.strut(_g, Vector3(190.0, 1.0, 151.25).lerp(Vector3(190.0, 5.6, 151.7), k), Vector3(190.0, 1.0, 151.25).lerp(Vector3(190.0, 5.6, 151.7), k + 0.1), 0.118, "red_paint", true)
	Props.block(_g, Vector3(189.8, 0, 151.12), Vector3(190.2, 1.15, 151.42), "iron")
	Props.obox(_g, Vector3(189.95, 4.35, 154.05), Vector3(0.1, 0.62, 5.6), "enamel_green")
	for z: float in [151.4, 156.7]:
		Props.pipe(_g, Vector3(189.95, 3.5, z), Vector3(189.95, 4.7, z), 0.045, "iron")
	Props.stencil(_g, Vector3(190.02, 4.35, 154.05), -90, "TIMBER   YARD", 74, Color("efe6be"), 0.0062)
	Props.stencil(_g, Vector3(189.88, 4.35, 154.05), 90, "HEADFRAME", 74, Color("efe6be"), 0.0062)
	_done()
	_edge(Vector2(x0 - 0.15, 150.0), Vector2(x0 - 0.15, wz - 0.8))
	_edge(Vector2(x0 - 0.15, wz + 0.8), Vector2(x0 - 0.15, 195.8))
	_edge(Vector2(x0, 150.15), Vector2(189.8, 150.15))
	_edge(Vector2(x0, 195.65), Vector2(174.0, 195.65))
	_saw_shed()
	_stacks()
	_yard_lamps()


## The open saw shed against the west wall: six posts, a snowed roof, a bench saw, a rack of blades, the stove.
func _saw_shed() -> void:
	_part("SawShed")
	var a: Vector3 = Vector3(159.3, 0, 167.5)
	var b: Vector3 = Vector3(166.8, 0, 178.0)
	for x: float in [a.x + 0.15, b.x - 0.15]:
		for z: float in [a.z + 0.15, (a.z + b.z) * 0.5, b.z - 0.15]:
			Props.block(_g, Vector3(x - 0.13, 0, z - 0.13), Vector3(x + 0.13, 3.3 if x < 162.0 else 4.1, z + 0.13), "beam")
			Props.block(_g, Vector3(x - 0.24, 0, z - 0.24), Vector3(x + 0.24, 0.22, z + 0.24), "stone")
			_solid(Vector3(x - 0.15, 0, z - 0.15), Vector3(x + 0.15, 3.3, z + 0.15))
	for z: float in [a.z + 0.15, (a.z + b.z) * 0.5, b.z - 0.15]:
		Props.strut(_g, Vector3(a.x - 0.3, 3.32, z), Vector3(b.x + 0.3, 4.2, z), 0.2, "beam")
		Props.strut(_g, Vector3(a.x + 0.2, 2.5, z), Vector3(a.x + 1.3, 3.45, z), 0.12, "beam")
		Props.strut(_g, Vector3(b.x - 0.2, 3.2, z), Vector3(b.x - 1.3, 3.95, z), 0.12, "beam")
	var mid: Vector3 = Vector3((a.x + b.x) * 0.5, 3.92, (a.z + b.z) * 0.5)
	var tilt: float = rad_to_deg(atan2(0.88, b.x - a.x + 0.6))
	Props.obox(_g, mid, Vector3(b.x - a.x + 1.3, 0.09, b.z - a.z + 1.0), "zinc", Vector3(0, 0, tilt))
	Props.obox(_g, mid + Vector3.UP * 0.12, Vector3(b.x - a.x + 1.2, 0.16, b.z - a.z + 0.9), "snow", Vector3(0, 0, tilt))
	Site.solid(self, mid, Vector3(b.x - a.x + 1.3, 0.3, b.z - a.z + 1.0), false)
	# the bench saw with its blade, a half-cut trunk on it, sawdust under it
	var s: Vector3 = Vector3(163.2, 0, 172.8)
	Props.block(_g, s + Vector3(-0.55, 0.0, -1.5), s + Vector3(0.55, 0.78, 1.5), "iron")
	Props.block(_g, s + Vector3(-0.75, 0.78, -2.3), s + Vector3(0.75, 0.86, 2.3), "steel")
	Props.cyl(_g, s + Vector3(0.1, 0.86, 0), 0.42, 0.012, "chrome_worn", Vector3(0, 0, 90))
	Props.cyl(_g, s + Vector3(-0.22, 1.05, 0.5), 0.19, 3.4, "pine", Vector3(90, 0, 0))
	Props.ball(_g, s + Vector3(0.2, 0.0, 0.2), Vector3(2.6, 0.3, 2.9), "straw_floor")
	Props.block(_g, s + Vector3(-0.3, 0.1, 1.7), s + Vector3(0.3, 0.7, 2.3), "machine_green")
	_solid(s + Vector3(-0.75, 0, -2.3), s + Vector3(0.75, 1.1, 2.3))
	Props.oil_drum(_g, Vector3(160.1, 0, 177.1), "rust")
	Props.oil_drum(_g, Vector3(160.85, 0, 177.3), "olive_drab")
	_solid(Vector3(159.75, 0, 176.75), Vector3(161.2, 0.95, 177.65))
	Props.stencil(_g, Vector3(166.98, 3.4, 172.75), -90, "SAW  SHED", 52, Color("e6dcc0"), 0.006)
	Props.obox(_g, Vector3(166.94, 3.4, 172.75), Vector3(0.05, 0.42, 2.3), "walnut")
	for i: int in 5:   # blades on the north posts' rail
		Props.cyl(_g, Vector3(160.4 + i * 1.3, 2.2, 167.72), 0.24 + 0.05 * (i % 3), 0.01, "chrome_worn", Vector3(90, 0, 0))
	Props.pipe(_g, Vector3(159.6, 2.5, 167.7), Vector3(166.5, 2.5, 167.7), 0.025, "iron")
	_done()


## Pit props in stacks, tubs on the rails, a lorry that was being loaded, the coal heap: the yard's cover.
func _stacks() -> void:
	_part("Stacks")
	for p: Array in [[168.6, 162.5, 5.2, 5, 0.0], [169.8, 184.6, 6.2, 6, 0.0], [161.5, 187.3, 5.0, 4, 90.0], [176.5, 154.9, 4.4, 4, 90.0]]:
		var c: Vector3 = Vector3(p[0], 0, p[1])
		var along: Node3D = Props.group(_g, "Stack", c, p[4])
		var rows: int = int(p[3])
		for r: int in rows:
			for i: int in rows + 1 - r:
				var rad: float = 0.17 + 0.02 * ((i * 7 + r * 3) % 3)
				Props.cyl(along, Vector3((i - (rows - r) * 0.5) * 0.4, 0.18 + r * 0.335, _rng.randf_range(-0.12, 0.12)), rad, float(p[2]) - _rng.randf_range(0.0, 0.3), "pine", Vector3(90, 0, 0))
		Props.obox(along, Vector3(0, 0.36 + rows * 0.335, 0), Vector3(0.75, 0.09, float(p[2]) * 0.9), "snow")
		for s: float in [-1.0, 1.0]:
			for z: float in [-float(p[2]) * 0.3, float(p[2]) * 0.3]:
				Props.strut(along, Vector3(s * (rows * 0.2 + 0.32), 0, z), Vector3(s * (rows * 0.2 + 0.22), 1.35, z), 0.09, "beam")
		var half: Vector3 = Vector3(rows * 0.2 + 0.35, 0, float(p[2]) * 0.5)
		if absf(float(p[4])) > 45.0:
			half = Vector3(half.z, 0, half.x)
		_solid(c - half, c + half + Vector3.UP * (rows * 0.335 + 0.3))
	for t: Array in [[156.8, 164.0, "ore_salt"], [156.8, 166.3, "coal"], [156.8, 184.5, "ore_salt"]]:
		Props.ore_cart(_g, Vector3(t[0], 0.07, t[1]), 0.0, str(t[2]))
		_solid(Vector3(float(t[0]) - 0.55, 0, float(t[1]) - 0.9), Vector3(float(t[0]) + 0.55, 1.2, float(t[1]) + 0.9))
	# the lorry, backed up to the south stacks: cab, bonnet, a flat bed half loaded
	var l: Node3D = Props.group(_g, "Lorry", Vector3(164.4, 0, 191.9), 90.0)
	Props.block(l, Vector3(-1.0, 0.62, -2.9), Vector3(1.0, 0.76, 2.6), "beam")
	Props.block(l, Vector3(-1.05, 0.76, -0.9), Vector3(1.05, 0.88, 2.6), "planks")
	for sx: float in [-1.04, 1.0]:
		Props.block(l, Vector3(sx, 0.88, -0.9), Vector3(sx + 0.05, 1.3, 2.6), "planks")
	Props.block(l, Vector3(-0.95, 0.76, -2.0), Vector3(0.95, 1.35, -0.95), "olive_drab")
	Props.block(l, Vector3(-0.92, 1.35, -1.85), Vector3(0.92, 2.05, -0.98), "cab_glass")
	Props.block(l, Vector3(-0.98, 2.05, -1.95), Vector3(0.98, 2.15, -0.92), "olive_drab")
	Props.block(l, Vector3(-0.96, 2.15, -1.93), Vector3(0.96, 2.24, -0.94), "snow")
	Props.block(l, Vector3(-0.62, 0.7, -3.1), Vector3(0.62, 1.42, -2.0), "olive_drab")
	Props.block(l, Vector3(-0.56, 0.72, -3.16), Vector3(0.56, 1.36, -3.08), "iron")
	for w: Array in [[-0.95, -2.5], [0.95, -2.5], [-0.95, 1.6], [0.95, 1.6]]:
		Props.cyl(l, Vector3(w[0], 0.45, w[1]), 0.45, 0.26, "rubber", Vector3(0, 0, 90))
		Props.cyl(l, Vector3(w[0], 0.45, w[1]), 0.22, 0.28, "iron", Vector3(0, 0, 90))
		Props.obox(l, Vector3(w[0], 0.98, w[1]), Vector3(0.36, 0.05, 1.05), "olive_drab")
	for s: float in [-0.72, 0.72]:
		Props.cyl(l, Vector3(s, 1.12, -2.95), 0.12, 0.12, "chrome_worn", Vector3(90, 0, 0))
	for i: int in 5:
		Props.cyl(l, Vector3(-0.66 + i * 0.33, 1.06, 0.8), 0.15, 3.1, "pine", Vector3(90, 0, 0))
	_solid(Vector3(161.2, 0, 190.85), Vector3(167.1, 1.9, 192.95))
	# the coal, its shovel, the weighbridge hut's crates, drifts in the corners
	for b: Array in [[186.6, 156.4, 1.0], [185.3, 156.7, 0.7]]:
		Props.ball(_g, Vector3(b[0], 0.0, b[1]), Vector3(2.8, 1.5, 1.9) * float(b[2]), "coal")
	_solid(Vector3(184.9, 0, 155.8), Vector3(187.7, 0.7, 157.4))
	Props.crate(_g, Vector3(182.0, 0, 151.3), 0.95, 8)
	Props.crate(_g, Vector3(183.05, 0, 151.35), 0.85, -14)
	Props.crate(_g, Vector3(182.4, 0.95, 151.3), 0.7, 31)
	_solid(Vector3(181.45, 0, 150.8), Vector3(183.55, 0.95, 151.85))
	for sn: Array in [[153.5, 151.2, 2.4, 0.9, 1.9], [153.4, 193.8, 2.2, 1.0, 3.6], [172.9, 194.8, 2.6, 0.8, 1.5], [153.2, 175.0, 1.6, 0.6, 7.0], [172.0, 150.9, 7.0, 0.5, 1.2]]:
		Props.snow_drift(_g, Vector3(sn[0], 0, sn[1]), Vector3(sn[2], sn[3], sn[4]))
	Props.sandbags(_g, Vector3(172.9, 0, 158.6), Vector3(170.3, 0, 158.6), 3)
	_solid(Vector3(170.2, 0, 158.3), Vector3(173.0, 0.75, 158.95))
	_done()


func _yard_lamps() -> void:
	_part("Lamps")
	_mast(Vector3(167.2, 0, 157.2), 5.2, [Vector3(-1.1, 0, 0), Vector3(1.1, 0, 0)], 3.4)
	_mast(Vector3(170.9, 0, 179.6), 5.2, [Vector3(-1.2, 0, 0)], 3.4)
	_mast(Vector3(157.9, 0, 181.6), 5.2, [Vector3(1.2, 0, 0)], 3.2)
	_mast(Vector3(180.4, 0, 157.2), 4.6, [Vector3(0, 0, -1.1)], 3.2)
	# a brazier by the saw shed: somebody was here an hour ago
	Props.oil_drum(_g, Vector3(168.1, 0, 170.6), "rust")
	_solid(Vector3(167.8, 0, 170.3), Vector3(168.4, 0.9, 170.9))
	_done()
	if DisplayServer.get_name() != "headless":
		Props.flames(art, Vector3(168.1, 0.92, 170.6), 0.4, 0.7, 16)
	_lamp(Vector3(168.1, 1.5, 170.6), 2.8, 7.0, "ff8a3c", 46.0)
	_lamp(Vector3(163.2, 3.1, 172.8), 2.4, 8.0, "ffc27a", 46.0)


# ---------------------------------------------------------------- Totenhafen: the wharf

func _wharf(d: Node3D) -> void:
	open_up(d, AABB(Vector3(32.35, 0.02, -250.4), Vector3(23.45, 3.2, 0.8)))
	open_up(d, AABB(Vector3(32.3, -0.5, -253.4), Vector3(17.4, 1.7, 3.1)))   # the two stages the dead climbed from
	for w: String in ["W_A_N1", "W_A_N2"]:
		move_window(d, w, Vector3(8.0 if w == "W_A_N1" else 22.0, 0, -16.5))
	_zone(d, &"A_QUAY", WHARF)
	_risers(d, &"A_QUAY", [Vector3(62.0, 0, -259.6), Vector3(84.0, 0, -260.4), Vector3(40.0, 0, -260.6)])
	var old: NavigationRegion3D = _region_of(d, Vector3(45.0, NAV_Y, -247.0))
	var south: float = _border(old, Rect2(38.0, -251.0, 17.0, 4.0), Vector3.AXIS_Z, true)
	if not is_finite(south):
		south = -249.5
	# (round the cannery's net loft: the closed shed at its north wall the dead tear a window open from)
	_walk("WharfWalk", [Rect2(34.3, -265.7, 34.5, 15.0), Rect2(68.8, -265.7, 4.4, 12.0), Rect2(73.2, -265.7, 20.1, 15.0), Rect2(34.3, -250.7, 21.0, south + 250.7)],
		old.navigation_layers, _lines([34.3, 55.3, 68.8, 73.2, 93.3]), _lines([-265.7, -253.7, -250.7, south]))
	# --- the deck: planks on a frame of beams, piles, the fender wall toward the sea
	_part("Deck")
	var r: Rect2 = WHARF
	var x: float = r.position.x
	var i: int = 0
	while x < r.end.x - 0.01:   # wide planks, no two courses level or alike
		var w2: float = minf(1.51, r.end.x - x)
		Props.block(_g, Vector3(x + 0.012, -0.16, r.position.y), Vector3(x + w2 - 0.012, 0.004 + 0.007 * (i % 3), r.end.y), "planks" if i % 4 else "board_wood")
		x += w2
		i += 1
	Props.block(_g, Vector3(r.position.x, -0.5, r.position.y + 0.05), Vector3(r.end.x, -0.16, r.position.y + 0.4), "beam")
	Props.block(_g, Vector3(r.position.x, -0.5, r.end.y - 0.4), Vector3(r.end.x, -0.16, r.end.y - 0.05), "beam")
	for k: int in 11:
		var px: float = lerpf(r.position.x + 0.3, r.end.x - 0.3, k / 10.0)
		Props.block(_g, Vector3(px - 0.16, -0.5, r.position.y), Vector3(px + 0.16, -0.16, r.end.y), "beam")
		for z: float in [r.position.y + 0.2, -261.0, -255.6]:
			Props.cyl(_g, Vector3(px, -2.4, z), 0.2, 4.6, "beam")
		Props.cyl(_g, Vector3(px, -0.6, r.position.y - 0.12), 0.15, 3.2, "tide_mark")
	Site.solid(self, Vector3(r.get_center().x, -0.24, r.get_center().y), Vector3(r.size.x, 0.48, r.size.y), false)
	# ice between the planks and snow swept to the sides
	for s: Array in [[36.0, -265.6, 5.5, 0.35, 1.4], [79.0, -251.4, 9.0, 0.6, 1.7], [66.0, -251.2, 8.0, 0.45, 1.3], [92.6, -258.5, 1.8, 0.7, 7.0], [58.0, -265.7, 6.0, 0.3, 1.2]]:
		Props.snow_drift(_g, Vector3(s[0], 0, s[1]), Vector3(s[2], s[3], s[4]))
	for k: int in 14:
		Props.puddle(_g, Vector3(_rng.randf_range(36, 91), 0.022, _rng.randf_range(-264, -252)), _rng.randf_range(0.6, 2.0), _rng.randf_range(0.5, 1.3), _rng.randf_range(0, 180))
	_done()
	_kerb()
	_sheds()
	_quay_gear()


## The sea side: a kerb and a chain between posts, the two boarded gaps where the dead come up, bollards, tyres.
func _kerb() -> void:
	_part("Kerb")
	var z: float = WHARF.position.y
	var gaps: Array = [42.0, 70.0]
	var at: float = WHARF.position.x
	for g: float in gaps + [WHARF.end.x + 0.8]:
		_kerb_run(Vector3(at, 0, z), Vector3(g - 0.8, 0, z))
		at = g + 0.8
	for g: float in gaps:   # the parapet block round a gap: what a window's boards are nailed to
		for s: float in [-1.0, 1.0]:
			_wall(Vector3(g + s * 1.05 - 0.25, 0, z - 0.18), Vector3(g + s * 1.05 + 0.25, 2.3, z + 0.18), "pier_concrete")
		_wall(Vector3(g - 0.8, 0, z - 0.15), Vector3(g + 0.8, 0.9, z + 0.15), "pier_concrete")
		_wall(Vector3(g - 1.3, 2.2, z - 0.2), Vector3(g + 1.3, 2.5, z + 0.2), "pier_concrete")
		Props.block(_g, Vector3(g - 1.28, 2.5, z - 0.18), Vector3(g + 1.28, 2.6, z + 0.18), "snow")
	_kerb_run(Vector3(WHARF.position.x, 0, -250.2), Vector3(WHARF.position.x, 0, z))
	_kerb_run(Vector3(WHARF.end.x, 0, -250.2), Vector3(WHARF.end.x, 0, z))
	for x: float in [38.0, 48.5, 58.0, 65.5, 76.0, 86.0]:
		Props.bollard(_g, Vector3(x, 0.01, z + 0.75))
		_solid(Vector3(x - 0.22, 0, z + 0.53), Vector3(x + 0.22, 0.6, z + 0.97))
		for k: int in 2:
			Props.cyl(_g, Vector3(x + 1.5 + k * 1.7, -0.75, z - 0.3), 0.42, 0.24, "rubber", Vector3(90, 0, 0))
			Props.cyl(_g, Vector3(x + 1.5 + k * 1.7, -0.75, z - 0.3), 0.2, 0.26, "black_paint", Vector3(90, 0, 0))
	# two lines out to the trawler
	Props.cable(_g, Vector3(48.5, 0.45, z + 0.75), Vector3(50.6, 1.2, z - 2.2), 0.25, 0.035, 7, "rope")
	Props.cable(_g, Vector3(58.0, 0.45, z + 0.75), Vector3(56.4, 1.2, z - 2.2), 0.25, 0.035, 7, "rope")
	_done()
	_edge(Vector2(WHARF.position.x, z), Vector2(41.2, z))
	_edge(Vector2(42.8, z), Vector2(69.2, z))
	_edge(Vector2(70.8, z), Vector2(WHARF.end.x, z))
	_edge(Vector2(WHARF.position.x, -250.0), Vector2(WHARF.position.x, z))
	_edge(Vector2(WHARF.end.x, -250.0), Vector2(WHARF.end.x, z))


func _kerb_run(a: Vector3, b: Vector3) -> void:
	var len_: float = a.distance_to(b)
	if len_ < 0.3:
		return
	var along: Vector3 = (b - a) / len_
	var side: Vector3 = Vector3(absf(along.z), 0, absf(along.x)) * 0.15
	var lo: Vector3 = Vector3(minf(a.x, b.x), 0, minf(a.z, b.z)) - side
	var hi: Vector3 = Vector3(maxf(a.x, b.x), 0.34, maxf(a.z, b.z)) + side
	Props.block(_g, lo, hi, "pier_concrete")
	_solid(lo, hi, false)
	var n: int = maxi(1, int(len_ / 2.6))
	for i: int in n + 1:
		var p: Vector3 = a.lerp(b, float(i) / n)
		Props.cyl(_g, p + Vector3.UP * 0.75, 0.04, 0.9, "crane_yellow")
		Props.ball(_g, p + Vector3.UP * 1.2, Vector3.ONE * 0.1, "crane_yellow")
		if i < n:
			for y: float in [0.7, 1.12]:
				Props.cable(_g, p + Vector3.UP * y, a.lerp(b, float(i + 1) / n) + Vector3.UP * y, 0.1, 0.014, 5, "iron")


## The net store at the east end: tarred boards, a hoist beam, a lit window, double doors standing shut.
func _sheds() -> void:
	_part("NetStore")
	var lo: Vector3 = Vector3(80.2, 0, -265.4)
	var hi: Vector3 = Vector3(90.4, 3.6, -258.6)
	Props.block(_g, Vector3(lo.x - 0.1, 0, lo.z - 0.1), Vector3(hi.x + 0.1, 0.4, hi.z + 0.1), "stone")
	Props.block(_g, Vector3(lo.x, 0.4, lo.z), hi, "board_wood_v")
	_solid(lo, Vector3(hi.x, 6.0, hi.z))
	Props.gable_roof(_g, Vector3(lo.x - 0.35, hi.y, lo.z - 0.4), Vector3(hi.x + 0.35, hi.y, hi.z + 0.4), 2.3, true, "roof", true)
	for x: float in [lo.x, hi.x]:
		for z: float in [lo.z, hi.z]:
			Props.block(_g, Vector3(x - 0.12, 0, z - 0.12), Vector3(x + 0.12, hi.y, z + 0.12), "beam")
	var f: float = hi.z + 0.02
	Props.block(_g, Vector3(83.6, 0.05, f - 0.03), Vector3(87.0, 2.7, f + 0.05), "wood_red")
	for x: float in [83.55, 85.3, 87.05]:
		Props.block(_g, Vector3(x - 0.07, 0.05, f), Vector3(x + 0.07, 2.8, f + 0.09), "beam")
	for y: float in [0.6, 2.15]:
		Props.block(_g, Vector3(83.6, y - 0.06, f + 0.03), Vector3(87.0, y + 0.06, f + 0.08), "iron")
	Props.block(_g, Vector3(83.4, 2.75, f - 0.02), Vector3(87.2, 2.92, f + 0.12), "beam")
	for wx: float in [81.7, 88.8]:
		Props.block(_g, Vector3(wx - 0.5, 1.3, f - 0.02), Vector3(wx + 0.5, 2.2, f + 0.03), "window_lit", false)
		Props.block(_g, Vector3(wx - 0.03, 1.3, f), Vector3(wx + 0.03, 2.2, f + 0.06), "beam")
		Props.block(_g, Vector3(wx - 0.6, 1.2, f - 0.02), Vector3(wx + 0.6, 1.3, f + 0.12), "beam")
	Props.strut(_g, Vector3(85.3, 4.9, hi.z - 0.5), Vector3(85.3, 4.9, hi.z + 1.7), 0.2, "beam")
	Props.cable(_g, Vector3(85.3, 4.8, hi.z + 1.5), Vector3(85.3, 3.2, hi.z + 1.5), 0.0, 0.03, 2, "rope")
	Props.obox(_g, Vector3(85.3, 3.1, hi.z + 1.5), Vector3(0.2, 0.3, 0.14), "iron")
	Props.obox(_g, Vector3(85.3, 3.35, f + 0.04), Vector3(3.6, 0.55, 0.06), "enamel_blue")
	Props.stencil(_g, Vector3(85.3, 3.35, f + 0.08), 180, "NET   STORE", 60, Color("efe9d6"), 0.0066)
	Props.net_pile(_g, Vector3(81.6, 0, -257.6), Vector3(2.2, 0.9, 1.3), 91)
	_solid(Vector3(80.6, 0, -258.3), Vector3(82.7, 0.8, -256.95))
	_done()
	_lamp(Vector3(85.3, 2.9, hi.z + 1.3), 3.0, 10.0)


## The wharf crane on its short rails, fish boxes, barrels, drying nets, a mine that came ashore, lamp posts.
func _quay_gear() -> void:
	_part("Gear")
	# the crane: a portal of four legs, the house, the jib out over the trawler
	var c: Vector3 = Vector3(62.5, 0, -262.6)
	for sz: float in [-1.7, 1.7]:
		Props.block(_g, Vector3(c.x - 6.5, 0.0, c.z + sz - 0.05), Vector3(c.x + 6.5, 0.09, c.z + sz + 0.05), "steel")
		for sx: float in [-1.7, 1.7]:
			var foot: Vector3 = c + Vector3(sx, 0, sz)
			Props.block(_g, foot + Vector3(-0.42, 0.05, -0.16), foot + Vector3(0.42, 0.55, 0.16), "iron")
			Props.strut(_g, foot + Vector3.UP * 0.5, c + Vector3(sx * 0.72, 4.3, sz * 0.72), 0.24, "crane_yellow")
			_solid(foot - Vector3(0.45, 0, 0.2), foot + Vector3(0.45, 2.4, 0.2))
	for s: float in [-1.0, 1.0]:
		Props.strut(_g, c + Vector3(-1.45, 2.3, s * 1.45), c + Vector3(1.45, 2.3, s * 1.45), 0.12, "crane_yellow")
		Props.strut(_g, c + Vector3(s * 1.45, 2.3, -1.45), c + Vector3(s * 1.45, 2.3, 1.45), 0.12, "crane_yellow")
	Props.block(_g, c + Vector3(-1.6, 4.2, -1.6), c + Vector3(1.6, 4.45, 1.6), "iron")
	Props.cyl(_g, c + Vector3.UP * 4.6, 1.2, 0.3, "steel")
	Props.block(_g, c + Vector3(-1.2, 4.75, -0.9), c + Vector3(1.2, 6.9, 2.1), "machine_green")
	Props.block(_g, c + Vector3(-1.0, 5.6, -0.95), c + Vector3(1.0, 6.6, -0.88), "window_lit", false)
	Props.block(_g, c + Vector3(-1.35, 6.9, -1.1), c + Vector3(1.35, 7.02, 2.25), "zinc")
	Props.block(_g, c + Vector3(-1.3, 7.02, -1.05), c + Vector3(1.3, 7.14, 2.2), "snow")
	var tip: Vector3 = c + Vector3(0, 12.2, -8.6)
	for s: float in [-0.5, 0.5]:
		Props.strut(_g, c + Vector3(s, 5.0, -0.9), tip + Vector3(s * 0.3, 0, 0), 0.13, "crane_yellow")
		Props.strut(_g, c + Vector3(s, 5.9, -0.8), tip + Vector3(s * 0.3, 0.3, 0), 0.08, "crane_yellow")
	for k: int in 9:
		var q: Vector3 = (c + Vector3(0, 5.2, -0.9)).lerp(tip, (k + 0.5) / 9.0)
		Props.strut(_g, q + Vector3(-0.45, 0, 0), q + Vector3(0.45, 0.5, -0.5), 0.05, "crane_yellow")
	Props.cable(_g, tip, tip + Vector3(0, -7.6, 0), 0.0, 0.025, 2, "iron")
	Props.obox(_g, tip + Vector3(0, -7.7, 0), Vector3(0.24, 0.42, 0.2), "iron")
	Props.cable(_g, c + Vector3(0, 7.0, 1.6), tip, 0.4, 0.025, 8, "iron")
	Props.ball(_g, tip + Vector3.UP * 0.3, Vector3.ONE * 0.2, "emergency_red")
	Props.bulkhead_lamp(_g, c + Vector3(0, 4.05, 1.75), 180, "bulb_warm")
	# fish boxes and barrels in blocks: cover down the middle
	for b: Array in [[50.5, -261.4, 3, 2, 2], [72.8, -259.2, 3, 2, 3], [37.6, -254.0, 2, 2, 2], [90.4, -254.2, 2, 3, 2]]:
		for bx: int in int(b[2]):
			for bz: int in int(b[3]):
				for by: int in int(b[4]) - (1 if (bx + bz) % 3 == 2 else 0):
					Props.obox(_g, Vector3(float(b[0]) + bx * 0.86, 0.2 + by * 0.36, float(b[1]) + bz * 0.62), Vector3(0.8, 0.32, 0.56), "planks" if (bx + by) % 2 else "board_wood", Vector3(0, _rng.randf_range(-4, 4), 0))
		_solid(Vector3(float(b[0]) - 0.45, 0, float(b[1]) - 0.32), Vector3(float(b[0]) + (int(b[2]) - 1) * 0.86 + 0.45, int(b[4]) * 0.36, float(b[1]) + (int(b[3]) - 1) * 0.62 + 0.32))
	for p: Array in [[56.2, -252.2], [56.95, -252.35], [56.5, -252.95], [76.2, -264.6], [77.0, -264.7]]:
		Props.barrel(_g, Vector3(p[0], 0.01, p[1]), _rng.randf_range(0, 90))
	_solid(Vector3(55.85, 0, -253.3), Vector3(57.3, 0.9, -251.9))
	_solid(Vector3(75.85, 0, -265.05), Vector3(77.35, 0.9, -264.25))
	# nets hung to dry on a frame
	for x: float in [44.0, 46.4, 48.8]:
		Props.cyl(_g, Vector3(x, 1.2, -264.2), 0.055, 2.4, "beam")
	Props.pipe(_g, Vector3(43.8, 2.35, -264.2), Vector3(49.0, 2.35, -264.2), 0.04, "beam")
	for k: int in 6:
		Props.obox(_g, Vector3(44.3 + k * 0.82, 1.5 - 0.1 * (k % 2), -264.2), Vector3(0.78, 1.5 + 0.15 * (k % 3), 0.05), "net", Vector3(_rng.randf_range(-4, 4), 0, _rng.randf_range(-3, 3)))
	_solid(Vector3(43.9, 0, -264.4), Vector3(48.9, 2.3, -264.0))
	# the mine: rusted, horned, chocked, and nobody has come for it
	var m: Vector3 = Vector3(68.3, 0.62, -253.3)
	Props.ball(_g, m, Vector3.ONE * 1.15, "rust")
	for k: int in 9:
		var dir: Vector3 = Vector3(cos(k * 2.4), sin(k * 1.7) * 0.8 + 0.25, sin(k * 2.4)).normalized()
		Props.strut(_g, m + dir * 0.52, m + dir * 0.74, 0.07, "iron", true)
	Props.obox(_g, m + Vector3(0, -0.52, 0), Vector3(1.3, 0.2, 0.9), "beam")
	_solid(m - Vector3(0.62, 0.62, 0.62), m + Vector3(0.62, 0.62, 0.62))
	Props.rope_coil(_g, Vector3(52.6, 0.02, -265.2), 0.5)
	Props.rope_coil(_g, Vector3(74.4, 0.02, -265.3), 0.42)
	Props.life_ring(_g, Vector3(80.1, 1.6, -262.0), 90)
	_mast(Vector3(39.6, 0, -258.6), 5.0, [Vector3(1.1, 0, 0)], 3.2)
	_mast(Vector3(54.2, 0, -258.9), 5.0, [Vector3(-1.1, 0, 0), Vector3(1.1, 0, 0)], 3.2)
	_mast(Vector3(70.6, 0, -262.2), 5.0, [Vector3(1.1, 0, 0)], 3.2)
	_mast(Vector3(79.0, 0, -253.4), 5.0, [Vector3(1.1, 0, 0), Vector3(-1.1, 0, 0)], 3.2)
	_done()
	_lamp(c + Vector3(0, 3.7, 2.0), 2.4, 8.0)
