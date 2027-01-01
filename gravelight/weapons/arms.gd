class_name Arms
extends RefCounted
## Per-character first-person arms (UPDATE_05 section 2 "Arms", T-089): the hand, forearm and sleeve meshes
## WeaponHolder puts on its two-bone IK rig, loaded from assets/ours/arms/<character>.glb (made by
## tools_src/blender/arms/make_arms.py in exactly the frames of the procedural arms in WeaponModels, so the IK,
## the sway and the reload choreography are untouched):
##   hand(left, grip_radius, pose)  "fist" / "trigger" (right: index finger on the trigger) / "open" (left: a looser
##                                  cup for a handguard), the nearest of three grip radii (14 / 19 / 27 mm);
##   forearm()                      the cuff piece (origin = wrist, +Y up the forearm);
##   sleeve()                       a unit sleeve tube the holder stretches between wrist, elbow and shoulder.
## The character is GameState.character_of(the holder's player) (Dutch, Peg, Deacon, Wren, Bolt, Vendelin;
## docs/gravelight/CHARACTERS.md). A character without a set falls back to Dutch's; without any GLB (or with
## GLSettings "greybox_arms") the procedural WeaponModels arms are used, so nothing depends on the files.

const SCULPT := preload("res://gravelight/weapons/field_hands.gd")
const DIR: String = "res://assets/ours/arms/"
const FALLBACK: StringName = &"dutch"
const RADII: Dictionary = {"s": 0.014, "m": 0.019, "l": 0.027}

static var _scenes: Dictionary = {}     # character -> Node3D (the instantiated GLB, kept as a mesh library)
static var _missing: Dictionary = {}    # character -> true when the GLB is absent


## The arms set a player uses: their survivor's, or Dutch's when that survivor has no set yet.
static func character_for(player: Player) -> StringName:
	var ch: StringName = GameState.character_of(player.player_id) if player != null else GameState.character_id
	if ch == &"" or not available(ch):
		return FALLBACK if available(FALLBACK) else &""
	return ch


## True when a GLB for this character is in the project (and imported).
static func available(ch: StringName) -> bool:
	if bool(GLSettings.values.get("greybox_arms", false)):
		return false
	if _missing.has(ch):
		return false
	if _scenes.has(ch):
		return true
	var path: String = DIR + String(ch) + ".glb"
	if not ResourceLoader.exists(path):
		if not MapPacks.pending():   # T-139: in the browser the arms arrive with a game pack; don't remember a miss before
			_missing[ch] = true
		return false
	var ps: PackedScene = load(path) as PackedScene
	if ps == null:
		_missing[ch] = true
		return false
	_scenes[ch] = ps.instantiate()
	return true


static func _mesh(ch: StringName, node_name: String, outfit: String = "") -> Mesh:
	if not available(ch):
		return null
	if OutfitLook.signature(outfit) == "":
		outfit = ""
	var key: String = String(ch) + "|" + node_name + ("|" + outfit if outfit != "" else "")
	if bool(GLSettings.values.get("plain_arms", false)):
		key += "|plain"
	if _dressed.has(key):
		return _dressed[key]
	var n: MeshInstance3D = (_scenes[ch] as Node).find_child(node_name, true, false) as MeshInstance3D
	var m: Mesh = n.mesh if n != null else null
	if m != null and not bool(GLSettings.values.get("plain_arms", false)):
		if node_name.begins_with("Hand"):
			var radius: float = RADII[node_name.get_slice("_", 2)]
			m = SCULPT.new().hand(m, node_name.begins_with("HandL"), radius, node_name.get_slice("_", 1))
		elif node_name in ["Sleeve", "Forearm"]:
			m = SCULPT.new().sleeve(m, node_name == "Sleeve", ch)
		m = dress(m, outfit, ch)
		if node_name.begins_with("Hand") and m.surface_get_arrays(0)[Mesh.ARRAY_BONES] != null:
			m.set_meta("wrist_pivot", hand_wrist(node_name.begins_with("HandL"), RADII[node_name.get_slice("_", 2)]))
	_dressed[key] = m
	return m


## T-302: the arms slot a surface belongs to, from its material name (make_arms.py): "sleeve" (sleeve, cuff),
## "glove" (glove, palm, strap) or "" (skin, buttons: never recoloured).
static func slot_of(sm: StandardMaterial3D) -> String:
	var nm: String = String(sm.resource_name).to_lower()
	if nm.begins_with("sleeve") or nm.begins_with("cuff"):
		return "sleeve"
	if nm.begins_with("glove") or nm.begins_with("palm") or nm.begins_with("strap"):
		return "glove"
	return ""


# ------------------------------------------------------------------ the surface detail (2026-11-12)

## 2026-11-12 (the owner: the first-person hands were "plain untextured shapes"): every surface of the arms GLB
## (flat Principled colours) is drawn with arms.gdshader: its colour, roughness and metal kept, the ambientCG
## fabric or leather laid over it in object space, a pore grain on skin. GLSettings "plain_arms" keeps the GLB's own.
const ARMS_SHADER: String = "res://assets/materials/shaders/arms.gdshader"
const DETAIL: Dictionary = {
	"fabric": ["res://assets/third_party/ambientcg/fabric-031/textures/Fabric031_", 7.0, 0.55, 0.32],    # [path prefix, repeats/m, albedo, normal]
	"leather": ["res://assets/third_party/ambientcg/leather-014/textures/Leather014_", 5.0, 0.55, 0.45],
	"skin": ["", 34.0, 0.0, 0.18],
	"metal": ["res://assets/third_party/ambientcg/leather-014/textures/Leather014_", 20.0, 0.0, 0.08],
}
static var _dressed: Dictionary = {}    # "<character>|<node>" -> Mesh
static var _shader_mats: Dictionary = {}
static var _means: Dictionary = {}


## A copy of `src` whose surfaces use the arms shader (the mesh data is shared, only the materials differ).
## T-302: `outfit` recolours the sleeve and glove surfaces with the outfit's colours (OutfitLook.arms_color), so the
## first-person arms match the outfit your squad sees; skin and buttons keep theirs.
static func dress(src: Mesh, outfit: String = "", character: StringName = &"") -> Mesh:
	var m: Mesh = src.duplicate(false)
	var person := PeopleBodies.row(String(character))
	var palette: Dictionary = person.get("palette", {})
	var overrides := OutfitLook.look_of(outfit)
	for si: int in m.get_surface_count():
		var sm: StandardMaterial3D = m.surface_get_material(si) as StandardMaterial3D
		if sm != null:
			var mat: Material = material_for(sm)
			var slot: String = slot_of(sm)
			var key := OutfitLook.arms_key(outfit, slot) if slot != "" else ""
			var col: Variant = OutfitLook.arms_color(outfit, slot) if outfit != "" and slot != "" else null
			var rough := sm.roughness
			if palette.has(key):
				var look := PeopleBodies.look_of(String(character), key, false, outfit)
				if col == null:
					col = (look[0] as Color).linear_to_srgb()
				if overrides.has(key):
					rough = float(look[1])
			elif col == null and outfit != "" and slot != "" and OutfitLook.arms_wear(outfit, slot) > 0.0:
				col = OutfitLook.worn(sm.albedo_color, OutfitLook.arms_wear(outfit, slot))
			elif kind_of(sm) == "skin" and person.has("tone"):
				var tone: Array = person.tone
				col = sm.albedo_color.lerp(Color(tone[0], tone[1], tone[2]).linear_to_srgb(), 0.45)
				rough = 0.55
			if col is Color and mat is ShaderMaterial:
				mat = (mat as ShaderMaterial).duplicate() as ShaderMaterial
				(mat as ShaderMaterial).set_shader_parameter("base_color", col as Color)
				(mat as ShaderMaterial).set_shader_parameter("roughness", rough)
			elif col is Color and mat is StandardMaterial3D:
				mat = (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
				(mat as StandardMaterial3D).albedo_color = col as Color
			if slot == "sleeve" and person.has("arms") and mat is ShaderMaterial:
				mat = _weathered(mat as ShaderMaterial, person["arms"])
			m.surface_set_material(si, mat)
	return m


## T-629: a pale sleeve is the brightest thing on the screen, so the near one wears the winter (people.json `arms`:
## sleeve_max_luma the linear luminance its cloth is held under, grime 0..1). The colour itself stays the survivor's or
## the outfit's (base_color), so a dark outfit keeps its own value and only gets dirtier.
static func _weathered(src: ShaderMaterial, cfg: Dictionary) -> ShaderMaterial:
	var m: ShaderMaterial = src.duplicate() as ShaderMaterial
	var c: Color = (m.get_shader_parameter("base_color") as Color).srgb_to_linear()
	var luma: float = c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722
	m.set_shader_parameter("shade", minf(1.0, float(cfg.get("sleeve_max_luma", 1.0)) / maxf(luma, 0.001)))
	m.set_shader_parameter("grime", clampf(float(cfg.get("grime", 0.0)), 0.0, 1.0))
	return m


## The kind of detail a surface gets, from its material's name (make_arms.py: glove, palm, skin, strap, cuff,
## sleeve, button) and its look: metal (Vendelin's brass hands, buttons), leather (smooth gloves, palms, straps),
## fabric (sleeves, cuffs, wool and work gloves: rough), skin.
static func kind_of(sm: StandardMaterial3D) -> String:
	var nm: String = String(sm.resource_name).to_lower()
	if sm.metallic > 0.5 or nm.begins_with("button"):
		return "metal"
	if nm.begins_with("skin"):
		return "skin"
	if nm.begins_with("sleeve") or nm.begins_with("cuff"):
		return "fabric"
	if nm.begins_with("glove") or nm.begins_with("palm") or nm.begins_with("strap"):
		return "leather" if sm.roughness <= 0.78 else "fabric"
	return "fabric"


static func material_for(sm: StandardMaterial3D) -> Material:
	if _shader_mats.has(sm):
		return _shader_mats[sm]
	var sh: Shader = load(ARMS_SHADER) as Shader
	if sh == null:
		return sm
	var kind: String = kind_of(sm)
	var d: Array = DETAIL[kind]
	var pre: String = str(d[0])
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("base_color", sm.albedo_color)
	m.set_shader_parameter("roughness", sm.roughness)
	m.set_shader_parameter("metallic", sm.metallic)
	m.set_shader_parameter("kind", ["fabric", "leather", "skin", "metal"].find(kind))
	if kind == "skin":
		m.set_shader_parameter("skin_grain", ZombieBody.skin_material("living").get_shader_parameter("noise_tex"))
		m.set_shader_parameter("detail_scale", float(d[1]))
		_shader_mats[sm] = m
		return m
	for slot: String in ["albedo", "normal", "orm"]:
		var t: Texture2D = load(pre + slot + ".png") as Texture2D if ResourceLoader.exists(pre + slot + ".png") else null
		if t != null:
			m.set_shader_parameter("detail_" + slot, t)
	m.set_shader_parameter("detail_mean", _mean_of(pre + "albedo.png"))
	m.set_shader_parameter("detail_scale", float(d[1]))
	m.set_shader_parameter("albedo_amount", float(d[2]))
	m.set_shader_parameter("normal_strength", float(d[3]))
	m.set_shader_parameter("orm_amount", 0.0 if kind == "metal" or kind == "skin" else 0.5)
	_shader_mats[sm] = m
	return m


## The mean luminance of a detail texture (sampled on a grid), so the detail centres on the character's colour.
static func _mean_of(path: String) -> float:
	if _means.has(path):
		return _means[path]
	var mean: float = 0.5
	var t: Texture2D = load(path) as Texture2D if ResourceLoader.exists(path) else null
	var img: Image = t.get_image() if t != null else null
	if img != null:
		if img.is_compressed():
			img.decompress()
		var sum: float = 0.0
		var cnt: int = 0
		var step: int = maxi(1, img.get_width() / 32)
		for y: int in range(0, img.get_height(), step):
			for x: int in range(0, img.get_width(), step):
				# detail_albedo is sampled as source_color in the shader.
				var c: Color = img.get_pixel(x, y).srgb_to_linear()
				sum += (c.r + c.g + c.b) / 3.0
				cnt += 1
		if cnt > 0:
			mean = sum / float(cnt)
	_means[path] = mean
	return mean


static func _radius_key(r: float) -> String:
	var best: String = "m"
	var best_d: float = INF
	for k: String in RADII.keys():
		var d: float = absf(float(RADII[k]) - r)
		if d < best_d:
			best_d = d
			best = k
	return best


## A hand mesh in the fist frame (origin = centre of the gripped part, grip axis +Y, palm +X for the right hand).
## null when the character has no set (the holder then uses WeaponModels.hand_mesh).
## `outfit` (T-302): the outfit the arms' sleeves and gloves follow ("" = the survivor's own).
static func hand(ch: StringName, left: bool, grip_radius: float, pose: String = "fist", outfit: String = "") -> Mesh:
	var p: String = pose
	if left and p == "trigger":
		p = "fist"
	if not left and p == "open":
		p = "fist"
	return _mesh(ch, "Hand%s_%s_%s" % ["L" if left else "R", p, _radius_key(grip_radius)], outfit)


## The fingers stay on the weapon. Steer the last rings of the palm towards
## the IK elbow. A halfway rotation keeps the wrist full at a deep bend.
static func pose_wrist(hand: Node3D, wrist: Vector3, direction: Vector3) -> Vector3:
	var mesh := hand.get_node("Mesh") as MeshInstance3D
	if mesh.mesh == null or not mesh.mesh.has_meta("wrist_pivot"):
		return direction
	var rig := hand.get_node_or_null("WristRig") as Skeleton3D
	if rig == null:
		rig = Skeleton3D.new()
		rig.name = "WristRig"
		hand.add_child(rig)
		var skin := Skin.new()
		for bone: String in ["Grip", "Wrist", "Cuff"]:
			var i := rig.add_bone(bone)
			skin.add_bind(i, Transform3D.IDENTITY)
		mesh.skeleton = NodePath("../WristRig")
		mesh.skin = skin
	var pivot: Vector3 = mesh.mesh.get_meta("wrist_pivot")
	var frame := hand.transform.basis.orthonormalized()
	var axis := frame.inverse() * direction
	var fit: Dictionary = GLData.table("gunfeel")["viewmodel_fit"]
	var limit := deg_to_rad(float(fit["wrist_bend_deg"]))
	if axis.z < cos(limit):
		var lateral := Vector3(axis.x, axis.y, 0)
		if lateral.is_zero_approx():
			lateral = Vector3.DOWN
		axis = Vector3.BACK * cos(limit) + lateral.normalized() * sin(limit)
	var turn := Quaternion(Vector3.BACK, axis.normalized())
	for i: int in [1, 2]:
		var q := Quaternion.IDENTITY.slerp(turn, 0.5) if i == 1 else turn
		rig.set_bone_pose_rotation(i, q)
		rig.set_bone_pose_position(i, wrist - q * pivot)
	return frame * axis


## The forearm cuff piece (origin = wrist, +Y up the forearm), or null.
static func forearm(ch: StringName, outfit: String = "") -> Mesh:
	return _mesh(ch, "Forearm", outfit)


## The unit sleeve tube (height 1 along Y, centred), or null.
static func sleeve(ch: StringName, outfit: String = "") -> Mesh:
	return _mesh(ch, "Sleeve", outfit)


## T-302: the outfit a player's first-person arms wear: their equipped outfit for the survivor the arms are
## (Net.identity: your own profile offline, the roster copy online). "" for a survivor without outfits.
static func outfit_for(player: Player, ch: StringName) -> String:
	if player == null:
		return ""
	var outs: Variant = Net.identity(player.player_id).get("outfits", {})
	var o: String = str((outs as Dictionary).get(String(ch), "")) if outs is Dictionary else ""
	return o if Cosmetics.outfit_fits(String(ch), o) else ""


## The wrist point of a hand in its frame: the same as the procedural hand's, so the IK chain is unchanged.
static func hand_wrist(left: bool, grip_radius: float) -> Vector3:
	return WeaponModels.hand_wrist(left, grip_radius)


## Drops the cached sets (tests, regenerated GLBs).
static func reset() -> void:
	for n: Node in _scenes.values():
		n.free()
	_scenes.clear()
	_missing.clear()
	_dressed.clear()
