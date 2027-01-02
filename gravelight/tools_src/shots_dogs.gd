extends Node3D
## The dogs on a plain floor in the game's own light (T-644), window off the screen: every trick and gait, and the dead ones.
##   Godot --path . --position -4000,-4000 --audio-driver Dummy res://gravelight/tools_src/shots_dogs.tscn -- --out=<folder>
const SHOTS: Array = [
	["stand", "shepherd", 0, {}], ["gear1", "shepherd", 1, {}], ["gear4", "shepherd", 4, {}], ["pant", "shepherd", 0, {"pant": 1.0, "wag": 1.0}], ["bite", "shepherd", 0, {"bite": 1.0}], ["howl", "shepherd", 4, {"howl": 1.0}],
	["walk", "shepherd", 2, {"speed": 1.4}], ["trot", "shepherd", 0, {"speed": 3.0}], ["run", "shepherd", 0, {"speed": 6.5}],
	["dead_stand", "dead", 0, {}], ["dead_run", "dead", 0, {"speed": 6.0}], ["dead_bite", "dead", 0, {"bite": 1.0, "leap": 1.0}], ["dead_down", "dead", 0, {"collapse": 1.0}], ["hound", "hound", 0, {}], ["hound_bite", "hound", 0, {"bite": 1.0, "crouch": 0.5}]]
var _out: String = "user://dogs"
var _only: PackedStringArray = []
var _cam: Camera3D


func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="): _out = a.substr(6)
		if a.begins_with("--only="): _only = a.substr(7).split(",")
	DirAccess.make_dir_recursive_absolute(_out)
	var we: WorldEnvironment = WorldEnvironment.new()
	var e: Environment = Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.36, 0.38, 0.42)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.62, 0.68, 0.8)
	e.ambient_light_energy = 0.7
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.ssao_enabled = true
	we.environment = e
	add_child(we)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, 145, 0)
	sun.light_energy = 2.0
	sun.light_color = Color(1.0, 0.93, 0.82)
	sun.shadow_enabled = true
	add_child(sun)
	var floor_mi: MeshInstance3D = MeshInstance3D.new()
	var pm: PlaneMesh = PlaneMesh.new()
	pm.size = Vector2(30, 30)
	floor_mi.mesh = pm
	floor_mi.material_override = MaterialLibrary.build("floorboards", {})
	add_child(floor_mi)
	_cam = Camera3D.new()
	_cam.fov = 32
	add_child(_cam)
	_run.call_deferred()


func _shot(nm: String, rig: DogRig, side: float = 1.0) -> void:
	var s: float = rig.scale.x
	var up: float = 0.45 if nm.begins_with("trick_flip") else 0.0
	_cam.global_position = Vector3(1.45 * side, 0.8 + up, -1.65 - up) * s
	_cam.look_at(Vector3(0, 0.36 + up, -0.05) * s)
	for i: int in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_jpg("%s/%s.jpg" % [_out, nm], 0.92)
	print("[shots_dogs] ", nm)


func _run() -> void:
	for i: int in 20:
		await get_tree().process_frame
	for s: Array in SHOTS:
		if not _only.is_empty() and not _only.has(str(s[0])):
			continue
		var rig: DogRig = DogRig.new(s[1])
		rig.scale = Vector3.ONE * (1.9 if s[1] == "hound" else 1.0)
		add_child(rig)
		rig.phase = 0.3
		rig.set_gear(s[2])
		for k: String in s[3]:
			rig.set(k, s[3][k])
		for i: int in 30:
			rig.tick(0.033)
		await _shot(str(s[0]), rig)
		rig.queue_free()
	for r: Dictionary in DogTricks.list():
		var id: String = r["id"]
		if not _only.is_empty() and not _only.has("trick_" + id) and not _only.has("tricks"):
			continue
		var dog: DogRig = DogRig.new("shepherd")
		add_child(dog)
		dog.set_gear(1)
		var n: float = float(r["s"])
		var at: Array = [0.5] if id != "roll" and id != "flip" else [0.38, 0.5, 0.62]
		var t: float = 0.0
		var k2: int = 0
		while t < n and k2 < at.size():
			t += 0.02
			DogTricks.apply(dog, id, t, n)
			dog.tick(0.02)
			if t >= n * float(at[k2]):
				await _shot("trick_%s_%d" % [id, k2], dog)
				k2 += 1
		dog.queue_free()
	print("[shots_dogs] DONE")
	get_tree().quit()
