class_name DogMesh
extends RefCounted
## The dogs' bodies (T-644): skinned models made by tools_src/blender/characters/dogs/build_dogs.py (Bruno the shepherd,
## the Totenhund, the three-headed Hoellenhund), their coats of fur shells, and where their joints are
## (data/gravelight/dog_models.json). DogRig poses the bones; the vertices follow them by name.
## Model space: nose toward -Z, +X the dog's right, the ground at y 0, 0.63 m at the withers.

const DIR: String = "res://assets/ours/characters/dogs/"
const MODEL: Dictionary = {"shepherd": "bruno", "dead": "totenhund", "hound": "hoellenhund"}
## The heads' places on a hound with three: [sideways, back, yaw, lift] (build_dogs.py grows them there).
const HEADS3: Array = [[0.0, -0.02, 0.0, 0.06], [-0.13, 0.03, 0.62, -0.045], [0.13, 0.03, -0.62, -0.045]]
const FIRE: Color = Color(1.0, 0.36, 0.06)
const VIOLET: Color = Color(0.62, 0.26, 1.0)
const FUR: Shader = preload("res://gravelight/world/dog/dog_fur.gdshader")

static var _joints: Dictionary = {}
static var _parts: Dictionary = {}
static var _mats: Dictionary = {}


static func heads(look: String) -> int:
	return 3 if look == "hound" else 1


static func _v(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


## Where this dog's joints are: body, hips, neck (two joints and the skull's), nose, jaw, ear_l, ear_r, tail (5), legs
## (LH, LF, RH, RF: shoulder or hip, elbow or stifle, wrist or hock, pastern, toe, tip), head_axis, head_up.
static func joints(look: String) -> Dictionary:
	if _joints.has(look):
		return _joints[look]
	var row: Dictionary = GLData.load_json("res://data/gravelight/dog_models.json")["totenhund" if look == "hound" else str(MODEL[look])]
	var j: Dictionary = {}
	for k: String in ["body", "hips", "nose", "jaw", "ear_l", "ear_r"]:
		j[k] = _v(row[k])
	for k: String in ["neck", "tail"]:
		j[k] = (row[k] as Array).map(func(p: Array) -> Vector3: return _v(p))
	var legs: Array = []
	for leg: int in 4:
		legs.append((row["legs"][HorseGait.LEG_NAMES[leg]] as Array).map(func(p: Array) -> Vector3: return _v(p)))
	j["legs"] = legs
	j["head_axis"] = ((j["nose"] as Vector3) - (j["neck"][2] as Vector3)).normalized()
	j["head_up"] = Vector3.RIGHT.cross(j["head_axis"] as Vector3).normalized()
	_joints[look] = j
	return j


## Head `h`'s place: from the one-headed dog's neck to its own.
static func head_xf(look: String, h: int) -> Transform3D:
	if heads(look) == 1:
		return Transform3D.IDENTITY
	var r: Array = HEADS3[h]
	var pivot: Vector3 = joints(look)["neck"][0]
	var b: Basis = Basis(Vector3.UP, float(r[2]))
	return Transform3D(b, pivot + Vector3(float(r[0]), float(r[3]), float(r[1])) - b * pivot)


static func bones(look: String) -> Array:
	var j: Dictionary = joints(look)
	var out: Array = [["Body", j["body"]], ["Hips", j["hips"]]]
	for h: int in heads(look):
		var x: Transform3D = head_xf(look, h)
		for i: int in 2:
			out.append(["Neck%d_%d" % [i + 1, h], x * (j["neck"][i] as Vector3)])
		out.append(["Head_%d" % h, x * (j["neck"][2] as Vector3)])
		out.append(["Jaw_%d" % h, x * (j["jaw"] as Vector3)])
		out.append(["EarL_%d" % h, x * (j["ear_l"] as Vector3)])
		out.append(["EarR_%d" % h, x * (j["ear_r"] as Vector3)])
	for i: int in 4:
		out.append(["Tail%d" % (i + 1), j["tail"][i]])
	for leg: int in 4:
		for s: int in 4:
			out.append(["%s_%s" % [HorseGait.LEG_NAMES[leg], "ABCD"[s]], j["legs"][leg][s]])
	return out


static func leg_joints(look: String, leg: int) -> Array:
	return joints(look)["legs"][leg]


## `s` metres from the skull's joint toward the nose, `side` to the right, `up` over the head's axis.
static func head_point(look: String, s: float, side: float, up: float) -> Vector3:
	var j: Dictionary = joints(look)
	return (j["neck"][2] as Vector3) + (j["head_axis"] as Vector3) * s + Vector3.RIGHT * side + (j["head_up"] as Vector3) * up


## The model's pieces: name ("Body", "Fur", "Gear1" to "Gear4") -> [mesh, the bone of each of its bind slots].
static func parts(look: String) -> Dictionary:
	if _parts.has(look):
		return _parts[look]
	var out: Dictionary = {}
	var root: Node = (load(DIR + str(MODEL[look]) + "/model.glb") as PackedScene).instantiate()
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		var sk: Skeleton3D = mi.get_node(mi.skeleton) as Skeleton3D
		var names: PackedStringArray = []
		for i: int in mi.skin.get_bind_count():
			var nm: String = mi.skin.get_bind_name(i)
			names.append(nm if nm != "" else sk.get_bone_name(mi.skin.get_bind_bone(i)))
		for s: int in mi.mesh.get_surface_count():
			var cur: Material = mi.mesh.surface_get_material(s)
			mi.mesh.surface_set_material(s, material(cur.resource_name if cur != null else "coat", look))
		out[String(mi.name).trim_prefix("M_")] = [mi.mesh, names]
	root.free()
	_parts[look] = out
	return out


static func _tex(look: String, map: String) -> Texture2D:
	var nm: String = "totenhund" if look == "hound" else str(MODEL[look])
	return load("%s%s/textures/%s_%s.png" % [DIR, nm, nm, map]) as Texture2D


static func material(slot: String, look: String) -> Material:
	var key: String = slot + "|" + look
	if _mats.has(key):
		return _mats[key]
	if slot == "fur":
		var f: ShaderMaterial = ShaderMaterial.new()
		f.shader = FUR
		f.set_shader_parameter(&"albedo_map", _tex(look, "albedo"))
		f.set_shader_parameter(&"strands", _strands())
		f.set_shader_parameter(&"density", 15.0 if look == "shepherd" else 11.0)
		f.set_shader_parameter(&"tint", Color(0.5, 0.46, 0.43) if look == "hound" else Color.WHITE)
		_mats[key] = f
		return f
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.roughness = 0.6
	match slot:
		"coat":
			m.albedo_texture = _tex(look, "albedo")
			m.normal_enabled = true
			m.normal_texture = _tex(look, "normal")
			m.roughness_texture = _tex(look, "orm")
			m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
			m.roughness = 1.0
			m.ao_enabled = true
			m.ao_texture = _tex(look, "orm")
			m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
			m.ao_light_affect = 0.35
			m.metallic_specular = 0.35
			if look == "hound":
				m.albedo_color = Color(0.5, 0.46, 0.43)   # (burnt, and still burning inside)
				m.emission_enabled = true
				m.emission_texture = _tex(look, "ember")
				m.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
				m.emission = FIRE
				m.emission_energy_multiplier = 5.0
		"mouth":
			m.albedo_color = Color(0.11, 0.022, 0.022)
			m.roughness = 0.35
		"tongue":
			m.albedo_color = Color(0.56, 0.19, 0.18)
			m.roughness = 0.3
			m.subsurf_scatter_enabled = true
			m.subsurf_scatter_strength = 0.3
		"bone":
			m.albedo_color = Color(0.78, 0.71, 0.55)
			m.roughness = 0.35
		"glow", "glow_violet":
			m.albedo_color = Color.BLACK
			m.emission_enabled = true
			m.emission = FIRE if look == "hound" else VIOLET
			m.emission_energy_multiplier = 7.0 if slot == "glow" else 1.6
		"leather_red", "leather_brown", "leather_dark":
			m.albedo_texture = load("res://assets/third_party/ambientcg/leather-014/textures/Leather014_albedo.png") as Texture2D
			m.albedo_color = {"leather_red": Color(0.5, 0.07, 0.06), "leather_brown": Color(0.34, 0.19, 0.1), "leather_dark": Color(0.16, 0.09, 0.055)}[slot]
			m.uv1_scale = Vector3(9, 9, 9)
			m.roughness = 0.55
		"metal_brass", "metal_steel":
			m.albedo_color = Color(0.8, 0.6, 0.28) if slot == "metal_brass" else Color(0.62, 0.62, 0.64)
			m.metallic = 0.95
			m.roughness = 0.3
	_mats[key] = m
	return m


static var _noise: ImageTexture = null


## The strands of a coat, seen from above and tiling: each texel's value is how far up its hair reaches (0 none).
static func _strands() -> ImageTexture:
	if _noise != null:
		return _noise
	const N: int = 256
	const CELLS: int = 64
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 612
	var c: PackedFloat32Array = []
	for i: int in CELLS * CELLS:
		c.append_array([rng.randf(), rng.randf(), 0.35 + 0.65 * pow(rng.randf(), 0.6), 0.0])
	var data: PackedByteArray = []
	data.resize(N * N)
	var step: float = float(CELLS) / N
	for y: int in N:
		for x: int in N:
			var p: Vector2 = Vector2(x, y) * step
			var best: float = 0.0
			for dy: int in [-1, 0, 1]:
				for dx: int in [-1, 0, 1]:
					var cx: int = int(p.x) + dx
					var cy: int = int(p.y) + dy
					var k: int = (posmod(cy, CELLS) * CELLS + posmod(cx, CELLS)) * 4
					var d: float = p.distance_to(Vector2(cx + c[k], cy + c[k + 1]))
					best = maxf(best, c[k + 2] * (1.0 - d / 0.72))
			data[y * N + x] = int(clampf(best, 0.0, 1.0) * 255.0)
	var im: Image = Image.create_from_data(N, N, false, Image.FORMAT_R8, data)
	im.generate_mipmaps()
	_noise = ImageTexture.create_from_image(im)
	return _noise
