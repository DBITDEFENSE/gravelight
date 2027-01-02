extends Node3D
## Portraits of the wonder weapons (T-646): each one alone on a dark ground, lit like a museum piece, in the game's own
## shaders, for the launcher's news and the guide.
##   Godot --path . --position -4000,-4000 --audio-driver Dummy --resolution 1600x900 res://gravelight/tools_src/wonder_beauty.tscn
##     -- --out=<folder> [--only=ashlight,undertow] [--up] (the Crucible version)
const IDS: Array[StringName] = [&"ashlight", &"totenglocke", &"elmsfeuer", &"lodestone", &"undertow", &"moon_sickle", &"suncatcher"]
## Where each is seen from (yaw, pitch in degrees; the muzzle points left).
const FROM: Dictionary = {"ashlight": [-62.0, 14.0], "totenglocke": [-48.0, 16.0], "elmsfeuer": [-66.0, 16.0], "lodestone": [-58.0, 8.0], "undertow": [-66.0, 14.0],
	"moon_sickle": [-58.0, 24.0], "suncatcher": [-62.0, 14.0]}
var _out: String = "user://wonder_beauty"
var _only: PackedStringArray = []
var _up: bool = false


func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="): _out = a.substr(6)
		elif a.begins_with("--only="): _only = a.substr(7).split(",")
		elif a == "--up": _up = true
	DirAccess.make_dir_recursive_absolute(_out)
	_run.call_deferred()


func _light(at: Vector3, energy: float, color: Color, size: float, range_m: float = 6.0) -> void:
	var l: OmniLight3D = OmniLight3D.new()
	l.position = at
	l.light_energy = energy
	l.light_color = color
	l.light_size = size
	l.omni_range = range_m
	l.light_specular = 0.28
	add_child(l)


func _run() -> void:
	var we: WorldEnvironment = WorldEnvironment.new()
	var env: Environment = Environment.new()
	var sky: Sky = Sky.new()
	var sm: ProceduralSkyMaterial = ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.55, 0.6, 0.72)
	sm.sky_horizon_color = Color(0.16, 0.15, 0.15)
	sm.ground_horizon_color = Color(0.14, 0.12, 0.1)
	sm.ground_bottom_color = Color(0.03, 0.025, 0.02)
	sky.sky_material = sm
	env.sky = sky
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.022, 0.021, 0.024)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 1.1
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.glow_enabled = true
	env.glow_intensity = 0.16
	env.glow_hdr_threshold = 1.8
	we.environment = env
	add_child(we)
	get_viewport().msaa_3d = Viewport.MSAA_8X
	_light(Vector3(-1.4, 1.5, 0.9), 3.0, Color(1.0, 0.9, 0.76), 0.5)
	_light(Vector3(-0.6, 0.9, -1.9), 2.6, Color(0.6, 0.75, 1.0), 0.3)
	_light(Vector3(1.6, 1.1, 0.4), 1.6, Color(1.0, 0.72, 0.5), 0.3)
	_light(Vector3(-1.2, -1.0, 0.6), 0.5, Color(0.7, 0.6, 0.9), 0.5)
	var cam: Camera3D = Camera3D.new()
	cam.fov = 24.0
	add_child(cam)
	cam.current = true
	for id: StringName in IDS:
		if not _only.is_empty() and not _only.has(String(id)):
			continue
		var gun: Node3D = WeaponModels.build(id, _up)
		add_child(gun)
		var box: AABB = WeaponModels.model_bounds(gun)
		var f: Array = FROM[String(id)]
		var dir: Vector3 = Vector3.BACK.rotated(Vector3.RIGHT, deg_to_rad(-float(f[1]))).rotated(Vector3.UP, deg_to_rad(float(f[0])))
		var c: Vector3 = box.get_center()
		cam.position = c + dir * 3.0
		cam.look_at(c, Vector3.UP)
		# as near as it fits: the box's corners on the screen
		var far: float = 0.0
		var tan_h: float = tan(deg_to_rad(cam.fov * 0.5))
		for i: int in 8:
			var p: Vector3 = cam.global_transform.affine_inverse() * box.get_endpoint(i)
			far = maxf(far, maxf(absf(p.y) / tan_h, absf(p.x) / (tan_h * 16.0 / 9.0)) + (p.z + 3.0))
		cam.position = c + dir * far * 1.04
		cam.look_at(c, Vector3.UP)
		for i: int in 14:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(_out.path_join(String(id) + ("_up" if _up else "") + ".png"))
		print("[beauty] ", id)
		gun.queue_free()
		await get_tree().process_frame
	get_tree().quit()
