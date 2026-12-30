class_name MoonWest
extends Node3D
## T-623 (the owner, 30 December: "rework and add locations to the moon map"): the far side of the plain and what is there.
##   the Rille      a lava channel eight metres deep across the plain, a bridge over it, the Moon Gate on its floor
##   the Ring       nine stones round a basin, older than the base (MoonRing gives them their light)
##   the Ear        a dish on a turning mount that listens to something that is not the Earth
##   the wreck      Wiederkehr 1, which came down hard in 1944, and its pilot's grave
##   the ice works  in the crater to the north-east, where the Sun never gets to the floor
## Everything lies on MoonGround and is the same on every peer.

const Site := preload("res://gravelight/world/transit_site.gd")
const RING := Vector3(-138.0, 0.9, 120.0)
const RING_R: float = 10.5
const EAR := Vector3(-141.0, 1.6, 157.0)
const WRECK := Vector3(-139.0, 0.5, 84.0)
const ICE := Vector2(82.0, 160.0)
const BRIDGE_Z: float = 112.0
const BRIDGE_X: Array = [-118.8, -88.0]
const BRIDGE_Y: float = 0.47

var map: MapRoot
var ground: MoonGround
var dish: Node3D            # turns about the mount's middle (yaw), its child "Head" nods
var _g: Node3D
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


static func build(root: MapRoot, on: MoonGround) -> MoonWest:
	var w: MoonWest = MoonWest.new()
	w.name = "MoonWest"
	w.map = root
	w.ground = on
	w._rng.seed = 623
	root.add_child(w)
	w._bridge()
	w._rille()
	LoadPump.tick(&"moon rille")
	w._ring()
	LoadPump.tick(&"moon ring")
	w._ear()
	LoadPump.tick(&"moon ear")
	w._wreck()
	LoadPump.tick(&"moon wreck")
	w._ice_works()
	LoadPump.tick(&"moon ice")
	return w


func _part(n: String) -> void:
	_g = Props.group(self, n, Vector3.ZERO)


func _done() -> void:
	Props.settle(_g)
	Props.bake(_g)


func _solid(lo: Vector3, hi: Vector3, nav: bool = true) -> void:
	Site.solid(self, (lo + hi) * 0.5, hi - lo, false)
	if nav:
		ground.blocks.append([(lo.x + hi.x) * 0.5, (lo.z + hi.z) * 0.5, (hi.x - lo.x) * 0.5, (hi.z - lo.z) * 0.5])


# ---------------------------------------------------------------- the bridge

func _bridge() -> void:
	_part("Bridge")
	var x0: float = BRIDGE_X[0]
	var x1: float = BRIDGE_X[1]
	var y: float = BRIDGE_Y
	var z: float = BRIDGE_Z
	var n: int = 14
	MoonKit.block(_g, Vector3(x0, y - 0.16, z - 1.9), Vector3(x1, y - 0.02, z + 1.9), "dark")
	for i: int in 62:   # the deck: plates with a gap between them
		var x: float = lerpf(x0, x1, (i + 0.5) / 62.0)
		MoonKit.obox(_g, Vector3(x, y - 0.01, z), Vector3(0.44, 0.03, 3.6), "grey" if i % 2 else "steel")
	for s: float in [-1.0, 1.0]:
		MoonKit.block(_g, Vector3(x0, y - 0.55, z + s * 1.86 - 0.09), Vector3(x1, y + 0.02, z + s * 1.86 + 0.09), "white")
		MoonKit.block(_g, Vector3(x0, y + 0.02, z + s * 1.72 - 0.05), Vector3(x1, y + 0.035, z + s * 1.72 + 0.05), "yellow")
		for h: float in [0.55, 1.08]:
			MoonKit.strut(_g, Vector3(x0, y + h, z + s * 1.9), Vector3(x1, y + h, z + s * 1.9), 0.06, "orange" if h > 1.0 else "steel")
		var last: Vector3 = Vector3.ZERO
		for i: int in n + 1:   # an arch either side, its hangers, the posts of the rail
			var t: float = float(i) / n
			var x: float = lerpf(x0 + 0.6, x1 - 0.6, t)
			var top: Vector3 = Vector3(x, y - 0.5 + 6.4 * 4.0 * t * (1.0 - t), z + s * (2.15 - 0.55 * 4.0 * t * (1.0 - t)))
			if i > 0:
				MoonKit.strut(_g, last, top, 0.3, "white")
				MoonKit.strut(_g, last + Vector3.DOWN * 0.62 * minf(1.0, i * 0.5), top + Vector3.DOWN * 0.62 * minf(1.0, (n - i) * 0.5), 0.13, "white")
			if i > 0 and i < n:
				MoonKit.strut(_g, Vector3(x, y, z + s * 1.9), top, 0.055, "steel")
				MoonKit.ball(_g, top, Vector3.ONE * 0.36, "orange")
			MoonKit.strut(_g, Vector3(x, y, z + s * 1.9), Vector3(x, y + 1.1, z + s * 1.9), 0.07, "steel")
			last = top
		Site.solid(self, Vector3((x0 + x1) * 0.5, y + 0.55, z + s * 1.92), Vector3(x1 - x0, 1.15, 0.12), false)
	for i: int in range(3, n - 2, 2):
		var t: float = float(i) / n
		var h: float = y - 0.5 + 6.4 * 4.0 * t * (1.0 - t)
		var w: float = 2.15 - 0.55 * 4.0 * t * (1.0 - t)
		var x: float = lerpf(x0 + 0.6, x1 - 0.6, t)
		MoonKit.strut(_g, Vector3(x, h, z - w), Vector3(x, h, z + w), 0.14, "white")
		MoonKit.block(_g, Vector3(x - 0.4, h - 0.16, z - 0.09), Vector3(x + 0.4, h - 0.09, z + 0.09), "glow_white")
	for e: Array in [[x0, 1.0], [x1, -1.0]]:   # the abutments
		var x: float = float(e[0])
		MoonKit.block(_g, Vector3(minf(x, x + e[1] * 2.6), y - 3.4, z - 2.5), Vector3(maxf(x, x + e[1] * 2.6), y - 0.17, z + 2.5), "grey")
		for s: float in [-1.0, 1.0]:
			MoonKit.block(_g, Vector3(x - 0.35, y - 1.0, z + s * 2.35 - 0.35), Vector3(x + 0.35, y + 1.5, z + s * 2.35 + 0.35), "ribbed_orange")
			MoonKit.ball(_g, Vector3(x, y + 1.68, z + s * 2.35), Vector3.ONE * 0.3, "glow_orange")
			_solid(Vector3(x - 0.35, y - 1.0, z + s * 2.35 - 0.35), Vector3(x + 0.35, y + 1.6, z + s * 2.35 + 0.35), false)
	_done()
	Site.solid(self, Vector3((x0 + x1) * 0.5, y - 0.3, z), Vector3(x1 - x0 + 0.8, 0.6, 3.84), false)
	MoonKit.text(self, "BRIDGE 1   LOAD 2 ROVERS   DO NOT LOOK DOWN", Vector3(x1 + 0.02, y + 1.02, z + 2.72), 90.0, 0.09, Color.WHITE)
	for x: float in [-97.0, -109.0]:
		MoonKit.lamp(self, "BridgeLamp%d" % int(-x), Vector3(x, y + 4.6, z), Color(0.86, 0.93, 1.0), 4.0, 13.0, &"C_YARD")
	var link: NavigationLink3D = NavigationLink3D.new()
	link.name = "BridgeWalk"
	link.start_position = Vector3(x1 + 1.6, y + 0.2, z)
	link.end_position = Vector3(x0 - 1.6, y + 0.2, z)
	link.bidirectional = true
	link.navigation_layers = _layers()
	add_child(link)


## The layers of the yard's own walk mesh.
func _layers() -> int:
	for n: Node in map.get_node("Navigation").get_children():
		if String(n.name).begins_with("Nav_C_YARD"):
			return (n as NavigationRegion3D).navigation_layers
	return 1


# ---------------------------------------------------------------- the Rille's floor

func _rille() -> void:
	_part("Rille")
	var gate: Vector3 = MoonGate.place(&"map04d_mondlicht")
	# crystals out of its walls, thickest round the gate
	for i: int in 26:
		var near: bool = i < 14
		var t: float = _rng.randf_range(0.0, 1.0)
		var k: int = 3 if near and i % 2 == 0 else (4 if near else _rng.randi_range(1, 4))
		var a: Array = MoonGround.RILLE[k]
		var b: Array = MoonGround.RILLE[mini(k + 1, MoonGround.RILLE.size() - 1)]
		var mid: Vector2 = Vector2(a[0], a[1]).lerp(Vector2(b[0], b[1]), t if not near else (t * 0.5 + (0.5 if k == 3 else 0.0)))
		var wide: float = lerpf(float(a[2]), float(b[2]), t)
		var s: float = 1.0 if _rng.randf() < 0.5 else -1.0
		var p: Vector3 = MoonGround.on(mid.x + s * (wide + _rng.randf_range(1.2, 3.0)), mid.y)
		if p.z < 64.0 or p.z > 176.0 or absf(p.z - BRIDGE_Z) < 4.0:
			continue
		var up: Vector3 = (MoonGround.normal(p.x, p.z) + Vector3.UP * 0.4).normalized()
		var big: float = _rng.randf_range(0.9, 2.1) * (1.25 if near else 1.0)
		Props.crystal_cluster(_g, p - up * 0.32 * big, 100 + i, big, "nachtglas_crystal" if i % 4 else "nachtglas_dim", up)
	# the way from the gate to the ramps: lamps low on stakes
	for r: Array in [[-100.5, 152.6], [-95.5, 155.0], [-116.0, 144.4], [-120.6, 142.0], [-107.0, 136.0], [-105.6, 126.0], [-103.6, 114.0], [-102.8, 104.0], [-105.0, 92.0]]:
		var p: Vector3 = MoonGround.on(r[0], r[1])
		MoonKit.strut(_g, p, p + Vector3.UP * 0.95, 0.07, "steel")
		MoonKit.cyl(_g, p + Vector3.UP * 1.0, 0.15, 0.2, "orange")
		MoonKit.cyl(_g, p + Vector3.UP * 0.94, 0.12, 0.12, "glow_warm")
	# cables from the gate to a power hut let into the wall
	var hut: Vector3 = Vector3(gate.x + 8.4, gate.y, gate.z + 3.0)
	MoonKit.block(_g, hut + Vector3(-1.2, -0.3, -1.7), hut + Vector3(1.6, 2.5, 1.7), "ribbed_navy")
	MoonKit.block(_g, hut + Vector3(-1.3, 2.5, -1.8), hut + Vector3(1.7, 2.66, 1.8), "orange")
	for i: int in 3:
		MoonKit.block(_g, hut + Vector3(-1.24, 0.5, -1.2 + i * 0.85), hut + Vector3(-1.2, 1.9, -0.55 + i * 0.85), "dark")
		MoonKit.block(_g, hut + Vector3(-1.27, 1.5, -1.1 + i * 0.85), hut + Vector3(-1.24, 1.7, -0.65 + i * 0.85), ["glow_teal", "glow_orange", "glow_teal"][i])
	_solid(hut + Vector3(-1.3, -0.3, -1.8), hut + Vector3(1.7, 2.7, 1.8))
	for d: float in [-0.9, 0.0, 0.9]:
		var p0: Vector3 = hut + Vector3(-1.2, 0.25, d)
		var p1: Vector3 = gate + Vector3(4.2 - absf(d), 0.12, d * 2.0 + 1.0)
		MoonKit.strut(_g, p0, p1, 0.11, "rubber")
	_done()
	MoonKit.lamp(self, "RilleGlowN", Vector3(gate.x - 6.0, gate.y + 2.6, gate.z + 5.0), Color(0.6, 0.38, 1.0), 4.6, 15.0, &"C_YARD")
	MoonKit.lamp(self, "RilleGlowS", MoonGround.on(-104.0, 119.0, 2.4), Color(0.5, 0.45, 1.0), 3.6, 14.0, &"C_YARD")
	MoonKit.lamp(self, "RilleLamp", MoonGround.on(-96.4, 154.0, 2.6), Color(1.0, 0.82, 0.58), 3.0, 11.0, &"C_YARD")


# ---------------------------------------------------------------- the Ring of Nine

## Where stone `i` stands (0..8), on the ring's level floor.
static func stone_at(i: int) -> Vector3:
	var a: float = TAU * i / 9.0 + 0.35
	return RING + Vector3(cos(a), 0, sin(a)) * RING_R


## A standing stone: six rough sides, drawn in to a slanting head.
static func stone_mesh(seed_: int, tall: float) -> ArrayMesh:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_
	var rings: Array = []
	for r: Array in [[-0.6, 1.12], [0.0, 1.06], [0.33, 1.0], [0.7, 0.9], [1.0, 0.7]]:
		var row: Array = []
		for k: int in 6:
			var a: float = TAU * k / 6.0 + 0.26
			var y: float = float(r[0]) * tall + (sin(a) * 0.5 if float(r[0]) == 1.0 else rng.randf_range(-0.08, 0.08))
			row.append(Vector3(cos(a) * 0.62 * float(r[1]) * rng.randf_range(0.93, 1.07), y, sin(a) * 1.02 * float(r[1]) * rng.randf_range(0.93, 1.07)))
		rings.append(row)
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	for j: int in rings.size() - 1:
		for k: int in 6:
			var q: Array = [rings[j][k], rings[j][(k + 1) % 6], rings[j + 1][(k + 1) % 6], rings[j + 1][k]]
			for t: int in [0, 1, 2, 0, 2, 3]:
				st.add_vertex(q[t])
	var top: Array = rings[rings.size() - 1]
	for k: int in range(1, 5):
		for v: Vector3 in [top[0], top[k], top[k + 1]]:
			st.add_vertex(v)
	st.generate_normals()
	return st.commit()


func _ring() -> void:
	_part("Ring")
	var c: Vector3 = RING
	var rock: StandardMaterial3D = MoonGround.rock_material()
	rock.albedo_color = Color(0.46, 0.44, 0.52)
	# a floor of slabs round a basin, laid in two rings
	for r: Array in [[7.4, 9.2, 22], [4.6, 7.2, 14]]:
		for i: int in int(r[2]):
			var a: float = TAU * (i + 0.5) / int(r[2])
			var mid: float = (float(r[0]) + float(r[1])) * 0.5
			var wide: float = TAU * mid / int(r[2]) - 0.16
			MoonKit.obox(_g, c + Vector3(cos(a) * mid, 0.02 + _rng.randf_range(-0.03, 0.03), sin(a) * mid), Vector3(float(r[1]) - float(r[0]) - 0.12, 0.14, wide), "ring_slab" if (i * 7) % 5 else "ring_slab_dark",
				Vector3(_rng.randf_range(-0.8, 0.8), -rad_to_deg(a), _rng.randf_range(-0.8, 0.8)))
	for i: int in 24:   # the basin's kerb
		var a: float = TAU * i / 24.0
		MoonKit.obox(_g, c + Vector3(cos(a) * 2.35, 0.24, sin(a) * 2.35), Vector3(0.5, 0.52, 0.64), "ring_slab_dark", Vector3(0, -rad_to_deg(a), 0))
	MoonKit.cyl(_g, c + Vector3.UP * 0.1, 2.2, 0.12, "black")
	_done()
	for i: int in 9:
		var p: Vector3 = stone_at(i)
		var tall: float = 4.6 + 0.9 * sin(i * 2.4)
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.name = "Stone%d" % i
		mi.mesh = stone_mesh(900 + i, tall)
		mi.material_override = rock
		mi.position = p
		mi.rotation.y = -(TAU * i / 9.0 + 0.35)
		mi.rotation.x = _rng.randf_range(-0.05, 0.05)
		add_child(mi)
		_solid(p + Vector3(-0.75, -0.4, -0.75), p + Vector3(0.75, tall, 0.75))
	ground.blocks.append([c.x, c.z, 2.5, 2.5])   # (its body is MoonRing's: the Suncatcher's beam has to find it)
	# a fallen tenth, and stumps of an older ring outside
	for i: int in 7:
		var a: float = TAU * i / 7.0 + 0.9
		var p: Vector3 = MoonGround.on(c.x + cos(a) * 15.4, c.z + sin(a) * 15.4)
		if MoonGround.rille(p.x, p.z) > 0.0 or MoonGround.outside(p.x, p.z) > 0.0:
			continue
		var st: MeshInstance3D = MeshInstance3D.new()
		st.mesh = stone_mesh(930 + i, _rng.randf_range(0.7, 1.8))
		st.material_override = rock
		st.position = p
		st.rotation = Vector3(_rng.randf_range(-0.3, 0.3), a, _rng.randf_range(-0.3, 0.3))
		add_child(st)
		_solid(p + Vector3(-0.7, -0.4, -0.7), p + Vector3(0.7, 1.4, 0.7))


# ---------------------------------------------------------------- the Ear

func _ear() -> void:
	_part("Ear")
	var c: Vector3 = EAR
	MoonKit.cyl(_g, c + Vector3.DOWN * 0.5, 4.6, 1.3, "grey")
	MoonKit.cyl(_g, c + Vector3.UP * 0.2, 4.2, 0.2, "white")
	for i: int in 20:
		var a: float = TAU * i / 20.0
		MoonKit.obox(_g, c + Vector3(cos(a) * 4.4, 0.18, sin(a) * 4.4), Vector3(0.24, 0.06, 0.7), "yellow" if i % 2 else "black", Vector3(0, -rad_to_deg(a), 0))
	MoonKit.cyl(_g, c + Vector3.UP * 0.9, 2.5, 1.3, "steel")
	MoonKit.cyl(_g, c + Vector3.UP * 1.6, 2.7, 0.16, "orange")
	for i: int in 3:   # rungs up its side
		MoonKit.block(_g, c + Vector3(2.46, 0.45 + i * 0.38, -0.35), c + Vector3(2.72, 0.5 + i * 0.38, 0.35), "yellow")
	# the cabin with the desk in front (MoonRing's quest uses it), a rack of valves, a stool
	var k: Vector3 = MoonGround.on(-133.6, 151.6)
	k.y = c.y
	MoonKit.block(_g, k + Vector3(-1.6, -0.4, -1.3), k + Vector3(1.6, 0.05, 1.3), "floor_white")
	MoonKit.block(_g, k + Vector3(-1.6, 0.05, 1.1), k + Vector3(1.6, 2.6, 1.3), "ribbed")
	for s: float in [-1.6, 1.45]:
		MoonKit.block(_g, k + Vector3(s, 0.05, -0.4), k + Vector3(s + 0.15, 2.6, 1.1), "ribbed")
	MoonKit.obox(_g, k + Vector3(0, 2.68, 0.1), Vector3(3.5, 0.12, 2.9), "orange", Vector3(-4, 0, 0))
	MoonKit.block(_g, k + Vector3(-1.2, 0.05, 0.55), k + Vector3(1.2, 0.95, 1.1), "dark")
	MoonKit.block(_g, k + Vector3(-1.2, 1.0, 0.95), k + Vector3(1.2, 1.95, 1.1), "black")
	for i: int in 8:
		MoonKit.block(_g, k + Vector3(-1.1 + i * 0.28, 0.97, 0.62), k + Vector3(-0.92 + i * 0.28, 1.0, 0.86), ["glow_teal", "glow_orange", "glow_red", "glow_teal", "dark", "glow_green", "glow_orange", "dark"][i])
	MoonKit.text(self, "THE EAR", k + Vector3(0, 2.2, 1.08), 180.0, 0.3, Color(0.62, 0.2, 0.04))
	_solid(k + Vector3(-1.6, 0, 0.5), k + Vector3(1.6, 2.7, 1.3))
	_solid(c + Vector3(-3.1, 0, -3.1), c + Vector3(3.1, 3.4, 3.1))
	MoonKit.lamp(self, "EarLamp", k + Vector3(0, 2.2, 0.1), Color(1.0, 0.84, 0.6), 2.6, 9.0, &"C_YARD")
	_done()
	# what turns: the fork, the dish, its ribs, the horn on three legs
	dish = Node3D.new()
	dish.name = "Dish"
	dish.position = c + Vector3.UP * 1.7
	dish.rotation.y = 0.9
	add_child(dish)
	var fork: Node3D = Props.group(dish, "Fork", Vector3.ZERO)
	MoonKit.cyl(fork, Vector3(0, 0.25, 0), 2.1, 0.5, "white")
	for s: float in [-1.0, 1.0]:
		MoonKit.strut(fork, Vector3(s * 1.5, 0.3, 0.9), Vector3(s * 2.1, 5.3, 0), 0.42, "white", false)
		MoonKit.strut(fork, Vector3(s * 1.5, 0.3, -1.1), Vector3(s * 2.1, 5.3, 0), 0.42, "white", false)
		MoonKit.cyl(fork, Vector3(s * 2.1, 5.3, 0), 0.55, 0.5, "orange", Vector3(0, 0, 90))
		MoonKit.block(fork, Vector3(s * 1.2 - 0.4, 0.5, -1.5), Vector3(s * 1.2 + 0.4, 1.5, -0.8), "ribbed_navy")
	Props.settle(fork)
	Props.bake(fork)
	var head: Node3D = Node3D.new()
	head.name = "Head"
	head.position = Vector3(0, 5.3, 0)
	head.rotation.x = -0.7
	dish.add_child(head)
	MoonKit.shape(head, _bowl(8.2, 2.5), Transform3D(Basis.IDENTITY, Vector3(0, 0.9, 0)), "dish")
	var back: Node3D = Props.group(head, "Back", Vector3.ZERO)
	MoonKit.cyl(back, Vector3(0, 0.2, 0), 1.3, 1.2, "steel")
	MoonKit.cyl(back, Vector3(0, 0, 0), 0.3, 4.4, "steel", Vector3(0, 0, 90))
	for i: int in 12:
		var a: float = TAU * i / 12.0
		var out: Vector3 = Vector3(cos(a), 0, sin(a))
		MoonKit.strut(back, out * 1.2 + Vector3.UP * 0.5, out * 5.0 + Vector3.UP * 1.62, 0.13, "steel")
		MoonKit.strut(back, out * 5.0 + Vector3.UP * 1.62, out * 8.1 + Vector3.UP * 3.24, 0.1, "steel")
		var a2: float = TAU * (i + 1) / 12.0
		var out2: Vector3 = Vector3(cos(a2), 0, sin(a2))
		MoonKit.strut(back, out * 8.18 + Vector3.UP * 3.4, out2 * 8.18 + Vector3.UP * 3.4, 0.17, "orange")
		MoonKit.strut(back, out * 5.0 + Vector3.UP * 1.6, out2 * 5.0 + Vector3.UP * 1.6, 0.09, "steel")
	for i: int in 3:
		var a: float = TAU * i / 3.0
		MoonKit.strut(back, Vector3(cos(a) * 5.4, 2.05, sin(a) * 5.4), Vector3(cos(a) * 0.5, 7.4, sin(a) * 0.5), 0.12, "white")
	MoonKit.cyl(back, Vector3(0, 7.5, 0), 0.62, 0.5, "white")
	MoonKit.cone(back, Vector3(0, 6.9, 0), 0.45, 0.8, "gold", Vector3(0, 0, 0))
	MoonKit.ball(back, Vector3(0, 7.95, 0), Vector3.ONE * 0.36, "glow_red")
	Props.settle(back)
	Props.bake(back)


## A dish: a paraboloid seen from both sides.
static func _bowl(r: float, deep: float) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const SEG: int = 48
	const ROWS: int = 9
	for j: int in ROWS:
		for i: int in SEG:
			var q: Array = []
			for e: Array in [[j, i], [j, i + 1], [j + 1, i + 1], [j + 1, i]]:
				var t: float = float(e[0]) / ROWS
				var a: float = TAU * float(e[1]) / SEG
				q.append([Vector3(cos(a) * r * t, deep * t * t, sin(a) * r * t), Vector3(-cos(a) * 2.0 * deep * t / r, 1.0, -sin(a) * 2.0 * deep * t / r).normalized()])
			for t: int in [0, 1, 2, 0, 2, 3]:
				st.set_normal(q[t][1])
				st.add_vertex(q[t][0])
	return st.commit()


## The Ear turns to `yaw` and nods to `pitch` (radians) in `seconds`; every peer plays it.
func turn_ear(yaw: float, pitch: float, seconds: float) -> void:
	var tw: Tween = create_tween().set_parallel()
	tw.tween_property(dish, "rotation:y", yaw, seconds).set_trans(Tween.TRANS_SINE)
	tw.tween_property(dish.get_node("Head"), "rotation:x", pitch, seconds).set_trans(Tween.TRANS_SINE)


# ---------------------------------------------------------------- the wreck

func _wreck() -> void:
	_part("Wreck")
	var c: Vector3 = WRECK
	# the after half on its side, open at the break; its fins, its engine
	var aft: Node3D = Props.group(_g, "Aft", c + Vector3(2.4, 1.45, 0.6), 14.0)
	aft.rotation_degrees.z = 4.0
	_hull(aft, 1.95, 7.4, true)
	MoonKit.cone(aft, Vector3(4.55, 0, 0), 1.25, 1.7, "dark", Vector3(0, 0, 90))
	MoonKit.cyl(aft, Vector3(3.8, 0, 0), 1.5, 0.3, "steel", Vector3(0, 0, 90))
	for i: int in 4:
		var a: float = TAU * i / 4.0 + 0.5
		if i == 3:
			continue   # (that one lies further back)
		var out: Vector3 = Vector3(0, cos(a), sin(a))
		MoonKit.obox(aft, Vector3(2.7, 0, 0) + out * 2.75, Vector3(2.6, 0.14, 1.9), "red", Vector3(rad_to_deg(a) - 90.0, 0, 0))
	# the fore half, nose in the ground
	var fore: Node3D = Props.group(_g, "Fore", c + Vector3(-7.2, 1.9, -1.6), -28.0)
	fore.rotation_degrees.z = 24.0
	_hull(fore, 1.95, 5.6, false)
	MoonKit.cone(fore, Vector3(-4.3, 0, 0), 1.9, 3.0, "red", Vector3(0, 0, 90))
	MoonKit.ball(fore, Vector3(-1.0, 1.5, 0), Vector3(1.6, 1.4, 1.5), "glass_dark")
	# what came off it
	MoonKit.obox(_g, c + Vector3(9.6, 0.3, 3.6), Vector3(2.6, 0.14, 1.9), "red", Vector3(12, 40, 6))
	for i: int in 26:
		var a: float = _rng.randf_range(0, TAU)
		var d: float = _rng.randf_range(4.0, 13.0)
		var p: Vector3 = MoonGround.on(c.x + cos(a) * d, c.z + sin(a) * d * 0.7)
		var s: float = _rng.randf_range(0.2, 0.9)
		MoonKit.obox(_g, p + Vector3.UP * 0.08, Vector3(s, 0.05, s * _rng.randf_range(0.4, 1.3)), ["white", "steel", "dark", "gold"][i % 4], Vector3(_rng.randf_range(-24, 24), _rng.randf_range(0, 180), _rng.randf_range(-24, 24)))
	for p: Array in [[-1.6, 2.8], [0.4, -2.9], [-3.4, 1.2]]:
		MoonKit.ball(_g, c + Vector3(p[0], 0.45, p[1]), Vector3.ONE * 1.15, "gold")
	# the parachute, spread where no air would take it
	for i: int in 9:
		var a: float = lerpf(-0.9, 0.9, i / 8.0)
		var p: Vector3 = MoonGround.on(c.x + 14.0 + cos(a) * 3.4, c.z - 5.0 + sin(a) * 3.4)
		MoonKit.obox(_g, p + Vector3.UP * 0.1, Vector3(3.6, 0.06, 0.9), "orange" if i % 2 else "cloth", Vector3(_rng.randf_range(-4, 4), -rad_to_deg(a), _rng.randf_range(-3, 5)))
		MoonKit.strut(_g, p - Vector3(cos(a), 0, sin(a)) * 1.8 + Vector3.UP * 0.1, c + Vector3(5.6, 1.0, -1.2), 0.025, "cloth")
	# the grave: stones, a pole out of the wreck, his helmet on it
	var q: Vector3 = MoonGround.on(-130.4, 90.2)
	for i: int in 15:
		var a: float = TAU * i / 15.0
		var p: Vector3 = MoonGround.on(q.x + cos(a) * 1.35, q.z + sin(a) * 0.8)
		_rock(p + Vector3.UP * 0.05, Vector3(0.5, 0.36, 0.44) * _rng.randf_range(0.8, 1.25), i)
	_rock(q + Vector3.DOWN * 0.06, Vector3(2.5, 0.62, 1.4), 3)
	MoonKit.strut(_g, q + Vector3(-1.3, -0.2, 0), q + Vector3(-1.3, 1.55, 0), 0.07, "steel")
	MoonKit.ball(_g, q + Vector3(-1.3, 1.68, 0), Vector3(0.44, 0.46, 0.44), "white")
	MoonKit.ball(_g, q + Vector3(-1.2, 1.68, 0), Vector3(0.34, 0.32, 0.36), "glass_dark")
	MoonKit.block(_g, q + Vector3(-1.36, 0.8, -0.42), q + Vector3(-1.31, 1.2, 0.42), "steel")
	_done()
	MoonKit.text(self, "HPTM. A. VOSS\nTHE FIRST\n19 IV 1944", q + Vector3(-1.29, 1.0, 0), 90.0, 0.085, Color(0.08, 0.08, 0.1))
	_solid(c + Vector3(-1.6, 0, -1.6), c + Vector3(6.6, 3.2, 3.2))
	_solid(c + Vector3(-10.6, 0, -4.4), c + Vector3(-4.4, 3.6, 1.0))
	MoonKit.lamp(self, "WreckGlow", c + Vector3(-2.6, 1.6, -0.4), Color(1.0, 0.5, 0.2), 3.0, 9.0, &"C_YARD")


func _rock(at: Vector3, size: Vector3, i: int) -> void:
	MoonKit.shape(_g, MoonGround.rock_mesh([11, 23, 37, 58][i % 4], true), Transform3D(Basis(Vector3.UP, i * 1.7) * Basis.from_scale(size), at), "boulder")


## A length of hull along X round the group's middle: plates, a band, ribs showing at the broken end.
func _hull(g: Node3D, r: float, long: float, aft: bool) -> void:
	const N: int = 18
	for i: int in N:
		var a: float = TAU * i / N
		var cut: float = _rng.randf_range(0.0, 1.5)
		var x0: float = -long * 0.5 + (cut if aft else 0.0)
		var x1: float = long * 0.5 - (0.0 if aft else cut)
		MoonKit.obox(g, Vector3((x0 + x1) * 0.5, cos(a) * r, sin(a) * r), Vector3(x1 - x0, 0.09, TAU * r / N + 0.03), "white" if (i / 3) % 2 == 0 else "hull", Vector3(rad_to_deg(a), 0, 0))
	for k: int in 5:
		var x: float = lerpf(-long * 0.5 + 0.1, long * 0.5 - 0.1, k / 4.0)
		for i: int in N:
			var a: float = TAU * (i + 0.5) / N
			MoonKit.obox(g, Vector3(x, cos(a) * (r - 0.13), sin(a) * (r - 0.13)), Vector3(0.12, 0.16, TAU * r / N), "dark", Vector3(rad_to_deg(a), 0, 0))
	for i: int in N:
		var a: float = TAU * (i + 0.5) / N
		MoonKit.obox(g, Vector3(0.9 if aft else -0.6, cos(a) * (r + 0.035), sin(a) * (r + 0.035)), Vector3(0.7, 0.06, TAU * r / N + 0.05), "orange", Vector3(rad_to_deg(a), 0, 0))
	if aft:
		for k: int in 4:
			MoonKit.strut(g, Vector3(-long * 0.5 + 0.6, -0.9 + k * 0.5, -0.6 + k * 0.3), Vector3(-long * 0.5 - 0.8 - k * 0.2, -1.2 + k * 0.3, -0.9 + k * 0.7), 0.06, "copper" if k % 2 else "rubber")
		MoonKit.ball(g, Vector3(-long * 0.5 + 1.6, -0.6, 0.2), Vector3.ONE * 0.5, "glow_orange")


# ---------------------------------------------------------------- the ice works

func _ice_works() -> void:
	_part("IceWorks")
	var c: Vector3 = MoonGround.on(ICE.x, ICE.y)
	# the ice: a face of it in the far wall, cut in steps, and a sheet underfoot
	for i: int in 15:
		var a: float = lerpf(-0.25, 2.5, i / 14.0)
		var d: float = _rng.randf_range(8.0, 9.6)
		var p: Vector3 = MoonGround.on(c.x + cos(a) * d, c.z + sin(a) * d)
		var h: float = _rng.randf_range(1.6, 3.8)
		MoonKit.obox(_g, p + Vector3.UP * h * 0.32, Vector3(2.5, h, 2.0), "ice", Vector3(_rng.randf_range(-7, 7), -rad_to_deg(a) + _rng.randf_range(-14, 14), _rng.randf_range(-6, 6)))
		if i % 3 == 1:
			MoonKit.obox(_g, p + Vector3.UP * h * 0.3, Vector3(1.5, h * 0.8, 1.2), "glow_ice", Vector3(0, -rad_to_deg(a), 0))
		_solid(p + Vector3(-1.0, -0.4, -1.0), p + Vector3(1.0, h * 0.8, 1.0))
	MoonKit.cyl(_g, c + Vector3(1.6, 0.05, 2.6), 4.2, 0.08, "ice_sheet")
	# cut blocks, stacked; one with somebody in it
	for b: Array in [[-3.6, 0.0, -3.0, 6], [-2.2, 0.0, -3.4, -4], [-2.9, 1.15, -3.2, 14], [-4.4, 0.0, -1.5, 20], [3.9, 0.0, -4.2, 9], [3.9, 1.15, -4.2, -6], [5.3, 0.0, -3.5, 30]]:
		var p: Vector3 = MoonGround.on(c.x + b[0], c.z + b[2]) + Vector3.UP * (float(b[1]) + 0.55)
		MoonKit.obox(_g, p, Vector3(1.25, 1.12, 1.25), "ice", Vector3(0, b[3], 0))
		if float(b[1]) == 0.0:
			_solid(p + Vector3(-0.7, -0.6, -0.7), p + Vector3(0.7, 0.6, 0.7))
	var m: Vector3 = MoonGround.on(c.x - 5.6, c.z + 2.2)
	MoonKit.block(_g, m + Vector3(-0.75, 0, -0.75), m + Vector3(0.75, 2.4, 0.75), "ice_clear")
	MoonKit.block(_g, m + Vector3(-0.85, -0.2, -0.85), m + Vector3(0.85, 0.06, 0.85), "dark")
	MoonKit.ball(_g, m + Vector3(0, 1.78, 0), Vector3(0.36, 0.4, 0.38), "white")
	MoonKit.ball(_g, m + Vector3(0, 1.78, -0.09), Vector3(0.27, 0.26, 0.28), "glass_dark")
	MoonKit.obox(_g, m + Vector3(0, 1.22, 0), Vector3(0.52, 0.68, 0.34), "orange", Vector3(5, 0, 0))
	for s: float in [-1.0, 1.0]:
		MoonKit.strut(_g, m + Vector3(s * 0.31, 1.5, 0), m + Vector3(s * 0.46, 1.0, -0.22), 0.15, "orange")
		MoonKit.strut(_g, m + Vector3(s * 0.46, 1.0, -0.22), m + Vector3(s * 0.34, 1.35, -0.52), 0.13, "orange")
		MoonKit.strut(_g, m + Vector3(s * 0.15, 0.9, 0), m + Vector3(s * 0.2, 0.12, 0.05), 0.18, "orange")
	_solid(m + Vector3(-0.8, 0, -0.8), m + Vector3(0.8, 2.4, 0.8))
	# the saw on its gantry, over the sheet
	var y: float = c.y
	for s: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			var f: Vector3 = MoonGround.on(c.x + 1.6 + s * 3.4, c.z + 2.6 + z * 2.4)
			MoonKit.strut(_g, f + Vector3.DOWN * 0.2, Vector3(f.x, y + 5.2, f.z), 0.24, "ribbed_orange" if false else "orange", false)
			_solid(f + Vector3(-0.2, -0.3, -0.2), f + Vector3(0.2, 3.0, 0.2), false)
		MoonKit.strut(_g, Vector3(c.x + 1.6 + s * 3.4, y + 5.1, c.z - 0.2), Vector3(c.x + 1.6 + s * 3.4, y + 5.1, c.z + 5.4), 0.3, "orange", false)
	MoonKit.strut(_g, Vector3(c.x - 2.2, y + 5.35, c.z + 2.6), Vector3(c.x + 5.4, y + 5.35, c.z + 2.6), 0.42, "yellow", false)
	MoonKit.block(_g, Vector3(c.x + 1.0, y + 4.3, c.z + 2.0), Vector3(c.x + 2.2, y + 5.2, c.z + 3.2), "dark")
	MoonKit.strut(_g, Vector3(c.x + 1.6, y + 4.4, c.z + 2.6), Vector3(c.x + 1.6, y + 2.5, c.z + 2.6), 0.22, "steel")
	MoonKit.cyl(_g, Vector3(c.x + 1.6, y + 1.5, c.z + 2.6), 1.3, 0.07, "chrome", Vector3(0, 0, 90))
	for i: int in 24:
		var a: float = TAU * i / 24.0
		MoonKit.obox(_g, Vector3(c.x + 1.6, y + 1.5 + cos(a) * 1.33, c.z + 2.6 + sin(a) * 1.33), Vector3(0.1, 0.16, 0.14), "steel", Vector3(rad_to_deg(a), 0, 0))
	# the tanks up at the edge, the pipe down to them, the sign
	for i: int in 3:
		var p: Vector3 = MoonGround.on(66.6 + i * 1.0, 163.5 + i * 4.0)
		MoonKit.cyl(_g, p + Vector3.UP * 1.6, 1.25, 3.0, "white")
		MoonKit.ball(_g, p + Vector3.UP * 3.1, Vector3(2.5, 1.1, 2.5), "white")
		MoonKit.cyl(_g, p + Vector3.UP * 1.9, 1.28, 0.4, "teal")
		MoonKit.block(_g, p + Vector3(1.22, 0.9, -0.15), p + Vector3(1.3, 2.5, 0.15), "glow_ice")
		_solid(p + Vector3(-1.2, -0.3, -1.2), p + Vector3(1.2, 3.6, 1.2))
	_done()
	var s: Vector3 = MoonGround.on(70.2, 151.0)
	var sg: Node3D = Props.group(self, "IceSign", s, -48.0)
	for x: float in [-1.3, 1.3]:
		MoonKit.strut(sg, Vector3(x, -0.2, 0), Vector3(x, 2.7, 0), 0.09, "white")
	MoonKit.block(sg, Vector3(-1.5, 1.6, -0.05), Vector3(1.5, 2.6, 0.05), "teal")
	Props.bake(sg)
	MoonKit.text(sg, "ICE WORKS", Vector3(0, 2.2, 0.06), 0.0, 0.4, Color.WHITE)
	MoonKit.text(sg, "MIND YOUR FEET", Vector3(0, 1.8, 0.06), 0.0, 0.18, Color(0.8, 0.95, 1.0))
	MoonKit.lamp(self, "IceGlowA", c + Vector3(3.5, 2.2, 6.0), Color(0.42, 0.78, 1.0), 6.0, 15.0, &"C_YARD")
	MoonKit.lamp(self, "IceGlowB", c + Vector3(-5.0, 2.6, -1.0), Color(0.5, 0.8, 1.0), 4.0, 11.0, &"C_YARD")
	MoonKit.lamp(self, "IceFlood", c + Vector3(1.6, 4.9, 1.0), Color(1.0, 0.95, 0.86), 4.0, 13.0, &"C_YARD")
