extends Node3D
## T-598: every surface texture set the rule covers (data/gravelight/texture_presets.json, TextureRule) on a lit
## panel, for the before and after of an import preset. Two pictures a set into <out>: <set>_near.png, the panel
## straight on with one screen pixel to one texel of a 2048 px picture (what the compression does to it; the
## window's height decides how much of the panel that shows), and
## <set>_far.png, the 1 m panel whole and at a slant (how it holds at a distance, where the mipmaps count).
## Nothing moves and nothing is random, so two runs of the same textures give the same pictures.
## Rendered, in a window off the screen:
##   godot --audio-driver Dummy --position -4000,-4000 --resolution 1280x720 --path .
##     res://gravelight/tools_src/probe_texture_sets.tscn -- --out=C:/dir [--only=concrete,m1919]
## `--compare=<dir a>,<dir b>` draws nothing: for every picture of the same name in both it prints the mean
## difference of a colour value (0 to 255) and the share of pixels where a value differs by more than 16.
## Prints "[tex] ..." lines and "[tex] RESULT: ...".

const FRAMES_A_PICTURE: int = 6

var _out: String = "user://texture_sets"
var _only: PackedStringArray = []
var _panel: MeshInstance3D
var _near: Camera3D
var _far: Camera3D


func _ready() -> void:
	var compare: String = ""
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--only="):
			_only = a.substr(7).split(",", false)
		elif a.begins_with("--compare="):
			compare = a.substr(10)
	if compare != "":
		_compare(compare.get_slice(",", 0), compare.get_slice(",", 1))
		get_tree().quit(0)
		return
	if DisplayServer.get_name() == "headless":
		print("[tex] RESULT: FAIL (the pictures need a renderer)")
		get_tree().quit(1)
		return
	_stage()
	_run.call_deferred()


func _stage() -> void:
	var vp: Viewport = get_viewport()
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_taa = false
	vp.use_debanding = false
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = 1.0
	vp.texture_mipmap_bias = 0.0
	var env: WorldEnvironment = WorldEnvironment.new()
	var e: Environment = Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.18, 0.18, 0.2)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(1, 1, 1)
	e.ambient_light_energy = 0.45
	e.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	e.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.environment = e
	add_child(env)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-28.0, -55.0, 0.0)   # low and from the side: the normal map shows
	sun.light_energy = 1.4
	sun.shadow_enabled = false
	add_child(sun)
	_panel = MeshInstance3D.new()
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	_panel.mesh = quad
	add_child(_panel)
	_near = Camera3D.new()
	_near.projection = Camera3D.PROJECTION_ORTHOGONAL
	_near.size = 0.5   # (set again in _run from the window's real height: one pixel to one texel of a 2048 px picture)
	_near.position = Vector3(0.0, 0.0, 2.0)
	add_child(_near)
	_far = Camera3D.new()
	_far.fov = 40.0
	add_child(_far)
	_far.look_at_from_position(Vector3(1.9, -0.55, 1.5), Vector3(0.0, 0.0, 0.0), Vector3.UP)


## The sets: [{name, colour, normal, packed}] (paths under res://, "" for a picture a set has not got).
func _sets() -> Array:
	var rules: Dictionary = TextureRule.rules()
	var textures: Dictionary = TextureRule.surface_textures(rules)
	var by_key: Dictionary = {}
	for rel: String in textures:
		var key: String = TextureRule.set_key(rules, rel)
		if not by_key.has(key):
			var stem: String = key.get_slice("|", 1)
			var label: String = stem if stem != "" else key.get_slice("|", 0).get_file()
			if (rules.get("files", {}) as Dictionary).has(rel):
				label = rel.get_base_dir().get_file() + "_" + rel.get_file().get_basename()
			by_key[key] = {"name": label, "colour": "", "normal": "", "packed": ""}
		by_key[key][str(textures[rel])] = rel
	var out: Array = []
	for key: String in by_key:
		var s: Dictionary = by_key[key]
		var keep: bool = _only.is_empty()
		for word: String in _only:
			if str(s["name"]).contains(word):
				keep = true
		if keep:
			out.append(s)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a["name"]) < str(b["name"]))
	return out


func _material(s: Dictionary) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if str(s["colour"]) != "":
		mat.albedo_texture = load("res://" + str(s["colour"])) as Texture2D
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR if (mat.albedo_texture != null and mat.albedo_texture.has_alpha()) else BaseMaterial3D.TRANSPARENCY_DISABLED
	if str(s["normal"]) != "":
		mat.normal_enabled = true
		mat.normal_texture = load("res://" + str(s["normal"])) as Texture2D
	if str(s["packed"]) != "":
		var packed: Texture2D = load("res://" + str(s["packed"])) as Texture2D
		mat.ao_enabled = true
		mat.ao_texture = packed
		mat.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		mat.roughness_texture = packed
		mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		mat.metallic = 1.0
		mat.metallic_texture = packed
		mat.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	return mat


func _run() -> void:
	var dir: String = ProjectSettings.globalize_path(_out) if _out.begins_with("user://") or _out.begins_with("res://") else _out
	DirAccess.make_dir_recursive_absolute(dir)
	var sets: Array = _sets()
	var saved: int = 0
	for _i: int in 20:   # (the game's settings size the window in its first frames)
		await get_tree().process_frame
	var window: Vector2 = Vector2(get_viewport().get_texture().get_size())   # (the picture's own size, not the canvas's)
	_near.size = window.y / 2048.0
	print("[tex] the pictures are %d x %d; the near view shows %.2f m of the 1 m panel from top to bottom" % [int(window.x), int(window.y), _near.size])
	for s: Dictionary in sets:
		_panel.material_override = _material(s)
		for view: String in ["near", "far"]:
			(_near if view == "near" else _far).make_current()
			for _i: int in FRAMES_A_PICTURE:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var img: Image = get_viewport().get_texture().get_image()
			if img != null and img.save_png(dir.path_join("%s_%s.png" % [str(s["name"]), view])) == OK:
				saved += 1
	print("[tex] %d sets, %d pictures into %s" % [sets.size(), saved, dir])
	print("[tex] RESULT: %s" % ("PASS" if saved == sets.size() * 2 and saved > 0 else "FAIL (pictures missing)"))
	get_tree().quit(0 if saved == sets.size() * 2 and saved > 0 else 1)


func _compare(dir_a: String, dir_b: String) -> void:
	var d: DirAccess = DirAccess.open(dir_a)
	if d == null or DirAccess.open(dir_b) == null:
		print("[tex] RESULT: FAIL (a folder is missing)")
		return
	var rows: Array = []
	var files: PackedStringArray = d.get_files()
	files.sort()
	for f: String in files:
		if f.get_extension().to_lower() != "png" or not FileAccess.file_exists(dir_b.path_join(f)):
			continue
		var a: Image = Image.load_from_file(dir_a.path_join(f))
		var b: Image = Image.load_from_file(dir_b.path_join(f))
		if a == null or b == null or a.get_size() != b.get_size():
			print("[tex] %s: not the same size" % f)
			continue
		a.convert(Image.FORMAT_RGB8)
		b.convert(Image.FORMAT_RGB8)
		var pa: PackedByteArray = a.get_data()
		var pb: PackedByteArray = b.get_data()
		var sum: int = 0
		var over: int = 0
		var i: int = 0
		var n: int = pa.size()
		while i < n:
			var d0: int = absi(pa[i] - pb[i])
			var d1: int = absi(pa[i + 1] - pb[i + 1])
			var d2: int = absi(pa[i + 2] - pb[i + 2])
			sum += d0 + d1 + d2
			if d0 > 16 or d1 > 16 or d2 > 16:
				over += 1
			i += 3
		rows.append([float(sum) / float(maxi(1, n)), 100.0 * float(over) / float(maxi(1, n / 3)), f])
	rows.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) > float(y[0]))
	var total: float = 0.0
	for r: Array in rows:
		total += float(r[0])
		print("[tex] %-52s mean difference %5.2f, over 16 in %5.2f %% of the pixels" % [str(r[2]), float(r[0]), float(r[1])])
	print("[tex] RESULT: %d pictures compared, mean difference %.2f of 255 (the largest: %s, %.2f)" % [rows.size(), total / float(maxi(1, rows.size())),
		str(rows[0][2]) if not rows.is_empty() else "-", float(rows[0][0]) if not rows.is_empty() else 0.0])
