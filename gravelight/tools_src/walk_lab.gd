extends Node3D
## T-647's ruler: does a sole that is down stay where it landed? A body seen from outside (RemoteBody) is walked in
## eight directions at the game's speeds and the speed of its lower foot over the floor is measured; the same with the
## old legs (body_stride off) beside it. `--shots` also draws a strip of a strafe, a step back and a sprint, each frame
## with a mark where the soles landed.
##   Godot ... res://gravelight/tools_src/walk_lab.tscn -- [--out=<folder>] [--shots]
const DT: float = 1.0 / 60.0
const SPEEDS: Array = [[1.6, 0, "walk slow"], [4.5, 0, "walk"], [2.4, NetMatch.PF_CROUCH, "crouch"], [6.8, NetMatch.PF_SPRINT, "sprint"]]
var _out: String = "user://walk_lab"
var _shots: bool = false


func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="): _out = a.substr(6)
		elif a == "--shots": _shots = true
	DirAccess.make_dir_recursive_absolute(_out)
	_run.call_deferred()


func _body(gun: StringName) -> RemoteBody:
	var b: RemoteBody = RemoteBody.new()
	add_child(b)
	b.setup(&"dutch", 10)
	b.set_weapon(gun)
	(b.get("_tag") as Label3D).hide()
	return b


## [median, 90th percentile] of the lower foot's speed over the floor as a share of the body's speed.
func _slide(deg: float, speed: float, flags: int) -> Array:
	var b: RemoteBody = _body(&"thompson")
	var dir: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(deg))
	var rig: PersonRig = b.person
	var last: Array = [Vector3.ZERO, Vector3.ZERO]
	var got: Array[float] = []
	for f: int in 260:
		b.position += dir * speed * DT
		b.update_pose(DT, speed, 0.0, flags | NetMatch.PF_FLOOR)
		var now: Array = [rig.bone_world("LeftFoot"), rig.bone_world("RightFoot")]
		if f > 80:
			var k: int = 0 if (now[0] as Vector3).y < (now[1] as Vector3).y else 1
			# a sole is down while it is the lower one and hardly rises
			if absf((now[k] as Vector3).y - (last[k] as Vector3).y) < 0.004:
				var v: Vector3 = ((now[k] as Vector3) - (last[k] as Vector3)) / DT
				got.append(Vector2(v.x, v.z).length() / speed)
		last = now
	b.free()
	got.sort()
	return [got[got.size() / 2], got[int(got.size() * 0.9)]] if got.size() > 8 else [-1.0, -1.0]


func _run() -> void:
	await get_tree().process_frame
	var table: Dictionary = GLData.table("movement")["body_stride"]
	for on: bool in [false, true]:
		table["enabled"] = on
		print("[walk] %s" % ("planted steps" if on else "the old legs"))
		for s: Array in SPEEDS:
			var line: String = "[walk]   %-10s" % s[2]
			for deg: int in ([0, 20, -20] if str(s[2]) == "sprint" else [0, 45, 90, 135, 180, -135, -90, -45]):
				var r: Array = _slide(float(deg), float(s[0]), int(s[1]))
				line += "  %4d:%.2f/%.2f" % [deg, r[0], r[1]]
			print(line)
	if _shots:
		await _strips()
	get_tree().quit()


func _strips() -> void:
	var we: WorldEnvironment = WorldEnvironment.new()
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.13, 0.14, 0.17)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.6, 0.65)
	env.ambient_light_energy = 0.8
	we.environment = env
	add_child(we)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 35, 0)
	sun.light_energy = 1.5
	sun.shadow_enabled = true
	add_child(sun)
	var fl: MeshInstance3D = MeshInstance3D.new()
	var pm: PlaneMesh = PlaneMesh.new()
	pm.size = Vector2(60, 60)
	fl.mesh = pm
	fl.material_override = Interactable.greybox_mat(Color(0.3, 0.29, 0.27))
	add_child(fl)
	var cam: Camera3D = Camera3D.new()
	add_child(cam)
	cam.fov = 38.0
	cam.current = true
	for job: Array in [["ahead", 0.0, 4.5, 0], ["strafe", 90.0, 4.5, 0], ["back", 180.0, 3.9, 0], ["sprint", 0.0, 6.8, NetMatch.PF_SPRINT], ["crouch", -90.0, 2.4, NetMatch.PF_CROUCH]]:
		for on: bool in [false, true]:
			(GLData.table("movement")["body_stride"] as Dictionary)["enabled"] = on
			var b: RemoteBody = _body(&"thompson")
			var dir: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(float(job[1])))
			for f: int in 120:
				b.position += dir * float(job[2]) * DT
				b.update_pose(DT, float(job[2]), 0.0, int(job[3]) | NetMatch.PF_FLOOR)
			var sheet: Image = Image.create(8 * 320, 480, false, Image.FORMAT_RGB8)
			var at: Vector3 = b.position
			for k: int in 8:
				cam.global_position = at + Vector3(3.6, 1.5, -3.4) + dir * 0.35
				cam.look_at(at + Vector3(0, 0.85, 0) + dir * 0.35, Vector3.UP)
				await get_tree().process_frame
				await RenderingServer.frame_post_draw
				var img: Image = get_viewport().get_texture().get_image()
				img.convert(Image.FORMAT_RGB8)
				var h: int = img.get_height()
				img = img.get_region(Rect2i((img.get_width() - h * 2 / 3) / 2, 0, h * 2 / 3, h))
				img.resize(320, 480, Image.INTERPOLATE_LANCZOS)
				sheet.blit_rect(img, Rect2i(0, 0, 320, 480), Vector2i(k * 320, 0))
				for f: int in 4:
					b.position += dir * float(job[2]) * DT
					b.update_pose(DT, float(job[2]), 0.0, int(job[3]) | NetMatch.PF_FLOOR)
			sheet.save_png(_out.path_join("%s_%s.png" % [job[0], "new" if on else "old"]))
			b.free()
	print("[walk] strips in ", _out)
