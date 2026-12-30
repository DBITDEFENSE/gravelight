class_name MoonBase
extends Node3D
## T-619 (the owner, 30 December: "Re work the moon map it's really bad right now"): the relay itself. The rooms were
## five grey boxes under flat lids. The reception now stands under a glass dome and looks out at the Earth; the
## concourse is a garden under a glass vault; the store is a high bay with a crane; the retention hall has tall windows
## toward the Sun; the Account keeps its dark, with gold in it. Doors, windows, prices, machines and the quest's places
## have not moved. The scene's roofs are cut out of its merged meshes (match-local copies); what is new is baked by
## material. Furniture is solid and cut from the walk mesh (TransitSite).

const Site := preload("res://gravelight/world/transit_site.gd")
const WARM := Color(1.0, 0.87, 0.7)
const DAY := Color(0.95, 0.98, 1.0)
const LEAF := Color(0.86, 1.0, 0.84)
const COOL := Color(0.8, 0.9, 1.0)
const GOLD := Color(1.0, 0.72, 0.36)
const VIOLET := Color(0.66, 0.36, 1.0)

var map: MapRoot
var _g: Node3D
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


static func build(root: MapRoot) -> MoonBase:
	var b: MoonBase = MoonBase.new()
	b.name = "MoonBase"
	b.map = root
	b._rng.seed = 619
	root.add_child(b)
	b._open_roofs()
	LoadPump.tick(&"moon open roofs")
	b._paint()
	LoadPump.tick(&"moon paint")
	b._lights()
	b._dome()
	LoadPump.tick(&"moon dome")
	b._vault()
	LoadPump.tick(&"moon vault")
	b._high_bay()
	LoadPump.tick(&"moon high bay")
	b._reception()
	LoadPump.tick(&"moon reception")
	b._garden()
	LoadPump.tick(&"moon garden")
	b._store()
	LoadPump.tick(&"moon store")
	b._hall()
	LoadPump.tick(&"moon hall")
	b._account()
	LoadPump.tick(&"moon account")
	b._outside()
	return b


func _part(n: String) -> void:
	_g = Props.group(self, n, Vector3.ZERO)


func _done() -> void:
	Props.settle(_g)
	Props.bake(_g)


## Solid, and the dead walk round it.
func _solid(lo: Vector3, hi: Vector3, nav: bool = true) -> void:
	Site.solid(self, (lo + hi) * 0.5, hi - lo, nav)


## What stops a player and nothing else (the glass overhead: a jump goes high here).
func _lid(lo: Vector3, hi: Vector3) -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.collision_layer = 1 << 10
	body.collision_mask = 0
	var cs: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = (hi - lo).abs()
	cs.shape = box
	body.add_child(cs)
	body.position = (lo + hi) * 0.5
	add_child(body)


# ---------------------------------------------------------------- what comes down, and the paint

func _cut(hole: AABB) -> void:
	for h: String in ["StaticBatches", "ZoneBatches"]:
		EvacFront.cut(map.get_node_or_null(h), hole)


func _open_roofs() -> void:
	_cut(AABB(Vector3(-11.86, 6.2, 0.16), Vector3(23.72, 1.0, 23.59)))      # the reception: lid, beams, tubes
	_cut(AABB(Vector3(-12.7, 7.02, -0.7), Vector3(25.4, 5.0, 24.9)))
	_cut(AABB(Vector3(-11.8, 4.6, 24.25), Vector3(23.6, 0.6, 33.6)))        # the concourse
	_cut(AABB(Vector3(-12.7, 5.02, 24.25), Vector3(24.4, 4.5, 36.4)))
	_cut(AABB(Vector3(12.3, 4.05, 24.3), Vector3(31.4, 1.1, 35.3)))         # the store
	_cut(AABB(Vector3(11.6, 5.02, 24.25), Vector3(33.2, 4.5, 36.4)))
	_cut(AABB(Vector3(16.5, 3.9, 24.3), Vector3(23.0, 1.3, 35.3)))          # its strip lamps, that hung from the old lid
	for z: float in [-9.4, 6.0, 17.6]:                                      # the hall's windows toward the Sun
		_cut(AABB(Vector3(43.3, 2.7, z - 1.3), Vector3(2.4, 4.9, 2.6)))


## Every surface of one paint in the old scene takes a new one.
func _swap(from: Material, key: String) -> void:
	if from == null:
		return
	for h: String in ["StaticBatches", "ZoneBatches"]:
		var holder: Node = map.get_node_or_null(h)
		if holder == null:
			continue
		for n: Node in holder.get_children():
			var mi: MeshInstance3D = n as MeshInstance3D
			if mi != null and mi.mesh != null and mi.mesh.get_surface_count() > 0 and mi.get_active_material(0) == from:
				mi.material_override = MoonKit.mat(key)


func _paint_of(batch: String) -> Material:
	var mi: MeshInstance3D = map.get_node_or_null("StaticBatches/" + batch) as MeshInstance3D
	return mi.get_active_material(0) if mi != null and mi.mesh != null and mi.mesh.get_surface_count() > 0 else null


func _named(key: String) -> Material:
	for n: Node in map.get_node("ZoneBatches").get_children():
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi != null and mi.mesh != null and mi.mesh.get_surface_count() > 0:
			var m: Material = mi.get_active_material(0)
			if m != null and m.resource_name == key:
				return m
	return null


func _paint() -> void:
	_swap(_paint_of("Batch_1"), "wall_reception")
	_swap(_paint_of("Batch_8"), "wall_garden")
	_swap(_paint_of("Batch_37"), "wall_hall")
	_swap(_paint_of("Batch_44"), "wall_core")
	_swap(_named("m4d_wall_d"), "ribbed")
	_swap(_named("m4d_hull"), "hull")
	for f: Array in [["m4d_floor_a", "floor_white"], ["m4d_floor_b", "floor_garden"], ["m4d_floor_d", "floor_store"], ["m4d_floor_e", "floor_hall"], ["m4d_floor_f", "floor_core"]]:
		_swap(_named(f[0]), f[1])


## The lamps that hang in the scene get the light of their room; the new ones are placed with the rooms.
func _lights() -> void:
	for n: Node in map.get_children():
		var l: Light3D = n as Light3D
		if l == null or l is DirectionalLight3D:
			continue
		var s: String = String(l.name)
		if s.begins_with("Lamp_A") or s.begins_with("KeySpot_A"):
			l.light_color = WARM if s.contains("Desk") or s.contains("Pad") else DAY
			l.light_energy *= 1.25
		elif s.begins_with("Lamp_B") or s.begins_with("T222_Concourse"):
			l.light_color = LEAF.lerp(DAY, 0.5)
			l.light_energy *= 1.5
		elif s.begins_with("KeySpot_B_Model"):
			l.light_color = DAY
		elif s.begins_with("Lamp_D") or s.begins_with("T222_Store") or s.begins_with("KeySpot_D"):
			l.light_color = COOL
			l.light_energy *= 1.15
		elif s.begins_with("T222_Hall_Up"):
			l.light_color = GOLD
			l.light_energy *= 1.6
		elif s.begins_with("T222_Hall_Ridge") or s.begins_with("Lamp_E") or s.begins_with("KeySpot_E"):
			l.light_color = VIOLET.lerp(Color(1.0, 0.92, 0.86), 0.72)
			l.light_energy *= 1.7
		elif s.begins_with("T222_Account") or s.begins_with("Lamp_F_Wash"):
			l.light_color = GOLD
			l.light_energy *= 1.4
		elif s == "Lamp_C_Earthshine":
			l.light_color = Color(0.45, 0.62, 1.0)
			l.light_energy = 0.5


# ---------------------------------------------------------------- glass

## A glass shell over a lattice of points: the panes in one mesh, a bar along every line of the lattice, every other
## pane braced across.
func _shell(pts: Array, bar: float, brace: bool) -> void:
	var nz: int = pts.size()
	var nx: int = (pts[0] as Array).size()
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j: int in nz - 1:
		for i: int in nx - 1:
			var a: Vector3 = pts[j][i]
			var b: Vector3 = pts[j][i + 1]
			var c: Vector3 = pts[j + 1][i + 1]
			var d: Vector3 = pts[j + 1][i]
			var n: Vector3 = (d - a).cross(b - a).normalized()
			for v: Vector3 in [a, b, c, a, c, d]:
				st.set_normal(n)
				st.add_vertex(v)
	var glass: MeshInstance3D = MeshInstance3D.new()
	glass.mesh = st.commit()
	glass.material_override = MoonKit.mat("glass")
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(glass)
	for j: int in nz:
		for i: int in nx:
			var p: Vector3 = pts[j][i]
			if i + 1 < nx:
				MoonKit.strut(_g, p, pts[j][i + 1], bar, "white", false)
			if j + 1 < nz:
				MoonKit.strut(_g, p, pts[j + 1][i], bar, "white", false)
			if brace and i + 1 < nx and j + 1 < nz:
				if (i + j) % 2 == 0:
					MoonKit.strut(_g, p, pts[j + 1][i + 1], bar * 0.6, "steel", false)
				else:
					MoonKit.strut(_g, pts[j][i + 1], pts[j + 1][i], bar * 0.6, "steel", false)


## The reception's dome: a square cushion of glass, 7 m of wall and 6.5 m of rise.
func _dome() -> void:
	_part("Dome")
	var pts: Array = []
	for j: int in 11:
		var row: Array = []
		for i: int in 11:
			var u: float = sin((i / 10.0 - 0.5) * PI)
			var v: float = sin((j / 10.0 - 0.5) * PI)
			var k: float = pow(maxf(0.0, (1.0 - u * u) * (1.0 - v * v)), 0.36)
			row.append(Vector3(u * 12.05, 7.12 + 6.6 * k, 11.95 + v * 12.0))
		pts.append(row)
	_shell(pts, 0.13, true)
	for s: float in [-1.0, 1.0]:
		MoonKit.block(_g, Vector3(s * 12.35, 6.96, -0.4), Vector3(s * 11.7, 7.24, 24.3), "white")
		MoonKit.block(_g, Vector3(s * 11.69, 7.02, 0.3), Vector3(s * 11.64, 7.1, 23.6), "glow_warm")
	for z: Array in [[-0.4, 0.3, 0.31], [24.3, 23.6, 23.59]]:
		MoonKit.block(_g, Vector3(-12.35, 6.96, z[0]), Vector3(12.35, 7.24, z[1]), "white")
		MoonKit.block(_g, Vector3(-11.6, 7.02, z[2]), Vector3(11.6, 7.1, z[2] + (0.05 if float(z[0]) < 1.0 else -0.05)), "glow_warm")
	_done()
	_lid(Vector3(-13, 11.0, -1), Vector3(13, 11.6, 25))


## The garden's vault: a glass barrel 36 m long, a glazed gable at either end.
func _vault() -> void:
	_part("Vault")
	var pts: Array = []
	for j: int in 13:
		var row: Array = []
		for i: int in 11:
			var a: float = PI * (1.0 - i / 10.0)
			row.append(Vector3(cos(a) * 12.0, 5.1 + sin(a) * 6.2, 24.25 + j * 2.96))
		pts.append(row)
	_shell(pts, 0.13, false)
	for z: float in [24.27, 59.8]:
		var st: SurfaceTool = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var base: float = 7.0 if z < 30.0 else 5.0
		for i: int in 10:
			var a: Vector3 = (pts[0][i] as Vector3) * Vector3(1, 1, 0) + Vector3(0, 0, z)
			var b: Vector3 = (pts[0][i + 1] as Vector3) * Vector3(1, 1, 0) + Vector3(0, 0, z)
			for v: Vector3 in [a, b, Vector3(b.x, minf(b.y, base), z), a, Vector3(b.x, minf(b.y, base), z), Vector3(a.x, minf(a.y, base), z)]:
				st.set_normal(Vector3.BACK)
				st.add_vertex(v)
			if a.y > base:
				MoonKit.strut(_g, a, Vector3(a.x, base, z), 0.1, "white", false)
			MoonKit.strut(_g, a, b, 0.16, "white", false)
		var pane: MeshInstance3D = MeshInstance3D.new()
		pane.mesh = st.commit()
		pane.material_override = MoonKit.mat("glass")
		pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(pane)
		MoonKit.strut(_g, Vector3(-9.0, base + 2.0, z), Vector3(9.0, base + 2.0, z), 0.09, "white", false)
	for s: float in [-1.0, 1.0]:   # the springing, with light under it
		MoonKit.block(_g, Vector3(s * 12.3, 4.94, 24.2), Vector3(s * 11.6, 5.2, 60.1), "white")
		MoonKit.block(_g, Vector3(s * 11.59, 4.98, 24.6), Vector3(s * 11.54, 5.06, 59.6), "glow_white")
	MoonKit.block(_g, Vector3(-12.0, 4.94, 59.62), Vector3(12.0, 5.2, 60.1), "white")
	# the grow lamps, on wires under the crown
	for z: float in [30.0, 38.0, 46.0, 54.0]:
		for x: float in [-4.4, 4.4]:
			MoonKit.block(_g, Vector3(x - 1.5, 7.6, z - 0.22), Vector3(x + 1.5, 7.74, z + 0.22), "white")
			MoonKit.block(_g, Vector3(x - 1.4, 7.55, z - 0.15), Vector3(x + 1.4, 7.6, z + 0.15), "glow_white")
			for w: float in [-1.3, 1.3]:
				MoonKit.strut(_g, Vector3(x + w, 7.7, z), Vector3(x + w, 5.1 + 6.2 * sqrt(1.0 - pow((x + w) / 12.0, 2.0)), z), 0.025, "steel", false)
			MoonKit.lamp(self, "Garden_%d_%d" % [int(x), int(z)], Vector3(x, 6.9, z), LEAF.lerp(WARM, 0.45), 3.4, 12.0, &"B_CONCOURSE")
	_done()
	_lid(Vector3(-13, 8.6, 24.5), Vector3(13, 9.2, 59.6))
	for s: float in [-1.0, 1.0]:
		_lid(Vector3(s * 12.3, 5.0, 24.5), Vector3(s * 11.9, 9.0, 59.6))


## The store's roof: walls up to 9 m with a band of windows, seven trusses, three strips of glass, a crane.
func _high_bay() -> void:
	_part("HighBay")
	var x0: float = 12.25
	var x1: float = 44.15
	var z0: float = 24.35
	var z1: float = 60.15
	for w: Array in [[Vector3(x0, 5.0, z0), Vector3(x0 + 0.22, 9.2, z1)], [Vector3(x1 - 0.22, 5.0, z0), Vector3(x1, 9.2, z1)], [Vector3(x0, 5.0, z1 - 0.22), Vector3(x1, 6.0, z1)], [Vector3(x0, 8.2, z1 - 0.22), Vector3(x1, 9.2, z1)]]:
		MoonKit.block(_g, w[0], w[1], "ribbed")
	for i: int in 9:   # the band toward the plain
		var x: float = lerpf(x0, x1, i / 8.0)
		MoonKit.block(_g, Vector3(x - 0.12, 6.0, z1 - 0.24), Vector3(x + 0.12, 8.2, z1), "white")
	MoonKit.block(_g, Vector3(x0, 6.0, z1 - 0.13), Vector3(x1, 8.2, z1 - 0.1), "glass")
	for i: int in 4:   # the lid, in strips, glass between them
		var a: float = lerpf(x0, x1, i / 4.0) + (0.8 if i > 0 else 0.0)
		var b: float = lerpf(x0, x1, (i + 1) / 4.0) - (0.8 if i < 3 else 0.0)
		MoonKit.block(_g, Vector3(a, 9.2, z0), Vector3(b, 9.42, z1), "hull")
		if i > 0:
			MoonKit.block(_g, Vector3(a - 1.6, 9.28, z0), Vector3(a, 9.32, z1), "glass")
	for i: int in 7:
		var z: float = lerpf(z0 + 1.2, z1 - 1.2, i / 6.0)
		MoonKit.block(_g, Vector3(x0, 9.0, z - 0.09), Vector3(x1, 9.18, z + 0.09), "orange")
		MoonKit.block(_g, Vector3(x0, 7.9, z - 0.07), Vector3(x1, 8.02, z + 0.07), "orange")
		for k: int in 16:
			var xa: float = lerpf(x0, x1, k / 16.0)
			var xb: float = lerpf(x0, x1, (k + 1) / 16.0)
			MoonKit.strut(_g, Vector3(xa, 7.96 if k % 2 == 0 else 9.05, z), Vector3(xb, 9.05 if k % 2 == 0 else 7.96, z), 0.07, "orange", false)
		for x: float in [x0 + 0.3, x1 - 0.3]:
			MoonKit.block(_g, Vector3(x - 0.14, 0.0, z - 0.14), Vector3(x + 0.14, 9.1, z + 0.14), "orange")
	for z: float in [30.0, 38.0, 46.0, 54.0]:   # high-bay lamps
		for x: float in [20.0, 28.0, 36.0]:
			MoonKit.cone(_g, Vector3(x, 7.4, z), 0.48, 0.4, "white")
			MoonKit.cyl(_g, Vector3(x, 7.19, z), 0.4, 0.04, "glow_white")
			MoonKit.strut(_g, Vector3(x, 7.5, z), Vector3(x, 7.96, z), 0.04, "steel", false)
		MoonKit.lamp(self, "Bay_W_%d" % int(z), Vector3(21.0, 6.6, z), COOL, 3.2, 13.0, &"D_FULFILLMENT")
		MoonKit.lamp(self, "Bay_E_%d" % int(z), Vector3(35.0, 6.6, z), COOL, 3.2, 13.0, &"D_FULFILLMENT")
	# the travelling crane with a box on its hook
	for x: float in [x0 + 0.65, x1 - 0.65]:
		MoonKit.block(_g, Vector3(x - 0.12, 7.0, z0), Vector3(x + 0.12, 7.24, z1), "steel")
	for z: float in [43.4, 45.0]:
		MoonKit.block(_g, Vector3(x0 + 0.5, 7.24, z - 0.2), Vector3(x1 - 0.5, 7.86, z + 0.2), "yellow")
	MoonKit.block(_g, Vector3(26.4, 7.3, 43.2), Vector3(28.4, 7.95, 45.2), "dark")
	for d: Vector2 in [Vector2(-1.0, -0.8), Vector2(1.0, -0.8), Vector2(-1.0, 0.8), Vector2(1.0, 0.8)]:
		MoonKit.strut(_g, Vector3(27.4, 7.3, 44.2), Vector3(27.4 + d.x * 1.2, 6.3, 44.2 + d.y * 1.1), 0.035, "steel", false)
	_container(Vector3(27.4, 5.0, 44.2), 0.0, "ribbed_orange", 1.25)
	_done()
	_lid(Vector3(12, 8.6, 24.2), Vector3(44.3, 9.2, 60.2))
	_lid(Vector3(43.9, 5.0, 24.2), Vector3(44.4, 9.0, 60.2))
	_lid(Vector3(12.0, 5.0, 59.9), Vector3(44.4, 9.0, 60.3))


# ---------------------------------------------------------------- the rooms

## A band of colour at hand height, a dado, posts and three runs of pipe along a wall. `side`: which way the room lies.
func _wall_run(a: Vector3, b: Vector3, inward: Vector3, stripe: String, top: float, gaps: Array = []) -> void:
	var along: Vector3 = (b - a).normalized()
	var length: float = a.distance_to(b)
	var spans: Array = []
	var at: float = 0.0
	for g: Array in gaps:
		if float(g[0]) > at:
			spans.append([at, float(g[0])])
		at = float(g[1])
	if at < length:
		spans.append([at, length])
	for s: Array in spans:
		var p: Vector3 = a + along * float(s[0])
		var q: Vector3 = a + along * float(s[1])
		MoonKit.block(_g, p + Vector3.UP * 1.12, q + inward * 0.03 + Vector3.UP * 1.3, stripe)
		MoonKit.block(_g, p, q + inward * 0.06 + Vector3.UP * 0.22, "dark")
	var n: int = int(length / 4.0)
	for i: int in n + 1:
		var d: float = clampf(length * i / n, 0.15, length - 0.15)
		var clear: bool = true
		for g: Array in gaps:
			clear = clear and (d < float(g[0]) - 0.1 or d > float(g[1]) + 0.1)
		if clear:
			var p: Vector3 = a + along * d
			MoonKit.block(_g, p - along * 0.11, p + along * 0.11 + inward * 0.16 + Vector3.UP * top, "white")
	for k: Array in [[0.32, 0.055, "copper"], [0.5, 0.04, "white"], [0.64, 0.04, stripe]]:
		var y: float = top - float(k[0])
		MoonKit.strut(_g, a + inward * 0.22 + Vector3.UP * y, b + inward * 0.22 + Vector3.UP * y, float(k[1]) * 2.0, str(k[2]))


func _bench(c: Vector3, yaw: float, length: float, key: String) -> void:
	var g: Node3D = Props.group(_g, "Bench", c, yaw)
	MoonKit.block(g, Vector3(-length * 0.5, 0.28, -0.36), Vector3(length * 0.5, 0.46, 0.36), key)
	MoonKit.obox(g, Vector3(0, 0.74, 0.36), Vector3(length, 0.62, 0.12), key, Vector3(10, 0, 0))
	for x: float in [-length * 0.4, length * 0.4]:
		MoonKit.block(g, Vector3(x - 0.05, 0.0, -0.3), Vector3(x + 0.05, 0.28, 0.32), "chrome")
	var half: Vector3 = Vector3(length * 0.5, 0, 0.42) if absf(fmod(yaw, 180.0)) < 1.0 else Vector3(0.42, 0, length * 0.5)
	_solid(c - half, c + half + Vector3.UP * 0.9)


func _reception() -> void:
	_part("Reception")
	_wall_run(Vector3(-11.9, 0, 0.2), Vector3(-11.9, 0, 23.8), Vector3.RIGHT, "orange", 6.6, [[6.6, 9.0], [12.1, 17.4]])
	_wall_run(Vector3(11.9, 0, 0.2), Vector3(11.9, 0, 23.8), Vector3.LEFT, "orange", 6.6, [[2.8, 4.8], [6.6, 9.0], [12.6, 15.6]])
	_wall_run(Vector3(-11.8, 0, 0.2), Vector3(11.8, 0, 0.2), Vector3.BACK, "orange", 6.6, [[15.8, 18.9]])
	# the globe in the middle: the Moon in light, on a round desk
	MoonKit.cyl(_g, Vector3(0, 0.4, 12.0), 1.25, 0.8, "white")
	MoonKit.cyl(_g, Vector3(0, 0.83, 12.0), 1.36, 0.08, "dark")
	MoonKit.cyl(_g, Vector3(0, 0.9, 12.0), 0.8, 0.07, "glow_blue")
	MoonKit.cyl(_g, Vector3(0, 0.5, 12.0), 1.27, 0.06, "glow_teal")
	_solid(Vector3(-1.3, 0, 10.7), Vector3(1.3, 1.0, 13.3))
	var globe: Node3D = Globe.new()
	globe.position = Vector3(0, 2.35, 12.0)
	add_child(globe)
	MoonKit.lamp(self, "Globe", Vector3(0, 2.3, 12.0), Color(0.4, 0.68, 1.0), 2.2, 8.0, &"A_RECEPTION")
	# where one waits
	for z: float in [15.6, 18.8]:
		_bench(Vector3(-6.4, 0, z), 0.0, 3.0, "leather")
	_bench(Vector3(5.4, 0, 19.4), 180.0, 3.0, "leather")
	MoonKit.cyl(_g, Vector3(-6.4, 0.2, 17.2), 0.5, 0.4, "chrome")
	MoonKit.cyl(_g, Vector3(-6.4, 0.42, 17.2), 0.62, 0.05, "wood")
	_solid(Vector3(-6.9, 0, 16.7), Vector3(-5.9, 0.45, 17.7))
	# palms in tubs in the corners
	for p: Vector3 in [Vector3(-10.4, 0, 22.4), Vector3(10.4, 0, 22.4), Vector3(10.4, 0, 1.6), Vector3(-3.2, 0, 1.4)]:
		_tub(p, 0.62)
		_palm(p + Vector3.UP * 0.55, 3.4 + _rng.randf() * 1.1)
	# freight by the capsule
	_crates([Vector3(-10.6, 0, 7.4 + 3.6), Vector3(-9.3, 0, 11.4)], 0.95)
	# banners from the ring of the dome
	for x: float in [-6.0, 6.0]:
		_banner(Vector3(x, 6.7, 0.42), 0.0, 1.5, 3.4, "orange" if x < 0.0 else "teal")
	MoonKit.text(self, "MONDLICHT", Vector3(0, 5.7, 0.36), 0.0, 0.78, Color(0.95, 0.96, 1.0))
	MoonKit.text(self, "384 400 KM FROM HOME", Vector3(0, 4.95, 0.36), 0.0, 0.26, Color(1.0, 0.62, 0.3))
	for x: float in [-7.0, 7.0]:
		for z: float in [5.0, 19.0]:
			MoonKit.lamp(self, "Dome_%d_%d" % [int(x), int(z)], Vector3(x, 6.0, z), WARM, 2.6, 11.0, &"A_RECEPTION")
	_done()


func _tub(c: Vector3, r: float) -> void:
	MoonKit.cyl(_g, c + Vector3.UP * 0.28, r, 0.56, "white")
	MoonKit.cyl(_g, c + Vector3.UP * 0.5, r * 0.9, 0.14, "soil")
	_solid(c - Vector3(r, 0, r) * 0.85, c + Vector3(r * 0.85, 0.6, r * 0.85))


func _crates(at: Array, s: float) -> void:
	for p: Vector3 in at:
		var y: float = 0.0
		for i: int in _rng.randi_range(1, 2):
			var k: float = s * _rng.randf_range(0.85, 1.05)
			MoonKit.obox(_g, p + Vector3.UP * (y + k * 0.42), Vector3(k * 1.1, k * 0.84, k), "orange" if i == 0 else "white", Vector3(0, _rng.randf_range(-12, 12), 0))
			MoonKit.obox(_g, p + Vector3.UP * (y + k * 0.42), Vector3(k * 1.12, k * 0.12, k * 1.02), "dark", Vector3(0, _rng.randf_range(-3, 3), 0))
			y += k * 0.84
		_solid(p - Vector3(s, 0, s) * 0.56, p + Vector3(s * 0.56, y, s * 0.56))


func _banner(top: Vector3, yaw: float, w: float, h: float, key: String) -> void:
	var g: Node3D = Props.group(_g, "Banner", top, yaw)
	MoonKit.block(g, Vector3(-w * 0.5, -h, -0.015), Vector3(w * 0.5, 0.0, 0.015), key)
	MoonKit.obox(g, Vector3(0, -h * 0.36, 0.02), Vector3(w * 0.42, w * 0.42, 0.02), "yellow", Vector3(0, 0, 45))
	MoonKit.obox(g, Vector3(0, -h * 0.36, 0.03), Vector3(w * 0.24, w * 0.24, 0.02), key, Vector3(0, 0, 45))
	MoonKit.block(g, Vector3(-w * 0.5, -h + 0.25, 0.0), Vector3(w * 0.5, -h + 0.4, 0.025), "yellow")
	MoonKit.strut(g, Vector3(-w * 0.55, 0.02, 0), Vector3(w * 0.55, 0.02, 0), 0.05, "chrome")


# --- the garden

func _palm(foot: Vector3, h: float) -> void:
	var lean: Vector3 = Vector3(_rng.randf_range(-0.5, 0.5), 0, _rng.randf_range(-0.5, 0.5))
	var prev: Vector3 = foot
	for i: int in 6:
		var t: float = (i + 1) / 6.0
		var p: Vector3 = foot + Vector3.UP * h * t + lean * t * t
		MoonKit.strut(_g, prev, p, lerpf(0.24, 0.14, t), "bark")
		prev = p
	var mi: MeshInstance3D = MoonKit.shape(self, _frond_mesh(17, 2.25), Transform3D(Basis(Vector3.UP, _rng.randf_range(0, TAU)), prev), "frond")
	mi.visibility_range_end = 120.0


## A crown of `n` feathered leaves that rise, arch over and hang, `reach` metres long.
static func _frond_mesh(n: int, reach: float, wide: float = 0.24) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i: int in n:
		var a: float = TAU * i / n + (i % 3) * 0.13
		var out: Vector3 = Vector3(cos(a), 0, sin(a))
		var side: Vector3 = Vector3(-sin(a), 0, cos(a))
		var lift: float = [1.15, 0.72, 0.36][i % 3]
		var last: Array = []
		for k: int in 8:
			var t: float = k / 7.0
			var p: Vector3 = out * reach * t * (1.0 - 0.16 * t) + Vector3.UP * reach * (lift * t - (0.7 + lift * 0.42) * t * t)
			var w: float = reach * wide
			var droop: Vector3 = Vector3.DOWN * w * 0.42
			var row: Array = [p - side * w + droop, p, p + side * w + droop]
			if k > 0:
				var t0: float = (k - 1) / 7.0
				for q: Array in [[last[0], last[1], row[1], row[0], 0.0, 0.5], [last[1], last[2], row[2], row[1], 0.5, 1.0]]:
					var nn: Vector3 = ((q[3] as Vector3) - (q[0] as Vector3)).cross((q[1] as Vector3) - (q[0] as Vector3)).normalized()
					nn = (nn if nn.y > 0.0 else -nn).lerp(Vector3.UP, 0.35).normalized()
					for v: Array in [[0, q[4], t0], [1, q[5], t0], [2, q[5], t], [0, q[4], t0], [2, q[5], t], [3, q[4], t]]:
						st.set_normal(nn)
						st.set_uv(Vector2(float(v[1]), float(v[2])))
						st.add_vertex(q[int(v[0])])
			last = row
	return st.commit()


## A bush, a metre across: twigs' ends all over a ball, lit as one ball.
static func _bush_mesh(seed_: int) -> ArrayMesh:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i: int in 130:
		var y: float = 1.0 - 2.0 * (i + 0.5) / 130.0
		var a: float = i * 2.39996
		var dir: Vector3 = Vector3(cos(a) * sqrt(1.0 - y * y), y, sin(a) * sqrt(1.0 - y * y))
		var p: Vector3 = dir * rng.randf_range(0.27, 0.5)
		var b: Basis = Basis(Quaternion(Vector3.BACK, dir) if dir.z > -0.99 else Quaternion.IDENTITY) * Basis.from_euler(Vector3(rng.randf_range(-0.8, 0.8), rng.randf_range(-0.8, 0.8), rng.randf_range(0, TAU)))
		var r: float = rng.randf_range(0.15, 0.24)
		for v: Array in [[-1, -1], [1, -1], [1, 1], [-1, -1], [1, 1], [-1, 1]]:
			st.set_normal((dir + Vector3.UP * 0.25).normalized())
			st.set_uv(Vector2(v[0] * 0.5 + 0.5, v[1] * 0.5 + 0.5))
			st.add_vertex(p + b * Vector3(v[0] * r, v[1] * r, 0))
	return st.commit()


func _many(mesh: Mesh, key: String, xfs: Array, gone: float = 60.0) -> void:
	if xfs.is_empty():
		return
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for i: int in xfs.size():
		mm.set_instance_transform(i, xfs[i])
	var mi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = MoonKit.mat(key)
	mi.visibility_range_end = gone
	add_child(mi)


func _garden() -> void:
	_part("Garden")
	_wall_run(Vector3(-11.9, 0, 24.3), Vector3(-11.9, 0, 59.6), Vector3.RIGHT, "teal", 4.7, [[4.8, 14.0], [14.9, 17.4], [19.4, 25.6], [30.6, 32.8]])
	_wall_run(Vector3(11.9, 0, 24.3), Vector3(11.9, 0, 59.6), Vector3.LEFT, "teal", 4.7, [[4.6, 13.6], [16.2, 19.2], [26.2, 29.2]])
	var ferns: Array = []
	var bushes: Array = [[], [], []]
	var fruits: Array = []
	var cores: Array = []
	# beds with a seat's edge: [x0, z0, x1, z1, palms]
	for bed: Array in [[-5.7, 26.6, -2.9, 32.6, 1], [2.9, 26.6, 5.7, 35.2, 2], [2.9, 45.4, 6.3, 55.0, 2], [-3.9, 53.4, -1.9, 56.6, 0]]:
		var lo: Vector3 = Vector3(bed[0], 0, bed[1])
		var hi: Vector3 = Vector3(bed[2], 0, bed[3])
		MoonKit.block(_g, lo, Vector3(hi.x, 0.46, hi.z), "white")
		MoonKit.block(_g, lo + Vector3(-0.07, 0.46, -0.07), Vector3(hi.x + 0.07, 0.53, hi.z + 0.07), "wood")
		MoonKit.block(_g, lo + Vector3(0.22, 0.5, 0.22), Vector3(hi.x - 0.22, 0.56, hi.z - 0.22), "soil")
		MoonKit.block(_g, lo + Vector3(-0.02, 0.06, -0.02), Vector3(hi.x + 0.02, 0.1, hi.z + 0.02), "glow_teal")
		_solid(lo, Vector3(hi.x, 0.62, hi.z))
		var area: float = (hi.x - lo.x) * (hi.z - lo.z)
		for i: int in int(area * 1.5):
			var p: Vector3 = Vector3(_rng.randf_range(lo.x + 0.4, hi.x - 0.4), 0.55, _rng.randf_range(lo.z + 0.4, hi.z - 0.4))
			ferns.append(Transform3D(Basis(Vector3.UP, _rng.randf_range(0, TAU)).scaled(Vector3.ONE * _rng.randf_range(0.5, 1.0)), p))
		for i: int in int(area * 1.25):
			var p: Vector3 = Vector3(_rng.randf_range(lo.x + 0.5, hi.x - 0.5), 0.55, _rng.randf_range(lo.z + 0.5, hi.z - 0.5))
			var s: float = _rng.randf_range(0.6, 1.3)
			(bushes[i % 3] as Array).append(Transform3D(Basis(Vector3.UP, _rng.randf_range(0, TAU)).scaled(Vector3(s, s * 0.9, s)), p + Vector3.UP * s * 0.3))
			if i % 3 == 0:
				for k: int in 5:
					fruits.append(Transform3D(Basis.from_scale(Vector3.ONE * 0.075), p + Vector3(_rng.randf_range(-0.45, 0.45) * s, s * _rng.randf_range(0.25, 0.7), _rng.randf_range(-0.45, 0.45) * s)))
		for i: int in int(bed[4]):
			_palm(Vector3((lo.x + hi.x) * 0.5 + _rng.randf_range(-0.4, 0.4), 0.5, lerpf(lo.z, hi.z, (i + 0.5) / float(bed[4]))), _rng.randf_range(3.8, 5.2))
	# the pool, with the old tree in the middle of it
	var c: Vector3 = Vector3(-3.0, 0, 48.6)
	MoonKit.cyl(_g, c + Vector3.UP * 0.22, 1.9, 0.44, "white")
	MoonKit.cyl(_g, c + Vector3.UP * 0.45, 1.98, 0.07, "wood")
	MoonKit.cyl(_g, c + Vector3.UP * 0.46, 1.62, 0.08, "water")
	MoonKit.cyl(_g, c + Vector3.UP * 0.42, 0.72, 0.4, "soil")
	_solid(c - Vector3(1.7, 0, 1.7), c + Vector3(1.7, 0.6, 1.7))
	var trunk: Array = [c + Vector3.UP * 0.5, c + Vector3(0.15, 1.7, 0.1), c + Vector3(-0.1, 2.8, 0.2)]
	MoonKit.strut(_g, trunk[0], trunk[1], 0.42, "bark")
	MoonKit.strut(_g, trunk[1], trunk[2], 0.34, "bark")
	for i: int in 9:
		var a: float = TAU * i / 9.0
		var tip: Vector3 = (trunk[2] as Vector3) + Vector3(cos(a) * _rng.randf_range(1.0, 1.9), _rng.randf_range(0.5, 1.7), sin(a) * _rng.randf_range(1.0, 1.9))
		MoonKit.strut(_g, trunk[2], tip, 0.12, "bark")
		var s: float = _rng.randf_range(1.5, 2.3)
		(bushes[i % 3] as Array).append(Transform3D(Basis(Vector3.UP, a).scaled(Vector3(s, s * 0.7, s)), tip + Vector3.UP * 0.2))
	for i: int in 14:
		fruits.append(Transform3D(Basis.from_scale(Vector3.ONE * 0.11), (trunk[2] as Vector3) + Vector3(_rng.randf_range(-1.9, 1.9), _rng.randf_range(0.2, 1.3), _rng.randf_range(-1.9, 1.9))))
	# trailing plants from the grow lamps
	for z: float in [30.0, 38.0, 46.0, 54.0]:
		for x: float in [-4.4, 4.4]:
			ferns.append(Transform3D(Basis(Vector3.UP, z).scaled(Vector3.ONE * 1.2), Vector3(x, 7.78, z)))
	_many(_frond_mesh(13, 0.78, 0.2), "frond", ferns)
	for k: int in 3:
		_many(_bush_mesh(31 + k * 9), ["leaves_a", "leaves_b", "leaves_c"][k], bushes[k])
		cores.append_array(bushes[k])
	var core: SphereMesh = SphereMesh.new()   # (what is dark inside a bush)
	core.radius = 0.3
	core.height = 0.6
	core.radial_segments = 8
	core.rings = 4
	_many(core, "leaf_c", cores)
	var berry: SphereMesh = SphereMesh.new()
	berry.radius = 0.5
	berry.height = 1.0
	berry.radial_segments = 8
	berry.rings = 4
	_many(berry, "fruit", fruits, 22.0)
	_bench(Vector3(8.9, 0, 47.4), 90.0, 2.6, "wood")
	_bench(Vector3(-8.6, 0, 30.6), -90.0, 2.4, "wood")
	MoonKit.text(self, "GREENHOUSE 1   /   PLEASE DO NOT FEED THE STAFF", Vector3(4.3, 0.3, 26.52), 180.0, 0.13, Color(0.1, 0.14, 0.14))
	_done()


# --- the store

func _container(c: Vector3, yaw: float, key: String, k: float = 1.0) -> void:
	var g: Node3D = Props.group(_g, "Box", c, yaw)
	MoonKit.block(g, Vector3(-1.5, -0.62, -0.75) * k, Vector3(1.5, 0.62, 0.75) * k, key)
	for x: float in [-1.5, 1.5]:
		for z: float in [-0.75, 0.75]:
			MoonKit.block(g, Vector3(x - 0.06, -0.66, z - 0.06) * k, Vector3(x + 0.06, 0.66, z + 0.06) * k, "dark")
	for x: float in [-1.5, 1.5]:
		MoonKit.block(g, Vector3(x - 0.05, -0.66, -0.75) * k, Vector3(x + 0.05, -0.56, 0.75) * k, "dark")
		MoonKit.block(g, Vector3(x - 0.05, 0.56, -0.75) * k, Vector3(x + 0.05, 0.66, 0.75) * k, "dark")


func _store() -> void:
	_part("Store")
	_wall_run(Vector3(43.75, 0, 24.3), Vector3(43.75, 0, 59.6), Vector3.LEFT, "yellow", 4.6, [[2.6, 4.8], [6.7, 9.0], [16.0, 19.6], [26.6, 28.8], [30.6, 32.6]])
	_wall_run(Vector3(12.25, 0, 24.3), Vector3(12.25, 0, 59.6), Vector3.RIGHT, "yellow", 4.6, [[16.6, 21.2]])
	# the racks go on up: two more shelves of boxes over the suits
	var paints: Array = ["ribbed_orange", "ribbed", "ribbed_navy", "ribbed"]
	for z: float in [34.0, 42.0, 50.0]:
		for x: float in [17.1, 21.5, 25.8, 30.2, 34.5, 38.9]:
			for s: float in [-0.52, 0.52]:
				MoonKit.block(_g, Vector3(x - 0.06, 2.3, z + s - 0.06), Vector3(x + 0.06, 6.2, z + s + 0.06), "navy")
		for y: float in [2.55, 4.4]:
			MoonKit.block(_g, Vector3(17.0, y, z - 0.62), Vector3(39.0, y + 0.1, z + 0.62), "orange")
			for i: int in 6:
				if _rng.randf() < 0.86:
					_container(Vector3(19.1 + i * 3.6 + _rng.randf_range(-0.15, 0.15), y + 0.72, z), _rng.randf_range(-2.0, 2.0), paints[_rng.randi_range(0, 3)], 0.92)
	# loose stock on the floor, a hand truck's worth at a time
	_crates([Vector3(14.4, 0, 31.2), Vector3(41.6, 0, 37.6), Vector3(41.8, 0, 47.0)], 1.15)
	_container(Vector3(14.6, 0.66, 52.6), 90.0, "ribbed_navy")
	_solid(Vector3(13.8, 0, 51.0), Vector3(15.4, 1.35, 54.2))
	# lanes on the floor
	for z: float in [30.0, 38.0, 46.0]:
		for s: float in [-1.35, 1.35]:
			MoonKit.block(_g, Vector3(15.8, 0.0, z + s - 0.05), Vector3(40.4, 0.006, z + s + 0.05), "yellow")
	for i: int in 3:
		MoonKit.text(self, "0%d" % (i + 1), Vector3(41.5, 0.012, 30.0 + i * 8.0), 90.0, 1.5, Color(0.9, 0.62, 0.1), -90.0)
	for z: float in [27.0, 57.0]:   # beacons
		MoonKit.cyl(_g, Vector3(43.5, 5.0, z), 0.12, 0.24, "glow_orange")
		MoonKit.lamp(self, "Beacon_%d" % int(z), Vector3(42.9, 5.0, z), Color(1.0, 0.45, 0.12), 2.0, 7.0, &"D_FULFILLMENT")
	_done()


# --- the hall

func _hall() -> void:
	_part("Hall")
	# three tall windows toward the Sun: a deep frame, violet and gold in the head, clear below
	for z: float in [-9.4, 6.0, 17.6]:
		MoonKit.block(_g, Vector3(43.5, 2.55, z - 1.45), Vector3(45.5, 2.72, z + 1.45), "white")
		MoonKit.block(_g, Vector3(43.5, 7.6, z - 1.45), Vector3(45.5, 7.78, z + 1.45), "white")
		for s: float in [-1.4, 1.4]:
			MoonKit.block(_g, Vector3(43.5, 2.6, z + s - 0.1), Vector3(45.5, 7.7, z + s + 0.1), "white")
		for s: float in [-0.45, 0.45]:
			MoonKit.block(_g, Vector3(43.9, 2.7, z + s - 0.035), Vector3(44.0, 7.6, z + s + 0.035), "dark")
		for y: float in [3.9, 5.1, 6.3]:
			MoonKit.block(_g, Vector3(43.9, y - 0.035, z - 1.3), Vector3(44.0, y + 0.035, z + 1.3), "dark")
		MoonKit.block(_g, Vector3(43.94, 2.7, z - 1.3), Vector3(43.96, 6.3, z + 1.3), "glass")
		for i: int in 3:
			MoonKit.block(_g, Vector3(43.94, 6.34, z - 1.3 + i * 0.88), Vector3(43.96, 7.6, z - 0.46 + i * 0.86), "glow_violet" if i != 1 else "glow_warm")
	# long banners between the ribs, gold on violet
	for z: float in [-6.0, 2.0, 10.0, 18.0]:
		_banner(Vector3(12.5, 7.6, z), 90.0, 1.7, 4.6, "violet")
	# rows of seats, as for a service, clear of the columns and the walk down the middle
	for x: float in [20.6, 35.4]:
		for z: float in [-8.6, -5.6, 11.4, 14.4]:
			_bench(Vector3(x, 0, z), 180.0, 4.2, "wood")
	for x: float in [14.6, 41.4]:   # standing lamps down both sides
		for z: float in [-13.4, -2.6, 9.0, 20.6]:
			MoonKit.cyl(_g, Vector3(x, 0.08, z), 0.3, 0.16, "dark")
			MoonKit.cyl(_g, Vector3(x, 1.3, z), 0.05, 2.4, "gold")
			MoonKit.ball(_g, Vector3(x, 2.6, z), Vector3(0.42, 0.52, 0.42), "glow_warm")
			MoonKit.lamp(self, "Nave_%d_%d" % [int(x), int(z)], Vector3(x, 2.7, z), GOLD, 2.0, 7.5, &"E_HALL")
			_solid(Vector3(x - 0.2, 0, z - 0.2), Vector3(x + 0.2, 2.5, z + 0.2), false)
	_done()


func _account() -> void:
	_part("Account")
	# drawers up to the ceiling, a file for everybody
	for i: int in 13:
		var z: float = -42.6 + i * 2.05
		if z > -17.6:
			break
		for x: Array in [[14.25, 1.0], [41.75, -1.0]]:
			if float(x[1]) > 0.0 and (absf(z + 24.0) < 1.7 or absf(z + 31.0) < 1.7):   # (the tonic machines' places)
				continue
			var at: float = float(x[0])
			var s: float = float(x[1])
			MoonKit.block(_g, Vector3(at, 0.25, z - 0.92), Vector3(at + s * 0.32, 4.3, z + 0.92), "wood")
			for r: int in 8:
				for k: int in 3:
					var y: float = 0.42 + r * 0.48
					var zz: float = z - 0.6 + k * 0.6
					MoonKit.block(_g, Vector3(at + s * 0.32, y, zz - 0.26), Vector3(at + s * 0.345, y + 0.4, zz + 0.26), "leather" if (r * 3 + k * 5 + i) % 7 else "wood")
					MoonKit.block(_g, Vector3(at + s * 0.345, y + 0.16, zz - 0.06), Vector3(at + s * 0.37, y + 0.22, zz + 0.06), "gold")
	# gold in the floor round the console
	for r: float in [4.6, 9.4]:
		for i: int in 48:
			var a: float = TAU * i / 48.0
			MoonKit.obox(_g, Vector3(28 + cos(a) * r, 0.006, -30 + sin(a) * r), Vector3(0.07, 0.012, TAU * r / 48.0 * 1.03), "gold", Vector3(0, -rad_to_deg(a), 0))
	for i: int in 8:
		var a: float = TAU * (i + 0.5) / 8.0
		MoonKit.obox(_g, Vector3(28 + cos(a) * 7.0, 0.006, -30 + sin(a) * 7.0), Vector3(4.7, 0.012, 0.05), "gold", Vector3(0, -rad_to_deg(a), 0))
	_done()


# --- from outside

func _outside() -> void:
	_part("Hull")
	# the front toward the plain: portholes, a stripe, the name in letters a man high
	for x: float in [-37.0, -31.0, -25.0, -19.0, -9.0, -5.6, 5.6, 9.0, 16.0, 21.0, 35.0, 40.0]:
		MoonKit.cyl(_g, Vector3(x, 1.9, 60.27), 0.62, 0.16, "white", Vector3(90, 0, 0))
		MoonKit.cyl(_g, Vector3(x, 1.9, 60.34), 0.46, 0.1, "glow_warm" if absf(x) < 13.0 or x > 13.0 else "glass_dark", Vector3(90, 0, 0))
	for s: Array in [[-40.0, -1.9], [1.9, 26.4], [29.6, 44.1]]:
		MoonKit.block(_g, Vector3(s[0], 3.0, 60.2), Vector3(s[1], 3.3, 60.25), "orange")
	MoonKit.text(self, "MONDLICHT", Vector3(-26.0, 4.1, 60.26), 0.0, 1.35, Color(0.9, 0.36, 0.1))
	# where the crew lives: three long tubs behind the front, a passage from the garden to them
	for x: float in [-37.0, -28.0, -19.0]:
		var pts: Array = []
		for i: int in 13:
			var a: float = PI * i / 12.0
			pts.append(Vector3(cos(a) * 3.7, 0.2 + sin(a) * 4.1, 0))
		for i: int in 12:
			var p: Vector3 = pts[i]
			var q: Vector3 = pts[i + 1]
			MoonKit.obox(_g, Vector3(x, 0, 47.0) + (p + q) * 0.5, Vector3(p.distance_to(q) + 0.1, 0.24, 25.0), "hull", Vector3(0, 0, rad_to_deg(atan2(q.y - p.y, q.x - p.x))))
			for z: float in [34.6, 40.8, 47.0, 53.2, 59.4]:
				MoonKit.obox(_g, Vector3(x, 0, z) + (p + q) * 0.515, Vector3(p.distance_to(q) + 0.2, 0.34, 0.5), "white" if z > 35.0 and z < 59.0 else "orange", Vector3(0, 0, rad_to_deg(atan2(q.y - p.y, q.x - p.x))))
		MoonKit.block(_g, Vector3(x - 3.7, -1.5, 34.6), Vector3(x + 3.7, 0.4, 59.6), "hull")
		for z: float in [37.7, 43.9, 50.1, 56.3]:
			for s: float in [-1.0, 1.0]:
				MoonKit.obox(_g, Vector3(x + s * 3.1, 2.6, z), Vector3(0.3, 0.9, 1.5), "glow_warm", Vector3(0, 0, s * 38.0))
		MoonKit.cyl(_g, Vector3(x, 1.7, 34.5), 3.3, 0.3, "white", Vector3(90, 0, 0))
	MoonKit.block(_g, Vector3(-37.0, -0.8, 45.6), Vector3(-11.9, 2.9, 48.4), "hull")
	MoonKit.block(_g, Vector3(-37.0, 2.9, 45.4), Vector3(-11.9, 3.1, 48.6), "white")
	# plant on the roofs of the hall and the Account: radiators, tanks, masts
	for i: int in 5:
		MoonKit.obox(_g, Vector3(16.0 + i * 5.6, 10.6, 22.6), Vector3(4.2, 2.2, 0.12), "white", Vector3(-24, 0, 0))
	for x: float in [16.5, 19.0, 37.0, 39.5]:
		MoonKit.cyl(_g, Vector3(x, 8.6, -41.5), 0.95, 2.6, "gold" if x < 30.0 else "white")
		MoonKit.ball(_g, Vector3(x, 9.9, -41.5), Vector3(1.9, 1.0, 1.9), "white")
	for p: Vector3 in [Vector3(12.8, 9.0, -14.8), Vector3(43.0, 9.0, -14.8), Vector3(13.0, 9.3, 59.2)]:
		MoonKit.strut(_g, p, p + Vector3.UP * 9.0, 0.12, "white")
		for k: int in 4:
			MoonKit.strut(_g, p + Vector3(-0.8, 5.0 + k, 0), p + Vector3(0.8, 5.0 + k, 0), 0.03, "steel")
		MoonKit.ball(_g, p + Vector3.UP * 9.1, Vector3.ONE * 0.26, "glow_red")
	# lamps over the airlocks' aprons
	for x: float in [-4.5, 4.5, 23.6, 32.4]:
		MoonKit.block(_g, Vector3(x - 0.3, 4.4, 60.2), Vector3(x + 0.3, 4.6, 61.0), "dark")
		MoonKit.block(_g, Vector3(x - 0.22, 4.36, 60.4), Vector3(x + 0.22, 4.4, 60.9), "glow_white")
		MoonKit.lamp(self, "Apron_%d" % int(x), Vector3(x, 4.0, 61.6), DAY, 3.0, 11.0, &"C_YARD")
	_done()


## The Moon in light over the reception's desk, turning.
class Globe extends Node3D:
	func _ready() -> void:
		var sm: SphereMesh = SphereMesh.new()
		sm.radius = 1.05
		sm.height = 2.1
		sm.radial_segments = 32
		sm.rings = 16
		var m: StandardMaterial3D = StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(0.55, 1.0, 1.9, 0.9)
		m.albedo_texture = load("res://assets/third_party/polyhaven/moon-dusted-01/textures/moon_dusted_01_albedo.png") as Texture2D
		m.uv1_scale = Vector3(2, 1, 1)
		m.rim_enabled = true
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = sm
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		for i: int in 5:   # its lines of height and length
			var tm: TorusMesh = TorusMesh.new()
			var lat: float = deg_to_rad(-60.0 + i * 30.0)
			tm.outer_radius = 1.09 * cos(lat)
			tm.inner_radius = tm.outer_radius - 0.012
			tm.rings = 40
			tm.ring_segments = 4
			var r: MeshInstance3D = MeshInstance3D.new()
			r.mesh = tm
			r.position.y = 1.08 * sin(lat)
			r.material_override = MoonKit.mat("glow_blue")
			r.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(r)
		visibility_changed.connect(func() -> void: set_process(is_visible_in_tree()))

	func _process(delta: float) -> void:
		rotate_y(delta * 0.22)
