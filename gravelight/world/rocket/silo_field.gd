class_name SiloField
extends Node3D
## T-615: the battery behind the launch clearing: six rocket silos under steel doors, on ground of its own north of the
## old fence (1,250 m2, the zone STELLUNG). A silo is a concrete collar round a shaft, two leaves on rails over it, a
## number, two red lamps, blast vents. They stay shut until Barrage opens them. Match-local: the map's scene and its walk
## mesh are not touched (the ground is a region of its own against the clearing's north side, like StartYards').
## World metres.

const Site := preload("res://gravelight/world/transit_site.gd")
const FIELD := Rect2(84.0, -12.0, 42.2, 29.8)
const OLD_Z: float = 17.8                    # the clearing's old north side
const LANES: PackedFloat32Array = [97.0, 115.0]
const LANE_BY: float = -29.8                 # how far the two spawn lanes move: to the new north side
const NAV_Y: float = 0.3
const LID_Y: float = 1.62
const MOUTH_Y: float = 2.0
const RUN: float = 2.6                       # how far a leaf slides
const SILOS: Array = [[91.0, 7.6], [105.2, 7.6], [119.4, 7.6], [91.0, -5.0], [105.2, -5.0], [119.4, -5.0]]
const MID_Z: float = 1.3                    # the cross road between the two rows

var map: MapRoot
var leaves: Array[Array] = []                # a silo's two leaves
var lamps: Array[OmniLight3D] = []
var wells: Array[OmniLight3D] = []           # the light in a shaft
var open_k: PackedFloat32Array = PackedFloat32Array()
var _g: Node3D
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _alarm: bool = false
var _t: float = 0.0


static func build(root: MapRoot) -> SiloField:
	if not root.has_node("Gameplay/Spawn_RktEdge1"):
		return null
	var s: SiloField = SiloField.new()
	s.name = "SiloField"
	s.map = root
	root.add_child(s)
	s._rng.seed = 615
	s._open_side()
	s._ground()
	s._walk()
	StartYards.mind_piers(root, FIELD)
	for i: int in SILOS.size():
		s._silo(i)
	s._fence()
	s._yard()
	s.set_process(false)
	return s


static func mouth(i: int) -> Vector3:
	return Vector3(float(SILOS[i][0]), MOUTH_Y, float(SILOS[i][1]))


func _part(n: String) -> Node3D:
	_g = Props.group(self, n, Vector3.ZERO)
	return _g


func _done() -> void:
	Props.settle(_g)
	Props.bake(_g)


func _solid(lo: Vector3, hi: Vector3, nav: bool = true) -> void:
	Site.solid(self, (lo + hi) * 0.5, hi - lo, nav)
	if nav:
		var s: Node = get_node("Structure")
		s.get_child(s.get_child_count() - 1).set_meta("stage", true)


## The clearing's north side comes down: the walls nobody sees, the two lanes the dead came by, the trees behind.
func _open_side() -> void:
	for n: Node in map.get_node("Navigation/Geometry").get_children():
		var b: StaticBody3D = n as StaticBody3D
		if b == null or b.collision_layer != 1 << 10:
			continue
		for c: Node in b.get_children():
			var cs: CollisionShape3D = c as CollisionShape3D
			if cs == null or not cs.shape is BoxShape3D:
				continue
			var p: Vector3 = cs.global_position
			var s: Vector3 = (cs.shape as BoxShape3D).size
			if p.x > FIELD.position.x and p.x < FIELD.end.x and absf(p.z - OLD_Z) < 0.4 and s.x > 1.5:
				cs.disabled = true
	for path: String in ["Gameplay", "EdgeGates"]:
		for n: Node in map.get_node(path).get_children():
			var at: Node3D = n as Node3D
			if at == null or at.position.y < -1.0 or at.position.z < 9.0 or at.position.z > 18.4 or not (at is ZombieSpawn or at is ZoneVolume or at is StaticBody3D):
				continue
			for x: float in LANES:
				if absf(at.position.x - x) < 0.4:
					at.position.z += LANE_BY
	var clear: Rect2 = Rect2(FIELD.position - Vector2(3.0, 4.0), FIELD.size + Vector2(5.0, 4.6))
	for n: Node in map.find_children("*", "NatureRows", true, false):
		for c: Node in n.get_children():
			var mmi: MultiMeshInstance3D = c as MultiMeshInstance3D
			if mmi == null or mmi.multimesh == null:
				continue
			for i: int in mmi.multimesh.instance_count:
				var xf: Transform3D = mmi.multimesh.get_instance_transform(i)
				var at: Vector3 = mmi.global_transform * xf.origin
				if clear.has_point(Vector2(at.x, at.z)):
					mmi.multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), xf.origin + Vector3.DOWN * 60.0))
	EvacFront.cut(map.get_node_or_null("StaticBatches"), AABB(Vector3(97.0, 0.02, 18.4), Vector3(17.5, 0.8, 1.8)))   # a drift that leaned on the old fence
	EvacFront.cut(map.get_node_or_null("StaticBatches"), AABB(Vector3(FIELD.position.x, 0.03, FIELD.position.y), Vector3(FIELD.size.x, 24.0, FIELD.size.y + 0.75)))


func _ground() -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "Ground"
	var cs: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(FIELD.size.x + 4.0, 0.5, FIELD.size.y + 9.0)
	cs.shape = box
	body.add_child(cs)
	body.position = Vector3(FIELD.get_center().x, -0.25, FIELD.get_center().y - 4.2)
	add_child(body)
	_part("Ground")
	Props.block(_g, Vector3(FIELD.position.x - 2.0, -0.5, FIELD.position.y - 8.0), Vector3(FIELD.end.x + 2.0, 0.0, FIELD.end.y), "snow", false)
	Props.block(_g, Vector3(FIELD.position.x + 0.5, -0.1, FIELD.position.y + 0.6), Vector3(FIELD.end.x - 0.5, 0.012, FIELD.end.y + 0.6), "snow_trodden", false)
	# the service road up from the launch table and its cross road, in slabs, with drains and painted lines
	for r: Array in [[96.5, -9.6, 99.7, 22.0], [110.7, -9.6, 113.9, 3.0], [85.4, -0.4, 125.0, 3.0]]:
		var along_x: bool = float(r[2]) - float(r[0]) > float(r[3]) - float(r[1])
		var a: float = float(r[0]) if along_x else float(r[1])
		var end: float = float(r[2]) if along_x else float(r[3])
		while a < end - 0.2:
			var b: float = minf(a + 3.0, end)
			var lo: Vector3 = Vector3(a + 0.02, -0.1, r[1]) if along_x else Vector3(r[0], -0.1, a + 0.02)
			var hi: Vector3 = Vector3(b - 0.02, 0.024 + 0.004 * float(int(a) % 3), r[3]) if along_x else Vector3(r[2], 0.024 + 0.004 * float(int(a) % 3), b - 0.02)
			Props.block(_g, lo, hi, "concrete", false)
			a = b
	for i: int in 13:
		Props.block(_g, Vector3(87.0 + i * 3.0, 0.036, 1.24), Vector3(88.4 + i * 3.0, 0.042, 1.36), "yellow_paint", false)
	for s: Array in SILOS:   # a spur from the cross road to every collar, and the pipe trench beside it
		var z0: float = minf(MID_Z, float(s[1]))
		var z1: float = maxf(MID_Z, float(s[1]))
		Props.block(_g, Vector3(float(s[0]) - 1.1, -0.1, z0), Vector3(float(s[0]) + 1.1, 0.02, z1), "concrete", false)
		Props.block(_g, Vector3(float(s[0]) + 1.5, -0.1, z0), Vector3(float(s[0]) + 1.95, 0.05, z1), "steel", false)
	_done()
	var zone: ZoneVolume = ZoneVolume.new()
	zone.zone_id = &"STELLUNG"
	zone.roam = true
	zone.position = Vector3(FIELD.get_center().x, 0, FIELD.get_center().y)
	zone.size = Vector3(FIELD.size.x, 8.0, FIELD.size.y + 1.0)
	add_child(zone)
	for i: int in 3:
		var sp: ZombieSpawn = ZombieSpawn.new()
		sp.name = "SiloRiser%d" % i
		sp.zone_id = &"STELLUNG"
		sp.kind = &"ground"
		sp.position = [Vector3(98.0, 0, -8.6), Vector3(118.6, 0, 15.2), Vector3(86.4, 0, 14.4)][i]
		add_child(sp)


func _walk() -> void:
	var old: NavigationRegion3D = map.get_node("Navigation") as NavigationRegion3D
	var south: float = StartYards._border(old, Rect2(85.0, 17.0, 9.0, 3.0), Vector3.AXIS_Z, true)
	if not is_finite(south):
		south = 18.25
	var x0: float = FIELD.position.x + 0.65
	var x1: float = FIELD.end.x - 0.65
	var z0: float = FIELD.position.y + 0.65
	var xs: Array = StartYards._lines([x0, LANES[0] - 1.1, LANES[0] + 1.1, LANES[1] - 1.1, LANES[1] + 1.1, x1])
	var zs: Array = StartYards._lines([FIELD.position.y - 6.6, z0, south])
	var verts: PackedVector3Array = PackedVector3Array()
	for z: float in zs:
		for x: float in xs:
			verts.append(Vector3(x, NAV_Y, z))
	var nav: NavigationMesh = NavigationMesh.new()
	nav.vertices = verts
	for k: int in zs.size() - 1:
		for i: int in xs.size() - 1:
			var cx: float = (float(xs[i]) + float(xs[i + 1])) * 0.5
			if float(zs[k]) < z0 - 0.01 and absf(cx - LANES[0]) > 1.1 and absf(cx - LANES[1]) > 1.1:
				continue
			var a: int = k * xs.size() + i
			nav.add_polygon(PackedInt32Array([a, a + 1, a + xs.size() + 1, a + xs.size()]))
	var region: NavigationRegion3D = NavigationRegion3D.new()
	region.name = "SiloWalk"
	region.navigation_mesh = nav
	region.navigation_layers = old.navigation_layers
	map.add_child(region)
	# the map keeps a second mesh for its opened passage, with the same edges, switched off: an edge can be joined to one
	# other only, so no edge margin joins this field to the clearing. Links do, one every four metres.
	var x: float = x0 + 1.2
	while x < x1 - 0.6:
		var on: Vector3 = _on_old(old, Vector3(x, NAV_Y, south + 0.8))
		if on != Vector3.INF:
			var l: NavigationLink3D = NavigationLink3D.new()
			l.name = "SiloSeam%d" % int(x)
			l.start_position = Vector3(x, NAV_Y, south - 0.7)
			l.end_position = on
			l.bidirectional = true
			l.navigation_layers = old.navigation_layers
			map.add_child(l)
		x += 4.0


## The nearest place on the clearing's own mesh within a metre and a half of `p` (INF: there is none).
static func _on_old(old: NavigationRegion3D, p: Vector3) -> Vector3:
	var best: Vector3 = Vector3.INF
	var vs: PackedVector3Array = old.navigation_mesh.get_vertices()
	for i: int in old.navigation_mesh.get_polygon_count():
		var poly: PackedInt32Array = old.navigation_mesh.get_polygon(i)
		for k: int in range(1, poly.size() - 1):
			var a: Vector3 = old.global_transform * vs[poly[0]]
			var b: Vector3 = old.global_transform * vs[poly[k]]
			var c: Vector3 = old.global_transform * vs[poly[k + 1]]
			if minf(a.z, minf(b.z, c.z)) > p.z + 1.5 or maxf(a.z, maxf(b.z, c.z)) < p.z - 1.5 or minf(a.x, minf(b.x, c.x)) > p.x + 1.5 or maxf(a.x, maxf(b.x, c.x)) < p.x - 1.5:
				continue
			for q: Vector3 in [p, p + Vector3(0, 0, 0.6), p + Vector3(0.7, 0, 0.3), p + Vector3(-0.7, 0, 0.3)]:
				if Geometry2D.point_is_inside_triangle(Vector2(q.x, q.z), Vector2(a.x, a.z), Vector2(b.x, b.z), Vector2(c.x, c.z)) and (best == Vector3.INF or q.distance_to(p) < best.distance_to(p)):
					best = q
	return best


## One silo: apron, collar, shaft, rails, two leaves, vents, lamps.
func _silo(i: int) -> void:
	var c: Vector3 = Vector3(float(SILOS[i][0]), 0, float(SILOS[i][1]))
	_part("Silo%d" % (i + 1))
	Props.block(_g, c + Vector3(-4.3, -0.1, -4.3), c + Vector3(4.3, 0.09, 4.3), "concrete", false)
	for e: int in 4:   # the painted edge: do not stand here
		for k: int in 11:
			var u: float = -4.0 + k * 0.8
			var at: Vector3 = [Vector3(u, 0.092, -4.1), Vector3(u, 0.092, 4.1), Vector3(-4.1, 0.092, u), Vector3(4.1, 0.092, u)][e]
			Props.obox(_g, c + at, Vector3(0.44, 0.012, 0.3) if e < 2 else Vector3(0.3, 0.012, 0.44), "yellow_paint" if k % 2 == 0 else "black_paint")
	for k: int in 14:   # the collar, its steel lip, the shaft's lining
		var a: float = TAU * k / 14.0
		var out: Vector3 = Vector3(cos(a), 0, sin(a))
		var turn: Vector3 = Vector3(0, -rad_to_deg(a), 0)
		Props.obox(_g, c + out * 2.78 + Vector3.UP * 0.76, Vector3(0.62, 1.38, 1.34), "concrete", turn)
		Props.obox(_g, c + out * 2.74 + Vector3.UP * 1.48, Vector3(0.72, 0.08, 1.38), "steel", turn)
		Props.obox(_g, c + out * 2.43 + Vector3.UP * 0.78, Vector3(0.08, 1.36, 1.14), "iron", turn)
		Props.obox(_g, c + out * 3.5 + Vector3.UP * 0.2, Vector3(1.0, 0.3, 1.5), "concrete", turn + Vector3(0, 0, -24))
	for z: float in [-2.62, 2.62]:   # the rails the leaves run on, out past the collar on trestles
		Props.block(_g, c + Vector3(-5.5, 1.5, z - 0.13), c + Vector3(5.5, 1.6, z + 0.13), "steel")
		for x: float in [-5.2, -3.9, 3.9, 5.2]:
			Props.block(_g, c + Vector3(x - 0.1, 0.0, z - 0.1), c + Vector3(x + 0.1, 1.5, z + 0.1), "olive_steel")
		for x: float in [-5.45, 5.45]:
			Props.block(_g, c + Vector3(x - 0.1, 1.5, z - 0.2), c + Vector3(x + 0.1, 1.95, z + 0.2), "red_paint")
	for s: float in [-1.0, 1.0]:   # blast vents on the two open sides, and the winch by each rail end
		var v: Vector3 = c + Vector3(0, 0, s * 4.55)
		Props.block(_g, v + Vector3(-1.5, 0.0, -0.45), v + Vector3(1.5, 0.62, 0.45), "concrete")
		for k: int in 7:
			Props.obox(_g, v + Vector3(-1.2 + k * 0.4, 0.66, 0), Vector3(0.07, 0.1, 0.86), "iron", Vector3(0, 0, 28))
		Props.block(_g, c + Vector3(s * 5.0 - 0.42, 0.0, -0.5), c + Vector3(s * 5.0 + 0.42, 0.72, 0.5), "machine_green")
		Props.cyl(_g, c + Vector3(s * 5.0, 0.86, 0), 0.24, 0.8, "iron", Vector3(90, 0, 0))
		Props.cable(_g, c + Vector3(s * 4.9, 0.95, 0.1), c + Vector3(s * 3.0, 1.66, 0.1), 0.06, 0.02, 4, "iron")
		_solid(v + Vector3(-1.5, 0, -0.45), v + Vector3(1.5, 0.7, 0.45))
	for k: int in 6:   # rungs, a hand rail
		Props.pipe(_g, c + Vector3(-0.3 + 2.2, 0.25 + k * 0.23, 2.72), c + Vector3(0.3 + 2.2, 0.25 + k * 0.23, 2.72), 0.022, "iron")
	Props.stencil(_g, c + Vector3(0, 0.86, 3.21), 180, "SILO  %d" % (i + 1), 88, Color("e9dfb4"), 0.0066)
	Props.stencil(_g, c + Vector3(0, 0.86, -3.21), 0, "SILO  %d" % (i + 1), 88, Color("e9dfb4"), 0.0066)
	for s: float in [-1.0, 1.0]:   # the two warning lamps
		var p: Vector3 = c + Vector3(s * 3.75, 0, -s * 3.75)
		Props.cyl(_g, p + Vector3.UP * 1.2, 0.05, 2.4, "iron")
		Props.ball(_g, p + Vector3.UP * 2.48, Vector3(0.26, 0.34, 0.26), "emergency_red")
		Props.block(_g, p + Vector3(-0.17, 2.24, -0.17), p + Vector3(0.17, 2.32, 0.17), "iron")
		_solid(p + Vector3(-0.12, 0, -0.12), p + Vector3(0.12, 2.5, 0.12))
	_done()
	_solid(c + Vector3(-2.95, 0, -2.95), c + Vector3(2.95, 1.95, 2.95))
	for s: float in [-1.0, 1.0]:
		_solid(c + Vector3(s * 4.3 - 1.25, 0, -2.75), c + Vector3(s * 4.3 + 1.25, 1.62, 2.75))
	# the shaft's dark: nothing reads the depth of it (the ground lies a hand under this disc)
	var dark: MeshInstance3D = MeshInstance3D.new()
	var disc: CylinderMesh = CylinderMesh.new()
	disc.top_radius = 2.44
	disc.bottom_radius = 2.44
	disc.height = 0.02
	disc.radial_segments = 28
	dark.mesh = disc
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.004, 0.004, 0.005)
	dark.material_override = m
	dark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dark.position = c + Vector3.UP * 0.12
	add_child(dark)
	var pair: Array = []
	for s: float in [-1.0, 1.0]:
		var leaf: Node3D = Node3D.new()
		leaf.name = "Leaf%d_%d" % [i + 1, 0 if s < 0.0 else 1]
		leaf.position = c + Vector3.UP * LID_Y
		add_child(leaf)
		var lo: float = 0.02 if s > 0.0 else -2.72
		var hi: float = 2.72 if s > 0.0 else -0.02
		Props.block(leaf, Vector3(lo, 0.0, -2.72), Vector3(hi, 0.26, 2.72), "olive_steel")
		for z: float in [-2.3, -1.15, 0.0, 1.15, 2.3]:
			Props.block(leaf, Vector3(lo + 0.3, 0.26, z - 0.08), Vector3(hi - 0.1, 0.38, z + 0.08), "enamel_green")
		Props.block(leaf, Vector3(lo, 0.26, -2.72), Vector3(lo + 0.24, 0.36, 2.72) if s > 0.0 else Vector3(lo + 0.24, 0.36, 2.72), "steel")
		for k: int in 9:
			Props.obox(leaf, Vector3(s * 0.14, 0.275, -2.4 + k * 0.6), Vector3(0.22, 0.03, 0.34), "yellow_paint" if k % 2 == 0 else "black_paint")
		for z: float in [-2.62, 2.62]:
			for x: float in [lo + 0.45, hi - 0.45]:
				Props.cyl(leaf, Vector3(x, 0.02, z), 0.13, 0.12, "iron", Vector3(90, 0, 0))
		Props.block(leaf, Vector3(lo + 0.5, 0.262, 0.2), Vector3(hi - 0.5, 0.3, 0.95), "snow", false)
		var num: Label3D = Label3D.new()
		num.text = str(i + 1) if s > 0.0 else "S"
		num.font_size = 190
		num.pixel_size = 0.0072
		num.modulate = Color("e9dfb4")
		num.outline_size = 0
		num.shaded = true
		num.double_sided = false
		num.position = Vector3(s * 1.45, 0.405, -0.55)
		num.rotation_degrees = Vector3(-90, 0, 0)
		num.visibility_range_end = 90.0
		leaf.add_child(num)
		Props.bake(leaf)
		pair.append(leaf)
	leaves.append(pair)
	open_k.append(0.0)
	if DisplayServer.get_name() == "headless":
		return
	var red: OmniLight3D = OmniLight3D.new()
	red.position = c + Vector3(0, 3.1, 0)
	red.light_color = Color(1.0, 0.13, 0.07)
	red.light_energy = 0.0
	red.omni_range = 13.0
	red.visible = false
	red.distance_fade_enabled = true
	red.distance_fade_begin = 130.0
	red.distance_fade_length = 40.0
	add_child(red)
	lamps.append(red)
	var well: OmniLight3D = OmniLight3D.new()
	well.position = c + Vector3(0, 0.9, 0)
	well.light_color = Color(1.0, 0.55, 0.22)
	well.light_energy = 0.0
	well.omni_range = 9.0
	well.visible = false
	add_child(well)
	wells.append(well)


## The fence round it: wire on posts, warning plates, the two gaps the dead come by.
func _fence() -> void:
	_part("Fence")
	var a: Vector2 = FIELD.position
	var b: Vector2 = FIELD.end
	var runs: Array = [[Vector3(a.x, 0, b.y - 0.4), Vector3(a.x, 0, a.y)], [Vector3(b.x, 0, a.y), Vector3(b.x, 0, b.y - 0.4)]]
	var at: float = a.x
	for x: float in Array(LANES) + [b.x + 1.6]:
		runs.append([Vector3(at, 0, a.y), Vector3(x - 1.6, 0, a.y)])
		at = x + 1.6
	for r: Array in runs:
		var p: Vector3 = r[0]
		var q: Vector3 = r[1]
		var n: int = maxi(1, roundi(p.distance_to(q) / 3.0))
		for i: int in n + 1:
			var s: Vector3 = p.lerp(q, float(i) / n)
			Props.block(_g, s + Vector3(-0.07, 0, -0.07), s + Vector3(0.07, 2.5, 0.07), "concrete")
			Props.strut(_g, s + Vector3.UP * 2.45, s + Vector3(0, 2.8, 0) + (s - Vector3(FIELD.get_center().x, 0, FIELD.get_center().y)).normalized() * 0.35, 0.09, "concrete")
			if i < n:
				var e: Vector3 = p.lerp(q, float(i + 1) / n)
				for y: float in [0.35, 0.85, 1.35, 1.85, 2.35]:
					Props.cable(_g, s + Vector3.UP * y, e + Vector3.UP * y, 0.05, 0.011, 3, "iron")
				Props.barbed_wire(_g, s + Vector3.UP * 0.02, e + Vector3.UP * 0.02, Vector3.ZERO, 2.72)
		_edge(Vector2(p.x, p.z), Vector2(q.x, q.z))
	for s: Array in [[84.12, 6.0, 90.0], [84.12, -6.0, 90.0], [126.08, 3.0, -90.0], [105.0, -11.88, 180.0]]:
		var pos: Vector3 = Vector3(s[0], 1.45, s[1])
		Props.obox(_g, pos, Vector3(1.5, 0.62, 0.04), "enamel_white", Vector3(0, s[2], 0))
		Props.stencil(_g, pos + Vector3(0, 0.1, 0) + Vector3(sin(deg_to_rad(float(s[2]))), 0, cos(deg_to_rad(float(s[2])))) * 0.035, float(s[2]) + 180.0, "BLAST  AREA", 50, Color("9b1c14"), 0.0052)
	for d: Array in [[85.6, -10.6, 3.0, 0.9, 1.7], [124.6, -10.4, 2.6, 0.8, 1.9], [105.4, -11.0, 5.0, 0.5, 1.1]]:
		Props.snow_drift(_g, Vector3(d[0], 0, d[1]), Vector3(d[2], d[3], d[4]))
	_done()


func _edge(a: Vector2, b: Vector2) -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.collision_layer = 1 << 10
	body.collision_mask = 0
	var cs: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(maxf(absf(b.x - a.x), 0.4), 6.5, maxf(absf(b.y - a.y), 0.4))
	cs.shape = box
	body.add_child(cs)
	body.position = Vector3((a.x + b.x) * 0.5, 2.75, (a.y + b.y) * 0.5)
	add_child(body)


## The board over the way in, four lamp masts, propellant bottles, a handcart, crates: cover between the silos.
func _yard() -> void:
	_part("Yard")
	for x: float in [95.6, 100.6]:
		Props.block(_g, Vector3(x - 0.14, 0, 17.6), Vector3(x + 0.14, 4.3, 17.88), "olive_steel")
		_solid(Vector3(x - 0.16, 0, 17.58), Vector3(x + 0.16, 4.3, 17.9))
	Props.block(_g, Vector3(95.4, 3.55, 17.64), Vector3(100.8, 4.3, 17.84), "enamel_green")
	Props.stencil(_g, Vector3(98.1, 3.92, 17.87), 180, "SILO   BATTERY   1 - 6", 72, Color("efe6be"), 0.0062)
	Props.stencil(_g, Vector3(98.1, 3.92, 17.61), 0, "LAUNCH   TABLE", 76, Color("efe6be"), 0.0062)
	for x: float in [95.9, 100.3]:
		Props.bulkhead_lamp(_g, Vector3(x, 3.4, 17.9), 0, "bulb_warm")
	for r: Array in [[86.6, -9.9], [105.2, 14.3], [98.1, 13.4]]:   # racks of bottles
		var c: Vector3 = Vector3(r[0], 0, r[1])
		for k: int in 5:
			Props.cyl(_g, c + Vector3(-0.72 + k * 0.36, 0.78, 0), 0.15, 1.42, "enamel_blue" if k % 2 else "rust")
			Props.ball(_g, c + Vector3(-0.72 + k * 0.36, 1.5, 0), Vector3(0.28, 0.2, 0.28), "iron")
		Props.block(_g, c + Vector3(-1.0, 0.5, -0.22), c + Vector3(1.0, 0.56, 0.22), "iron")
		Props.block(_g, c + Vector3(-1.0, 1.05, -0.22), c + Vector3(1.0, 1.11, 0.22), "iron")
		_solid(c + Vector3(-1.0, 0, -0.25), c + Vector3(1.0, 1.55, 0.25))
	for b: Array in [[88.6, 14.6, 1.0, 12], [89.8, 14.9, 0.85, -7], [103.4, 14.6, 0.95, 40], [112.2, -10.4, 1.0, -18], [113.4, -10.6, 0.8, 21]]:
		Props.crate(_g, Vector3(b[0], 0, b[1]), b[2], b[3])
		_solid(Vector3(float(b[0]) - 0.55, 0, float(b[1]) - 0.55), Vector3(float(b[0]) + 0.55, b[2], float(b[1]) + 0.55))
	Props.sandbags(_g, Vector3(90.8, 0, 16.2), Vector3(94.4, 0, 16.2), 3)
	_solid(Vector3(90.7, 0, 15.9), Vector3(94.5, 0.75, 16.55))
	Props.sandbags(_g, Vector3(120.6, 0, 14.2), Vector3(124.2, 0, 14.2), 3)
	_solid(Vector3(120.5, 0, 13.9), Vector3(124.3, 0.75, 14.55))
	for t: Array in [[96.1, 2.9, 1.2], [96.1, -10.6, 1.2], [114.3, 2.9, -1.2], [114.4, -10.6, -1.2], [101.6, 13.9, -1.2]]:
		var at: Vector3 = Vector3(t[0], 0, t[1])
		var tip: Vector3 = at + Vector3(float(t[2]), 5.0, 0)
		Props.cyl(_g, at + Vector3.UP * 2.6, 0.085, 5.2, "beam")
		Props.strut(_g, at + Vector3.UP * 5.1, tip, 0.05, "iron", true)
		Props.cone(_g, tip + Vector3.DOWN * 0.1, 0.28, 0.2, "enamel_green")
		Props.ball(_g, tip + Vector3.DOWN * 0.2, Vector3.ONE * 0.15, "bulb_warm")
		_solid(at - Vector3(0.14, 0, 0.14), at + Vector3(0.14, 5.0, 0.14))
		var l: OmniLight3D = OmniLight3D.new()
		l.position = tip + Vector3.DOWN * 0.45
		l.light_color = Color("ffc98a")
		l.light_energy = 3.6
		l.omni_range = 12.5
		l.omni_attenuation = 1.1
		l.distance_fade_enabled = true
		l.distance_fade_begin = 55.0
		l.distance_fade_length = 20.0
		add_child(l)
	_done()


# ---------------------------------------------------------------- what Barrage asks of it

## The red lamps turn (`on`), or stop.
func alarm(on: bool) -> void:
	_alarm = on
	for l: OmniLight3D in lamps:
		l.visible = on
	set_process(on)


func _process(delta: float) -> void:
	_t += delta
	for i: int in lamps.size():
		lamps[i].light_energy = 5.5 * pow(maxf(0.0, sin(_t * 5.2 + i * 0.9)), 2.0)


## Silo `i`'s leaves `k` of the way open.
func slide(i: int, k: float) -> void:
	if i >= leaves.size() or is_equal_approx(open_k[i], k):
		return
	open_k[i] = k
	var x: float = RUN * smoothstep(0.0, 1.0, k)
	(leaves[i][0] as Node3D).position.x = float(SILOS[i][0]) - x
	(leaves[i][1] as Node3D).position.x = float(SILOS[i][0]) + x


## The light in the shaft: 0 dark, 1 a rocket burning in it.
func glow(i: int, k: float) -> void:
	if i >= wells.size():
		return
	wells[i].visible = k > 0.01
	wells[i].light_energy = 14.0 * k
	wells[i].omni_range = 9.0 + 14.0 * k
