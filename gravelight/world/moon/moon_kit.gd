class_name MoonKit
extends RefCounted
## T-617: the Moon's own paint box for the rebuilt Mondlicht (MoonGround, MoonBase, MoonPlaces, MoonBuggy): materials by
## key and the Props primitives with them, so Props.settle / Props.bake merge the lot by material as everywhere else.

const PBR: String = "res://assets/materials/shaders/surface_pbr.gdshader"
const TEX: String = "res://assets/third_party/polyhaven/%s/textures/%s_%s.png"

## key -> [albedo, roughness, metallic, glow colour or null, glow energy, alpha]
const FLAT: Dictionary = {
	"white": [Color(0.68, 0.69, 0.7), 0.36, 0.0, null, 0.0, 1.0],
	"grey": [Color(0.46, 0.48, 0.51), 0.5, 0.05, null, 0.0, 1.0],
	"dark": [Color(0.1, 0.11, 0.125), 0.5, 0.2, null, 0.0, 1.0],
	"black": [Color(0.025, 0.027, 0.03), 0.6, 0.0, null, 0.0, 1.0],
	"steel": [Color(0.5, 0.52, 0.55), 0.34, 0.75, null, 0.0, 1.0],
	"chrome": [Color(0.86, 0.87, 0.9), 0.16, 0.9, null, 0.0, 1.0],
	"copper": [Color(0.78, 0.4, 0.22), 0.32, 0.85, null, 0.0, 1.0],
	"orange": [Color(0.74, 0.22, 0.035), 0.42, 0.0, null, 0.0, 1.0],
	"yellow": [Color(0.88, 0.62, 0.08), 0.42, 0.0, null, 0.0, 1.0],
	"red": [Color(0.62, 0.07, 0.05), 0.4, 0.0, null, 0.0, 1.0],
	"teal": [Color(0.06, 0.34, 0.36), 0.42, 0.0, null, 0.0, 1.0],
	"navy": [Color(0.05, 0.1, 0.24), 0.45, 0.0, null, 0.0, 1.0],
	"violet": [Color(0.27, 0.12, 0.46), 0.38, 0.0, null, 0.0, 1.0],
	"wood": [Color(0.36, 0.2, 0.1), 0.55, 0.0, null, 0.0, 1.0],
	"leather": [Color(0.4, 0.13, 0.06), 0.5, 0.0, null, 0.0, 1.0],
	"olive": [Color(0.25, 0.29, 0.21), 0.71, 0.09, null, 0.0, 1.0],
	"ochre": [Color(0.79, 0.56, 0.23), 0.54, 0.04, null, 0.0, 1.0],
	"cloth": [Color(0.72, 0.68, 0.6), 0.95, 0.0, null, 0.0, 1.0],
	"rubber": [Color(0.04, 0.04, 0.045), 0.9, 0.0, null, 0.0, 1.0],
	"wall_core": [Color(0.16, 0.12, 0.2), 0.42, 0.05, null, 0.0, 1.0],
	"soil": [Color(0.13, 0.085, 0.055), 1.0, 0.0, null, 0.0, 1.0],
	"bark": [Color(0.24, 0.15, 0.09), 0.95, 0.0, null, 0.0, 1.0],
	"leaf_a": [Color(0.13, 0.36, 0.09), 0.7, 0.0, null, 0.0, 1.0],
	"leaf_b": [Color(0.24, 0.48, 0.11), 0.7, 0.0, null, 0.0, 1.0],
	"leaf_c": [Color(0.07, 0.24, 0.1), 0.7, 0.0, null, 0.0, 1.0],
	"fruit": [Color(0.86, 0.2, 0.05), 0.4, 0.0, null, 0.0, 1.0],
	"water": [Color(0.05, 0.2, 0.26), 0.06, 0.1, null, 0.0, 0.8],
	"glass": [Color(0.3, 0.42, 0.5), 0.03, 0.0, null, 0.0, 0.05],
	"glass_dark": [Color(0.05, 0.08, 0.12), 0.05, 0.3, null, 0.0, 0.62],
	"ring_slab": [Color(0.29, 0.275, 0.335), 0.82, 0.0, null, 0.0, 1.0],
	"ring_slab_dark": [Color(0.165, 0.15, 0.205), 0.7, 0.0, null, 0.0, 1.0],
	"ice_clear": [Color(0.5, 0.76, 0.92), 0.04, 0.0, null, 0.0, 0.34],
	"glow_ice": [Color(0.4, 0.8, 1.0), 0.3, 0.0, Color(0.3, 0.74, 1.0), 1.7, 1.0],
	"glow_white": [Color(0.9, 0.93, 1.0), 0.4, 0.0, Color(0.9, 0.95, 1.0), 3.2, 1.0],
	"glow_warm": [Color(1.0, 0.86, 0.64), 0.4, 0.0, Color(1.0, 0.78, 0.48), 3.0, 1.0],
	"glow_orange": [Color(1.0, 0.45, 0.1), 0.4, 0.0, Color(1.0, 0.42, 0.08), 3.4, 1.0],
	"glow_teal": [Color(0.3, 0.95, 0.9), 0.4, 0.0, Color(0.2, 0.92, 0.86), 2.6, 1.0],
	"glow_green": [Color(0.4, 1.0, 0.45), 0.4, 0.0, Color(0.3, 1.0, 0.38), 2.6, 1.0],
	"glow_red": [Color(1.0, 0.15, 0.1), 0.4, 0.0, Color(1.0, 0.12, 0.07), 3.6, 1.0],
	"glow_blue": [Color(0.35, 0.62, 1.0), 0.4, 0.0, Color(0.3, 0.58, 1.0), 3.0, 1.0],
	"glow_violet": [Color(0.7, 0.42, 1.0), 0.4, 0.0, Color(0.62, 0.3, 1.0), 3.4, 1.0],
}

## key -> [set folder, file id, metres a tile, tint, rough lo, rough hi, metallic, normal, neutral albedo]
const SETS: Dictionary = {
	"floor_hall": ["granite-tile", "granite_tile", 2.4, Color(0.7, 0.64, 0.66), 0.08, 0.42, 0.0, 0.8, false],
	"floor_core": ["marble-tiles", "marble_tiles", 1.4, Color(0.4, 0.33, 0.52), 0.06, 0.34, 0.0, 0.7, false],
	"ribbed": ["box-profile-metal-sheet", "box_profile_metal_sheet", 2.4, Color(0.86, 0.87, 0.88), 0.32, 0.7, 0.25, 0.8, true],
	"hull": ["box-profile-metal-sheet", "box_profile_metal_sheet", 3.0, Color(0.7, 0.71, 0.73), 0.36, 0.75, 0.2, 0.6, true],
	"ribbed_orange": ["box-profile-metal-sheet", "box_profile_metal_sheet", 2.0, Color(0.9, 0.34, 0.08), 0.32, 0.7, 0.1, 0.9, true],
	"ribbed_navy": ["box-profile-metal-sheet", "box_profile_metal_sheet", 2.0, Color(0.1, 0.17, 0.32), 0.32, 0.7, 0.2, 0.9, true],
}

## key -> [colour, metres across the picture, panels across, rows, staggered, seam px, seam brightness, how much panels
## differ, chips (terrazzo), roughness, bolts]: clean new panels, drawn at load
const PANELS: Dictionary = {
	"wall_reception": [Color(0.7, 0.71, 0.72), 4.8, 2, 4, true, 2, 0.6, 0.02, 0, 0.42, true],
	"wall_garden": [Color(0.66, 0.72, 0.68), 4.8, 2, 4, true, 2, 0.6, 0.02, 0, 0.45, true],
	"wall_hall": [Color(0.42, 0.37, 0.42), 4.8, 4, 2, true, 4, 0.45, 0.05, 0, 0.42, false],
	"floor_white": [Color(0.64, 0.65, 0.67), 4.0, 2, 2, false, 3, 0.6, 0.03, 500, 0.2, false],
	"floor_garden": [Color(0.63, 0.61, 0.55), 3.0, 3, 3, true, 3, 0.62, 0.05, 1700, 0.26, false],
	"floor_store": [Color(0.4, 0.405, 0.41), 6.0, 2, 2, false, 3, 0.6, 0.04, 260, 0.48, false],
}

static var _cache: Dictionary = {}


static func mat(key: String) -> Material:
	if _cache.has(key):
		return _cache[key]
	var m: Material = null
	if FLAT.has(key):
		m = _flat(FLAT[key])
	elif SETS.has(key):
		m = _textured(SETS[key])
	elif PANELS.has(key):
		m = _panels(PANELS[key])
	elif key == "frond":
		m = _leafy(_frond_picture(), Color(0.8, 1.0, 0.55))
	elif key.begins_with("leaves_"):
		m = _leafy(_leaves_picture(), {"leaves_a": Color(0.9, 1.3, 0.62), "leaves_b": Color(1.2, 1.35, 0.6), "leaves_c": Color(0.62, 1.1, 0.72)}[key])
	elif key == "gold":
		m = _foil()
	elif key == "solar":
		m = _solar()
	elif key == "boulder":
		m = MoonGround.rock_material()
	elif key == "ice" or key == "ice_sheet":
		m = _icy(key == "ice_sheet")
	elif key == "dish":
		m = _flat(FLAT["white"])
		(m as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
	else:
		m = Mats.get_mat(key)
	if m != null and m.resource_name == "":
		m.resource_name = "moon_" + key
	_cache[key] = m
	return m


static func forget() -> void:
	_cache.clear()


static func _flat(e: Array) -> Material:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	var c: Color = e[0]
	m.roughness = float(e[1])
	m.metallic = float(e[2])
	if e[3] != null:
		m.emission_enabled = true
		m.emission = e[3]
		m.emission_energy_multiplier = float(e[4])
	if float(e[5]) < 1.0:
		c.a = float(e[5])
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.metallic_specular = 0.7
	m.albedo_color = c
	return m


## T-623: the ice works' ice: deep blue with white cracks and clouds of frost in it, wet on top; `sheet` = the floor's,
## darker and smoother. The pictures are noise, made on a worker thread.
static func _icy(sheet: bool) -> Material:
	var cracks: FastNoiseLite = FastNoiseLite.new()
	cracks.seed = 31 if sheet else 17
	cracks.noise_type = FastNoiseLite.TYPE_CELLULAR
	cracks.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	cracks.frequency = 0.012
	cracks.fractal_type = FastNoiseLite.FRACTAL_FBM
	cracks.fractal_octaves = 2
	cracks.domain_warp_enabled = true
	cracks.domain_warp_amplitude = 22.0
	var ramp: Gradient = Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.05, 0.14, 0.5, 1.0])
	ramp.colors = PackedColorArray([Color(0.9, 0.96, 1.0), Color(0.62, 0.8, 0.88), Color(0.46, 0.67, 0.78), Color(0.38, 0.59, 0.72), Color(0.6, 0.78, 0.87)])
	var a: NoiseTexture2D = NoiseTexture2D.new()
	a.width = 512
	a.height = 512
	a.seamless = true
	a.generate_mipmaps = true
	a.noise = cracks
	a.color_ramp = ramp
	var lumps: FastNoiseLite = FastNoiseLite.new()
	lumps.seed = 5
	lumps.frequency = 0.016
	lumps.fractal_octaves = 4
	var n: NoiseTexture2D = NoiseTexture2D.new()
	n.width = 512
	n.height = 512
	n.seamless = true
	n.generate_mipmaps = true
	n.as_normal_map = true
	n.bump_strength = 5.0
	n.noise = lumps
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_texture = a
	m.albedo_color = Color(0.7, 0.78, 0.86) if sheet else Color.WHITE
	m.normal_enabled = true
	m.normal_texture = n
	m.normal_scale = 0.25 if sheet else 0.4
	m.roughness = 0.1 if sheet else 0.24
	m.metallic_specular = 0.65
	m.emission_enabled = not sheet
	m.emission = Color(0.05, 0.17, 0.26)
	m.emission_energy_multiplier = 0.35
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * (0.16 if sheet else 0.25)
	return m


static func _textured(e: Array) -> Material:
	var alb: Texture2D = null
	if bool(e[8]):
		var im: Image = Image.create(4, 4, false, Image.FORMAT_RGB8)
		im.fill(Color(0.9, 0.9, 0.9))
		alb = ImageTexture.create_from_image(im)
	else:
		alb = load(TEX % [e[0], e[1], "albedo"]) as Texture2D
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = load(PBR) as Shader
	m.set_shader_parameter("albedo_tex", alb)
	m.set_shader_parameter("normal_tex", load(TEX % [e[0], e[1], "normal"]) as Texture2D)
	m.set_shader_parameter("orm_tex", load(TEX % [e[0], e[1], "orm"]) as Texture2D)
	m.set_shader_parameter("uv_scale", Vector3.ONE / float(e[2]))
	m.set_shader_parameter("triplanar", true)
	m.set_shader_parameter("albedo_tint", e[3])
	m.set_shader_parameter("rough_min", float(e[4]))
	m.set_shader_parameter("rough_max", float(e[5]))
	m.set_shader_parameter("metallic_mul", float(e[6]))
	m.set_shader_parameter("normal_strength", float(e[7]))
	m.set_shader_parameter("grime", 0.06)
	m.set_shader_parameter("macro_var", 0.08)
	return m


static func _panels(e: Array) -> Material:
	const N: int = 512
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 77
	var al: Image = Image.create(N, N, false, Image.FORMAT_RGBA8)
	var hi: Image = Image.create(N, N, false, Image.FORMAT_RGBA8)
	hi.fill(Color.BLACK)
	var base: Color = e[0]
	var seam: int = int(e[5])
	al.fill(base * float(e[6]))
	var w: int = N / int(e[2])
	var h: int = N / int(e[3])
	for r: int in int(e[3]):
		for c: int in int(e[2]) + 1:
			var x: int = c * w - (w / 2 if bool(e[4]) and r % 2 == 1 else 0)
			var k: float = 1.0 + (float((c % int(e[2])) * 7 + r * 5) - floorf(((c % int(e[2])) * 7 + r * 5) / 4.0) * 4.0 - 1.5) / 1.5 * float(e[7])
			var box: Rect2i = Rect2i(x, r * h, w - seam, h - seam)
			al.fill_rect(box, base * k)
			hi.fill_rect(box, Color(0.5, 0.5, 0.5))
			if bool(e[10]):
				for q: Vector2i in [Vector2i(9, 9), Vector2i(w - seam - 13, 9), Vector2i(9, h - seam - 13), Vector2i(w - seam - 13, h - seam - 13)]:
					al.fill_rect(Rect2i(box.position + q, Vector2i(4, 4)), base * 0.62)
	for i: int in int(e[8]):
		var g: float = rng.randf_range(0.78, 1.16)
		al.fill_rect(Rect2i(rng.randi_range(0, N - 6), rng.randi_range(0, N - 6), rng.randi_range(2, 5), rng.randi_range(1, 4)), base * g)
	al.generate_mipmaps()
	hi.bump_map_to_normal_map(2.0)
	hi.generate_mipmaps()
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(al)
	m.normal_enabled = true
	m.normal_texture = ImageTexture.create_from_image(hi)
	m.roughness = float(e[9])
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_triplanar_sharpness = 8.0
	m.uv1_scale = Vector3.ONE / float(e[1])
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


static func _leafy(im: Image, tint: Color) -> Material:
	im.generate_mipmaps()
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(im)
	m.albedo_color = tint
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.34
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.62
	m.backlight_enabled = true
	m.backlight = Color(0.16, 0.26, 0.06)
	return m


## One long leaf, feathered: a rib and forty leaflets a side, pointing on.
static func _frond_picture() -> Image:
	var im: Image = Image.create(96, 256, false, Image.FORMAT_RGBA8)
	for y: int in 256:
		var t: float = y / 255.0
		var wide: float = pow(sin(PI * clampf(t * 0.93 + 0.07, 0.0, 1.0)), 0.55)
		for x: int in 96:
			var u: float = absf(x - 47.5) / 47.5
			var s: float = (t - u * 0.16) * 30.0
			var f: float = absf(s - floorf(s) - 0.5) * 2.0
			var leaf: bool = u < wide and f < 0.86 - 0.62 * u / maxf(wide, 0.01) + 0.1
			var rib: bool = u < 0.045
			var c: float = 0.42 + 0.3 * (1.0 - f) + 0.12 * u
			im.set_pixel(x, y, Color(0.42 * c, 0.62 * c, 0.2 * c, 1.0 if leaf or rib else 0.0) if not rib else Color(0.42, 0.46, 0.2, 1.0))
	return im


## A twig's end with a dozen leaves on it.
static func _leaves_picture() -> Image:
	var im: Image = Image.create(128, 128, false, Image.FORMAT_RGBA8)
	im.fill(Color(0.2, 0.32, 0.1, 0.0))
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5
	for i: int in 13:
		var a: float = TAU * i / 13.0 + rng.randf_range(-0.15, 0.15)
		var c: Vector2 = Vector2(64, 64) + Vector2(cos(a), sin(a)) * rng.randf_range(20, 41)
		var ax: Vector2 = Vector2(cos(a + rng.randf_range(-0.5, 0.5)), sin(a + rng.randf_range(-0.5, 0.5))).normalized()
		var bright: float = rng.randf_range(0.6, 1.05)
		for y: int in range(maxi(0, int(c.y) - 22), mini(128, int(c.y) + 22)):
			for x: int in range(maxi(0, int(c.x) - 22), mini(128, int(c.x) + 22)):
				var d: Vector2 = Vector2(x, y) - c
				var l: float = d.dot(ax) / 20.0
				var q: float = absf(d.dot(ax.orthogonal())) / 9.0
				if absf(l) < 1.0 and q < 1.0 - l * l:
					var v: float = bright * (0.62 if q < 0.09 else 0.5 - 0.14 * q)
					im.set_pixel(x, y, Color(0.45 * v, 0.75 * v, 0.24 * v, 1.0))
	return im


## Crumpled gold foil, as on every lander.
static func _foil() -> Material:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = Color(1.0, 0.7, 0.26)
	m.metallic = 0.95
	m.roughness = 0.3
	var n: FastNoiseLite = FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_CELLULAR
	n.frequency = 0.045
	var im: Image = n.get_seamless_image(128, 128)
	im.convert(Image.FORMAT_RGBA8)
	im.bump_map_to_normal_map(5.0)
	im.generate_mipmaps()
	m.normal_enabled = true
	m.normal_texture = ImageTexture.create_from_image(im)
	m.normal_scale = 1.3
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE * 0.9
	return m


## Solar cells: dark blue squares between silver lines.
static func _solar() -> Material:
	var im: Image = Image.create(64, 64, false, Image.FORMAT_RGB8)
	for y: int in 64:
		for x: int in 64:
			var line: bool = x % 32 < 1 or y % 32 < 1
			var fine: bool = x % 8 == 3
			im.set_pixel(x, y, Color(0.62, 0.68, 0.76) if line else (Color(0.06, 0.12, 0.34) if fine else Color(0.02, 0.05, 0.2)))
	im.generate_mipmaps()
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(im)
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE * 1.1
	m.metallic = 0.55
	m.roughness = 0.16
	return m


# ---------------------------------------------------------------- the primitives, in the kit's paint

static func _as(mi: MeshInstance3D, key: String) -> MeshInstance3D:
	if mi == null:
		return null
	mi.material_override = mat(key)
	if key.begins_with("glow") or key.begins_with("glass"):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func block(p: Node3D, a: Vector3, b: Vector3, key: String) -> MeshInstance3D:
	return _as(Props.block(p, a, b, "steel"), key)


static func obox(p: Node3D, c: Vector3, size: Vector3, key: String, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	return _as(Props.obox(p, c, size, "steel", rot_deg), key)


static func cyl(p: Node3D, c: Vector3, r: float, h: float, key: String, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	return _as(Props.cyl(p, c, r, h, "steel", rot_deg), key)


static func ball(p: Node3D, c: Vector3, size: Vector3, key: String) -> MeshInstance3D:
	return _as(Props.ball(p, c, size, "steel"), key)


static func cone(p: Node3D, c: Vector3, r: float, h: float, key: String, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	return _as(Props.cone(p, c, r, h, "steel", rot_deg), key)


static func strut(p: Node3D, a: Vector3, b: Vector3, thick: float, key: String, round_: bool = true) -> MeshInstance3D:
	return _as(Props.strut(p, a, b, thick, "steel", round_), key)


## A mesh of the kit's own (a dome, a tank) that a bake would not take: it is not a primitive.
static func shape(p: Node3D, mesh: Mesh, xf: Transform3D, key: String) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = mesh
	mi.transform = xf
	p.add_child(mi)
	return _as(mi, key)


## Flat writing on a wall or a plate.
static func text(p: Node3D, s: String, at: Vector3, yaw_deg: float, height_m: float, col: Color, pitch_deg: float = 0.0) -> Label3D:
	var l: Label3D = Label3D.new()
	l.text = s
	l.font_size = 96
	l.pixel_size = height_m / 96.0
	l.modulate = col
	l.outline_size = 0
	l.shaded = false
	l.double_sided = false
	l.position = at
	l.rotation_degrees = Vector3(pitch_deg, yaw_deg, 0)
	l.visibility_range_end = 90.0
	p.add_child(l)
	return l


static func lamp(p: Node3D, n: String, at: Vector3, col: Color, energy: float, reach: float, zone: StringName = &"", gone: float = 80.0) -> OmniLight3D:
	var l: OmniLight3D = OmniLight3D.new()
	l.name = n
	l.position = at
	l.light_color = col
	l.light_energy = energy
	l.omni_range = reach
	l.omni_attenuation = 1.2
	l.distance_fade_enabled = true
	l.distance_fade_begin = gone * 0.75
	l.distance_fade_length = gone * 0.25
	if zone != &"":
		l.set_meta("zone", zone)
	p.add_child(l)
	return l
