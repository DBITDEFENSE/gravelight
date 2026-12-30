extends RefCounted
## T-622 (the owner, 30 December: "Put the tele-porter in underground area in one front"): the chamber the Moon Gate stands
## in, south of the Loading, and the passage to it. Ribs of iron, two banks of condensers that feed the gate's towers, a
## great enamelled Moon on the back wall, crystal that has come through the rock round it, a watcher's booth, a lit board
## over the way in. The rock, floor and walk mesh are CrossroadsLine's (BAYS 15 and 16 of T-622, STANDING); all lamps are
## the line's own fixtures (dark without the power, as the galleries are).

const Headframe := preload("res://gravelight/world/headframe.gd")
const Y: float = -10.0
const MID := Vector3(10.0, Y, 90.0)


static func build(line: Node3D) -> void:
	var g: Node3D = Props.group(line.shell, "GateChamber", Vector3.ZERO)
	_way_in(line, g)
	_ribs(g)
	_banks(line, g)
	_back_wall(g)
	_booth(line, g)
	_floor(g)
	Props.bake(g)
	_words(line)
	for p: Array in [[3.4, 85.4], [16.6, 85.4], [3.4, 95.2], [16.6, 95.2]]:   # hanging lamps
		var at: Vector3 = Vector3(p[0], Y + 5.4, p[1])
		var s: Node3D = Props.group(line.shell, "GateLamp", at)
		MoonKit.strut(s, Vector3(0, 0.3, 0), Vector3(0, 2.8, 0), 0.03, "iron")
		MoonKit.cone(s, Vector3(0, 0.18, 0), 0.42, 0.34, "machine_green")
		MoonKit.ball(s, Vector3(0, -0.02, 0), Vector3(0.24, 0.24, 0.24), "glow_warm")
		Props.bake(s)
		Headframe.lamp(line, at + Vector3.DOWN * 0.35, 5.2, 13.0)
	Headframe.lamp(line, Vector3(10, Y + 3.1, 78.0), 3.2, 8.5)
	Headframe.lamp(line, Vector3(10, Y + 5.0, 96.4), 2.6, 9.5, true)
	Headframe.lamp(line, Vector3(10, Y + 6.3, 73.0), 2.4, 7.5)


## The board over the passage, in the Loading; the passage's own iron; the conduits that lead the eye in.
static func _way_in(line: Node3D, g: Node3D) -> void:
	var y: float = Y + 4.55   # (over the Loading's pipes)
	MoonKit.block(g, Vector3(6.9, y + 0.5, 74.78), Vector3(13.1, y + 1.95, 74.94), "navy")
	for b: Array in [[6.78, y + 1.95, 13.22, y + 2.08], [6.78, y + 0.38, 13.22, y + 0.5], [6.78, y + 0.5, 6.9, y + 1.95], [13.1, y + 0.5, 13.22, y + 1.95]]:
		MoonKit.block(g, Vector3(b[0], b[1], 74.72), Vector3(b[2], b[3], 74.96), "brass")
	for i: int in 21:   # bulbs along its frame
		var x: float = lerpf(6.84, 13.16, i / 20.0)
		for yy: float in [y + 2.015, y + 0.44]:
			MoonKit.ball(g, Vector3(x, yy, 74.7), Vector3.ONE * 0.085, "glow_warm")
	y = Y + 3.75
	for s: float in [-1.0, 1.0]:   # posts and a lintel of iron round the opening, striped to the shoulder
		var x: float = 10.0 + s * 3.86
		MoonKit.block(g, Vector3(x - 0.14, Y, 74.8), Vector3(x + 0.14, y, 75.4), "iron")
		for i: int in 6:
			MoonKit.block(g, Vector3(x - 0.15, Y + 0.1 + i * 0.26, 74.78), Vector3(x + 0.15, Y + 0.23 + i * 0.26, 74.83), "yellow" if i % 2 == 0 else "dark")
		for z: float in [77.0, 79.2, 80.8]:
			MoonKit.block(g, Vector3(x - 0.12, Y, z - 0.12), Vector3(x + 0.12, y, z + 0.12), "iron")
		for i: int in 3:   # conduits along both walls
			Props.pipe(g, Vector3(10.0 + s * 3.9, Y + 2.3 + i * 0.22, 75.2), Vector3(10.0 + s * 3.9, Y + 2.3 + i * 0.22, 81.0), 0.06, "copper" if i == 1 else "rubber")
	MoonKit.block(g, Vector3(6.0, y - 0.16, 74.8), Vector3(14.0, y, 75.4), "iron")
	for z: float in [77.0, 79.2, 80.8]:
		MoonKit.block(g, Vector3(6.1, y - 0.22, z - 0.12), Vector3(13.9, y - 0.02, z + 0.12), "iron")


static func _ribs(g: Node3D) -> void:
	for z: float in [82.2, 86.4, 93.6, 97.8]:
		for s: float in [-1.0, 1.0]:
			var x: float = 10.0 + s * 11.72
			MoonKit.block(g, Vector3(x - 0.2, Y, z - 0.24), Vector3(x + 0.2, Y + 6.4, z + 0.24), "iron")
			MoonKit.strut(g, Vector3(x, Y + 6.2, z), Vector3(10.0 + s * 9.4, Y + 8.1, z), 0.3, "iron", false)
			for i: int in 5:
				MoonKit.ball(g, Vector3(x - s * 0.21, Y + 0.6 + i * 1.3, z), Vector3.ONE * 0.09, "steel")
		MoonKit.block(g, Vector3(-1.8, Y + 7.98, z - 0.2), Vector3(21.8, Y + 8.36, z + 0.2), "iron")
	for x: float in [2.0, 18.0]:
		MoonKit.block(g, Vector3(x - 0.12, Y + 8.05, 81.2), Vector3(x + 0.12, Y + 8.34, 98.8), "beam")


## Two banks of condensers along the side walls, each fed from the wall and feeding the nearest tower.
static func _banks(line: Node3D, g: Node3D) -> void:
	for s: float in [-1.0, 1.0]:
		var x: float = 10.0 + s * 11.1
		MoonKit.block(g, Vector3(x - 0.62, Y, 87.2), Vector3(x + 0.62, Y + 0.32, 92.9), "pier_concrete")
		for i: int in 4:
			var z: float = 87.95 + i * 1.4
			MoonKit.cyl(g, Vector3(x, Y + 1.2, z), 0.46, 1.75, "machine_green")
			for k: int in 3:
				MoonKit.cyl(g, Vector3(x, Y + 0.62 + k * 0.58, z), 0.49, 0.07, "brass")
			for k: int in 4:
				MoonKit.cyl(g, Vector3(x, Y + 2.16 + k * 0.15, z), 0.2 - k * 0.022, 0.09, "white")
				MoonKit.cyl(g, Vector3(x, Y + 2.235 + k * 0.15, z), 0.11, 0.07, "dark")
			MoonKit.ball(g, Vector3(x, Y + 2.86, z), Vector3.ONE * 0.26, "copper")
			MoonKit.obox(g, Vector3(x - s * 0.47, Y + 1.22, z), Vector3(0.04, 0.3, 0.22), "glow_violet")
			if i > 0:
				Props.cable(g, Vector3(x, Y + 2.9, z - 1.4), Vector3(x, Y + 2.9, z), 0.16, 0.025, 6, "copper")
		line._box(Vector3(x, Y + 1.3, 90.05), Vector3(1.3, 2.6, 5.7), "")
		var foot: Vector3 = Vector3(13.86, Y + 0.12, 87.78) if s > 0.0 else Vector3(6.14, Y + 0.12, 87.78)
		for k: int in 3:   # the leads over the floor, in their gutter
			var a: Vector3 = Vector3(x - s * 0.62, Y + 0.05, 88.0 + k * 0.16)
			var b: Vector3 = Vector3(foot.x, Y + 0.05, 88.0 + k * 0.16)
			MoonKit.strut(g, a, b, 0.07, "rubber" if k != 1 else "copper")
		MoonKit.block(g, Vector3(minf(x - s * 0.62, foot.x), Y, 87.86), Vector3(maxf(x - s * 0.62, foot.x), Y + 0.025, 87.92), "iron")
		MoonKit.block(g, Vector3(minf(x - s * 0.62, foot.x), Y, 88.42), Vector3(maxf(x - s * 0.62, foot.x), Y + 0.025, 88.48), "iron")


## The Moon in enamel over the plate, and the crystal that has come through to it.
static func _back_wall(g: Node3D) -> void:
	var c: Vector3 = Vector3(10.0, Y + 4.5, 98.8)
	MoonKit.cyl(g, c, 2.95, 0.16, "brass", Vector3(90, 0, 0))
	MoonKit.cyl(g, c + Vector3(0, 0, -0.05), 2.74, 0.16, "dark", Vector3(90, 0, 0))
	for i: int in 24:   # hours round it
		var a: float = TAU * i / 24.0
		MoonKit.obox(g, c + Vector3(cos(a) * 2.84, sin(a) * 2.84, -0.1), Vector3(0.05, 0.16 if i % 6 else 0.24, 0.04), "glow_warm" if i % 6 == 0 else "steel", Vector3(0, 0, rad_to_deg(a) - 90.0))
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 622
	for e: Array in [[4.6, 98.2, 1.5], [15.6, 98.3, 1.7], [5.6, 98.5, 0.9], [14.4, 98.5, 1.0]]:
		Props.crystal_cluster(g, Vector3(e[0], Y, e[1]), rng.randi() % 1000, float(e[2]), "nachtglas_crystal")
	for e: Array in [[6.2, 6.6, 0.8, 1], [13.9, 6.9, 0.9, 1], [12.9, 2.0, 0.6, 1], [7.0, 1.9, 0.55, 1]]:
		Props.crystal_cluster(g, Vector3(e[0], Y + float(e[1]), 98.95), rng.randi() % 1000, float(e[2]), "nachtglas_crystal", Vector3(0, 0.25, -1).normalized())


## A booth of lead glass by the way in, where somebody could watch without going along.
static func _booth(line: Node3D, g: Node3D) -> void:
	var a: Vector3 = Vector3(16.4, Y, 81.4)
	var b: Vector3 = Vector3(20.6, Y, 83.8)
	MoonKit.block(g, a, Vector3(b.x, Y + 1.0, a.z + 0.14), "machine_green")
	MoonKit.block(g, Vector3(a.x, Y, b.z - 0.14), Vector3(b.x, Y + 1.0, b.z), "machine_green")
	MoonKit.block(g, Vector3(a.x, Y, a.z), Vector3(a.x + 0.14, Y + 1.0, a.z + 0.9), "machine_green")
	for x: float in [a.x + 0.07, 18.5, b.x - 0.07]:
		MoonKit.block(g, Vector3(x - 0.06, Y + 1.0, b.z - 0.13), Vector3(x + 0.06, Y + 2.5, b.z - 0.01), "iron")
	MoonKit.block(g, Vector3(a.x, Y + 2.5, a.z), Vector3(b.x, Y + 2.62, b.z), "iron")
	MoonKit.block(g, Vector3(a.x + 0.1, Y + 1.0, b.z - 0.09), Vector3(b.x - 0.1, Y + 2.5, b.z - 0.05), "glass")
	MoonKit.block(g, Vector3(17.0, Y + 0.78, b.z - 0.85), Vector3(20.2, Y + 0.86, b.z - 0.16), "wood")
	for i: int in 4:
		MoonKit.obox(g, Vector3(17.5 + i * 0.72, Y + 1.04, b.z - 0.36), Vector3(0.52, 0.34, 0.2), "dark", Vector3(14, 0, 0))
		MoonKit.cyl(g, Vector3(17.5 + i * 0.72, Y + 1.06, b.z - 0.47), 0.12, 0.03, "glow_teal" if i % 2 else "glow_warm", Vector3(104, 0, 0))
	line._box(Vector3(18.5, Y + 1.31, 82.6), Vector3(4.2, 2.62, 2.4), "")


static func _floor(g: Node3D) -> void:
	for i: int in 40:   # a ring of warning round the plate and its towers
		var t: float = TAU * i / 40.0
		MoonKit.obox(g, MID + Vector3(cos(t) * 5.6, 0.012, sin(t) * 5.6), Vector3(0.26, 0.02, 0.62), "yellow" if i % 2 == 0 else "dark", Vector3(0, -rad_to_deg(t), 0))
	for z: float in [75.4, 76.6, 77.8, 79.0, 80.2, 81.4, 82.6]:   # arrows from the Loading to the plate
		for s: float in [-1.0, 1.0]:
			MoonKit.obox(g, Vector3(10.0 + s * 0.3, Y + 0.012, z), Vector3(0.16, 0.02, 0.7), "yellow", Vector3(0, s * -42.0, 0))


static func _words(line: Node3D) -> void:
	var y: float = Y + 4.55
	MoonKit.text(line.shell, "MOON GATE", Vector3(10.0, y + 1.4, 74.74), 180.0, 0.82, Color(1.0, 0.92, 0.7))
	MoonKit.text(line.shell, "PERSONS AND FREIGHT  ·  MIND THE TIDE", Vector3(10.0, y + 0.78, 74.74), 180.0, 0.24, Color(0.82, 0.8, 1.0))
	MoonKit.text(line.shell, "OBSERVERS", Vector3(18.5, Y + 2.8, 83.82), 0.0, 0.26, Color(1.0, 0.92, 0.7))
	# the enamel Moon: seas and craters painted once
	const N: int = 256
	var n: FastNoiseLite = FastNoiseLite.new()
	n.seed = 1609
	n.frequency = 0.011
	n.fractal_octaves = 4
	var im: Image = Image.create_empty(N, N, true, Image.FORMAT_RGB8)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1609
	var holes: Array = []
	for i: int in 46:
		holes.append([Vector2(rng.randf_range(0, N), rng.randf_range(0, N)), rng.randf_range(3.0, 14.0)])
	for py: int in N:
		for px: int in N:
			var v: float = 0.82 - 0.34 * smoothstep(0.05, 0.28, n.get_noise_2d(px, py))
			for h: Array in holes:
				var d: float = Vector2(px, py).distance_to(h[0]) / float(h[1])
				if d < 1.15:
					v += (-0.12 if d < 0.85 else 0.13) * (1.0 if d < 1.0 else (1.15 - d) / 0.15)
			im.set_pixel(px, py, Color(v * 1.0, v * 0.97, v * 0.86))
	im.generate_mipmaps()
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(im)
	m.roughness = 0.25
	m.emission_enabled = true
	m.emission_texture = m.albedo_texture
	m.emission_energy_multiplier = 0.55
	var disc: MeshInstance3D = MeshInstance3D.new()
	disc.name = "EnamelMoon"
	var am: ArrayMesh = ArrayMesh.new()
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i: int in 64:
		for k: int in [-1, i, i + 1]:
			var a: float = TAU * k / 64.0
			var p: Vector2 = Vector2.ZERO if k < 0 else Vector2(cos(a), sin(a))
			st.set_normal(Vector3(0, 0, -1))
			st.set_uv(Vector2(0.5 + p.x * 0.49, 0.5 - p.y * 0.49))
			st.add_vertex(Vector3(p.x * 2.6, p.y * 2.6, 0))
	st.commit(am)
	disc.mesh = am
	disc.material_override = m
	disc.position = Vector3(10.0, Y + 4.5, 98.66)
	line.shell.add_child(disc)
