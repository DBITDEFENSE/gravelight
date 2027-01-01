class_name ZombieBody
extends RefCounted
## Procedural zombie bodies (ZOMBIE_ANIM_SPEC §1 and §6, T-041). Nothing is imported: every body is cylinders,
## spheres and boxes authored here, now **skinned to the shared ZombieRig skeleton**: `build_skinned()` merges a
## base body (build x height x sex) and an outfit kit into one ArrayMesh with bone weights, two surfaces:
##   0 "skin": the Nachtglas infection shader (veins pulsing with the map hum, cracks growing with the round,
##             per-instance tint / dirt / frost / char / fuel / dissolve as instance uniforms)
##   1 "kit":  one shared shader for cloth, leather, metal, eyes and crystal, albedo from vertex colour and
##             roughness / metallic / emission from CUSTOM0, so a whole horde is two draw calls per body.
## Gear pieces (helmets, caps, armbands...) are small meshes hung on bone attachments and rolled per instance.
## The old per-bone StandardMaterial3D path (`material()`, `build_mesh()`, `_cyl()`...) stays for the Foreman's
## own body, the kind parts (crystal plates, lantern) and the Screamer's throat.
## Kits: soldier, villager, miner, labstaff, technician, sailor, dockworker, bellringer, nurse, and (UPDATE 11,
## T-192) the Soviet risen: soviet (the shinel greatcoat), soviet_tunic (the M1935 gymnastyorka), soviet_burial (from
## a field grave). `laborer` is retired (forced laborers are never zombies, v2 §0.1).

const KITS: PackedStringArray = ["soldier", "villager", "miner", "labstaff", "technician", "sailor", "dockworker", "bellringer", "nurse",
	"soviet", "soviet_tunic", "soviet_burial"]
## T-192: the Soviet risen ("the Returned"): never marked (CANON 2.2), so no Marke; their weak point is the wound that
## killed them (WOUND_SITES), their skin the frost look, their eyes milky (KIT_PALETTE).
const SOVIET_KITS: PackedStringArray = ["soviet", "soviet_tunic", "soviet_burial"]
const BUILDS: PackedStringArray = ["thin", "medium", "heavy"]
const LIMB_BONES: PackedStringArray = ["LeftUpperLeg", "RightUpperLeg", "LeftLowerLeg", "RightLowerLeg", "LeftFoot", "RightFoot",
	"LeftUpperArm", "RightUpperArm", "LeftLowerArm", "RightLowerArm", "LeftHand", "RightHand", "Neck", "Head"]

## Legacy bone names for the hitbox layout (the gameplay contract: head/neck/torso/arms/legs).
const HITBOXES: Array = [
	["head", &"head", Vector3(0.24, 0.27, 0.25), Vector3(0, 0.11, -0.01)],
	["neck", &"neck", Vector3(0.12, 0.11, 0.12), Vector3(0, 0.05, 0)],
	["chest", &"torso", Vector3(0.44, 0.34, 0.26), Vector3(0, 0.15, 0)],
	["abdomen", &"torso", Vector3(0.36, 0.26, 0.24), Vector3(0, 0.1, 0)],
	["sh_l", &"arms", Vector3(0.13, 0.32, 0.13), Vector3(0, -0.15, 0)],
	["sh_r", &"arms", Vector3(0.13, 0.32, 0.13), Vector3(0, -0.15, 0)],
	["el_l", &"arms", Vector3(0.11, 0.42, 0.11), Vector3(0, -0.2, -0.01)],
	["el_r", &"arms", Vector3(0.11, 0.42, 0.11), Vector3(0, -0.2, -0.01)],
	["thigh_l", &"legs", Vector3(0.17, 0.46, 0.17), Vector3(0, -0.22, 0)],
	["thigh_r", &"legs", Vector3(0.17, 0.46, 0.17), Vector3(0, -0.22, 0)],
	["shin_l", &"legs", Vector3(0.14, 0.52, 0.17), Vector3(0, -0.25, -0.02)],
	["shin_r", &"legs", Vector3(0.14, 0.52, 0.17), Vector3(0, -0.25, -0.02)],
]

## The Marke (UPDATE 09 section 1, T-137; docs/U09_CONTRACTS.md C1): Darkmatter's chip under the skin, the weak
## point. site -> [bone, offset on that bone, the host limb a hit counts as]. Not part of HITBOXES (that layout is
## the body contract the mesh tests check); Zombie builds the "marke" hitbox and the glint from this table.
const MARKE_SITES: Dictionary = {
	&"hand": ["RightHand", Vector3(0.0, -0.05, 0.0), &"arms"],         # between thumb and forefinger
	&"forehead": ["Head", Vector3(0.04, 0.17, -0.125), &"head"],       # above the right brow
}
const MARKE_COLOR: Color = Color(0.75, 0.49, 1.0)   # Darkmatter violet (#c07dff)

## Which site a zombie's Marke sits on, from its net_id: deterministic, so a co-op client's puppet shows the same
## site as the host's zombie without anything being sent. hand_chance of a right-hand mark, else the forehead.
static func marke_site_for(net_id: int, hand_chance: float) -> StringName:
	var h: int = posmod(net_id * 2654435761 + 97, 1000)
	return &"hand" if float(h) / 1000.0 < hand_chance else &"forehead"


## The limb a hit on the Marke continues as (armour, wounds, death clips, the headshot path).
static func marke_host_limb(site: StringName) -> StringName:
	return StringName(weak_site(site)[2])


## UPDATE 11 (T-192): the wound that killed a Soviet risen, their weak point instead of a Marke (the same hitbox
## cube, the same enemies.json marke.damage_mult and scrip_bonus, a different place, no glint). site -> [bone, offset,
## host limb]; a kit's anim.json "wound_sites" lists which it can carry (picked from net_id like the Marke's).
## Local -Z is the front of each bone.
const WOUND_SITES: Dictionary = {
	&"chest": ["Chest", Vector3(-0.075, 0.17, -0.128), &"torso"],     # a rifle round on the heart side
	&"belly": ["Spine", Vector3(0.06, 0.07, -0.118), &"torso"],       # a shell splinter in the belly
	&"throat": ["Neck", Vector3(0.025, 0.05, -0.056), &"neck"],       # a splinter in the throat
	&"temple": ["Head", Vector3(0.088, 0.13, -0.03), &"head"],        # a round at the temple
}
const WOUND_COLOR: Color = Color(0.16, 0.025, 0.03)   # frozen blood, never emissive


## The site's [bone, offset, host limb] from the Marke table or the wound table (the hand when unknown).
static func weak_site(site: StringName) -> Array:
	if MARKE_SITES.has(site):
		return MARKE_SITES[site]
	if WOUND_SITES.has(site):
		return WOUND_SITES[site]
	return MARKE_SITES[&"hand"]


static func is_wound_site(site: StringName) -> bool:
	return WOUND_SITES.has(site)


## The wound a body of `kit` carries, from its net_id (deterministic, like marke_site_for, so a co-op puppet shows the
## host's): one of the kit's anim.json "wound_sites", &"" for a kit without them.
static func wound_site_for(net_id: int, kit: String) -> StringName:
	var sites: Array = ((GLData.table("anim")["kits"] as Dictionary).get(kit, {}) as Dictionary).get("wound_sites", [])
	if sites.is_empty():
		return &""
	var h: int = posmod(net_id * 40503 + 211, 997)
	return StringName(str(sites[h % sites.size()]))


## Colour / roughness / metallic / emission per material key (vertex-baked into the kit surface).
const KEY_LOOK: Dictionary = {
	"dark": [Color(0.05, 0.03, 0.04), 1.0, 0.0, 0.0],
	"eye": [Color(0.7, 0.3, 1.0), 0.3, 0.0, 3.2],
	"teeth": [Color(0.58, 0.54, 0.4), 0.5, 0.0, 0.0],
	"leather": [Color(0.2, 0.13, 0.08), 0.6, 0.0, 0.0],
	"metal": [Color(0.3, 0.3, 0.31), 0.45, 0.7, 0.0],
	"helmet": [Color(0.27, 0.3, 0.25), 0.55, 0.45, 0.0],
	"painted_steel": [Color(0.66, 0.67, 0.6), 0.51, 0.24, 0.0],
	"rim_steel": [Color(0.53, 0.5, 0.42), 0.36, 0.84, 0.0],
	"gasket": [Color(0.09, 0.09, 0.085), 0.74, 0.0, 0.0],
	"port": [Color(0.14, 0.24, 0.29), 0.12, 0.28, 0.0],
	"wood": [Color(0.42, 0.3, 0.18), 0.85, 0.0, 0.0],
	"lens": [Color(0.9, 0.75, 0.4), 0.2, 0.0, 0.6],
	"white": [Color(0.86, 0.84, 0.8), 0.9, 0.0, 0.0],
	"patch": [Color(0.85, 0.83, 0.75), 0.9, 0.0, 0.0],
	"crystal": [Color(0.42, 0.18, 0.78), 0.1, 0.4, 1.3],
	"glove": [Color(0.1, 0.14, 0.1), 0.35, 0.0, 0.0],
	"hair": [Color(0.1, 0.08, 0.07), 0.9, 0.0, 0.0],
	"hat": [Color(0.15, 0.13, 0.11), 0.9, 0.0, 0.0],
	"navy": [Color(0.12, 0.14, 0.22), 0.9, 0.0, 0.0],
	"oilskin": [Color(0.5, 0.42, 0.2), 0.3, 0.0, 0.0],
	"rubber": [Color(0.14, 0.14, 0.15), 0.35, 0.0, 0.0],
	"knit": [Color(0.3, 0.28, 0.24), 1.0, 0.0, 0.0],
	"armband": [Color(0.08, 0.08, 0.09), 0.9, 0.0, 0.0],
	"brass": [Color(0.6, 0.5, 0.25), 0.4, 0.8, 0.0],
	"rope": [Color(0.5, 0.42, 0.28), 1.0, 0.0, 0.0],
	"stump": [Color(0.4, 0.035, 0.04), 0.22, 0.0, 0.0],
	"meat": [Color(0.2, 0.018, 0.022), 0.3, 0.0, 0.0],
	"bone": [Color(0.6, 0.52, 0.42), 0.45, 0.0, 0.0],
	"eye_white": [Color(0.74, 0.7, 0.64), 0.25, 0.0, 0.0],
	"iris": [Color(0.16, 0.12, 0.09), 0.2, 0.0, 0.0],
	"lip": [Color(0.4, 0.28, 0.3), 0.5, 0.0, 0.0],
	"nail": [Color(0.46, 0.42, 0.4), 0.4, 0.0, 0.0],
	# T-092: the named people's keys (PeopleBodies colours them per person; these are the defaults)
	"canvas": [Color(0.36, 0.33, 0.22), 0.95, 0.0, 0.0],
	"cloth3": [Color(0.22, 0.21, 0.2), 0.95, 0.0, 0.0],
	"accent": [Color(0.4, 0.15, 0.12), 0.9, 0.0, 0.0],
	"lid": [Color(0.55, 0.45, 0.4), 0.6, 0.0, 0.0],
	"brow": [Color(0.1, 0.08, 0.07), 0.9, 0.0, 0.0],
	"stitch": [Color(0.18, 0.1, 0.12), 0.9, 0.0, 0.0],
}
## Kit cloth colours [cloth, cloth2].
const KIT_CLOTH: Dictionary = {
	"soldier": [Color(0.34, 0.36, 0.29), Color(0.25, 0.26, 0.23)],
	"villager": [Color(0.36, 0.3, 0.24), Color(0.3, 0.3, 0.32)],
	"miner": [Color(0.33, 0.27, 0.2), Color(0.19, 0.17, 0.15)],
	"labstaff": [Color(0.56, 0.56, 0.52), Color(0.21, 0.21, 0.23)],
	"technician": [Color(0.38, 0.4, 0.4), Color(0.24, 0.25, 0.26)],
	"sailor": [Color(0.12, 0.14, 0.22), Color(0.15, 0.16, 0.2)],
	"dockworker": [Color(0.3, 0.28, 0.24), Color(0.22, 0.2, 0.18)],
	"bellringer": [Color(0.22, 0.19, 0.16), Color(0.17, 0.15, 0.13)],
	"nurse": [Color(0.37, 0.41, 0.52), Color(0.15, 0.17, 0.28)],
	"drowned": [Color(0.11, 0.15, 0.15), Color(0.13, 0.15, 0.14)],
	"drowned_diver": [Color(0.27, 0.25, 0.2), Color(0.2, 0.19, 0.16)],
	# T-192: the shinel's grey-brown wool, the gymnastyorka's faded khaki, the breeches a shade darker
	"soviet": [Color(0.29, 0.265, 0.225), Color(0.25, 0.235, 0.17)],
	"soviet_tunic": [Color(0.4, 0.365, 0.235), Color(0.27, 0.255, 0.18)],
	"soviet_burial": [Color(0.37, 0.34, 0.23), Color(0.25, 0.235, 0.17)],
}
## T-192: per-kit part-key looks over KEY_LOOK ([colour, roughness, metallic, emission]): the Soviet risen's eyes are
## milky, not the Nachtglas violet (they rose from FOURTH DAY, not from the crystal; CANON 2.2: never marked).
const KIT_PALETTE: Dictionary = {
	"soviet": {"eye": [Color(0.6, 0.64, 0.68), 0.35, 0.0, 0.25]},
	"soviet_tunic": {"eye": [Color(0.6, 0.64, 0.68), 0.35, 0.0, 0.25]},
	"soviet_burial": {"eye": [Color(0.55, 0.58, 0.6), 0.35, 0.0, 0.15]},
}
## T-153 (Totenhafen): kits drawn with another kit's geometry (no GLB Kit_ object of their own). The drowned are
## U-1047's ratings and the harbour's divers: the sailor's cut, waterlogged (DROWNED_PALETTE recolours the part keys).
## Not in KITS: they are tagged onto Gangers by KielholerController, never rolled from variants_by_map.
const KIT_ALIAS: Dictionary = {"drowned": "sailor", "drowned_diver": "sailor"}
const DROWNED_PALETTE: Dictionary = {
	"navy": Color(0.1, 0.14, 0.14), "cloth": Color(0.11, 0.15, 0.15), "cloth2": Color(0.13, 0.15, 0.14),
	"white": Color(0.42, 0.45, 0.4), "hat": Color(0.1, 0.13, 0.13), "leather": Color(0.12, 0.1, 0.08),
}

static var _mats: Dictionary = {}
static var _meshes: Dictionary = {}
static var _crack_round: int = -999
static var _blood: StandardMaterial3D
static var _skin_shader: Shader
static var _kit_shader: Shader
static var _globals_ready: bool = false
static var _stump: ArrayMesh


# ================================================================== materials (legacy StandardMaterial path)

static func _noise_tex(seed_v: int, freq: float, lo: Color, hi: Color, cellular: bool = false) -> NoiseTexture2D:
	var n: FastNoiseLite = FastNoiseLite.new()
	n.seed = seed_v
	n.frequency = freq
	if cellular:
		n.noise_type = FastNoiseLite.TYPE_CELLULAR
		n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
		n.fractal_type = FastNoiseLite.FRACTAL_NONE
	else:
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.fractal_octaves = 3
	var t: NoiseTexture2D = NoiseTexture2D.new()
	t.width = 128
	t.height = 128
	t.seamless = true
	t.noise = n
	var g: Gradient = Gradient.new()
	g.set_color(0, lo)
	g.set_color(1, hi)
	t.color_ramp = g
	return t


## Hairline cracks: ridged noise, only the sharpest ridges glow (amber core, violet edge).
static func _crack_tex() -> NoiseTexture2D:
	var n: FastNoiseLite = FastNoiseLite.new()
	n.seed = 911
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX
	n.frequency = 0.035
	n.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	n.fractal_octaves = 3
	var t: NoiseTexture2D = NoiseTexture2D.new()
	t.width = 128
	t.height = 128
	t.seamless = true
	t.noise = n
	var g: Gradient = Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.8, 0.88, 0.95, 1.0])
	g.colors = PackedColorArray([Color.BLACK, Color.BLACK, Color(0.45, 0.12, 0.8), Color(0.75, 0.3, 1.0), Color(1.0, 0.65, 0.3)])
	t.color_ramp = g
	return t


## Raw ridged noise (the crack density mask the shader thresholds by round).
static func _ridge_tex() -> NoiseTexture2D:
	var n: FastNoiseLite = FastNoiseLite.new()
	n.seed = 911
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX
	n.frequency = 0.035
	n.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	n.fractal_octaves = 3
	var t: NoiseTexture2D = NoiseTexture2D.new()
	t.width = 128
	t.height = 128
	t.seamless = true
	t.noise = n
	return t


## Cellular noise: the edges are the veins.
static func _vein_tex() -> NoiseTexture2D:
	var n: FastNoiseLite = FastNoiseLite.new()
	n.seed = 313
	n.frequency = 0.08
	n.noise_type = FastNoiseLite.TYPE_CELLULAR
	n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	n.fractal_type = FastNoiseLite.FRACTAL_NONE
	var t: NoiseTexture2D = NoiseTexture2D.new()
	t.width = 128
	t.height = 128
	t.seamless = true
	t.noise = n
	return t


static func _cloth(c: Color, seed_v: int, scale: float = 4.0) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_texture = _noise_tex(seed_v, 0.06, c.darkened(0.35), c.lightened(0.08))
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE * scale
	m.roughness = 0.95
	return m


static func _skin(tint: Color, crack_color: Color) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_texture = _noise_tex(77, 0.07, tint.darkened(0.38), tint.lightened(0.1))
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE * 3.0
	m.roughness = 0.68
	m.emission_enabled = true
	m.emission = crack_color
	m.emission_texture = _crack_tex()
	m.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	m.emission_energy_multiplier = 0.4
	return m


static func _plain(c: Color, rough: float = 0.8, metal: float = 0.0, emit: float = 0.0) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emit
	return m


## Legacy material for a key resolved against a kit (the Foreman, kind parts, the Screamer's throat, gibs).
static func material(variant: String, key: String) -> StandardMaterial3D:
	var cache_key: String = variant + ":" + key
	if _mats.has(cache_key):
		return _mats[cache_key]
	var m: StandardMaterial3D
	match key:
		"skin":
			if variant == "bellringer":
				m = material("_", "skin_bell")
			elif variant == "nurse":
				m = material("_", "skin_nurse")
			else:
				m = material("_", "skin_base")
		"skin_base":
			m = _skin(Color(0.55, 0.6, 0.62), Color(0.75, 0.4, 1.0))
		"skin_bell":
			m = _skin(Color(0.66, 0.64, 0.6), Color(1.0, 0.6, 0.3))
		"skin_nurse":
			m = _skin(Color(0.7, 0.68, 0.72), Color(0.75, 0.4, 1.0))
		"skin_glass":
			m = _skin(Color(0.42, 0.38, 0.52), Color(0.8, 0.4, 1.0))
			m.metallic = 0.25
			m.roughness = 0.35
		"cloth", "cloth2":
			var pair: Array = KIT_CLOTH.get(variant, KIT_CLOTH["soldier"])
			m = _cloth(pair[0] if key == "cloth" else pair[1], hash(variant + key) % 1000)
		"leather":
			m = _cloth(Color(0.2, 0.13, 0.08), 41, 5.0)
			m.roughness = 0.6
		"helmet":
			m = _cloth(Color(0.27, 0.3, 0.25), 12, 3.0)
			m.metallic = 0.45
			m.roughness = 0.55
		"wood":
			m = _cloth(Color(0.42, 0.3, 0.18), 63, 6.0)
		"white":
			m = _cloth(Color(0.86, 0.84, 0.8), 88, 3.0)
		"hair":
			m = _cloth(Color(0.1, 0.08, 0.07), 5, 8.0)
		"hat":
			m = _cloth(Color(0.15, 0.13, 0.11), 21, 4.0)
		_:
			if KEY_LOOK.has(key):
				var l: Array = KEY_LOOK[key]
				m = _plain(l[0], float(l[1]), float(l[2]), float(l[3]))
			else:
				m = _plain(Color(1, 0, 1))
	_mats[cache_key] = m
	return m


static func blood_material() -> StandardMaterial3D:
	if _blood == null:
		# the gore rework: a wound is a ragged dark hole with a wet torn rim, not a soft red disc
		_blood = StandardMaterial3D.new()
		var n: int = 48
		var img: Image = Image.create(n, n, false, Image.FORMAT_RGBA8)
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = 1943
		var lobes: Array[float] = []
		for i: int in 7:
			lobes.append(rng.randf_range(-1.0, 1.0))
		for y: int in n:
			for x: int in n:
				var v: Vector2 = Vector2(x + 0.5 - n * 0.5, y + 0.5 - n * 0.5) / (n * 0.5)
				var r: float = v.length()
				var ang: float = atan2(v.y, v.x)
				var wob: float = 0.0
				for k: int in lobes.size():
					wob += lobes[k] * sin(ang * float(k + 2) + float(k) * 1.7) / float(k + 2)
				var hole: float = 0.3 * (1.0 + 0.6 * wob)
				var rim: float = hole + 0.34 * (1.0 + 0.9 * wob)
				var c: Color = Color(0, 0, 0, 0)
				if r < hole:
					c = Color(0.045, 0.004, 0.006, 1.0)                                  # the hole: near black
				elif r < rim:
					var t: float = (r - hole) / maxf(0.01, rim - hole)
					c = Color(lerpf(0.4, 0.2, t), 0.03, 0.035, (1.0 - t * t) * (0.8 + 0.2 * rng.randf()))   # torn, wet
				img.set_pixel(x, y, c)
		_blood.albedo_texture = ImageTexture.create_from_image(img)
		_blood.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_blood.roughness = 0.14
		_blood.metallic_specular = 0.7
		_blood.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _blood


## Crack glow follows the round: the global gl_round_k = clamp(r/30, 0.1, 1) the infection shader reads, and
## the legacy skin materials' emission. Cheap: runs once per round change.
static func update_cracks(round_number: int, max_energy: float) -> void:
	if round_number == _crack_round:
		return
	_crack_round = round_number
	var k: float = clampf(float(round_number) / 30.0, 0.1, 1.0)
	ensure_globals()
	RenderingServer.global_shader_parameter_set("gl_round_k", k)
	for key: String in ["_:skin_base", "_:skin_bell", "_:skin_nurse", "_:skin_glass"]:
		if _mats.has(key):
			(_mats[key] as StandardMaterial3D).emission_energy_multiplier = k * max_energy * (1.6 if key == "_:skin_glass" else 1.0)


## Global shader parameters the infection shader reads (registered at runtime so no project.godot entry is needed).
static func ensure_globals() -> void:
	if _globals_ready:
		return
	_globals_ready = true
	# not in project.godot (shader_globals), so they exist only once this process adds them; the static flag
	# keeps the add to one call (global_shader_parameter_get_list is editor-only)
	RenderingServer.global_shader_parameter_add("gl_hum", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.5)
	RenderingServer.global_shader_parameter_add("gl_round_k", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.1)
	RenderingServer.global_shader_parameter_add("gl_night_rim", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0)   # T-337: DayCycle


# ================================================================== the Marke's glint (T-137)

static var _marke_shader: Shader
static var _marke_mesh: ArrayMesh

## One shared unshaded violet material for every Marke glint: its emission pulses with the map hum (gl_hum) between
## enemies.json marke.glow_min and glow_max and brightens with the round (gl_round_k), all on the GPU (no per-frame
## work per zombie). A tiny glass bead with a slow amber shimmer inside, like the veins.
static func marke_material() -> ShaderMaterial:
	var key: String = "shader:marke"
	if _mats.has(key):
		return _mats[key]
	ensure_globals()
	if _marke_shader == null:
		_marke_shader = Shader.new()
		_marke_shader.code = """
shader_type spatial;
render_mode unshaded, cull_back;
global uniform float gl_hum;
global uniform float gl_round_k;
uniform vec3 glint_color : source_color = vec3(0.75, 0.49, 1.0);
uniform float glow_min = 0.25;
uniform float glow_max = 1.0;
void fragment() {
	float pulse = mix(glow_min, glow_max, clamp(gl_hum, 0.0, 1.0));
	float ring = 0.6 + 0.4 * sin(TIME * 2.6 + UV.x * 6.2831);
	vec3 core = mix(glint_color, vec3(1.0, 0.8, 0.45), 0.25 * ring);   // the amber vein inside the violet
	float k = pulse * (0.6 + 0.6 * gl_round_k);
	ALBEDO = core * 0.35;
	EMISSION = core * (1.6 + 2.4 * k);
}
"""
	var mk: Dictionary = (GLData.table("enemies") as Dictionary).get("marke", {})
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = _marke_shader
	m.set_shader_parameter("glint_color", MARKE_COLOR)
	m.set_shader_parameter("glow_min", float(mk.get("glow_min", 0.25)))
	m.set_shader_parameter("glow_max", float(mk.get("glow_max", 1.0)))
	_mats[key] = m
	return m


## The glint's mesh (shared): a bead a little smaller than the hitbox, so it reads as something under the skin.
static func marke_glint_mesh() -> ArrayMesh:
	if _marke_mesh != null:
		return _marke_mesh
	var mk: Dictionary = (GLData.table("enemies") as Dictionary).get("marke", {})
	var r: float = float(mk.get("hitbox_m", 0.07)) * 0.22
	_marke_mesh = build_mesh("_", [_sph(r, Vector3.ZERO, "crystal", Vector3(1.0, 0.75, 1.0), false, 8)])
	_marke_mesh.surface_set_material(0, marke_material())
	return _marke_mesh


# ================================================================== shaders (skinned path)

const TRIPLANAR: String = """
vec3 tri(sampler2D t, vec3 p, vec3 n, float s) {
	vec3 w = abs(n); w = w / max(0.0001, w.x + w.y + w.z);
	return texture(t, p.yz * s).rgb * w.x + texture(t, p.xz * s).rgb * w.y + texture(t, p.xy * s).rgb * w.z;
}
"""

const CAST_SURFACE: String = """
uniform sampler2D cast_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cast_orm : filter_linear_mipmap, hint_default_white;
uniform bool cast_has_normal = false;
uniform bool cast_has_orm = false;
uniform float surface_detail : hint_range(0.0, 1.0) = 0.0;
uniform float decay_strength : hint_range(0.0, 1.0) = 0.0;
"""


## Bind only maps authored for this portrait. A swapped head keeps its own maps.
static func bind_cast_pbr(material: ShaderMaterial, src: Dictionary, undead: bool = false) -> void:
	if legacy_bodies or (undead and "--legacy-zombie-materials" in OS.get_cmdline_user_args()):
		return
	for key: String in ["normal", "orm"]:
		var tex := src.get(key) as Texture2D
		material.set_shader_parameter("cast_has_" + key, tex != null)
		if tex != null:
			material.set_shader_parameter("cast_" + key, tex)
	material.set_shader_parameter("surface_detail", 1.0)
	material.set_shader_parameter("decay_strength", 1.0 if undead else 0.0)


static func skin_shader() -> Shader:
	if _skin_shader != null:
		return _skin_shader
	ensure_globals()
	_skin_shader = Shader.new()
	# Avoid requesting the full-screen scattering pass on low settings or on unsupported renderers.
	var scatter := RenderingServer.get_current_rendering_method() == "forward_plus" and int(ProjectSettings.get_setting(
		"rendering/environment/subsurface_scattering/subsurface_scattering_quality", 0)) > 0
	var sss := "SSS_STRENGTH = surface_detail * mix(0.12, 0.055, decay_strength) * (1.0 - max(eye, wet)) * (1.0 - frost);" if scatter else ""
	_skin_shader.code = """
shader_type spatial;
render_mode cull_back;
global uniform float gl_hum;
global uniform float gl_round_k;
global uniform float gl_night_rim;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D ridge_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D vein_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 skin_mul = vec3(1.0);
uniform vec3 crack_color : source_color = vec3(1.0, 0.65, 0.3);
uniform vec3 crack_edge : source_color = vec3(0.75, 0.3, 1.0);
uniform vec3 vein_color : source_color = vec3(0.55, 0.2, 1.0);
uniform float crack_energy = 2.6;
uniform float vein_energy = 1.4;
uniform float hum_pulse = 0.7;
uniform float roughness = 0.68;
uniform float metallic = 0.0;
// T-091: the base body's painted maps on its UVs (albedo: skin variation around linear 0.5 x the kit's skin tone,
// alpha = where the Nachtglas starts: eyes, mouth, hands; normal OpenGL +Y; ORM). use_maps 0 = the procedural look.
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, hint_default_white;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : filter_linear_mipmap, hint_default_white;
uniform float use_maps = 0.0;
uniform float normal_depth = 0.6;
uniform float origin_bias = 0.09;
// A portrait atlas supplies the finished skin colour. The infection mask is stored in COLOR.a.
uniform bool cast_atlas = false;
// T-629: a close-up of this head (2048 x 1024 over the atlas's head panel, cast/heads/head_<id>.png). The painted face
// carries the character there, so the shared blotches, sores and socket shadows step back and let it show.
uniform bool head_map = false;
uniform sampler2D head_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable, hint_default_white;
uniform float head_relief = 0.0016;
uniform float head_overlay : hint_range(0.0, 1.0) = 0.35;
// one instance, two surfaces, one per-instance buffer: the slots are fixed so the skin and the kit shader agree
instance uniform vec4 inst_tint : source_color, instance_index(0) = vec4(1.0);
instance uniform float inst_dirt : instance_index(1) = 0.3;
instance uniform float inst_frost : instance_index(2) = 0.0;
instance uniform float inst_char : instance_index(3) = 0.0;
instance uniform float inst_fuel : instance_index(4) = 0.0;
instance uniform float inst_dissolve : instance_index(5) = 0.0;
// T-269 (ZombieWardrobe.look_params): the dead look. inst_wear: x blood (mouth, hands), y dead (sockets, veins)
instance uniform vec4 inst_wear : instance_index(10) = vec4(0.0);
instance uniform vec4 inst_skin : instance_index(11) = vec4(1.0, 1.0, 1.0, 0.0);
instance uniform vec4 inst_mottle : instance_index(12) = vec4(0.0);
// T-284 (ZombieTerror.look_vec): x eye glow, y wet sheen, z rot, w 0 purple / 1 green eyes (T-408); all 0 = the T-269 look
instance uniform vec4 inst_terror : instance_index(13) = vec4(0.0);
uniform vec3 eye_centre = vec3(0.0345, 1.7213, -0.0757);
uniform float eye_radius = 0.0175;
uniform vec3 eye_violet = vec3(0.54, 0.21, 1.0);
uniform vec3 eye_green = vec3(0.11, 1.0, 0.04);
uniform vec3 rot_color = vec3(0.023, 0.033, 0.009);
uniform vec3 stain_color = vec3(0.07, 0.004, 0.003);
uniform vec3 dead_vein_color = vec3(0.02, 0.03, 0.07);
uniform vec3 socket_color = vec3(0.023, 0.005, 0.007);
uniform float min_light = 0.0;
uniform float rim = 0.0;
uniform float rim_power = 3.0;
uniform vec3 rim_color = vec3(1.0);
varying vec3 v_pos;
varying vec3 v_nrm;
varying vec4 v_col;
varying float v_h;
""" + TRIPLANAR + CAST_SURFACE + """
#include "res://gravelight/enemies/zombie_kit_detail.gdshaderinc"
// Perturb a skinned surface from a height field in metres. Rest-space noise follows
// the pose, and the projection needs neither an atlas-specific UV nor a tangent.
vec3 skin_relief(vec3 normal, vec3 pos, float height) {
	vec3 dx = dFdx(pos);
	vec3 dy = dFdy(pos);
	vec3 u = cross(dy, normal);
	vec3 v = cross(normal, dx);
	float det = dot(dx, u);
	vec3 slope = (dFdx(height) * u + dFdy(height) * v) * sign(det) / max(abs(det), 0.000000001);
	return normalize(normal - slope * min(1.0, 0.35 * inversesqrt(max(dot(slope, slope), 0.00001))));
}
void vertex() {
	v_pos = CUSTOM1.xyz;
	v_nrm = NORMAL;
	v_col = COLOR;
	v_h = VERTEX.y;
}
void fragment() {
	vec3 nz = tri(noise_tex, v_pos, v_nrm, 3.0);
	float n = nz.r;
	vec4 alb = texture(albedo_tex, UV);
	vec3 orm = cast_atlas ? vec3(1.0, roughness, 0.0) : texture(orm_tex, UV).rgb;
	vec3 painted = alb.rgb * 1.5 * mix(0.9, 1.06, n);
	if (cast_atlas) {
		painted = alb.rgb;
		alb.a = v_col.a;
		if (cast_has_orm) { orm = texture(cast_orm, UV).rgb; }
	}
	float head = 0.0;
	float head_h = 0.0;
	float gore = 0.0;
	float lips = 0.0;
	if (head_map) {
		vec2 hu = UV / vec2(0.640625, 0.3203125);
		head = step(hu.x, 1.0) * step(hu.y, 1.0);
		vec3 close = texture(head_tex, hu).rgb;
		// the ears sit elsewhere on the atlas: they take the cheek's colour
		vec3 cheek = textureLod(head_tex, vec2(0.38, 0.5), 6.0).rgb;
		vec3 ear = cheek * clamp(dot(painted, vec3(0.333)) / 0.16, 0.45, 1.5) * 1.1;
		painted = mix(ear, close, head);
		head_h = dot(close, vec3(0.333)) * head;
		float oval = (1.0 - smoothstep(0.17, 0.22, abs(hu.x - 0.5))) * smoothstep(0.16, 0.24, hu.y);
		gore = smoothstep(0.015, 0.07, close.r - 2.1 * max(close.g, close.b)) * oval * head;
		// the infection's origin mask is a 5 cm ball round the mouth: whole, it lights the jaw and hides the painted one
		lips = smoothstep(0.7, 0.95, alb.a);
		alb.a *= head_overlay * 0.4;
	}
	float over = head_map ? head_overlay : 1.0;
	vec3 base = v_col.rgb * skin_mul * inst_tint.rgb * mix(vec3(mix(0.62, 1.1, n)), painted, use_maps);
	// T-269: dead skin. The tone, bruise-coloured blotches, dark veins under the skin (the same cells the Nachtglas
	// veins glow along), sunken sockets and mouth, blood on the mouth and the hands (the painted map's alpha).
	float ridge = tri(ridge_tex, v_pos, v_nrm, 3.0).r;
	float cell = tri(vein_tex, v_pos, v_nrm, 2.2).r;
	float mouth_hands = alb.a * use_maps;
	base *= mix(vec3(1.0), inst_skin.rgb, head_map ? 0.3 : 1.0);
	float blotch = smoothstep(0.42, 0.74, (n - 0.62) * 1.25 + ridge * 0.5) * inst_skin.a * inst_mottle.a;
	base = mix(base, inst_mottle.rgb * (0.7 + 1.4 * dot(base, vec3(0.333))), blotch * 0.75 * over);
	base = mix(base, dead_vein_color, (1.0 - smoothstep(0.0, 0.075, cell)) * 0.6 * inst_wear.y * over);
	base = mix(base, socket_color, mouth_hands * 0.62 * inst_wear.y * over);
	float bloody = mouth_hands * smoothstep(0.25, 0.75, n * 0.9 + mouth_hands * 0.35) * inst_wear.x * mix(1.0, over, 0.6);
	base = mix(base, stain_color * mix(0.7, 1.3, n), bloody * 0.9);
	float dirt = inst_dirt * (1.0 - smoothstep(0.0, 1.3, v_h)) * (0.4 + 0.6 * n);
	base = mix(base, base * vec3(0.5, 0.42, 0.38), dirt);
	// T-284: rot. Sores where the ridged noise and the cells agree: the skin goes green-black and wet there.
	float sore = smoothstep(0.55, 0.8, ridge * 0.7 + (1.0 - smoothstep(0.0, 0.2, cell)) * 0.45 + n * 0.25) * inst_terror.z * over;
	base = mix(base, rot_color * (0.6 + 0.8 * n), sore * 0.85);
	// A shallow torn edge and darker wet centre. The same mask drives the
	// indentation, ambient occlusion and gloss, even on a paint-only portrait.
	float damage = decay_strength * clamp(0.28 + 0.55 * inst_wear.y + 0.4 * inst_terror.z, 0.0, 1.0) * mix(1.0, over, 0.7);
	float cut = (1.0 - smoothstep(0.012, 0.10, cell)) * smoothstep(0.47, 0.78, ridge + (n - 0.8) * 0.8);
	float wound = damage * smoothstep(0.24, 0.77, cut);
	float scab = damage * smoothstep(0.06, 0.33, cut) - wound;
	base = mix(base, base * vec3(0.68, 0.41, 0.36), scab);
	base = mix(base, stain_color * (0.38 + 0.72 * ridge), wound);
	bloody = max(max(bloody, wound), gore);
	// the eyes: a small disc round each socket's centre in the rig's rest space (both builds and sexes share it)
	vec3 ec = vec3(abs(v_pos.x), v_pos.y, v_pos.z);
	float eye_d = length(ec - vec3(abs(eye_centre.x), eye_centre.y, eye_centre.z));
	float radius = cast_atlas ? eye_radius * 0.66 : eye_radius;
	float eye = (1.0 - smoothstep(radius * 0.45, radius, eye_d)) * step(0.001, inst_terror.x);
	float orbit = 1.0 - smoothstep(0.013, 0.039, eye_d);
	float muzzle = 1.0 - smoothstep(0.016, 0.045, length((ec - vec3(0.012, 1.64, -0.085)) * vec3(0.9, 1.3, 1.0)));
	base = mix(base, head_map ? base * 0.55 : socket_color, max(orbit, head_map ? 0.0 : muzzle) * 0.82 * step(0.001, inst_terror.x));
	base = mix(base, vec3(0.02, 0.012, 0.01), eye * 0.85);
	float up = clamp(v_nrm.y, 0.0, 1.0);
	float frost = inst_frost * smoothstep(0.35, 0.9, n * 0.55 + up * 0.55);
	base = mix(base, vec3(0.86, 0.9, 0.96), frost);
	base = mix(base, vec3(0.03, 0.02, 0.02), clamp(inst_char * smoothstep(0.15, 0.75, n + inst_char * 0.4), 0.0, 1.0));
	ALBEDO = base;
	float wet = clamp(inst_terror.y * (bloody + mouth_hands * 0.6 + lips * 0.5 + sore * 0.8) + eye, 0.0, 1.0);
	ROUGHNESS = mix(roughness, 0.2, max(inst_fuel, frost * 0.6)) * mix(1.0, orm.g / max(roughness, 0.05), use_maps) * mix(1.0, 0.34, bloody) * mix(1.0, 0.22, wet);
	SPECULAR = mix(0.5, 0.72, max(bloody, wet * 0.6));
	METALLIC = max(metallic, cast_has_orm ? orm.b : 0.0);
	if (cast_has_normal) {
		NORMAL = detail_normal(cast_normal, UV, NORMAL, VERTEX, normal_depth);
	} else if (use_maps > 0.5 && !cast_atlas) {
		NORMAL = detail_normal(normal_tex, UV, NORMAL, VERTEX, normal_depth);
	}
	if (surface_detail > 0.0) {
		// One additional filtered noise sample. Its fine grain fades into the
		// mip chain before it can sparkle on a distant face.
		float grain = texture(noise_tex, UV * 18.0).r - 0.85;
		float relief = grain * 0.00034 + ridge * 0.00038 + scab * 0.0008 - wound * 0.0016 + head_h * head_relief;
		NORMAL = skin_relief(NORMAL, VERTEX, relief * surface_detail);
		ROUGHNESS = clamp(ROUGHNESS + surface_detail * (grain * 0.32 + (ridge - 0.5) * 0.09 + dirt * 0.12 + scab * 0.15), 0.10, 0.98);
	}
	AO = mix(1.0, orm.r, use_maps) * (1.0 - 0.28 * wound);
	AO_LIGHT_AFFECT = 0.6;
	""" + sss + """
	// where the Nachtglas starts (eyes, mouth, hands): cracks open there first and the veins run thicker
	float origin = mouth_hands;
	// cracks: the ridged noise thresholded by the round (more of the body crystallises as rounds climb)
	float thr = mix(0.93, 0.74, gl_round_k) - origin_bias * origin;
	float cr = smoothstep(thr, thr + 0.03, ridge);
	float cr_edge = smoothstep(thr - 0.05, thr, ridge) * (1.0 - cr);
	// veins: cellular edges under the skin, pulsing with the map's hum
	float vein = (1.0 - smoothstep(0.0, 0.09, cell)) * 0.55 * mix(1.0, 0.45 + 0.9 * alb.a, use_maps);
	if (head_map) { vein *= 0.5; }
	float pulse = 0.35 + hum_pulse * gl_hum;
	vec3 em = crack_color * cr * crack_energy * gl_round_k + crack_edge * cr_edge * crack_energy * 0.35 * gl_round_k
		+ vein_color * vein * vein_energy * pulse * (0.35 + 0.65 * gl_round_k);
	em *= (1.0 - frost * 0.7) * (1.0 - clamp(inst_char, 0.0, 1.0) * 0.5);
	// T-284: the eyes burn in the dark: a hot core and a softer ring, breathing with the map's hum
	float eye_core = 1.0 - smoothstep(0.0, eye_radius * 0.55, eye_d);
	// (a faint halo round the socket too, so the bloom carries the eyes across a lit room at 7-10 m)
	float eye_halo = (1.0 - smoothstep(eye_radius, eye_radius * 2.4, eye_d)) * step(0.001, inst_terror.x);
	vec3 eye_col = mix(eye_violet, eye_green, inst_terror.w);
	em += eye_col * (eye_halo * 0.18 + eye * 1.0 + eye_core * 2.6) * inst_terror.x * (0.8 + 0.35 * gl_hum) * (1.0 - clamp(inst_char, 0.0, 1.0));
	if (inst_dissolve > 0.0) {
		if (n < inst_dissolve) { discard; }
		em += vec3(0.55, 0.25, 1.0) * smoothstep(inst_dissolve + 0.08, inst_dissolve, n) * 4.0;
	}
	// T-269: readable in the dark without a map light: a floor of its own colour, and a soft edge light in it
	float fres = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), rim_power);
	em += base * (vec3(min_light) + rim_color * (rim * fres));
	// T-337: the sky's rim on the silhouette at night (DayCycle sets gl_night_rim from the night table x the dark):
	// a cold edge that does not depend on the cloth being pale, so a zombie in front of a black tree still has an outline
	em += rim_color * (fres * gl_night_rim) * (base * 0.5 + vec3(0.03));
	EMISSION = em;
}
"""
	return _skin_shader


static func kit_shader() -> Shader:
	if _kit_shader != null:
		return _kit_shader
	ensure_globals()
	_kit_shader = Shader.new()
	_kit_shader.code = """
shader_type spatial;
render_mode cull_back;
global uniform float gl_hum;
global uniform float gl_night_rim;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D fabric_tex : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D leather_tex : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform float fabric_mean = 1.0;
uniform float leather_mean = 1.0;
uniform float fabric_scale = 7.0;
uniform float knit_scale = 4.0;
uniform float leather_scale = 5.0;
uniform float detail_amount = 0.0;
uniform bool zombie_pbr = false;
uniform bool cast_atlas = false;
uniform sampler2D cast_tex : source_color, filter_linear_mipmap_anisotropic, hint_default_white;
uniform sampler2D fabric_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D fabric_orm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D leather_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D leather_orm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D steel_albedo : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D steel_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D steel_orm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float steel_scale = 0.0;
uniform float steel_mean = 1.0;
uniform float steel_normal_strength = 0.0;
uniform float fabric_normal_strength = 0.0;
uniform float leather_normal_strength = 0.0;
uniform float fabric_roughness_floor = 0.7;
uniform float leather_roughness_floor = 0.4;
uniform float roughness_amount = 0.0;
uniform float ao_amount = 0.0;
// one instance, two surfaces, one per-instance buffer: the slots are fixed so the skin and the kit shader agree
instance uniform vec4 inst_tint : source_color, instance_index(0) = vec4(1.0);
instance uniform float inst_dirt : instance_index(1) = 0.3;
instance uniform float inst_frost : instance_index(2) = 0.0;
instance uniform float inst_char : instance_index(3) = 0.0;
instance uniform float inst_fuel : instance_index(4) = 0.0;
instance uniform float inst_dissolve : instance_index(5) = 0.0;
// T-269 (ZombieWardrobe.look_params): the outfit. A vertex's colour slot is in CUSTOM0.a (see fragment); rgb = the
// cloth's colour (linear), a = 1 to use it (0 keeps the baked colour: specials, the people, the squads).
instance uniform vec4 inst_cloth : instance_index(6) = vec4(0.0);
instance uniform vec4 inst_cloth2 : instance_index(7) = vec4(0.0);
instance uniform vec4 inst_accent : instance_index(8) = vec4(0.0);
instance uniform vec4 inst_pattern : instance_index(9) = vec4(0.0);   // rgb the pattern's colour, a 1 stripes / 2 check / 3 dots
instance uniform vec4 inst_wear : instance_index(10) = vec4(0.0);    // x blood stains, z their layout, w how wet the cloth is (T-629)
uniform vec3 stain_color = vec3(0.07, 0.004, 0.003);
uniform float min_light = 0.0;
uniform float rim = 0.0;
uniform float rim_power = 3.0;
uniform vec3 rim_color = vec3(1.0);
varying vec3 v_pos;
varying vec3 v_nrm;
varying vec4 v_col;
varying vec4 v_cus;
varying float v_h;
varying vec3 v_rest_nrm;
""" + TRIPLANAR + CAST_SURFACE + """
#include "res://gravelight/enemies/zombie_kit_detail.gdshaderinc"
void vertex() {
	v_pos = CUSTOM1.xyz;
	v_nrm = NORMAL;
	v_col = COLOR;
	v_cus = CUSTOM0;
#ifdef LOCAL_SUIT
	// Reserve the near field for the compressed hands and weapon, keeping
	// perspective, lighting and the visible clothing silhouette unchanged.
	vec4 eye = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	// Keep the open collar below the lower frustum plane even when a
	// climbing knee drops the pelvis or a wide FOV exposes more torso.
	float collar = smoothstep(1.06, 1.36, CUSTOM1.y);
	eye.y = mix(eye.y, min(eye.y, -1.16 * abs(eye.z / PROJECTION_MATRIX[1][1])), collar);
	POSITION = PROJECTION_MATRIX * eye;
	if (-eye.z < 0.76 && eye.z < 0.0) {
		// Preserve depth ordering between seams and the jacket underneath.
		vec4 limit = PROJECTION_MATRIX * vec4(0.0, 0.0, -0.38 + eye.z * 0.5, 1.0);
		POSITION.z = limit.z / limit.w * POSITION.w;
	}
#endif
	// (a gear piece, CUSTOM0.a >= 64, hangs on a bone: its height on the body is its rest position's)
	v_h = CUSTOM0.a > 63.5 ? CUSTOM1.y : VERTEX.y;
	// the rest-pose normal packed in CUSTOM1.w (ZombieBody.pack_rest_normal: octahedral, 12 bits a component, +1;
	// 0 = none); an exact integer in the float attribute, so the split below is exact
	v_rest_nrm = vec3(0.0);
	if (CUSTOM1.w > 0.5) {
		float q = CUSTOM1.w - 1.0;
		float hi = floor(q / 4096.0);
		vec2 e = vec2(hi, q - hi * 4096.0) / 4095.0 * 2.0 - 1.0;
		vec3 rn = vec3(e, 1.0 - abs(e.x) - abs(e.y));
		float t = max(-rn.z, 0.0);
		rn.xy += mix(vec2(t), vec2(-t), step(vec2(0.0), rn.xy));
		v_rest_nrm = normalize(rn);
	}
}
void fragment() {
#ifdef LOCAL_SUIT
	// Keep the eye clear through abrupt stance and animation changes.
	if (-VERTEX.z < 0.06) { discard; }
#endif
	float n = tri(noise_tex, v_pos, v_nrm, 4.0).r;
	float emit = v_cus.b;
	// CUSTOM0.a = detail class + 8 x colour slot (+ 64 on a gear piece). T-269: a slotted vertex (1 the kit's main
	// cloth, 2 its second, 3 the accent) takes the instance's colour for that slot times its baked AO (COLOR.a)
	float code = floor(v_cus.a + 0.5);
	code -= 64.0 * step(63.5, code);
	float slot = floor(code / 8.0);
	float cls = code - slot * 8.0;
	if (cast_atlas && slot > 0.5 && v_pos.y < 1.0) { slot = 2.0; }
	vec3 colour = v_col.rgb;
	if (slot > 0.5) {
		vec4 sc = slot < 1.5 ? inst_cloth : (slot < 2.5 ? inst_cloth2 : inst_accent);
		vec3 c = sc.rgb;
		if (slot < 1.5 && inst_pattern.a > 0.5) {
			// stripes / check / dots on the rest position (fixed to the cloth); they fade to their mean where a
			// band is under a pixel wide
			float k;
			float freq;
			if (inst_pattern.a < 1.5) {
				freq = 15.0;
				k = smoothstep(0.22, 0.28, abs(fract(v_pos.y * freq) - 0.5));
			} else if (inst_pattern.a < 2.5) {
				freq = 10.0;
				k = 0.5 * (smoothstep(0.2, 0.3, abs(fract(v_pos.x * freq) - 0.5)) + smoothstep(0.2, 0.3, abs(fract(v_pos.y * freq) - 0.5)));
			} else {
				freq = 12.0;
				k = 1.0 - smoothstep(0.17, 0.25, length(fract(vec2(v_pos.x + v_pos.z * 0.7, v_pos.y) * freq) - 0.5));
			}
			float aa = clamp(1.5 - 2.5 * freq * max(fwidth(v_pos.x), fwidth(v_pos.y)), 0.0, 1.0);
			c = mix(c, inst_pattern.rgb, mix(inst_pattern.a < 2.5 ? 0.5 : 0.2, k, aa));
		}
		colour = mix(colour, c * v_col.a, sc.a);
	}
	vec3 base = colour * mix(0.7, 1.08, n);
	if (cast_atlas) {
		// Keep the painted seams, folds and wear under an outfit dye. Plain kit keeps its atlas colours.
		vec3 paint = texture(cast_tex, UV).rgb;
		// T-629: some coats were painted on a living man. On the dead, the bare throat and hands lose the blood in them.
		float bare = decay_strength * (1.0 - step(0.01, v_col.a)) * max(smoothstep(1.40, 1.46, v_pos.y) * (1.0 - smoothstep(0.085, 0.11, abs(v_pos.x))),
			smoothstep(0.21, 0.24, abs(v_pos.x)) * (1.0 - smoothstep(0.90, 0.95, v_pos.y)));
		bare *= smoothstep(0.25, 0.55, (paint.r - paint.b) / max(paint.r, 0.01));
		paint = mix(paint, dot(paint, vec3(0.2126, 0.7152, 0.0722)) * vec3(1.02, 0.95, 0.84), bare * 0.8);
		float value = clamp(dot(paint, vec3(0.2126, 0.7152, 0.0722)) / 0.18, 0.1, 3.5);
		base = mix(paint, colour * value, v_col.a);
		// Portrait eyes use a broad socket vertex mask with a small luminous core.
		if (emit > 0.0 && v_pos.y > 1.68) {
			vec2 eye = vec2(abs(v_pos.x) - 0.034, (v_pos.y - 1.724) * 1.45);
			emit *= 1.0 - smoothstep(0.006, 0.016, length(eye));
		}
	}
	// T-091: tiling detail by class: 1 wool, 2 knit, 5 canvas -> the fabric weave; 3 leather, 4 rubber
	// -> the leather grain (rubber flattened); triplanar on the rest position, centred on its mean so the vertex
	// colour stays the colour
	float material_roughness = v_cus.r;
	float cloth_ao = 1.0;
	float material_metal = v_cus.g;
	// Class 6 is weathered headgear. Sample only on those fragments, anchored to the head's rest pose.
	if (cls > 5.5 && steel_scale > 0.0) {
		vec3 weights = pow(abs(v_rest_nrm), vec3(4.0));
		weights /= max(0.00001, weights.x + weights.y + weights.z);
		vec3 paint = tri(steel_albedo, v_pos, weights, steel_scale);
		vec3 orm = tri_detail_orm(steel_orm, v_pos, weights, steel_scale);
		float l = dot(paint, vec3(0.2126, 0.7152, 0.0722)) / max(steel_mean, 0.001);
		// Keep field paint and bare rolled edges distinct. Duller patches expose the warm oxide colour.
		float oxide = smoothstep(0.62, 0.82, orm.g) * (1.0 - orm.b) * smoothstep(0.03, 0.13, paint.r - paint.b);
		base = mix(base * mix(1.0, clamp(l, 0.38, 1.55), 0.54), paint, 0.52 * oxide);
		cloth_ao = mix(1.0, orm.r, ao_amount);
		material_roughness = clamp(material_roughness + (orm.g - 0.55) * roughness_amount, 0.22, 0.95);
		material_metal = mix(material_metal, orm.b, 0.5) * (1.0 - oxide);
		NORMAL = tri_detail_normal(steel_normal, v_pos, weights, NORMAL, VERTEX, steel_scale, steel_normal_strength);
	} else if (cls > 0.5 && cls < 5.5) {
		bool leathery = cls > 2.5 && cls < 4.5;
		float sc = cls > 1.5 && cls < 2.5 ? knit_scale : (leathery ? leather_scale : fabric_scale);
		vec3 weights = v_nrm;
		if (zombie_pbr) {
			// Keep colour, roughness and normals on the same stable rest-space projections. The weights come from
			// the rest-pose normal: smooth across faces and fixed to the body under skinning (the skinned NORMAL
			// would make the blend swim as a limb turns). A mesh without one falls back to the rest position's
			// face normal (stable, but it facets on curved low-poly cloth).
			if (dot(v_rest_nrm, v_rest_nrm) > 0.25) {
				weights = pow(abs(normalize(v_rest_nrm)), vec3(4.0));
			} else {
				weights = pow(abs(cross(dFdx(v_pos), dFdy(v_pos))), vec3(2.0));
			}
			float weight_sum = weights.x + weights.y + weights.z;
			weights = weight_sum > 0.0000000000000001 ? weights / weight_sum : vec3(0.0, 0.0, 1.0);
		}
		vec3 t = leathery ? tri(leather_tex, v_pos, weights, sc) : tri(fabric_tex, v_pos, weights, sc);
		float l = dot(t, vec3(0.333)) / max(leathery ? leather_mean : fabric_mean, 0.05);
		float amt = cls > 3.5 && cls < 4.5 ? 0.25 : detail_amount;
		base *= mix(1.0, clamp(l, 0.3, 1.8), amt);
		if (zombie_pbr) {
			vec3 orm = leathery ? tri_detail_orm(leather_orm, v_pos, weights, sc) : tri_detail_orm(fabric_orm, v_pos, weights, sc);
			float floor_r = leathery ? leather_roughness_floor : fabric_roughness_floor;
			material_roughness = mix(material_roughness, clamp(orm.g, floor_r, 1.0), roughness_amount);
			cloth_ao = mix(1.0, orm.r, ao_amount);
			NORMAL = leathery ? tri_detail_normal(leather_normal, v_pos, weights, NORMAL, VERTEX, sc, leather_normal_strength)
				: tri_detail_normal(fabric_normal, v_pos, weights, NORMAL, VERTEX, sc, fabric_normal_strength);
		}
	}
	if (cast_has_normal) {
		NORMAL = detail_normal(cast_normal, UV, NORMAL, VERTEX, 0.8);
	}
	if (cast_has_orm) {
		vec3 map = texture(cast_orm, UV).rgb;
		cloth_ao *= map.r;
		material_roughness = mix(material_roughness, map.g, 0.85);
		material_metal = map.b;
	}
	if (emit < 0.01) { base *= inst_tint.rgb; }
	float dirt = inst_dirt * (1.0 - smoothstep(0.0, 1.3, v_h)) * (0.4 + 0.6 * n) * (1.0 - step(0.01, emit));
	base = mix(base, base * vec3(0.5, 0.45, 0.4), dirt);
	float wear = decay_strength * (1.0 - step(0.01, emit)) * (1.0 - material_metal);
	float fray = wear * smoothstep(0.92, 1.0, n) * (0.20 + 0.45 * inst_wear.x);
	base = mix(base, base * vec3(1.14, 1.10, 1.03) + vec3(0.012), fray);
	material_roughness = clamp(material_roughness + fray * 0.17 + dirt * surface_detail * 0.11, 0.04, 1.0);
	// T-269: dried blood on the clothes, thickest down the chest; the layout differs per zombie (inst_wear.z)
	if (inst_wear.x > 0.0 && emit < 0.01) {
		float ph = inst_wear.z * 6.2831;
		float blob = sin(v_pos.x * 8.0 + ph) * sin(v_pos.y * 6.0 + ph * 1.7) + 0.6 * sin(v_pos.z * 9.0 - ph + v_pos.y * 4.0);
		float chest = 1.0 - smoothstep(0.0, 0.45, abs(v_pos.y - 1.25));
		float thr = 1.22 - 0.6 * inst_wear.x;
		float st = smoothstep(thr, thr + 0.07, 0.5 + 0.42 * blob + (n - 0.86) * 0.45 + 0.3 * chest);
		base = mix(base, stain_color * mix(0.7, 1.2, n), st * 0.88);
		material_roughness = mix(material_roughness, 0.24, st * 0.8);
	}
	// T-629: they came up out of wet ground. Soaked cloth is darker and takes a low shine: the hems and the legs most,
	// then the shoulders the rain falls on, in patches. 0 on everyone who is not one of the dead.
	if (inst_wear.w > 0.0) {
		float soak = (1.0 - smoothstep(0.15, 1.05, v_h)) * 0.8 + clamp(v_nrm.y, 0.0, 1.0) * 0.45 + (n - 0.84) * 1.6 + 0.12;
		float damp = inst_wear.w * smoothstep(0.15, 0.6, soak) * (1.0 - step(0.01, emit)) * (1.0 - material_metal);
		base *= mix(1.0, 0.66, damp);
		material_roughness = mix(material_roughness, 0.3, damp * 0.75);
	}
	float up = clamp(v_nrm.y, 0.0, 1.0);
	// (T-269: a gear piece's metal takes no rime: a helmet is on this shader now and was not frosted before)
	float frost = inst_frost * smoothstep(0.35, 0.9, n * 0.55 + up * 0.55) * (1.0 - step(0.01, emit)) * (1.0 - step(63.5, v_cus.a) * step(0.2, v_cus.g));
	base = mix(base, vec3(0.86, 0.9, 0.96), frost);
	base = mix(base, vec3(0.03, 0.02, 0.02), clamp(inst_char * smoothstep(0.15, 0.75, n + inst_char * 0.4), 0.0, 1.0) * (1.0 - step(0.01, emit)));
	ALBEDO = base;
	ROUGHNESS = mix(material_roughness, 0.2, max(inst_fuel, frost * 0.6));
	AO = cloth_ao;
	METALLIC = material_metal;
	vec3 em = v_col.rgb * emit * (1.0 + 0.35 * gl_hum * step(2.0, emit));
	if (inst_dissolve > 0.0) {
		if (n < inst_dissolve) { discard; }
		em += vec3(0.55, 0.25, 1.0) * smoothstep(inst_dissolve + 0.08, inst_dissolve, n) * 4.0;
	}
	// T-269: readable in the dark without a map light: a floor of its own colour, and a soft edge light in it
	float fres = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), rim_power);
	em += base * (vec3(min_light) + rim_color * (rim * fres));
	// T-337: the sky's rim on the silhouette at night (DayCycle sets gl_night_rim from the night table x the dark):
	// a cold edge that does not depend on the cloth being pale, so a zombie in front of a black tree still has an outline
	em += rim_color * (fres * gl_night_rim) * (base * 0.5 + vec3(0.03));
	EMISSION = em;
}
"""
	return _kit_shader


## The shared skin material (one per look: base, bellringer amber, nurse pale, glasshide glassy).
static func skin_material(look: String = "base") -> ShaderMaterial:
	var key: String = ("legacy:" if legacy_bodies else "") + "shader:skin:" + look
	if _mats.has(key):
		return _mats[key]
	var inf: Dictionary = GLData.table("anim")["infection"]
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = skin_shader()
	m.set_shader_parameter("noise_tex", _noise_tex(77, 0.07, Color(0.62, 0.62, 0.62), Color(1.1, 1.1, 1.1)))
	m.set_shader_parameter("ridge_tex", _ridge_tex())
	m.set_shader_parameter("vein_tex", _vein_tex())
	m.set_shader_parameter("crack_energy", float(inf.get("crack_energy", 2.6)))
	m.set_shader_parameter("vein_energy", float(inf.get("vein_energy", 1.4)))
	m.set_shader_parameter("hum_pulse", float(inf.get("hum_pulse", 0.7)))
	match look:
		"bell":
			m.set_shader_parameter("crack_color", Color(1.0, 0.6, 0.3))
			m.set_shader_parameter("crack_edge", Color(1.0, 0.75, 0.4))
			m.set_shader_parameter("vein_color", Color(1.0, 0.5, 0.2))
		"glass":
			m.set_shader_parameter("skin_mul", Vector3(0.75, 0.65, 0.85))
			m.set_shader_parameter("metallic", 0.25)
			m.set_shader_parameter("roughness", 0.35)
			m.set_shader_parameter("crack_energy", float(inf.get("crack_energy_glass", 4.2)))
		"frost":
			# T-192: the Soviet risen, frost-white: cold blue-grey veins that barely pulse, faint pale cracks, no violet
			# (anim.json infection.frost_look)
			var fr: Dictionary = inf.get("frost_look", {})
			var sm: Array = fr.get("skin_mul", [0.96, 1.0, 1.07])
			m.set_shader_parameter("skin_mul", Vector3(float(sm[0]), float(sm[1]), float(sm[2])))
			m.set_shader_parameter("vein_color", Color(0.24, 0.3, 0.42))
			m.set_shader_parameter("crack_color", Color(0.62, 0.74, 0.88))
			m.set_shader_parameter("crack_edge", Color(0.5, 0.58, 0.72))
			m.set_shader_parameter("vein_energy", float(fr.get("vein_energy", 0.12)))
			m.set_shader_parameter("crack_energy", float(fr.get("crack_energy", 0.3)))
			m.set_shader_parameter("hum_pulse", float(fr.get("hum_pulse", 0.1)))
			m.set_shader_parameter("roughness", float(fr.get("roughness", 0.5)))
		"living":
			# the people builder's living humans (no Nachtglas: no cracks, no veins)
			m.set_shader_parameter("crack_energy", 0.0)
			m.set_shader_parameter("vein_energy", 0.0)
			m.set_shader_parameter("roughness", 0.55)
	# T-091: the painted maps of the base bodies (all six share one UV layout)
	var set_name: String = "living" if look == "living" else "zombie"
	var tex: Dictionary = (char_cfg().get("textures", {}) as Dictionary).get(set_name, {})
	var dir: String = str(char_cfg().get("zombie_dir", "res://assets/ours/characters/zombie_base"))
	if set_name == "living":
		dir = dir.get_base_dir().path_join("human_base")
	var alb: String = dir.path_join(str(tex.get("albedo", "")))
	if not legacy_bodies and not tex.is_empty() and ResourceLoader.exists(alb):
		m.set_shader_parameter("albedo_tex", load(alb))
		m.set_shader_parameter("normal_tex", load(dir.path_join(str(tex.get("normal", "")))))
		m.set_shader_parameter("orm_tex", load(dir.path_join(str(tex.get("orm", "")))))
		m.set_shader_parameter("use_maps", 1.0)
	if look != "living":
		if not legacy_bodies and not "--legacy-zombie-materials" in OS.get_cmdline_user_args():
			m.set_shader_parameter("surface_detail", 1.0)
			m.set_shader_parameter("decay_strength", 1.0)
		_look_uniforms(m)
		ZombieTerror.apply_material(m)   # T-284: the eye centres and colours (inst_terror 0 leaves the look as it was)
	_mats[key] = m
	return m


## T-269: the readability terms and the wear colours of the two zombie materials (zombie_wardrobe.json light / wear).
static func _look_uniforms(m: ShaderMaterial) -> void:
	if legacy_bodies or not ZombieWardrobe.enabled():
		return
	var c: Dictionary = ZombieWardrobe.cfg()
	var wear: Dictionary = c.get("wear", {})
	for pair: Array in [["stain_color", "stain_color"], ["dead_vein_color", "vein_color"], ["socket_color", "socket_color"]]:
		if wear.has(pair[1]) and Color.html_is_valid(str(wear[pair[1]])):
			var col: Color = Color.html(str(wear[pair[1]])).srgb_to_linear()
			m.set_shader_parameter(str(pair[0]), Vector3(col.r, col.g, col.b))
	if ZombieWardrobe.rim_enabled():
		var li: Dictionary = c.get("light", {})
		# the values are for an exposure of 1 (Map 0): a map graded at 1.7 would show the floor 1.7 times as bright
		# and the figures would glow, so both terms are divided by the map's exposure (data/look/<map>.json)
		var expo: float = maxf(1.0, float(LookGrade.data(String(GameState.map_id)).get("exposure", 1.0)))
		m.set_shader_parameter("min_light", float(li.get("min_light", 0.0)) / expo)
		m.set_shader_parameter("rim", float(li.get("rim", 0.0)) / expo)
		m.set_shader_parameter("rim_power", float(li.get("rim_power", 3.0)))
		var rc: Color = Color.html(str(li.get("rim_color", "#ffffff"))).srgb_to_linear()
		m.set_shader_parameter("rim_color", Vector3(rc.r, rc.g, rc.b))


## Fabric and leather detail for the kit shader (the CC0 library's wool and leather sets, T-088).
const FABRIC_TEX: String = "res://assets/third_party/ambientcg/fabric-031/textures/Fabric031_albedo.png"
const LEATHER_TEX: String = "res://assets/third_party/ambientcg/leather-014/textures/Leather014_albedo.png"


static func kit_material(zombie_detail: bool = false) -> ShaderMaterial:
	var mkey: String = ("legacy:" if legacy_bodies else "") + ("shader:kit_zombie" if zombie_detail else "shader:kit")
	if _mats.has(mkey):
		return _mats[mkey]
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = kit_shader()
	m.set_shader_parameter("zombie_pbr", false)
	m.set_shader_parameter("noise_tex", _noise_tex(31, 0.06, Color(0.65, 0.65, 0.65), Color(1.08, 1.08, 1.08)))
	for pair: Array in [["fabric", FABRIC_TEX], ["leather", LEATHER_TEX]]:
		if not legacy_bodies and ResourceLoader.exists(str(pair[1])):
			var t: Texture2D = load(str(pair[1])) as Texture2D
			m.set_shader_parameter(str(pair[0]) + "_tex", t)
			m.set_shader_parameter(str(pair[0]) + "_mean", _linear_mean(t))
			m.set_shader_parameter("detail_amount", 0.55)
	if zombie_detail and not legacy_bodies and not "--legacy-zombie-materials" in OS.get_cmdline_user_args():
		bind_fabric_pbr(m)
		_bind_steel_pbr(m)
		m.set_shader_parameter("decay_strength", 1.0)
	if zombie_detail:
		_look_uniforms(m)
	_mats[mkey] = m
	return m


static func _bind_steel_pbr(m: ShaderMaterial) -> void:
	var data: Dictionary = GLData.load_json("res://data/gravelight/zombie_materials.json")
	if not bool(data.get("enabled", false)):
		return
	var steel: Dictionary = data["steel"]
	for key: String in ["albedo", "normal", "orm"]:
		var tex := load(str(steel[key])) as Texture2D
		m.set_shader_parameter("steel_" + key, tex)
		if key == "albedo":
			m.set_shader_parameter("steel_mean", _linear_mean(tex))
	m.set_shader_parameter("steel_scale", float(steel["scale"]))
	m.set_shader_parameter("steel_normal_strength", float(steel["normal_strength"]))


## Also usable on a living portrait's private kit without applying undead effects.
static func bind_fabric_pbr(m: ShaderMaterial) -> void:
	if legacy_bodies:
		return
	var detail: Dictionary = GLData.load_json("res://data/gravelight/zombie_materials.json")
	if not bool(detail.get("enabled", false)):
		return
	for kind: String in ["fabric", "leather"]:
		var settings: Dictionary = detail[kind]
		for map: String in ["normal", "orm"]:
			m.set_shader_parameter(kind + "_" + map, load(str(settings[map])))
		for value: String in ["normal_strength", "roughness_floor", "scale"]:
			m.set_shader_parameter(kind + "_" + value, float(settings[value]))
	m.set_shader_parameter("roughness_amount", float(detail["roughness_amount"]))
	m.set_shader_parameter("ao_amount", float(detail["ao_amount"]))
	m.set_shader_parameter("zombie_pbr", true)
	m.set_shader_parameter("surface_detail", 1.0)


## Mean linear luminance of a texture (so a detail map multiplies around 1.0).
static func _linear_mean(t: Texture2D) -> float:
	var img: Image = t.get_image()
	if img == null:
		return 1.0
	img = img.duplicate() as Image
	if img.is_compressed():
		img.decompress()
	img.resize(16, 16, Image.INTERPOLATE_BILINEAR)
	var sum: float = 0.0
	for y: int in 16:
		for x: int in 16:
			var c: Color = img.get_pixel(x, y).srgb_to_linear()
			sum += (c.r + c.g + c.b) / 3.0
	return maxf(0.05, sum / 256.0)


## Builds the kits a map uses up front (avoids a hitch on first spawn).
static func warm_up(kits: PackedStringArray = KITS) -> void:
	# T-269: the materials outlive a map (static cache); their light terms follow the map being loaded
	for mk: String in _mats.keys():
		if mk.contains("shader:skin:") and not mk.ends_with(":living") or mk.ends_with("shader:kit_zombie"):
			_look_uniforms(_mats[mk] as ShaderMaterial)
	var kit_rows: Dictionary = GLData.table("anim")["kits"]
	for k: String in kits:
		for b: String in BUILDS:
			build_skinned(k, b, false)
			warm_pieces(k, b, false)
			LoadPump.tick(&"zombie kit")   # T-580: this adds no node, so the loading card is told between bodies
		build_skinned(k, "thin", true)
		warm_pieces(k, "thin", true)
		LoadPump.tick(&"zombie kit")
		# a kit that spawns women spawns them in every build of its row (Zombie._apply_variant): the villager's,
		# the lab staff's and the dock worker's medium and heavy women were first built in the tick that spawned
		# one (20 ms each in the middle of a round; two in one spawn tick made a 42 ms frame)
		var row: Dictionary = kit_rows.get(k, {})
		if float(row.get("female", 0.0)) > 0.0:
			for fb: Variant in row.get("builds", []):
				build_skinned(k, str(fb), true)
				warm_pieces(k, str(fb), true)
				LoadPump.tick(&"zombie kit")
	skin_material("base")
	skin_material("glass")
	kit_material()
	material("_", "skin_glass")
	material("_", "crystal")
	blood_material()
	stump_mesh()
	LoadPump.tick(&"zombie materials")
	ZombieClips.library()
	LoadPump.tick(&"zombie clips")


# ================================================================== GLB bodies (T-091, docs/CHARACTER_PIPELINE.md)

const CHARACTERS_JSON: String = "res://data/gravelight/art/characters.json"
static var _char_cfg: Dictionary = {}
## Tools only (shots_zombie_anim's before / after lineup): build the pre-T-091 procedural bodies and plain skin.
static var legacy_bodies: bool = false
static var _base: Dictionary = {}      # "m_medium" / "living:f_thin" -> {object name: arrays (bones remapped to the rig)}

## Detail class per part key for the kit shader's tiling fabric (CUSTOM0.a): 0 none, 1 wool, 2 knit, 3 leather,
## 4 rubber / oilskin, 5 canvas / linen, 6 weathered steel.
const DETAIL: Dictionary = {"cloth": 1, "cloth2": 1, "navy": 1, "hat": 1, "armband": 1, "knit": 2, "leather": 3,
	"glove": 4, "rubber": 4, "oilskin": 4, "gasket": 4, "white": 5, "patch": 5, "rope": 5,
	"helmet": 6, "painted_steel": 6, "rim_steel": 6}


static func char_cfg() -> Dictionary:
	if _char_cfg.is_empty():
		_char_cfg = GLData.load_json(CHARACTERS_JSON)
		# bench A/B switches (docs/gravelight/PERFORMANCE.md, T-091): `-- --legacy-bodies` runs the pre-T-091
		# procedural bodies, `-- --body-lod=auto|none` overrides characters.json lod.mode
		for a: String in OS.get_cmdline_user_args():
			if a == "--legacy-bodies":
				legacy_bodies = true
			elif a.begins_with("--body-lod="):
				(_char_cfg["lod"] as Dictionary)["mode"] = a.substr(11)
	return _char_cfg


## res:// path of a base body GLB (zombie or living).
static func body_path(build: String, female: bool, living: bool = false) -> String:
	var c: Dictionary = char_cfg()
	var dir: String = str(c.get("zombie_dir", "res://assets/ours/characters/zombie_base"))
	if living:
		dir = dir.get_base_dir().path_join("human_base")
	return dir.path_join(str(c.get("living_file" if living else "zombie_file", "")) % ["f" if female else "m", build])


## A living human (the people builder's entry point, docs/CHARACTER_PIPELINE.md): the human_base GLB for the
## build / sex, dressed in `kit` ("" = none; any ZombieBody.KITS kit fits every body), skin `tone` (linear), the
## living skin set (no Nachtglas, plain eyes). Same two-surface layout, rig and LODs as a zombie, so ZombieRig,
## ZombieClips and BoneAttachment3D gear work unchanged. Cached per kit / build / sex / tone.
static func build_living(kit: String, build: String = "medium", female: bool = false, tone: Color = Color(0.62, 0.5, 0.44)) -> ArrayMesh:
	var key: String = "living:%s:%s" % [_cache_key(kit, build, female), tone.to_html()]
	if _meshes.has(key):
		return _meshes[key]
	var base: Dictionary = base_parts(build, female, true)
	if not base.has("Body"):
		return build_skinned(kit if kit != "" else "villager", build, female)
	var mesh: ArrayMesh = _merge_glb(base, kit, female, true, Color(tone.r, tone.g, tone.b, 1.0))
	_meshes[key] = mesh
	return mesh


## T-142 (the relief squads): a body in `kit`'s clothes recoloured by `palette` (part key -> linear Color: cloth,
## cloth2, hair, leather...), living (the human_base GLB, the living skin, plain eyes, skin `tone`) or risen (the zombie
## base GLB, the kit's dead skin and the violet eyes). Same layout, rig and LODs as every body. Cached per argument set.
static func build_dressed(kit: String, build: String, female: bool, tone: Color, palette: Dictionary, living: bool = true) -> ArrayMesh:
	var key: String = _dressed_key(kit, build, female, tone, palette, living)
	if _meshes.has(key):
		return _meshes[key]
	var ahead: ArrayMesh = _take_dressed(key)   # (merged by a worker: request_dressed)
	if ahead != null:
		_meshes[key] = ahead
		return ahead
	var base: Dictionary = base_parts(build, female, living)
	if not base.has("Body"):
		return build_living(kit, build, female, tone) if living else build_skinned(kit, build, female)
	var mesh: ArrayMesh = _merge_glb(base, kit, female, living, Color(tone.r, tone.g, tone.b, 1.0) if living else Color(0, 0, 0, 0), palette)
	_meshes[key] = mesh
	return mesh


static func _dressed_key(kit: String, build: String, female: bool, tone: Color, palette: Dictionary, living: bool) -> String:
	var pk: PackedStringArray = []
	for k: Variant in palette.keys():
		pk.append("%s=%s" % [str(k), (palette[k] as Color).to_html()])
	pk.sort()
	return "dressed:%s:%s:%s:%s" % [("living" if living else "risen"), _cache_key(kit, build, female), tone.to_html(), ",".join(pk)]


# ------------------------------------------------------------------ dressed bodies, merged ahead of time
# A relief squad's soldiers are dressed per soldier (a rolled tone and palette), so their bodies cannot be built at
# map load; each merge is 20 ms of script loops and LOD generation. A squad of three to six arriving merged all of
# its bodies in one tick (60-120 ms), and every soldier that died merged its risen body in the tick it got up.
# request_dressed has a worker thread do the merge; build_dressed takes the result when it is in and merges on the
# spot when it is not (as before). The mesh is the same either way (_merge_glb). Off with piece_warm and in the
# browser build.
static var _dressed_lock: Mutex = Mutex.new()
static var _dressed_done: Dictionary = {}    # key -> ImporterMesh, written by the worker under the lock
static var _dressed_tasks: Dictionary = {}   # key -> WorkerThreadPool task id (until its mesh is taken)


## Asks for build_dressed's mesh ahead of time. Everything the merge reads from shared tables is made on the calling
## thread first (the body's parts, the two materials); the worker then only reads.
static func request_dressed(kit: String, build: String, female: bool, tone: Color, palette: Dictionary, living: bool = true) -> void:
	if not piece_warm or legacy_bodies or OS.has_feature("web"):
		return
	var key: String = _dressed_key(kit, build, female, tone, palette, living)
	if _meshes.has(key) or _dressed_tasks.has(key):
		return
	var base: Dictionary = base_parts(build, female, living)
	if not base.has("Body"):
		return
	char_cfg()
	ZombieWardrobe.cfg()
	skin_material("living" if living else _skin_look(kit))
	kit_material(not living)
	_dressed_tasks[key] = WorkerThreadPool.add_task(_dressed_job.bind(key, base, kit, female, living, tone, palette.duplicate(true)), true, "dressed body")


static func _dressed_job(key: String, base: Dictionary, kit: String, female: bool, living: bool, tone: Color, palette: Dictionary) -> void:
	var source := _assemble_glb(base, kit, female, living, Color(tone.r, tone.g, tone.b, 1.0) if living else Color(0, 0, 0, 0), palette)
	_dressed_lock.lock()
	_dressed_done[key] = source
	_dressed_lock.unlock()


## True when build_dressed would not merge on the calling thread now (cached, or a worker's merge is in).
static func dressed_ready(kit: String, build: String, female: bool, tone: Color, palette: Dictionary, living: bool = true) -> bool:
	var key: String = _dressed_key(kit, build, female, tone, palette, living)
	if _meshes.has(key):
		return true
	return _dressed_tasks.has(key) and WorkerThreadPool.is_task_completed(int(_dressed_tasks[key]))


## The mesh a worker merged for `key`, or null (none asked for, or not finished: the caller merges on the spot and
## the worker's copy is dropped when it arrives).
static func _take_dressed(key: String) -> ArrayMesh:
	if not _dressed_tasks.has(key):
		return null
	var id: int = int(_dressed_tasks[key])
	if not WorkerThreadPool.is_task_completed(id):
		return null
	WorkerThreadPool.wait_for_task_completion(id)
	_dressed_tasks.erase(key)
	_dressed_lock.lock()
	var source := _dressed_done.get(key) as ImporterMesh
	_dressed_done.erase(key)
	_dressed_lock.unlock()
	return _commit_body(source) if source != null else null


## Every mesh object of a body GLB as surface arrays, the skin's bind indices remapped to ZombieRig bone indices
## (the GLB's joints carry the rig's bone names; the bind order is the exporter's). Cached; {} when the GLB is absent.
static func base_parts(build: String, female: bool, living: bool = false) -> Dictionary:
	var key: String = ("living:" if living else "") + ("f_" if female else "m_") + build
	if _base.has(key):
		return _base[key]
	var out: Dictionary = {}
	var path: String = body_path(build, female, living)
	if ResourceLoader.exists(path):
		var ps: PackedScene = load(path) as PackedScene
		if ps != null:
			var root: Node = ps.instantiate()
			for n: Node in root.find_children("*", "MeshInstance3D", true, false):
				var mi: MeshInstance3D = n as MeshInstance3D
				var am: ArrayMesh = mi.mesh as ArrayMesh
				if am == null or am.get_surface_count() == 0:
					continue
				var arrays: Array = am.surface_get_arrays(0)
				_remap_binds(arrays, mi.skin)
				out[String(mi.name)] = arrays
			root.free()
	_base[key] = out
	return out


static func _remap_binds(arrays: Array, skin: Skin) -> void:
	if skin == null or arrays[Mesh.ARRAY_BONES] == null:
		return
	var map: PackedInt32Array = []
	for i: int in skin.get_bind_count():
		map.append(maxi(0, ZombieRig.bone_index(String(skin.get_bind_name(i)))))
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	for i: int in bones.size():
		bones[i] = map[bones[i]] if bones[i] < map.size() else 0
	arrays[Mesh.ARRAY_BONES] = bones


static func part_keys() -> Array:
	return char_cfg().get("part_keys", [])


## Bit of a kit in a body vertex's coverage mask (characters.json kit_order).
static func kit_bit(kit: String) -> int:
	var i: int = (char_cfg().get("kit_order", []) as Array).find(kit)
	return 0 if i < 0 else 1 << i


## The coverage mask a body vertex carries in its colour (bits 0-7 in blue, bit 8 = alpha below one half, bits 9-16
## in red: T-192, the skin key's index is 0, so the older GLBs read 0 there).
static func mask_of(c: Color) -> int:
	return int(round(c.b * 255.0)) | (0x100 if c.a < 0.5 else 0) | (int(round(c.r * 255.0)) << 9)


## Which hair object a kit wears (characters.json "hair"; "" = bald).
static func hair_for(kit: String, female: bool) -> String:
	var k: Dictionary = (char_cfg().get("hair", {}) as Dictionary).get(kit, {})
	return str(k.get("f" if female else "m", "Hair_f" if female else "Hair_m"))


## The two-surface mesh from a body GLB: surface 0 = Body minus the triangles the kit covers (all three vertices
## carry the kit's bit), surface 1 = the face parts, the hair and the kit's clothes (vertex colour = the part key's
## look x baked AO, CUSTOM0 = roughness / metallic / emission / detail class, CUSTOM1 = rest position). With
## characters.json lod.mode "auto" Godot's mesh LODs are generated on the result (no extra nodes or draw calls).
static func _merge_glb(base: Dictionary, kit: String, female: bool, living: bool = false, tone_override: Color = Color(0, 0, 0, 0), palette: Dictionary = {}) -> ArrayMesh:
	return _commit_body(_assemble_glb(base, kit, female, living, tone_override, palette))


## Workers build arrays and LODs. ImporterMesh.get_mesh allocates renderer
## storage, which can race the synchronous fallback on a busy headless host.
static func _assemble_glb(base: Dictionary, kit: String, female: bool, living: bool, tone_override: Color, palette: Dictionary) -> ImporterMesh:
	var keys: Array = part_keys()
	var bit: int = kit_bit(kit)
	var tone: Color = _look(kit, "skin")[0] if tone_override.a <= 0.0 else tone_override
	var flags: int = (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
	# ---- surface 0: skin
	var b: Array = base["Body"]
	var sv: PackedVector3Array = b[Mesh.ARRAY_VERTEX]
	if not living:
		# Packed arrays are shared by reference. Sculpt a private copy so
		# another wardrobe or a worker never deforms the cached base again.
		sv = sv.duplicate()
		for i: int in sv.size():
			var p: Vector3 = sv[i]
			if p.y < 1.61 or p.z > -0.02:
				continue
			var cheek: Vector2 = Vector2(absf(p.x), p.y)
			var hollow: float = 1.0 - smoothstep(0.0, 0.039, cheek.distance_to(Vector2(0.054, 1.655)))
			var ridge: float = 1.0 - smoothstep(0.0, 0.032, cheek.distance_to(Vector2(0.06, 1.689)))
			p.x += signf(p.x) * (ridge * 0.005 - hollow * 0.009)
			var brow: float = 1.0 - smoothstep(0.0, 0.028, cheek.distance_to(Vector2(0.043, 1.739)))
			p.z += hollow * 0.01 - ridge * 0.006 - brow * 0.009
			sv[i] = p
	var scol: PackedColorArray = b[Mesh.ARRAY_COLOR]
	var sidx: PackedInt32Array = b[Mesh.ARRAY_INDEX]
	var keep: PackedInt32Array = []
	for t: int in range(0, sidx.size(), 3):
		if bit != 0 and (mask_of(scol[sidx[t]]) & mask_of(scol[sidx[t + 1]]) & mask_of(scol[sidx[t + 2]]) & bit) != 0:
			continue
		keep.append(sidx[t])
		keep.append(sidx[t + 1])
		keep.append(sidx[t + 2])
	var cols: PackedColorArray = []
	cols.resize(sv.size())
	var cus1: PackedFloat32Array = []
	cus1.resize(sv.size() * 4)
	for i: int in sv.size():
		var ao: float = scol[i].g
		cols[i] = Color(tone.r * ao, tone.g * ao, tone.b * ao, 1.0)
		cus1[i * 4] = sv[i].x
		cus1[i * 4 + 1] = sv[i].y
		cus1[i * 4 + 2] = sv[i].z
	var skin_arr: Array = []
	skin_arr.resize(Mesh.ARRAY_MAX)
	for slot: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS]:
		skin_arr[slot] = b[slot]
	skin_arr[Mesh.ARRAY_VERTEX] = sv
	skin_arr[Mesh.ARRAY_COLOR] = cols
	skin_arr[Mesh.ARRAY_CUSTOM1] = cus1
	skin_arr[Mesh.ARRAY_INDEX] = keep
	# ---- surface 1: parts + hair + clothes
	var acc: _SurfaceAcc = _SurfaceAcc.new()
	var objs: Array = ["Parts"]
	var hair: String = hair_for(kit, female)
	if hair != "":
		objs.append(hair)
	objs.append("Kit_" + kit)
	var looks: Dictionary = {}
	var slots: Dictionary = {}   # T-269: part key -> colour slot (ZombieWardrobe.slot_of); 0 keeps the baked colour
	for name: String in objs:
		if not base.has(name):
			continue
		var a: Array = base[name]
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		var c: PackedColorArray = a[Mesh.ARRAY_COLOR]
		var bones: PackedInt32Array = a[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
		var stride: int = bones.size() / maxi(1, v.size())
		var start: int = acc.verts.size()
		for i: int in v.size():
			var ki: int = int(round(c[i].r * 255.0))
			var kname: String = str(keys[ki]) if ki < keys.size() else "dark"
			if living and kname == "eye":
				kname = "eye_white"
			if not looks.has(kname):
				looks[kname] = _look(kit, kname)
				# (only a plain kit body is recoloured per instance: a body dressed from a palette, the people, the
				# squads and the drowned, keeps the colours it was built with)
				slots[kname] = ZombieWardrobe.slot_of(kit, kname) if palette.is_empty() and not living else 0
				if palette.has(kname):
					if palette[kname] is Array:
						looks[kname] = (palette[kname] as Array).duplicate()   # T-192: a whole look (the milky eyes)
					else:
						var lk: Array = (looks[kname] as Array).duplicate()
						lk[0] = palette[kname]
						looks[kname] = lk
			var look: Array = looks[kname]
			var ao: float = c[i].g
			var col: Color = look[0]
			acc.verts.append(v[i])
			acc.norms.append(n[i])
			var slot: int = slots[kname]
			acc.cols.append(Color(col.r * ao, col.g * ao, col.b * ao, ao if slot > 0 else 1.0))
			acc.cus0.append_array(PackedFloat32Array([float(look[1]), float(look[2]), float(look[3]), float(int(DETAIL.get(kname, 0)) + 8 * slot)]))
			acc.cus1.append_array(PackedFloat32Array([v[i].x, v[i].y, v[i].z, pack_rest_normal(n[i])]))
			for k: int in 4:
				acc.bones.append(bones[i * stride + k] if k < stride else 0)
				acc.weights.append(weights[i * stride + k] if k < stride else 0.0)
		var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		for i: int in idx.size():
			acc.index.append(idx[i] + start)
	if not living:
		_risen_details(acc, tone, kit)
	var kit_arr: Array = []
	kit_arr.resize(Mesh.ARRAY_MAX)
	kit_arr[Mesh.ARRAY_VERTEX] = acc.verts
	kit_arr[Mesh.ARRAY_NORMAL] = acc.norms
	kit_arr[Mesh.ARRAY_COLOR] = acc.cols
	kit_arr[Mesh.ARRAY_CUSTOM0] = acc.cus0
	kit_arr[Mesh.ARRAY_CUSTOM1] = acc.cus1
	kit_arr[Mesh.ARRAY_BONES] = acc.bones
	kit_arr[Mesh.ARRAY_WEIGHTS] = acc.weights
	kit_arr[Mesh.ARRAY_INDEX] = acc.index
	var im: ImporterMesh = ImporterMesh.new()
	im.add_surface(Mesh.PRIMITIVE_TRIANGLES, skin_arr, [], {}, skin_material("living" if living else _skin_look(kit)), "skin", flags)
	im.add_surface(Mesh.PRIMITIVE_TRIANGLES, kit_arr, [], {}, kit_material(not living), "kit", flags)
	if str((char_cfg().get("lod", {}) as Dictionary).get("mode", "auto")) == "auto":
		im.generate_lods(60.0, 25.0, [])
	return im


static func _commit_body(im: ImporterMesh) -> ArrayMesh:
	var mesh: ArrayMesh = im.get_mesh()
	mesh.set_meta("lod_counts", [im.get_surface_lod_count(0), im.get_surface_lod_count(1)])
	return mesh


## Model-space details baked into the existing second surface before LOD
## generation. Single-bone weights let the jaw open and the cuffs detach.
static func _risen_details(acc: _SurfaceAcc, tone: Color, kit: String) -> void:
	var ash: Color = tone * Color(0.16, 0.125, 0.13)
	var shadow: Color = Color(0.031, 0.016, 0.021)
	var gum: Color = Color(0.135, 0.043, 0.039)
	# Sunken sockets framed by sloping brows, hollow cheeks and taut neck cords.
	_ridge(acc, "Neck", Vector3(0, 1.49, 0), Vector3(0, 1.629, 0.008), 0.053, 0.043, ash)
	for s: float in [-1.0, 1.0]:
		_ridge(acc, "Neck", Vector3(0.012*s, 1.505, -0.04), Vector3(0.038*s, 1.601, -0.013), 0.006, 0.009, ash)
		var wrist: String = "LeftLowerArm" if s < 0.0 else "RightLowerArm"
		_ridge(acc, wrist, Vector3(0.2*s, 0.925, 0), Vector3(0.19*s, 0.836, -0.004), 0.031, 0.032, ash)
		# Fraying cuff, several uneven strips folded over the wrist.
		var cloth: Color = (_look(kit, "cloth2")[0] as Color).darkened(0.5)
		for i: int in 3:
			var x: float = s * (0.177 + 0.021 * i)
			_ridge(acc, wrist, Vector3(x, 0.943, -0.047), Vector3(x + 0.008*s, 0.875 + 0.013 * sin(i * 4.0 + s), -0.039), 0.014, 0.006, cloth, 1)
	# Upper teeth stay with the skull. Leave gaps and vary crown length.
	_ridge(acc, "Head", Vector3(-0.037, 1.647, -0.073), Vector3(0.037, 1.644, -0.077), 0.016, 0.018, shadow)
	_ridge(acc, "Jaw", Vector3(-0.03, 1.629, -0.077), Vector3(0.028, 1.628, -0.08), 0.01, 0.013, gum)
	for i: int in [-3, -2, 0, 1, 2, 3]:
		var x: float = i * 0.008
		var z: float = -0.095 + absf(x) * 0.31
		var enamel: Color = Color(0.34, 0.28, 0.15)
		_ridge(acc, "Head", Vector3(x, 1.657, z), Vector3(x + 0.001, 1.645 + 0.003 * cos(i * 3.0), z), 0.004, 0.004, enamel)
		if i != 2:
			_ridge(acc, "Jaw", Vector3(x, 1.626, z + 0.004), Vector3(x - 0.002, 1.638, z + 0.004), 0.0035, 0.004, enamel)
	if kit == "soldier":
		# Folded lapels with tarnished collar studs.
		for s: float in [-1.0, 1.0]:
			_ridge(acc, "Chest", Vector3(0.097*s, 1.529, -0.058), Vector3(0.025*s, 1.43, -0.12), 0.023, 0.014, Color(0.073, 0.083, 0.062), 1)
			_ridge(acc, "Chest", Vector3(0.046*s, 1.454, -0.125), Vector3(0.046*s, 1.464, -0.125), 0.006, 0.006, Color(0.3, 0.25, 0.16))


## Short bevels at either end soften the silhouette. Positions and normals
## are stored in bind space, like the imported parts above.
static func _ridge(acc: _SurfaceAcc, bone: String, a: Vector3, b: Vector3, width: float, depth: float, tint: Color, detail: int = 0) -> void:
	var bi: int = ZombieRig.bone_index(bone)
	var axis: Vector3 = a.direction_to(b)
	var u: Vector3 = axis.cross(Vector3.BACK).normalized()
	var v: Vector3 = axis.cross(u)
	const N: int = 8
	for ring: int in 4:
		var center: Vector3 = a.lerp(b, [0.0, 0.18, 0.78, 1.0][ring])
		var radius: float = [0.0, 1.0, 0.83, 0.0][ring]
		var base: int = acc.verts.size()
		for j: int in N:
			var angle: float = TAU * j / N
			var pos: Vector3 = center + radius * (width * cos(angle) * u + depth * sin(angle) * v)
			var n: Vector3 = (cos(angle) * u / width + sin(angle) * v / depth).normalized()
			if ring == 0 or ring == 3:
				n = -axis if ring == 0 else axis
			acc.verts.append(pos)
			acc.norms.append(n)
			acc.cols.append(tint)
			acc.cus0.append_array(PackedFloat32Array([0.71, 0.0, 0.0, float(detail)]))
			acc.cus1.append_array(PackedFloat32Array([pos.x, pos.y, pos.z, pack_rest_normal(n)]))
			acc.bones.append_array(PackedInt32Array([bi, 0, 0, 0]))
			acc.weights.append_array(PackedFloat32Array([1.0, 0.0, 0.0, 0.0]))
			if ring > 0:
				var p: int = base + j
				var q: int = base + (j + 1) % N
				if ring > 1:
					acc.index.append_array(PackedInt32Array([p - N, p, q - N]))
				if ring < 3:
					acc.index.append_array(PackedInt32Array([q - N, p, q]))


## The triangles of a merged body under `root_bone`'s chain (by dominant weight), unskinned, in that bone's rest
## frame, keeping every vertex attribute and the surface materials.
static func _cut_piece(body: ArrayMesh, root_bone: String, omitted: PackedStringArray = []) -> ArrayMesh:
	var src: Array = []
	# Fitted meshes still have their CPU-side slices. Avoid synchronising the
	# renderer on the first cut of each bone and on repeated partial cuts.
	var cached: Array = body.get_meta("cast_cut_sources", [])
	for si: int in body.get_surface_count():
		if si < cached.size():
			var binding: Dictionary = cached[si][1]
			if not binding.has("bones"):
				binding.bones = dominant_bones(cached[si][0])
			src.append([cached[si][0], binding.bones])
		else:
			var a: Array = body.surface_get_arrays(si)
			src.append([a, dominant_bones(a)])
	var chain: Dictionary = _cut_chain(root_bone)
	for bone: String in omitted:
		chain.erase(ZombieRig.bone_index(bone))
	return _cut_mesh(body, _cut_arrays(src, chain, ZombieRig.rest_global(root_bone).origin))


## The rig bone indices under `root_bone` (itself included), as a set.
static func _cut_chain(root_bone: String) -> Dictionary:
	var chain: Dictionary = {}
	for bn: String in ZombieRig.chain_of(root_bone):
		chain[ZombieRig.bone_index(bn)] = true
	return chain


## The cut itself: per surface of `src` ([[surface arrays, dominant bones], ...]) that has a triangle wholly inside
## `chain`, [surface index, the piece's arrays] with `origin` taken off every vertex. It reads nothing but its
## arguments: warm_pieces runs it on a worker thread.
static func _cut_arrays(src: Array, chain: Dictionary, origin: Vector3) -> Array:
	var cut: Array = []
	for si: int in src.size():
		var a: Array = src[si][0]
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var dom: PackedInt32Array = src[si][1]
		var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		var remap: Dictionary = {}
		var nidx: PackedInt32Array = []
		for t: int in range(0, idx.size(), 3):
			if not (chain.has(dom[idx[t]]) and chain.has(dom[idx[t + 1]]) and chain.has(dom[idx[t + 2]])):
				continue
			for k: int in 3:
				var o: int = idx[t + k]
				if not remap.has(o):
					remap[o] = remap.size()
				nidx.append(remap[o])
		if nidx.is_empty():
			continue
		var order: Array = remap.keys()
		var na: Array = []
		na.resize(Mesh.ARRAY_MAX)
		var nv: PackedVector3Array = []
		var nn: PackedVector3Array = []
		var nc: PackedColorArray = []
		for o: int in order:
			nv.append(v[o] - origin)
			nn.append((a[Mesh.ARRAY_NORMAL] as PackedVector3Array)[o])
			nc.append((a[Mesh.ARRAY_COLOR] as PackedColorArray)[o])
		na[Mesh.ARRAY_VERTEX] = nv
		na[Mesh.ARRAY_NORMAL] = nn
		na[Mesh.ARRAY_COLOR] = nc
		if a[Mesh.ARRAY_TEX_UV] != null:
			var uv: PackedVector2Array = []
			for o: int in order:
				uv.append((a[Mesh.ARRAY_TEX_UV] as PackedVector2Array)[o])
			na[Mesh.ARRAY_TEX_UV] = uv
		for slot: int in [Mesh.ARRAY_TANGENT, Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1]:
			if a[slot] != null:
				var src_f: PackedFloat32Array = a[slot]
				var dst: PackedFloat32Array = []
				for o: int in order:
					dst.append_array(src_f.slice(o * 4, o * 4 + 4))
				na[slot] = dst
		na[Mesh.ARRAY_INDEX] = nidx
		cut.append([si, na])
	return cut


## The piece mesh of a cut (_cut_arrays) of `body`: one surface per cut surface, with the body's names and materials.
static func _cut_mesh(body: ArrayMesh, cut: Array) -> ArrayMesh:
	var flags: int = (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
	var out: ArrayMesh = ArrayMesh.new()
	for c: Array in cut:
		var si: int = c[0]
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, c[1], [], {}, flags)
		var s2: int = out.get_surface_count() - 1
		out.surface_set_name(s2, body.surface_get_name(si))
		out.surface_set_material(s2, body.surface_get_material(si))
	return out


# ------------------------------------------------------------------ the pieces, cut ahead of time
# The first limb a body kind loses was cut from its skinned mesh in the frame that severed it: 2.5-5.5 ms a piece
# in script (a crawler is two legs: 9 ms in one tick; a grenade in a pack made the worst ticks of a round). The
# cache made every later one free, but a map has its kits x 4 bodies x 10 pieces to meet, all match long.
# warm_pieces has a worker thread cut a body's ten pieces when the body is built at map load (warm_up); a piece
# asked for before its cut is in is cut on the spot, as before. The meshes are the same either way (_cut_arrays).

## The bones a body can lose (ZombieGore.STUMP_SCALE).
const PIECE_BONES: PackedStringArray = ["LeftUpperArm", "RightUpperArm", "LeftLowerArm", "RightLowerArm",
	"LeftUpperLeg", "RightUpperLeg", "LeftLowerLeg", "RightLowerLeg", "Head", "Jaw"]
## Off: nothing is cut ahead (a test of the on-the-spot path; never in the browser build, which has no threads).
static var piece_warm: bool = true
static var _piece_lock: Mutex = Mutex.new()
static var _piece_cuts: Dictionary = {}     # piece cache key -> its cut (_cut_arrays), written by the worker under the lock
static var _piece_queued: Dictionary = {}   # skinned-body cache key -> true once its pieces were handed to a worker
static var _piece_tasks: PackedInt64Array = []


## Hands the ten pieces of a GLB-built body to a worker thread (once per body kind). The body's arrays are read
## here, on the calling thread; the worker only computes.
static func warm_pieces(kit: String, build: String, female: bool) -> void:
	_reap_piece_tasks()
	if not piece_warm or legacy_bodies or OS.has_feature("web") or not base_parts(build, female).has("Body"):
		return
	var bkey: String = _cache_key(kit, build, female)
	if _piece_queued.has(bkey):
		return
	_piece_queued[bkey] = true
	var jobs: Array = []
	for bone: String in PIECE_BONES:
		var key: String = "piece:%s:%s" % [bkey, bone]
		if not _meshes.has(key):
			jobs.append([key, _cut_chain(bone), ZombieRig.rest_global(bone).origin])
	if jobs.is_empty():
		return
	var body: ArrayMesh = build_skinned(kit, build, female)
	var arrays: Array = []
	for si: int in body.get_surface_count():
		arrays.append(body.surface_get_arrays(si))
	_piece_tasks.append(WorkerThreadPool.add_task(_piece_job.bind(arrays, jobs), true, "zombie pieces"))


## The same for any skinned body on the rig (a named person's risen mesh): its ten pieces cut by a worker, kept
## under "<prefix>:<bone>" until take_mesh_piece asks for one.
static func warm_mesh_pieces(prefix: String, body: ArrayMesh) -> void:
	_reap_piece_tasks()
	if not piece_warm or OS.has_feature("web") or body == null or _piece_queued.has(prefix):
		return
	_piece_queued[prefix] = true
	var jobs: Array = []
	for bone: String in PIECE_BONES:
		jobs.append(["%s:%s" % [prefix, bone], _cut_chain(bone), ZombieRig.rest_global(bone).origin])
	var arrays: Array = []
	for si: int in body.get_surface_count():
		arrays.append(body.surface_get_arrays(si))
	_piece_tasks.append(WorkerThreadPool.add_task(_piece_job.bind(arrays, jobs), true, "body pieces"))


## The piece of `body` a worker cut under `prefix`, or null when none is in (the caller cuts it on the spot).
static func take_mesh_piece(prefix: String, bone: String, body: ArrayMesh) -> ArrayMesh:
	var cut: Variant = _take_piece_cut("%s:%s" % [prefix, bone])
	return _cut_mesh(body, cut as Array) if cut != null else null


static func _piece_job(arrays: Array, jobs: Array) -> void:
	var src: Array = []
	for a: Array in arrays:
		src.append([a, dominant_bones(a)])
	for j: Array in jobs:
		var cut: Array = _cut_arrays(src, j[1], j[2])
		_piece_lock.lock()
		_piece_cuts[j[0]] = cut
		_piece_lock.unlock()


## Finished worker tasks are waited for (the pool keeps a task's record until someone does).
static func _reap_piece_tasks() -> void:
	var i: int = _piece_tasks.size() - 1
	while i >= 0:
		if WorkerThreadPool.is_task_completed(_piece_tasks[i]):
			WorkerThreadPool.wait_for_task_completion(_piece_tasks[i])
			_piece_tasks.remove_at(i)
		i -= 1


## True while a worker still has pieces to cut (tools and tests wait on it).
static func pieces_warming() -> bool:
	_reap_piece_tasks()
	return not _piece_tasks.is_empty()


## The cut a worker made for this piece key, or null (taken out of the table: the caller caches the mesh).
static func _take_piece_cut(key: String) -> Variant:
	if _piece_queued.is_empty():
		return null
	_piece_lock.lock()
	var cut: Variant = _piece_cuts.get(key)
	_piece_cuts.erase(key)
	_piece_lock.unlock()
	return cut


## Dominant rig bone of every vertex of a surface's arrays (the gore split, tests).
static func dominant_bones(arrays: Array) -> PackedInt32Array:
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var stride: int = bones.size() / maxi(1, v.size())
	var out: PackedInt32Array = []
	out.resize(v.size())
	for i: int in v.size():
		var best: int = 0
		for k: int in range(1, stride):
			if weights[i * stride + k] > weights[i * stride + best]:
				best = k
		out[i] = bones[i * stride + best]
	return out


# ================================================================== geometry primitives

static func _cyl(top: float, bottom: float, h: float, pos: Vector3, mat: String, rot: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE, segs: int = 9, caps: bool = true) -> Array:
	var c: CylinderMesh = CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = h
	c.radial_segments = segs
	c.rings = 1
	c.cap_top = caps
	c.cap_bottom = caps
	return [c, Transform3D(Basis.from_euler(rot).scaled(scl), pos), mat]


static func _sph(r: float, pos: Vector3, mat: String, scl: Vector3 = Vector3.ONE, hemi: bool = false, segs: int = 10) -> Array:
	var s: SphereMesh = SphereMesh.new()
	s.radius = r
	s.height = r * (1.0 if hemi else 2.0)
	s.is_hemisphere = hemi
	s.radial_segments = segs
	s.rings = 5
	return [s, Transform3D(Basis.IDENTITY.scaled(scl), pos), mat]


static func _box(size: Vector3, pos: Vector3, mat: String, rot: Vector3 = Vector3.ZERO) -> Array:
	var b: BoxMesh = BoxMesh.new()
	b.size = size
	return [b, Transform3D(Basis.from_euler(rot), pos), mat]


## T-192: a flat five-pointed star of outer radius r facing -Z (a cap star), 2.5 mm proud.
static func _star(r: float, pos: Vector3, mat: String) -> Array:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts: PackedVector2Array = []
	for i: int in 10:
		var a: float = PI * 0.5 + TAU * float(i) / 10.0
		var rr: float = r if i % 2 == 0 else r * 0.42
		pts.append(Vector2(cos(a), sin(a)) * rr)
	var d: float = 0.0025
	for i: int in 10:
		var p0: Vector2 = pts[i]
		var p1: Vector2 = pts[(i + 1) % 10]
		st.set_normal(Vector3(0, 0, -1))
		st.add_vertex(Vector3(0, 0, -d))
		st.add_vertex(Vector3(p1.x, p1.y, -d * 0.4))
		st.add_vertex(Vector3(p0.x, p0.y, -d * 0.4))
		var n: Vector3 = Vector3(p0.y - p1.y, p1.x - p0.x, 0).normalized()
		st.set_normal(-n)
		st.add_vertex(Vector3(p0.x, p0.y, -d * 0.4))
		st.add_vertex(Vector3(p1.x, p1.y, -d * 0.4))
		st.add_vertex(Vector3(p1.x, p1.y, 0))
		st.add_vertex(Vector3(p0.x, p0.y, -d * 0.4))
		st.add_vertex(Vector3(p1.x, p1.y, 0))
		st.add_vertex(Vector3(p0.x, p0.y, 0))
	return [st.commit(), Transform3D(Basis.IDENTITY, pos), mat]


static var _wound_mesh: ArrayMesh

## T-192: the wound a Soviet risen died of (one shared mesh): a dark frozen hole in a ragged, frost-rimmed tear, a
## little proud of the cloth so it reads at range. Vertex-coloured, one lit surface, never emissive (no glint).
static func wound_mesh() -> ArrayMesh:
	if _wound_mesh != null:
		return _wound_mesh
	var mk: Dictionary = (GLData.table("enemies") as Dictionary).get("marke", {})
	var r: float = float(mk.get("hitbox_m", 0.07)) * 0.5
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1944
	var n: int = 14
	var rim: Array[Vector3] = []
	var outer: Array[Vector3] = []
	for i: int in n:
		var a: float = TAU * float(i) / float(n)
		var k: float = rng.randf_range(0.7, 1.15)
		rim.append(Vector3(cos(a) * r * 0.45 * k, sin(a) * r * 0.45 * k, -0.004))
		outer.append(Vector3(cos(a) * r * k * rng.randf_range(0.9, 1.35), sin(a) * r * k * rng.randf_range(0.9, 1.35), -0.002))
	var hole: Color = Color(0.03, 0.005, 0.008)
	var frost: Color = Color(0.7, 0.74, 0.8)
	st.set_normal(Vector3(0, 0, -1))
	for i: int in n:
		var j: int = (i + 1) % n
		st.set_color(hole)
		st.add_vertex(Vector3(0, 0, 0.002))
		st.set_color(WOUND_COLOR)
		st.add_vertex(rim[j])
		st.add_vertex(rim[i])
		st.add_vertex(rim[i])
		st.add_vertex(rim[j])
		st.set_color(frost)
		st.add_vertex(outer[j])
		st.set_color(WOUND_COLOR)
		st.add_vertex(rim[i])
		st.set_color(frost)
		st.add_vertex(outer[j])
		st.add_vertex(outer[i])
	_wound_mesh = st.commit()
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.35
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_wound_mesh.surface_set_material(0, m)
	return _wound_mesh


## T-407: the bullet craters (Zombie._crater). VARIANTS entry wounds and VARIANTS exit wounds, unit radius, facing +Z
## (out of the body), built once and shared by every zombie: a near-black hole sunk into the body, a wall of dark meat,
## a raised, torn wet rim with pale fat in it, and a ragged skirt of blood over the cloth. An exit wound is bigger
## (the instance scale), its rim more torn and turned out, with splinters of bone in the meat. Vertex-coloured, one lit
## wet surface, never emissive.
const CRATER_VARIANTS: int = 3
static var _craters: Array[ArrayMesh] = []
static var _crater_mat: StandardMaterial3D


static func crater_mesh(exit: bool, variant: int) -> ArrayMesh:
	if _craters.is_empty():
		for e: int in 2:
			for v: int in CRATER_VARIANTS:
				_craters.append(_build_crater(e == 1, 4070 + v * 31 + e * 977))
	return _craters[(1 if exit else 0) * CRATER_VARIANTS + posmod(variant, CRATER_VARIANTS)]


static func crater_material() -> StandardMaterial3D:
	if _crater_mat == null:
		_crater_mat = StandardMaterial3D.new()
		_crater_mat.vertex_color_use_as_albedo = true
		_crater_mat.roughness = 0.2          # wet
		_crater_mat.metallic_specular = 0.6
		_crater_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _crater_mat


static func _build_crater(exit: bool, seed_v: int) -> ArrayMesh:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_v
	var n: int = 16
	var hole_c: Color = Color(0.025, 0.002, 0.004)
	var meat_c: Color = Color(0.2, 0.018, 0.022)
	var rim_c: Color = Color(0.4, 0.055, 0.055)
	var fat_c: Color = Color(0.58, 0.42, 0.33)
	var skirt_c: Color = Color(0.17, 0.012, 0.016)
	var edge_c: Color = Color(0.1, 0.008, 0.01)
	var bone_c: Color = Color(0.82, 0.77, 0.66)
	var depth: float = 0.75 if exit else 0.6
	var bottom: Vector3 = Vector3(0, 0, -depth)
	var wall: Array[Vector3] = []
	var rim: Array[Vector3] = []
	var skirt: Array[Vector3] = []
	var rim_col: Array[Color] = []
	for i: int in n:
		var a: float = TAU * float(i) / float(n) + rng.randf_range(-0.12, 0.12)
		var d: Vector3 = Vector3(cos(a), sin(a), 0)
		var k: float = rng.randf_range(0.75, 1.2)
		wall.append(d * 0.32 * k + Vector3(0, 0, -depth * rng.randf_range(0.45, 0.7)))
		var torn: float = rng.randf_range(1.0, 1.5) if exit else rng.randf_range(0.95, 1.15)
		rim.append(d * 0.55 * k * torn + Vector3(0, 0, rng.randf_range(0.1, 0.28) * (1.6 if exit else 1.0)))
		var sk: float = rng.randf_range(0.9, 1.25) if rng.randf() > 0.25 else rng.randf_range(1.3, 1.9)   # a few runs
		skirt.append(d * k * sk + Vector3(0, 0, 0.04))
		rim_col.append(fat_c if rng.randf() < 0.22 else rim_c)
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var up: Vector3 = Vector3(0, 0, 1)
	for i: int in n:
		var j: int = (i + 1) % n
		var ri: Vector3 = Vector3(rim[i].x, rim[i].y, 0).normalized()
		var rj: Vector3 = Vector3(rim[j].x, rim[j].y, 0).normalized()
		# the bottom of the hole
		st.set_normal(up)
		st.set_color(hole_c)
		st.add_vertex(bottom)
		st.set_color(hole_c)
		st.add_vertex(wall[j])
		st.add_vertex(wall[i])
		# the wall of meat (faces into the hole)
		_crater_quad(st, wall[i], wall[j], rim[j], rim[i], [meat_c, meat_c, rim_col[j], rim_col[i]], (up - ri * 0.8).normalized(), (up - rj * 0.8).normalized())
		# the torn rim falling to the skirt (faces out)
		_crater_quad(st, rim[i], rim[j], skirt[j], skirt[i], [rim_col[i], rim_col[j], skirt_c, skirt_c], (up + ri * 0.6).normalized(), (up + rj * 0.6).normalized())
		# the skirt's ragged edge, darker
		var oi: Vector3 = skirt[i] * rng.randf_range(1.05, 1.2) + Vector3(0, 0, -0.03)
		var oj: Vector3 = skirt[j] * rng.randf_range(1.05, 1.2) + Vector3(0, 0, -0.03)
		_crater_quad(st, skirt[i], skirt[j], oj, oi, [skirt_c, skirt_c, edge_c, edge_c], up, up)
	if exit:   # splinters of bone standing out of the meat
		for b: int in rng.randi_range(3, 5):
			var a: float = rng.randf() * TAU
			var base: Vector3 = Vector3(cos(a), sin(a), 0) * rng.randf_range(0.15, 0.4) + Vector3(0, 0, -depth * 0.4)
			var tip: Vector3 = base + Vector3(cos(a) * 0.15, sin(a) * 0.15, rng.randf_range(0.35, 0.6))
			var side: Vector3 = Vector3(-sin(a), cos(a), 0) * rng.randf_range(0.04, 0.08)
			st.set_normal(Vector3(cos(a), sin(a), 0.5).normalized())
			st.set_color(bone_c)
			st.add_vertex(base - side)
			st.add_vertex(base + side)
			st.set_color(Color(0.92, 0.88, 0.8))
			st.add_vertex(tip)
	return st.commit()


## One quad (a, b, c, d around it) of a crater: colours per corner, the a/d side's normal na and the b/c side's nb.
static func _crater_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, cols: Array, na: Vector3, nb: Vector3) -> void:
	st.set_normal(na)
	st.set_color(cols[0])
	st.add_vertex(a)
	st.set_normal(nb)
	st.set_color(cols[1])
	st.add_vertex(b)
	st.set_color(cols[2])
	st.add_vertex(c)
	st.set_normal(na)
	st.set_color(cols[0])
	st.add_vertex(a)
	st.set_normal(nb)
	st.set_color(cols[2])
	st.add_vertex(c)
	st.set_normal(na)
	st.set_color(cols[3])
	st.add_vertex(d)


## Legacy: an ArrayMesh from [primitive, transform, material key] parts, one StandardMaterial3D surface per key.
static func build_mesh(variant: String, parts: Array) -> ArrayMesh:
	var groups: Dictionary = {}
	for p: Array in parts:
		var k: String = p[2]
		if not groups.has(k):
			groups[k] = []
		(groups[k] as Array).append(p)
	var mesh: ArrayMesh = ArrayMesh.new()
	for k: String in groups.keys():
		var st: SurfaceTool = SurfaceTool.new()
		for p: Array in groups[k]:
			st.append_from(p[0] as Mesh, 0, p[1] as Transform3D)
		st.commit(mesh)
		var idx: int = mesh.get_surface_count() - 1
		mesh.surface_set_material(idx, material(variant, k))
		mesh.surface_set_name(idx, k)
	return mesh


# ================================================================== the skinned body

static func _look(kit: String, key: String) -> Array:
	if key == "cloth" or key == "cloth2":
		var pair: Array = KIT_CLOTH.get(kit, KIT_CLOTH["soldier"])
		return [pair[0] if key == "cloth" else pair[1], 0.95, 0.0, 0.0]
	if key == "skin":
		var tone: Array = (GLData.table("anim")["kits"] as Dictionary).get(kit, {}).get("skin", [0.55, 0.6, 0.62])
		return [Color(float(tone[0]), float(tone[1]), float(tone[2])), 0.68, 0.0, 0.0]
	return KEY_LOOK.get(key, [Color(1, 0, 1), 0.8, 0.0, 0.0])


static func _cache_key(kit: String, build: String, female: bool) -> String:
	return "%s/%s/%s" % [kit, build, "f" if female else "m"]


## The whole body as one skinned ArrayMesh (surface 0 skin, surface 1 kit). Cached per kit/build/sex. Since T-091
## the body and its clothes come from the Blender-built GLBs (`base_parts`, `_merge_glb`); the procedural primitives
## below stay as the fallback when a GLB is missing (a checkout that has not imported yet).
static func build_skinned(kit: String, build: String = "medium", female: bool = false) -> ArrayMesh:
	char_cfg()
	var key: String = ("legacy:" if legacy_bodies else "") + "skinned:" + _cache_key(kit, build, female)
	if _meshes.has(key):
		return _meshes[key]
	var mesh: ArrayMesh
	var base: Dictionary = {} if legacy_bodies else base_parts(build, female)
	var geo: String = str(KIT_ALIAS.get(kit, kit))
	if base.has("Body"):
		if geo != kit:
			# T-153: an alias kit (the drowned) wears its base kit's clothes in its own palette and skin tone
			mesh = _merge_glb(base, geo, female, false, _look(kit, "skin")[0], DROWNED_PALETTE)
		else:
			mesh = _merge_glb(base, kit, female, false, Color(0, 0, 0, 0), KIT_PALETTE.get(kit, {}))
	else:
		mesh = _skin_parts(body_parts(geo, build, female), kit)
	_meshes[key] = mesh
	return mesh


## Merges bone-local parts into skinned surfaces. parts_by_bone: bone -> [[primitive, xform, key], ...].
static func _skin_parts(parts_by_bone: Dictionary, kit: String, root_bone: String = "") -> ArrayMesh:
	var blend: float = float(GLData.table("anim")["skeleton"].get("joint_blend_m", 0.05))
	var root_inv: Transform3D = Transform3D.IDENTITY if root_bone == "" else ZombieRig.rest_global(root_bone).affine_inverse()
	var surf: Dictionary = {"skin": _SurfaceAcc.new(), "kit": _SurfaceAcc.new()}
	for bone: String in parts_by_bone.keys():
		var bi: int = ZombieRig.bone_index(bone)
		var parent: String = ZombieRig.parent_of(bone)
		var pi: int = ZombieRig.bone_index(parent) if parent != "" else bi
		var rest: Transform3D = root_inv * ZombieRig.rest_global(bone)
		for p: Array in parts_by_bone[bone]:
			var prim: Mesh = p[0]
			var xf: Transform3D = p[1]
			var mkey: String = str(p[2])
			var look: Array = _look(kit, mkey)
			var acc: _SurfaceAcc = surf["skin"] if mkey == "skin" else surf["kit"]
			var arrays: Array = prim.surface_get_arrays(0)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var base: int = acc.verts.size()
			var nb: Basis = (rest.basis * xf.basis).inverse().transposed()
			for i: int in verts.size():
				var local: Vector3 = xf * verts[i]           # bone-local
				var model: Vector3 = rest * local
				acc.verts.append(model)
				var rest_n: Vector3 = (nb * norms[i]).normalized()
				acc.norms.append(rest_n)
				acc.cols.append(look[0] as Color)
				acc.cus0.append_array(PackedFloat32Array([float(look[1]), float(look[2]), float(look[3]), 0.0]))
				acc.cus1.append_array(PackedFloat32Array([model.x, model.y, model.z, pack_rest_normal(rest_n)]))
				var w_parent: float = 0.0
				if LIMB_BONES.has(bone) and pi != bi and local.y > -blend and mkey != "eye":
					w_parent = clampf(0.5 * (local.y + blend) / blend, 0.0, 0.5)
				acc.bones.append_array(PackedInt32Array([bi, pi, 0, 0]))
				acc.weights.append_array(PackedFloat32Array([1.0 - w_parent, w_parent, 0.0, 0.0]))
			for i: int in idx.size():
				acc.index.append(idx[i] + base)
	var mesh: ArrayMesh = ArrayMesh.new()
	for name: String in ["skin", "kit"]:
		var acc2: _SurfaceAcc = surf[name]
		if acc2.verts.is_empty():
			continue
		var arr: Array = []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = acc2.verts
		arr[Mesh.ARRAY_NORMAL] = acc2.norms
		arr[Mesh.ARRAY_COLOR] = acc2.cols
		arr[Mesh.ARRAY_CUSTOM0] = acc2.cus0
		arr[Mesh.ARRAY_CUSTOM1] = acc2.cus1
		arr[Mesh.ARRAY_BONES] = acc2.bones
		arr[Mesh.ARRAY_WEIGHTS] = acc2.weights
		arr[Mesh.ARRAY_INDEX] = acc2.index
		var flags: int = (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, flags)
		var si: int = mesh.get_surface_count() - 1
		mesh.surface_set_name(si, name)
		# this builder makes zombies only (build_skinned's fallback), so they get the zombie kit material like the GLB bodies
		mesh.surface_set_material(si, skin_material(_skin_look(kit)) if name == "skin" else kit_material(true))
	return mesh


## The rest-pose normal packed into one float for CUSTOM1.w: octahedral, 12 bits a component, +1 so 0 means none.
## An integer below 2^24, so exact in the float32 vertex attribute. The zombie kit shader takes its triplanar
## weights from it (T-242 b).
static func pack_rest_normal(n: Vector3) -> float:
	var l: float = absf(n.x) + absf(n.y) + absf(n.z)
	if l < 1e-8:
		return 0.0
	var e: Vector2 = Vector2(n.x, n.y) / l
	if n.z < 0.0:
		e = Vector2((1.0 - absf(e.y)) * (1.0 if e.x >= 0.0 else -1.0), (1.0 - absf(e.x)) * (1.0 if e.y >= 0.0 else -1.0))
	var u: int = clampi(roundi((e.x * 0.5 + 0.5) * 4095.0), 0, 4095)
	var v: int = clampi(roundi((e.y * 0.5 + 0.5) * 4095.0), 0, 4095)
	return float(u * 4096 + v + 1)


## The inverse of pack_rest_normal (the shader's vertex() decode, for tests and tools). 0 -> Vector3.ZERO.
static func unpack_rest_normal(p: float) -> Vector3:
	if p < 0.5:
		return Vector3.ZERO
	var q: int = int(p) - 1
	var e: Vector2 = Vector2(float(q >> 12), float(q & 4095)) / 4095.0 * 2.0 - Vector2.ONE
	var n: Vector3 = Vector3(e.x, e.y, 1.0 - absf(e.x) - absf(e.y))
	var t: float = maxf(-n.z, 0.0)
	n.x += -t if n.x >= 0.0 else t
	n.y += -t if n.y >= 0.0 else t
	return n.normalized()


static func _skin_look(kit: String) -> String:
	if SOVIET_KITS.has(kit):
		return "frost"   # T-192
	return "bell" if kit == "bellringer" else "base"


class _SurfaceAcc:
	var verts: PackedVector3Array = []
	var norms: PackedVector3Array = []
	var cols: PackedColorArray = []
	var cus0: PackedFloat32Array = []
	var cus1: PackedFloat32Array = []
	var bones: PackedInt32Array = []
	var weights: PackedFloat32Array = []
	var index: PackedInt32Array = []


## A detachable piece (a severed forearm, a head): the triangles of the skinned body whose vertices all belong
## (by dominant bone weight) to the chain under `root_bone`, unskinned, in that bone's rest frame, both surfaces
## with the body's own materials (a sleeve comes off with the arm). Procedural fallback: the legacy primitives.
static func piece_mesh(kit: String, build: String, female: bool, root_bone: String) -> ArrayMesh:
	var key: String = ("legacy:" if legacy_bodies else "") + "piece:%s:%s" % [_cache_key(kit, build, female), root_bone]
	if _meshes.has(key):
		return _meshes[key]
	var mesh: ArrayMesh
	if not legacy_bodies and base_parts(build, female).has("Body"):
		var warmed: Variant = _take_piece_cut(key)   # (cut ahead of time by warm_pieces; else on the spot)
		mesh = _cut_mesh(build_skinned(kit, build, female), warmed as Array) if warmed != null else _cut_piece(build_skinned(kit, build, female), root_bone)
	else:
		var all: Dictionary = body_parts(kit, build, female)
		var parts: Array = []
		var root_inv: Transform3D = ZombieRig.rest_global(root_bone).affine_inverse()
		for bone: String in ZombieRig.chain_of(root_bone):
			var rel: Transform3D = root_inv * ZombieRig.rest_global(bone)
			for p: Array in all.get(bone, []):
				parts.append([p[0], rel * (p[1] as Transform3D), p[2]])
		mesh = build_mesh(kit, parts)
	_meshes[key] = mesh
	return mesh


## The stump cap: a dark disc with a raw red core, placed at a severed joint.
static func stump_mesh() -> ArrayMesh:
	if _stump != null:
		return _stump
	# the gore rework: a ragged ring of torn meat around the snapped end of the bone (the open side is -Y)
	_stump = build_mesh("_", [
		_cyl(0.055, 0.06, 0.03, Vector3(0, -0.01, 0), "dark", Vector3.ZERO, Vector3.ONE, 8),
		_cyl(0.04, 0.047, 0.012, Vector3(0, -0.028, 0), "stump", Vector3.ZERO, Vector3.ONE, 8),
		_sph(0.022, Vector3(0.026, -0.03, 0.008), "stump", Vector3(1.0, 0.7, 1.0), false, 6),
		_sph(0.018, Vector3(-0.022, -0.034, 0.02), "stump", Vector3(1.0, 0.9, 1.0), false, 6),
		_sph(0.02, Vector3(-0.012, -0.03, -0.028), "stump", Vector3(1.0, 0.6, 1.0), false, 6),
		_sph(0.015, Vector3(0.02, -0.036, -0.022), "meat", Vector3(1.0, 1.2, 1.0), false, 6),
		_sph(0.014, Vector3(0.002, -0.038, 0.03), "meat", Vector3(1.0, 1.1, 1.0), false, 6),
		_cyl(0.013, 0.016, 0.05, Vector3(0.004, -0.05, -0.002), "bone", Vector3(0.12, 0, -0.08), Vector3.ONE, 6),
		_cyl(0.002, 0.011, 0.024, Vector3(0.008, -0.082, 0.001), "bone", Vector3(3.3, 0, 0.3), Vector3.ONE, 5)])
	return _stump


## The Projekt Wiederkehr armband mark (tools_src/blender/characters/make_textures.py emblem(), ART_FACTIONS.md).
const EMBLEM_TEX: String = "res://assets/ours/characters/zombie_base/tex_armband_wiederkehr.png"


## A continuous rolled skirt. At the forehead it lifts clear of the eyes,
## with deeper protection around the ears and neck on the field helmet.
static func _helmet_band(profile: Array[Vector3], key: String) -> Array:
	const SIDES := 24
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ring: int in profile.size():
		var row: Vector3 = profile[ring]   # radius, brow height, drop at the sides
		var d := profile[mini(profile.size() - 1, ring + 1)] - profile[maxi(0, ring - 1)]
		for i: int in SIDES:
			var angle := TAU * float(i) / SIDES
			var x := sin(angle)
			var z := -cos(angle)
			var t := clampf((z + 0.86) / 0.79, 0.0, 1.0)
			var drop := t * t * (3.0 - 2.0 * t)
			var tangent := Vector3(-z * row.x, -row.z * 6.0 * t * (1.0 - t) * x / 0.79, x * row.x * 1.06)
			var down := Vector3(x * d.x, d.y - drop * d.z, z * d.x * 1.06)
			st.set_normal(tangent.cross(down).normalized())
			st.set_uv(Vector2(float(i) / SIDES, float(ring) / (profile.size() - 1)))
			st.add_vertex(Vector3(x * row.x, row.y - drop * row.z, z * row.x * 1.06 + 0.008))
			if ring == 0:
				continue
			var a := (ring - 1) * SIDES + i
			var b := (ring - 1) * SIDES + (i + 1) % SIDES
			for ix: int in [a, a + SIDES, b, b, a + SIDES, b + SIDES]:
				st.add_index(ix)
	return [st.commit(), Transform3D.IDENTITY, key]


static func _steel_helmet(short_rim: bool) -> Array:
	var radius := 0.148 if short_rim else 0.14
	var crown := 0.156 if short_rim else 0.175
	var drop := 0.0 if short_rim else 0.053
	var edge := 0.163 if short_rim else 0.158
	var y := 0.142 if short_rim else 0.154
	var parts := [
		_sph(radius, Vector3(0, crown, 0.008), "helmet", Vector3(1, 0.82 if short_rim else 0.74, 1.06), true, 24),
		_helmet_band([Vector3(radius, crown, 0), Vector3(radius + 0.001, y + 0.01, drop * 0.68),
			Vector3(radius + 0.005, y + 0.005, drop), Vector3(edge, y, drop)], "helmet"),
		_helmet_band([Vector3(edge, y, drop), Vector3(edge + 0.001, y - 0.002, drop),
			Vector3(edge - 0.002, y - 0.005, drop), Vector3(radius - 0.006, y - 0.002, drop)], "rim_steel"),
		_helmet_band([Vector3(radius - 0.006, y - 0.002, drop), Vector3(0.105, y + 0.006, drop * 0.5)], "leather"),
	]
	for side: float in [-1.0, 1.0]:
		var axis := Vector3(0, 0, PI * 0.5)
		# Rolled air vent, hollow centre and liner rivet.
		parts.append(_cyl(0.009, 0.009, 0.008, Vector3(side * (radius - 0.003), crown + 0.021, 0.006), "rim_steel", axis, Vector3.ONE, 10))
		parts.append(_cyl(0.005, 0.005, 0.009, Vector3(side * (radius - 0.003), crown + 0.021, 0.006), "gasket", axis, Vector3.ONE, 8))
		parts.append(_sph(0.008, Vector3(side * (radius - 0.014), crown + 0.003, -0.055), "rim_steel", Vector3.ONE, false, 7))
		# One hanging strap is broken off just below its loop.
		var h := 0.116 if side < 0 else 0.05
		parts.append(_box(Vector3(0.009, h, 0.021), Vector3(side * 0.108, 0.129 - h * 0.5, -0.012), "leather", Vector3(0.15, 0, -0.06 * side)))
		parts.append(_box(Vector3(0.012, 0.012, 0.026), Vector3(side * 0.11, 0.096, -0.017), "brass"))
	return parts


static func _field_cap(lamp: bool) -> Array:
	var parts := [
		_sph(0.128, Vector3(0, 0.208, 0), "hat", Vector3(1.0, 0.36, 1.07), true, 18),
		_cyl(0.128, 0.121, 0.044, Vector3(0, 0.188, 0), "hat", Vector3.ZERO, Vector3(1, 1, 1.07), 18, false),
		_cyl(0.125, 0.125, 0.015, Vector3(0, 0.174, 0), "leather", Vector3.ZERO, Vector3(1, 1, 1.07), 18, false),
		_cyl(0.13, 0.13, 0.004, Vector3(0, 0.209, 0), "knit", Vector3.ZERO, Vector3(1, 1, 1.07), 18, false),
		_cyl(0.1, 0.102, 0.009, Vector3(0, 0.166, -0.114), "leather", Vector3(-0.15, 0, 0), Vector3(1, 1, 0.72), 18),
	]
	for side: float in [-1.0, 1.0]:
		parts.append(_cyl(0.007, 0.008, 0.008, Vector3(side * 0.117, 0.177, -0.049), "brass", Vector3(0, 0, PI * 0.5), Vector3.ONE, 8))
	if lamp:
		var axis := Vector3(PI * 0.5, 0, 0)
		parts.append(_box(Vector3(0.05, 0.071, 0.023), Vector3(0, 0.211, -0.129), "leather"))
		parts.append(_cyl(0.032, 0.031, 0.058, Vector3(0, 0.219, -0.155), "helmet", axis, Vector3.ONE, 14))
		parts.append(_cyl(0.036, 0.036, 0.009, Vector3(0, 0.219, -0.184), "rim_steel", axis, Vector3.ONE, 14))
		parts.append(_cyl(0.027, 0.027, 0.01, Vector3(0, 0.219, -0.186), "lens", axis, Vector3.ONE, 14))
	else:
		parts.append(_cyl(0.009, 0.01, 0.005, Vector3(0, 0.193, -0.136), "brass", Vector3(PI * 0.5, 0, 0), Vector3.ONE, 10))
	return parts


## A flanged pressure shell turned around the viewing port (-Z). The centre
## stays open so the face and eyes show through the visor. Each profile is
## [radius, depth], from the inner edge towards the back of the helmet.
static func _pressure_band(profile: Array, key: String) -> Array:
	const SIDES := 24
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row in profile.size():
		var p: Vector2 = profile[row]
		var d: Vector2 = profile[mini(row + 1, profile.size() - 1)] - profile[maxi(row - 1, 0)]
		for i in SIDES:
			var angle := TAU * float(i) / SIDES
			var x := cos(angle)
			var y := sin(angle)
			st.set_normal(Vector3(x * d.y, y * d.y / 0.94, -d.x).normalized())
			st.set_uv(Vector2(float(i) / SIDES, float(row) / (profile.size() - 1)))
			st.add_vertex(Vector3(x * p.x, 0.107 + y * p.x * 0.94, p.y))
			if row == 0:
				continue
			var a := (row - 1) * SIDES + i
			var b := (row - 1) * SIDES + (i + 1) % SIDES
			for ix: int in [a, a + SIDES, b, b, a + SIDES, b + SIDES]:
				st.add_index(ix)
	return [st.commit(), Transform3D.IDENTITY, key]


## Cached with the other gear in ZombieBody. All the collar, seal, fasteners
## and helmet hardware merge into a single surface on the common head bone.
static func _lunar_helmet_parts() -> Array:
	var parts: Array = [
		# A dark inner liner closes the gap below the chin when the head pitches down.
		_pressure_band([Vector2(0.0, 0.158), Vector2(0.145, 0.083), Vector2(0.165, -0.018),
			Vector2(0.145, -0.117), Vector2(0.110, -0.153)], "gasket"),
		_pressure_band([Vector2(0.110, -0.153), Vector2(0.112, -0.184), Vector2(0.123, -0.189)], "port"),
		_pressure_band([Vector2(0.123, -0.189), Vector2(0.129, -0.191), Vector2(0.135, -0.184)], "gasket"),
		_pressure_band([Vector2(0.135, -0.184), Vector2(0.137, -0.189), Vector2(0.155, -0.189),
			Vector2(0.161, -0.183), Vector2(0.161, -0.162)], "rim_steel"),
		_pressure_band([Vector2(0.161, -0.162), Vector2(0.158, -0.151), Vector2(0.158, -0.134)], "gasket"),
		_pressure_band([Vector2(0.158, -0.134), Vector2(0.173, -0.093), Vector2(0.185, -0.025),
			Vector2(0.181, 0.045), Vector2(0.162, 0.094), Vector2(0.128, 0.138),
			Vector2(0.081, 0.167), Vector2(0.038, 0.179), Vector2(0, 0.183)], "painted_steel"),
		_cyl(0.165, 0.194, 0.054, Vector3(0, -0.046, 0), "gasket", Vector3.ZERO, Vector3.ONE, 20),
		_cyl(0.198, 0.210, 0.028, Vector3(0, -0.082, 0), "rim_steel", Vector3.ZERO, Vector3.ONE, 20),
		_cyl(0.208, 0.207, 0.009, Vector3(0, -0.100, 0), "brass", Vector3.ZERO, Vector3.ONE, 20),
	]
	for i in 12:
		var a := TAU * i / 12.0
		parts.append(_cyl(0.007, 0.008, 0.007, Vector3(0.146 * cos(a), 0.107 + 0.137 * sin(a), -0.191),
			"brass", Vector3(PI * 0.5, 0, 0), Vector3.ONE, 6))
	for side: float in [-1.0, 1.0]:
		var axis := Vector3(0, 0, PI * 0.5)
		parts.append(_cyl(0.066, 0.066, 0.037, Vector3(side * 0.181, 0.101, 0.003), "rim_steel", axis, Vector3.ONE, 14))
		parts.append(_cyl(0.052, 0.052, 0.017, Vector3(side * 0.205, 0.101, 0.003), "gasket", axis, Vector3.ONE, 14))
		parts.append(_cyl(0.031, 0.031, 0.012, Vector3(side * 0.218, 0.101, 0.003), "brass", axis, Vector3.ONE, 8))
		parts.append(_box(Vector3(0.031, 0.057, 0.021), Vector3(side * 0.078, -0.076, -0.189), "brass"))
		parts.append(_box(Vector3(0.036, 0.014, 0.013), Vector3(side * 0.078, -0.061, -0.203), "gasket"))
	return parts


## Gear pieces hung on a bone attachment: name -> [bone, ArrayMesh]. Rolled per instance from the kit's gear table.
static func gear_mesh(piece: String, female: bool = false, undead: bool = false) -> Array:
	# Living characters use the original kit. Keep their cached geometry separate
	# only for the pieces where the undead have a different silhouette.
	var detailed := undead and piece in ["helmet", "ssh40", "cap", "lamp_cap", "sailor_cap", "goggles"]
	var key: String = "gear:%s:%s" % [piece, "f" if female else "m"]
	if detailed:
		key += ":undead"
	if _meshes.has(key):
		return _meshes[key]
	var bone: String = "Head"
	var parts: Array = []
	match piece:
		"lunar_helmet":
			parts = _lunar_helmet_parts()
		"helmet", "ssh40" when detailed:
			parts = _steel_helmet(piece == "ssh40")
		"cap", "lamp_cap" when detailed:
			parts = _field_cap(piece == "lamp_cap")
		"sailor_cap" when detailed:
			parts = [_sph(0.145, Vector3(0, 0.217, 0.002), "navy", Vector3(1.0, 0.26, 1.07), true, 18),
				_cyl(0.145, 0.121, 0.036, Vector3(0, 0.199, 0.002), "navy", Vector3.ZERO, Vector3(1, 1, 1.07), 18),
				_cyl(0.146, 0.146, 0.004, Vector3(0, 0.215, 0.002), "patch", Vector3.ZERO, Vector3(1, 1, 1.07), 18, false),
				_cyl(0.124, 0.123, 0.023, Vector3(0, 0.174, 0), "gasket", Vector3.ZERO, Vector3(1, 1, 1.07), 18, false),
				_box(Vector3(0.032, 0.011, 0.005), Vector3(0, 0.175, -0.132), "brass")]
			for side: float in [-1.0, 1.0]:
				parts.append(_box(Vector3(0.021, 0.135, 0.004), Vector3(side * 0.025, 0.111, 0.14), "navy", Vector3(-0.18, 0, side * 0.23)))
		"goggles" when detailed:
			parts = [_cyl(0.118, 0.118, 0.023, Vector3(0, 0.17, 0), "leather", Vector3(0.1, 0, 0), Vector3(0.9, 1, 1.01), 18, false),
				_box(Vector3(0.034, 0.012, 0.009), Vector3(0, 0.178, -0.132), "brass")]
			for side: float in [-1.0, 1.0]:
				var axis := Vector3(PI * 0.5 + 0.3, 0, 0)
				parts.append(_cyl(0.036, 0.034, 0.043, Vector3(side * 0.042, 0.175, -0.107), "gasket", axis, Vector3.ONE, 14))
				parts.append(_cyl(0.032, 0.032, 0.012, Vector3(side * 0.042, 0.182, -0.13), "rim_steel", axis, Vector3.ONE, 14))
				parts.append(_cyl(0.025, 0.025, 0.006, Vector3(side * 0.042, 0.184, -0.136), "lens", axis, Vector3.ONE, 14))
		"helmet":
			parts = [_sph(0.14, Vector3(0, 0.174, 0.008), "helmet", Vector3(1.0, 0.73, 1.06), true, 20),
				_cyl(0.136, 0.155, 0.05, Vector3(0, 0.159, 0.015), "helmet", Vector3(0.19, 0, 0), Vector3(1.0, 1.0, 1.04), 20, false),
				_box(Vector3(0.012, 0.125, 0.009), Vector3(-0.104, 0.082, -0.02), "leather", Vector3(-0.13, 0, -0.12))]
		"cap":
			parts = [_cyl(0.125, 0.128, 0.06, Vector3(0, 0.2, 0), "hat", Vector3.ZERO, Vector3(1, 1, 1.05), 10),
				_box(Vector3(0.13, 0.012, 0.08), Vector3(0, 0.18, -0.14), "hat", Vector3(-0.15, 0, 0))]
		"lamp_cap":
			parts = [_cyl(0.125, 0.13, 0.075, Vector3(0, 0.2, 0), "hat", Vector3.ZERO, Vector3(1, 1, 1.05), 10),
				_box(Vector3(0.14, 0.014, 0.09), Vector3(0, 0.17, -0.14), "hat", Vector3(-0.18, 0, 0)),
				_cyl(0.026, 0.026, 0.07, Vector3(0, 0.215, -0.14), "metal", Vector3(PI * 0.5, 0, 0), Vector3.ONE, 8),
				_cyl(0.021, 0.021, 0.012, Vector3(0, 0.215, -0.177), "lens", Vector3(PI * 0.5, 0, 0), Vector3.ONE, 8)]
		"goggles":
			parts = [_cyl(0.118, 0.118, 0.022, Vector3(0, 0.17, 0), "leather", Vector3(0.1, 0, 0), Vector3(0.9, 1, 1.01), 12, false),
				_cyl(0.03, 0.03, 0.035, Vector3(-0.042, 0.175, -0.105), "metal", Vector3(PI * 0.5 + 0.3, 0, 0), Vector3.ONE, 8),
				_cyl(0.03, 0.03, 0.035, Vector3(0.042, 0.175, -0.105), "metal", Vector3(PI * 0.5 + 0.3, 0, 0), Vector3.ONE, 8),
				_cyl(0.024, 0.024, 0.01, Vector3(-0.042, 0.181, -0.122), "lens", Vector3(PI * 0.5 + 0.3, 0, 0), Vector3.ONE, 8),
				_cyl(0.024, 0.024, 0.01, Vector3(0.042, 0.181, -0.122), "lens", Vector3(PI * 0.5 + 0.3, 0, 0), Vector3.ONE, 8)]
		"wimple":
			parts = [_box(Vector3(0.2, 0.07, 0.24), Vector3(0, 0.2, 0.01), "white"),
				_box(Vector3(0.28, 0.03, 0.2), Vector3(-0.16, 0.22, 0.02), "white", Vector3(0, 0, 0.5)),
				_box(Vector3(0.28, 0.03, 0.2), Vector3(0.16, 0.22, 0.02), "white", Vector3(0, 0, -0.5)),
				_box(Vector3(0.22, 0.24, 0.03), Vector3(0, 0.06, 0.1), "white")]
		"beret":
			# T-142: a commando's beret, pulled down over the right ear
			parts = [_sph(0.128, Vector3(0.03, 0.2, 0.0), "hat", Vector3(1.1, 0.32, 1.05), false, 12),
				_cyl(0.118, 0.118, 0.016, Vector3(0, 0.178, 0), "leather", Vector3(0, 0, -0.12), Vector3.ONE, 12, false)]
		"side_cap":
			# T-142: a folded side cap (a scout's pilotka, a field cap without its badge)
			parts = [_box(Vector3(0.11, 0.07, 0.25), Vector3(0, 0.215, 0.0), "hat", Vector3(0, 0, 0)),
				_box(Vector3(0.13, 0.03, 0.26), Vector3(0, 0.185, 0.0), "hat")]
		"sailor_cap":
			parts = [_cyl(0.13, 0.12, 0.05, Vector3(0, 0.2, 0), "navy", Vector3.ZERO, Vector3(1, 1, 1.05), 10),
				_cyl(0.125, 0.125, 0.018, Vector3(0, 0.175, 0), "dark", Vector3.ZERO, Vector3.ONE, 10),
				_box(Vector3(0.035, 0.012, 0.012), Vector3(0.0, 0.23, 0.0), "white")]
		"hood":
			parts = [_sph(0.14, Vector3(0, 0.13, 0.02), "oilskin", Vector3(1.0, 0.95, 1.05), true, 10),
				_box(Vector3(0.26, 0.12, 0.02), Vector3(0, 0.06, 0.13), "oilskin", Vector3(-0.3, 0, 0))]
		"scarf":
			bone = "Chest"
			parts = [_cyl(0.075, 0.08, 0.06, Vector3(0, 0.3, 0), "knit", Vector3.ZERO, Vector3(1.1, 1, 0.9), 9),
				_box(Vector3(0.07, 0.22, 0.012), Vector3(0.05, 0.17, -0.13), "knit", Vector3(0.1, 0, 0.15))]
		"armband":
			bone = "LeftUpperArm"
			# T-091: sized for the modelled sleeves; the Wiederkehr mark (docs/ART_FACTIONS.md) is a textured patch
			parts = [_cyl(0.081, 0.078, 0.05, Vector3(0, -0.11, 0), "armband", Vector3.ZERO, Vector3.ONE, 12, false)]
		"sling":
			bone = "Chest"
			parts = [_box(Vector3(0.034, 0.33, 0.014), Vector3(0.021, 0.11, -0.121), "leather", Vector3(0, 0, 0.72)),
				_box(Vector3(0.034, 0.114, 0.014), Vector3(-0.119, 0.27, -0.092), "leather", Vector3(0.55, 0, 0.72)),
				_box(Vector3(0.045, 0.013, 0.02), Vector3(-0.036, 0.175, -0.125), "metal", Vector3(0, 0, 0.72))]
		"apron":
			bone = "Spine"
			parts = [_box(Vector3(0.3, 0.56, 0.02), Vector3(0, -0.2, -0.13), "leather", Vector3(0.08, 0, 0)),
				_box(Vector3(0.24, 0.22, 0.015), Vector3(0, 0.14, -0.12), "leather")]
		"pack":
			bone = "Chest"
			parts = [_box(Vector3(0.26, 0.3, 0.14), Vector3(0, 0.1, 0.19), "cloth2"),
				_box(Vector3(0.03, 0.4, 0.012), Vector3(-0.1, 0.1, -0.12), "leather"),
				_box(Vector3(0.03, 0.4, 0.012), Vector3(0.1, 0.1, -0.12), "leather")]
		"collar":
			bone = "Chest"
			parts = [_box(Vector3(0.3, 0.26, 0.012), Vector3(0, 0.12, 0.13), "white", Vector3(0.1, 0, 0)),
				_box(Vector3(0.12, 0.08, 0.012), Vector3(0, 0.26, -0.11), "white", Vector3(0.3, 0, 0))]
		"oilskin":
			bone = "Spine"
			parts = [_cyl(0.19, 0.3, 0.7, Vector3(0, -0.3, 0.01), "oilskin", Vector3.ZERO, Vector3(1.05, 1, 0.85), 11, false)]
		"diver_helmet":
			# T-153: the Kielholer diver's brass salvage helmet: the bowl, the corselet on the shoulders, the front port
			# (its glass is the helmet_glass hitbox) and two side ports. Local -Z is the face.
			parts = [_sph(0.205, Vector3(0, 0.12, 0.0), "brass", Vector3(1.0, 1.05, 1.0), false, 14),
				_cyl(0.25, 0.27, 0.07, Vector3(0, -0.07, 0.0), "brass", Vector3.ZERO, Vector3(1.0, 1.0, 0.9), 14, true),
				_cyl(0.085, 0.085, 0.04, Vector3(0, 0.12, -0.2), "brass", Vector3(PI * 0.5, 0, 0), Vector3.ONE, 12),
				_cyl(0.07, 0.07, 0.012, Vector3(0, 0.12, -0.222), "lens", Vector3(PI * 0.5, 0, 0), Vector3.ONE, 12),
				_cyl(0.05, 0.05, 0.03, Vector3(-0.19, 0.13, -0.05), "brass", Vector3(0, 0, PI * 0.5), Vector3.ONE, 10),
				_cyl(0.05, 0.05, 0.03, Vector3(0.19, 0.13, -0.05), "brass", Vector3(0, 0, PI * 0.5), Vector3.ONE, 10),
				_box(Vector3(0.05, 0.05, 0.06), Vector3(0, 0.28, 0.06), "metal")]
		"pilotka":
			# T-192: the Red Army side cap (pilotka) with the small enamel cap star at the front (period issue; dull,
			# never emissive). Local -Z is the face.
			parts = [_box(Vector3(0.11, 0.065, 0.25), Vector3(0, 0.215, 0.005), "hat"),
				_box(Vector3(0.128, 0.028, 0.258), Vector3(0, 0.186, 0.005), "hat"),
				_star(0.0075, Vector3(0, 0.205, -0.124), "accent")]
		"ushanka":
			# T-192: the fur cap with its ear flaps tied up over the crown, the cap star on the front flap
			parts = [_sph(0.14, Vector3(0, 0.155, 0.006), "knit", Vector3(1.04, 0.82, 1.08), true, 12),
				_cyl(0.15, 0.155, 0.07, Vector3(0, 0.16, 0.006), "knit", Vector3.ZERO, Vector3(1.0, 1.0, 1.06), 12, false),
				_box(Vector3(0.15, 0.06, 0.03), Vector3(0, 0.205, -0.14), "knit", Vector3(-0.35, 0, 0)),
				_box(Vector3(0.05, 0.08, 0.13), Vector3(-0.135, 0.215, 0.01), "knit", Vector3(0, 0, 0.45)),
				_box(Vector3(0.05, 0.08, 0.13), Vector3(0.135, 0.215, 0.01), "knit", Vector3(0, 0, -0.45)),
				_star(0.009, Vector3(0, 0.205, -0.158), "accent")]
		"ssh40":
			# T-192: the SSh-40 steel helmet: a round bowl with a short even rim all the way round (no flared skirt)
			parts = [_sph(0.148, Vector3(0, 0.145, 0.006), "helmet", Vector3(1.0, 0.86, 1.06), true, 12),
				_cyl(0.155, 0.168, 0.018, Vector3(0, 0.15, 0.006), "helmet", Vector3.ZERO, Vector3(1.0, 1.0, 1.06), 12, false),
				_box(Vector3(0.012, 0.1, 0.012), Vector3(-0.11, 0.08, -0.01), "leather")]
		"weed":
			# T-153: kelp hanging off a drowned man's shoulders (dark green strips)
			bone = "Chest"
			parts = [_box(Vector3(0.03, 0.32, 0.01), Vector3(-0.14, 0.12, -0.12), "glove", Vector3(0.15, 0, 0.2)),
				_box(Vector3(0.025, 0.26, 0.01), Vector3(0.12, 0.15, -0.125), "glove", Vector3(0.1, 0, -0.25)),
				_box(Vector3(0.03, 0.36, 0.01), Vector3(0.06, 0.1, 0.13), "glove", Vector3(-0.1, 0, 0.1))]
	var m: ArrayMesh = build_mesh("_", parts)
	if piece == "armband" and ResourceLoader.exists(EMBLEM_TEX):
		var q: QuadMesh = QuadMesh.new()
		q.size = Vector2(0.075, 0.047)
		var st: SurfaceTool = SurfaceTool.new()
		st.append_from(q, 0, Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(-0.0835, -0.11, 0)))
		st.commit(m)
		var em: StandardMaterial3D = StandardMaterial3D.new()
		em.albedo_texture = load(EMBLEM_TEX)
		em.roughness = 0.95
		m.surface_set_material(m.get_surface_count() - 1, em)
		m.surface_set_name(m.get_surface_count() - 1, "emblem")
	var out: Array = [bone, m]
	_meshes[key] = out
	return out


## T-269: a gear piece as a walker wears it: [bone, mesh] like gear_mesh, the piece's material surfaces merged into
## ONE surface on the shared zombie kit material (vertex colour = the part key's look, CUSTOM0 = roughness /
## metallic / emission / detail class + 8 x colour slot + 64, CUSTOM1 = the position on the body at rest), so a cap,
## a scarf or an oilskin takes the outfit's colours from the instance parameters, is one draw call instead of one
## per material key, and adds no material. The armband's textured mark stays its own surface. With the look off
## (`--zombie-look=off`) it is gear_mesh's mesh.
static func zombie_gear_mesh(piece: String, female: bool = false) -> Array:
	if legacy_bodies or not ZombieWardrobe.enabled():
		return gear_mesh(piece, female)
	var key: String = "zgear:%s:%s" % [piece, "f" if female else "m"]
	if _meshes.has(key):
		return _meshes[key]
	var spec: Array = gear_mesh(piece, female, true)
	var src: ArrayMesh = spec[1]
	var rest: Transform3D = ZombieRig.rest_global(str(spec[0]))
	var acc: _SurfaceAcc = _SurfaceAcc.new()
	var kept: Array = []
	for si: int in src.get_surface_count():
		var kname: String = src.surface_get_name(si)
		if not (KEY_LOOK.has(kname) or kname == "cloth" or kname == "cloth2"):
			kept.append(si)
			continue
		var look: Array = _look("_", kname)
		# gear_mesh's legacy materials take the key's colour as sRGB (albedo_color); a vertex colour on the kit
		# shader is linear. Converted here, so a helmet or a strap is as dark as it was.
		var col: Color = (look[0] as Color).srgb_to_linear()
		var code: float = float(int(DETAIL.get(kname, 0)) + 8 * ZombieWardrobe.slot_of("", kname) + 64)
		var a: Array = src.surface_get_arrays(si)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		var start: int = acc.verts.size()
		for i: int in v.size():
			var on_body: Vector3 = rest * v[i]
			acc.verts.append(v[i])
			acc.norms.append(n[i])
			acc.cols.append(Color(col.r, col.g, col.b, 1.0))
			acc.cus0.append_array(PackedFloat32Array([float(look[1]), float(look[2]), float(look[3]), code]))
			acc.cus1.append_array(PackedFloat32Array([on_body.x, on_body.y, on_body.z, pack_rest_normal(rest.basis * n[i])]))
		if a[Mesh.ARRAY_INDEX] != null:
			for ix: int in (a[Mesh.ARRAY_INDEX] as PackedInt32Array):
				acc.index.append(ix + start)
		else:
			for i: int in v.size():
				acc.index.append(i + start)
	var mesh: ArrayMesh = ArrayMesh.new()
	if not acc.verts.is_empty():
		var arr: Array = []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = acc.verts
		arr[Mesh.ARRAY_NORMAL] = acc.norms
		arr[Mesh.ARRAY_COLOR] = acc.cols
		arr[Mesh.ARRAY_CUSTOM0] = acc.cus0
		arr[Mesh.ARRAY_CUSTOM1] = acc.cus1
		arr[Mesh.ARRAY_INDEX] = acc.index
		var flags: int = (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, flags)
		mesh.surface_set_name(0, "kit")
		mesh.surface_set_material(0, kit_material(true))
	for si: int in kept:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, src.surface_get_arrays(si))
		var s2: int = mesh.get_surface_count() - 1
		mesh.surface_set_name(s2, src.surface_get_name(si))
		mesh.surface_set_material(s2, src.surface_get_material(si))
	var out: Array = [spec[0], mesh]
	_meshes[key] = out
	return out


# ================================================================== body parts

## Every part of a body keyed by profile bone: the base body for the build / sex, then the kit's clothes.
static func body_parts(kit: String, build: String, female: bool) -> Dictionary:
	var builds: Dictionary = GLData.table("anim")["builds"]
	var b: Dictionary = builds.get(build, builds["medium"])
	var w: float = float(b.get("w", 1.0))
	var sh: float = float(b.get("shoulder", 1.0))
	var hipw: float = 1.0
	if female:
		var f: Dictionary = builds["female"]
		w *= float(f.get("w", 0.92))
		sh *= float(f.get("shoulder", 0.88))
		hipw = float(f.get("hip", 1.08))
	if kit == "bellringer":
		w *= 0.85
	var out: Dictionary = {}
	for bone: String in ZombieRig.bone_names():
		var parts: Array = _bone_parts(kit, bone, w, sh, hipw, female)
		if not parts.is_empty():
			out[bone] = parts
	return out


static func _bone_parts(v: String, bone: String, w: float, sh: float, hipw: float, female: bool) -> Array:
	var p: Array = []
	var bell: bool = v == "bellringer"
	var sleeve: String = "skin" if bell else ("navy" if v == "sailor" else ("knit" if v == "dockworker" else "cloth"))
	var leg_mat: String = "cloth2" if not bell else "cloth2"
	if v == "sailor":
		leg_mat = "navy"
	elif v == "technician":
		leg_mat = "cloth"
	match bone:
		"Hips":
			p.append(_cyl(0.135 * w * hipw, 0.13 * w * hipw, 0.17, Vector3.ZERO, leg_mat, Vector3.ZERO, Vector3(1.25, 1, 0.82)))
			match v:
				"soldier":
					p.append(_cyl(0.18, 0.27, 0.56, Vector3(0, -0.27, 0.01), "cloth", Vector3.ZERO, Vector3(1.05, 1, 0.82), 11, false))
					p.append(_box(Vector3(0.09, 0.17, 0.012), Vector3(0.2, -0.6, -0.12), "cloth", Vector3(0.1, 0.3, 0.25)))
					p.append(_box(Vector3(0.07, 0.13, 0.012), Vector3(-0.15, -0.6, 0.2), "cloth", Vector3(-0.15, 0, -0.2)))
				"labstaff":
					p.append(_cyl(0.17, 0.22, 0.62, Vector3(0, -0.3, 0.01), "cloth", Vector3.ZERO, Vector3(1.05, 1, 0.82), 11, false))
					p.append(_box(Vector3(0.06, 0.3, 0.012), Vector3(0.12, -0.42, -0.19), "dark", Vector3(0.12, 0, 0.05)))
				"miner":
					p.append(_box(Vector3(0.3, 0.56, 0.02), Vector3(0, -0.2, -0.13), "leather", Vector3(0.08, 0, 0)))
				"bellringer":
					p.append(_cyl(0.15, 0.2, 0.32, Vector3(0, -0.17, 0), "cloth", Vector3.ZERO, Vector3(1.1, 1, 0.85), 7, false))
					p.append(_box(Vector3(0.06, 0.2, 0.012), Vector3(-0.1, -0.36, -0.15), "cloth", Vector3(0, 0, 0.35)))
				"nurse":
					p.append(_cyl(0.165, 0.31, 0.8, Vector3(0, -0.39, 0), "cloth", Vector3.ZERO, Vector3(1.05, 1, 0.9), 12, false))
					p.append(_box(Vector3(0.28, 0.62, 0.015), Vector3(0, -0.3, -0.22), "white", Vector3(0.18, 0, 0)))
				"villager":
					if female:
						p.append(_cyl(0.17, 0.3, 0.78, Vector3(0, -0.38, 0), "cloth2", Vector3.ZERO, Vector3(1.05, 1, 0.9), 12, false))
					else:
						p.append(_cyl(0.15, 0.16, 0.12, Vector3(0, -0.04, 0), "cloth", Vector3.ZERO, Vector3(1.22, 1, 0.84), 10, false))
						p.append(_box(Vector3(0.14, 0.02, 0.02), Vector3(0, 0.07, -0.12), "leather"))
				"technician":
					p.append(_cyl(0.152, 0.152, 0.045, Vector3(0, 0.03, 0), "leather", Vector3.ZERO, Vector3(1.24, 1, 0.86)))
					p.append(_box(Vector3(0.09, 0.09, 0.04), Vector3(0.1, -0.05, -0.12), "cloth2"))
				"sailor":
					p.append(_box(Vector3(0.2, 0.09, 0.03), Vector3(0, -0.03, -0.118), "navy"))
					for i: int in 3:
						p.append(_sph(0.009, Vector3(-0.05 + 0.05 * float(i), -0.03, -0.136), "brass"))
				"dockworker":
					p.append(_cyl(0.155, 0.155, 0.045, Vector3(0, 0.03, 0), "leather", Vector3.ZERO, Vector3(1.24, 1, 0.86)))
					p.append(_box(Vector3(0.05, 0.035, 0.02), Vector3(0, 0.03, -0.13), "metal"))
		"LeftUpperLeg", "RightUpperLeg":
			var flare: float = 1.0
			if v == "sailor":
				flare = 1.12
			p.append(_cyl(0.075 * w, 0.058 * w * flare, 0.44, Vector3(0, -0.22, 0), leg_mat))
			if bell:
				p.append(_box(Vector3(0.05, 0.12, 0.012), Vector3(0.05, -0.3, -0.06), "skin", Vector3(0, 0, 0.3)))
		"LeftLowerLeg", "RightLowerLeg":
			match v:
				"soldier":
					p.append(_cyl(0.056, 0.045, 0.2, Vector3(0, -0.1, 0), "cloth2"))
					p.append(_cyl(0.063, 0.055, 0.23, Vector3(0, -0.29, 0), "leather"))
				"bellringer":
					p.append(_cyl(0.045, 0.036, 0.22, Vector3(0, -0.11, 0), "cloth2"))
					p.append(_cyl(0.035, 0.03, 0.18, Vector3(0, -0.31, 0), "skin"))
				"technician":
					p.append(_cyl(0.052, 0.044, 0.18, Vector3(0, -0.09, 0), "cloth"))
					p.append(_cyl(0.06, 0.054, 0.24, Vector3(0, -0.29, 0), "rubber"))
				"sailor":
					p.append(_cyl(0.058, 0.07, 0.4, Vector3(0, -0.2, 0), "navy"))
				"dockworker":
					p.append(_cyl(0.055, 0.046, 0.16, Vector3(0, -0.08, 0), "cloth2"))
					p.append(_cyl(0.064, 0.058, 0.26, Vector3(0, -0.28, 0), "rubber"))
				"villager":
					if female:
						p.append(_cyl(0.05, 0.04, 0.4, Vector3(0, -0.2, 0), "dark"))
					else:
						p.append(_cyl(0.055, 0.043, 0.4, Vector3(0, -0.2, 0), leg_mat))
						p.append(_box(Vector3(0.04, 0.06, 0.012), Vector3(0.02, -0.15, -0.045), "patch", Vector3(0, 0, 0.2)))
				_:
					p.append(_cyl(0.055, 0.043, 0.4, Vector3(0, -0.2, 0), leg_mat))
		"LeftFoot", "RightFoot":
			var boot: String = "leather"
			match v:
				"bellringer":
					boot = "skin"
				"technician", "dockworker":
					boot = "rubber"
				"nurse", "labstaff":
					boot = "dark"
			p.append(_box(Vector3(0.095, 0.07, 0.22), Vector3(0, -0.03, -0.05), boot))
		"Spine":
			var ab_mat: String = "skin" if bell else ("navy" if v == "sailor" else ("knit" if v == "dockworker" else "cloth"))
			p.append(_cyl(0.145 * w, 0.135 * w, 0.24, Vector3(0, 0.11, 0), ab_mat, Vector3.ZERO, Vector3(1.2, 1, 0.82)))
			match v:
				"soldier":
					p.append(_cyl(0.152, 0.152, 0.05, Vector3(0, 0.02, 0), "leather", Vector3.ZERO, Vector3(1.24, 1, 0.86)))
					p.append(_box(Vector3(0.07, 0.07, 0.05), Vector3(-0.09, 0.02, -0.13), "leather"))
					p.append(_box(Vector3(0.07, 0.07, 0.05), Vector3(0.09, 0.02, -0.13), "leather"))
					p.append(_box(Vector3(0.04, 0.035, 0.02), Vector3(0, 0.02, -0.13), "metal"))
				"miner":
					p.append(_box(Vector3(0.3, 0.26, 0.02), Vector3(0, 0.13, -0.12), "leather"))
				"bellringer":
					for i: int in 3:
						p.append(_box(Vector3(0.2, 0.012, 0.02), Vector3(0, 0.08 + i * 0.05, -0.108), "dark"))
					p.append(_box(Vector3(0.24, 0.1, 0.012), Vector3(0.02, 0.02, -0.11), "cloth", Vector3(0, 0, 0.2)))
				"labstaff":
					p.append(_box(Vector3(0.05, 0.08, 0.015), Vector3(0.07, 0.15, -0.12), "dark", Vector3(0, 0, 0.4)))
				"nurse":
					p.append(_box(Vector3(0.24, 0.22, 0.015), Vector3(0, 0.12, -0.12), "white"))
				"villager":
					p.append(_box(Vector3(0.26, 0.2, 0.014), Vector3(0, 0.12, -0.117), "cloth2"))
					for i: int in 3:
						p.append(_sph(0.009, Vector3(0.0, 0.05 + 0.06 * float(i), -0.126), "dark"))
				"technician":
					p.append(_box(Vector3(0.1, 0.12, 0.02), Vector3(-0.07, 0.1, -0.12), "cloth2"))
					p.append(_box(Vector3(0.1, 0.12, 0.02), Vector3(0.07, 0.1, -0.12), "cloth2"))
				"sailor":
					for i: int in 2:
						p.append(_sph(0.009, Vector3(-0.045 + 0.09 * float(i), 0.12, -0.122), "brass"))
		"Chest":
			var ch_mat: String = "skin" if bell else ("navy" if v == "sailor" else ("knit" if v == "dockworker" else "cloth"))
			var cw: float = (1.05 if bell or w < 0.95 else 1.3) * sh
			p.append(_cyl(0.17 * w, 0.145 * w, 0.3, Vector3(0, 0.15, 0), ch_mat, Vector3.ZERO, Vector3(cw, 1, 0.78)))
			p.append(_sph(0.075 * w, Vector3(-0.19 * w * sh, 0.25, 0), sleeve))
			p.append(_sph(0.075 * w, Vector3(0.19 * w * sh, 0.25, 0), sleeve))
			if female and not bell:
				p.append(_sph(0.055, Vector3(-0.06, 0.15, -0.09), ch_mat, Vector3(1.0, 0.8, 0.7)))
				p.append(_sph(0.055, Vector3(0.06, 0.15, -0.09), ch_mat, Vector3(1.0, 0.8, 0.7)))
			match v:
				"soldier":
					p.append(_cyl(0.085, 0.13, 0.08, Vector3(0, 0.31, 0), "cloth", Vector3.ZERO, Vector3(1.1, 1, 0.9)))
					for i: int in 3:
						p.append(_sph(0.011, Vector3(-0.04, 0.06 + i * 0.08, -0.12), "metal"))
					p.append(_box(Vector3(0.1, 0.16, 0.012), Vector3(0.14, 0.05, -0.1), "dark", Vector3(0, 0, -0.3)))
				"labstaff":
					p.append(_box(Vector3(0.06, 0.2, 0.012), Vector3(-0.06, 0.18, -0.118), "cloth", Vector3(0, 0, 0.18)))
					p.append(_box(Vector3(0.06, 0.2, 0.012), Vector3(0.06, 0.18, -0.118), "cloth", Vector3(0, 0, -0.18)))
					p.append(_box(Vector3(0.05, 0.035, 0.01), Vector3(-0.1, 0.2, -0.125), "patch"))
				"miner":
					p.append(_box(Vector3(0.03, 0.32, 0.014), Vector3(-0.08, 0.14, -0.116), "leather"))
					p.append(_box(Vector3(0.03, 0.32, 0.014), Vector3(0.08, 0.14, -0.116), "leather"))
				"bellringer":
					for i: int in 4:
						p.append(_box(Vector3(0.24, 0.014, 0.02), Vector3(0, 0.06 + i * 0.05, -0.112), "dark"))
					p.append(_cyl(0.07, 0.1, 0.07, Vector3(0, 0.31, 0), "cloth"))
				"nurse":
					p.append(_box(Vector3(0.2, 0.2, 0.014), Vector3(0, 0.13, -0.117), "white"))
					p.append(_box(Vector3(0.46, 0.55, 0.02), Vector3(0, 0.05, 0.13), "cloth2", Vector3(-0.08, 0, 0)))
					p.append(_cyl(0.085, 0.11, 0.06, Vector3(0, 0.31, 0), "white"))
				"villager":
					p.append(_box(Vector3(0.05, 0.26, 0.012), Vector3(-0.055, 0.14, -0.118), "cloth2", Vector3(0, 0, 0.12)))
					p.append(_box(Vector3(0.05, 0.26, 0.012), Vector3(0.055, 0.14, -0.118), "cloth2", Vector3(0, 0, -0.12)))
					if female:
						p.append(_box(Vector3(0.4, 0.3, 0.02), Vector3(0, 0.15, 0.1), "knit", Vector3(-0.15, 0, 0)))
				"technician":
					p.append(_box(Vector3(0.03, 0.3, 0.012), Vector3(0, 0.15, -0.12), "cloth2"))
					p.append(_box(Vector3(0.07, 0.05, 0.01), Vector3(-0.09, 0.22, -0.123), "patch"))
					p.append(_box(Vector3(0.1, 0.07, 0.03), Vector3(0.1, 0.08, -0.115), "cloth2"))
				"sailor":
					for i: int in 3:
						p.append(_sph(0.01, Vector3(-0.05, 0.05 + i * 0.08, -0.122), "brass"))
						p.append(_sph(0.01, Vector3(0.05, 0.05 + i * 0.08, -0.122), "brass"))
					p.append(_box(Vector3(0.1, 0.1, 0.01), Vector3(0, 0.26, -0.11), "white", Vector3(0.3, 0, 0)))
				"dockworker":
					p.append(_cyl(0.08, 0.1, 0.06, Vector3(0, 0.31, 0), "knit", Vector3.ZERO, Vector3(1.1, 1, 0.9)))
					p.append(_cyl(0.02, 0.02, 0.5, Vector3(0.1, 0.14, 0.0), "rope", Vector3(0.0, 0, 0.5), Vector3.ONE, 6))
		"Neck":
			p.append(_cyl(0.048 * w, 0.055 * w, 0.11, Vector3(0, 0.05, 0), "skin"))
			p.append(_box(Vector3(0.03, 0.06, 0.012), Vector3(0.03, 0.05, -0.048), "dark", Vector3(0, 0, 0.3)))
		"Head":
			p.append(_sph(0.115, Vector3(0, 0.11, 0), "skin", Vector3(0.88 * (0.96 if female else 1.0), 1.08, 1.0)))
			p.append(_sph(0.034, Vector3(-0.042, 0.125, -0.086), "dark", Vector3(1.25, 0.85, 0.6)))
			p.append(_sph(0.034, Vector3(0.042, 0.125, -0.086), "dark", Vector3(1.25, 0.85, 0.6)))
			p.append(_sph(0.0135, Vector3(-0.042, 0.124, -0.102), "eye"))
			p.append(_sph(0.0135, Vector3(0.042, 0.124, -0.102), "eye"))
			p.append(_box(Vector3(0.17, 0.026, 0.045), Vector3(0, 0.158, -0.088), "skin"))
			p.append(_box(Vector3(0.026, 0.05, 0.03), Vector3(0, 0.1, -0.112), "skin", Vector3(0.25, 0, 0)))
			p.append(_box(Vector3(0.07, 0.03, 0.01), Vector3(0, 0.058, -0.1), "dark"))
			p.append(_box(Vector3(0.06, 0.012, 0.01), Vector3(0, 0.066, -0.102), "teeth"))
			p.append(_box(Vector3(0.02, 0.05, 0.04), Vector3(-0.1, 0.11, 0), "skin"))
			p.append(_box(Vector3(0.02, 0.05, 0.04), Vector3(0.1, 0.11, 0), "skin"))
			p.append(_box(Vector3(0.04, 0.012, 0.004), Vector3(0.05, 0.19, -0.092), "dark", Vector3(0, 0, 0.6)))
			if female and v != "nurse":
				p.append(_sph(0.12, Vector3(0, 0.14, 0.02), "hair", Vector3(0.92, 0.9, 1.0), true))
				p.append(_sph(0.06, Vector3(0, 0.08, 0.1), "hair", Vector3(1.0, 1.2, 0.8)))
			elif v in ["labstaff", "villager", "sailor", "dockworker", "technician"]:
				p.append(_sph(0.118, Vector3(0, 0.13, 0.005), "hair", Vector3(0.9, 0.95, 1.0), true))
			elif bell:
				p.append(_box(Vector3(0.012, 0.06, 0.012), Vector3(-0.04, 0.22, 0.02), "hair", Vector3(0, 0, 0.5)))
				p.append(_box(Vector3(0.012, 0.05, 0.012), Vector3(0.05, 0.21, 0.04), "hair", Vector3(0, 0, -0.6)))
		"Jaw":
			p.append(_box(Vector3(0.085, 0.035, 0.085), Vector3(0, -0.012, -0.045), "skin"))
			p.append(_box(Vector3(0.055, 0.011, 0.008), Vector3(0, 0.008, -0.086), "teeth"))
		"LeftUpperArm", "RightUpperArm":
			p.append(_cyl(0.055 * w, 0.046 * w, 0.31, Vector3(0, -0.15, 0), sleeve))
			if v == "soldier" or v == "labstaff":
				p.append(_box(Vector3(0.05, 0.1, 0.012), Vector3(0.0, -0.22, 0.05), "cloth", Vector3(0.3, 0, 0)))
		"LeftLowerArm", "RightLowerArm":
			var hand: String = "glove" if v == "labstaff" else ("rubber" if v == "technician" else "skin")
			if bell:
				p.append(_cyl(0.042 * w, 0.033 * w, 0.27, Vector3(0, -0.135, 0), "skin"))
			else:
				p.append(_cyl(0.05 * w, 0.047 * w, 0.13, Vector3(0, -0.065, 0), sleeve))
				p.append(_cyl(0.04 * w, 0.033 * w, 0.16, Vector3(0, -0.19, 0), hand if v in ["labstaff", "technician"] else "skin"))
		"LeftHand", "RightHand":
			var hand2: String = "glove" if v == "labstaff" else ("rubber" if v == "technician" else "skin")
			p.append(_box(Vector3(0.06, 0.085, 0.03), Vector3(0, -0.02, -0.005), hand2))
			for f: float in [-0.021, 0.0, 0.021]:
				p.append(_box(Vector3(0.013, 0.075, 0.013), Vector3(f, -0.085, -0.025), hand2, Vector3(0.55, 0, 0)))
			p.append(_box(Vector3(0.014, 0.05, 0.014), Vector3(0.036, -0.02, -0.02), hand2, Vector3(0.3, 0, -0.5)))
	return p
