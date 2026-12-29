extends Node
## T-600, the looking pass for the weather: One Front's Inn in every kind, from the yard and along the road, by night
## and at noon, and what each kind costs a frame. Rendered, in a window off the screen:
##   --position -4000,-4000 --audio-driver Dummy --disable-vsync --path . res://gravelight/tools_src/shots_weather.tscn
##     -- --out=D:/somewhere [--kinds=mist,blizzard] [--map=res://...] [--secs=4]
## Headless it visits every view and saves nothing.
const VIEWS := [
	["yard", [30.0, 1.7, 47.0], [16.0, 3.0, 16.0]],
	["road", [-6.0, 1.7, -8.0], [40.0, 2.5, -14.0]],
	["taproom", [12.0, 1.7, 8.0], [22.0, 1.6, 8.0]],
]
var _out := ""
var _kinds: PackedStringArray = ["clear", "flurries", "snow", "mist", "gale", "blizzard"]
var _scene := "res://gravelight/maps/front_inn.tscn"
var _secs := 4.0


func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--kinds="):
			_kinds = a.substr(8).split(",", false)
		elif a.begins_with("--map="):
			_scene = a.substr(6)
		elif a.begins_with("--secs="):
			_secs = float(a.substr(7))
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), true)
	ProfileSave.path = "user://_qa_shots_weather_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_shots_weather_settings.cfg"
	GLSettings.values["bot_local_ai"] = false
	_run.call_deferred()


func _run() -> void:
	var headless: bool = DisplayServer.get_name() == "headless"
	if _out != "" and not headless:
		DirAccess.make_dir_recursive_absolute(_out)
	GameState.bot_count = 0
	Campaign.reset()
	var map: MapRoot = (load(_scene) as PackedScene).instantiate() as MapRoot
	map.auto_rounds = false
	get_tree().root.add_child(map)
	get_tree().current_scene = map
	for i: int in 60:
		await get_tree().physics_frame
	GameState.god_mode = true
	RoundManager.stop()
	map.director.set_physics_process(false)
	var opening: Node = map.get_node_or_null("Gameplay/InnOpening")
	if opening != null:
		opening.call("cancel")
	for layer: Node in get_tree().root.find_children("*", "CanvasLayer", true, false):
		(layer as CanvasLayer).visible = false
	var cam: Camera3D = Camera3D.new()
	cam.far = 1200.0
	cam.fov = 75.0
	cam.cull_mask &= ~WeaponHolder.VM_LAYER
	map.add_child(cam)
	var day: DayCycle = DayCycle.of(map)
	var weather: Weather = Weather.of(map)
	if weather == null:
		print("RESULT shots_weather FAIL: no weather on this map")
		get_tree().quit(1)
		return
	var saved: int = 0
	# three of the dead at 10, 20 and 32 m along the road: what a player still makes out in each kind
	map.director.debug_spawn(3)
	await get_tree().create_timer(2.5).timeout
	map.player.set_physics_process(false)
	for hour: float in [0.0, 12.0]:
		if day != null:
			day.hold_hour(hour)
		for k: String in _kinds:
			weather.hold(k)
			for view: Array in VIEWS:
				var eye: Vector3 = Vector3(view[1][0], view[1][1], view[1][2])
				map.player.global_position = eye - Vector3.UP * 1.6
				cam.global_position = eye
				cam.look_at(Vector3(view[2][0], view[2][1], view[2][2]), Vector3.UP)
				cam.current = true
				for i: int in 3:   # the kind turns in the next _process: snap() before that would keep the last one
					await get_tree().process_frame
				weather.snap()
				var t0: int = Time.get_ticks_msec()
				var frames: int = 0
				while Time.get_ticks_msec() - t0 < int(_secs * 1000.0):
					await get_tree().process_frame
					if Time.get_ticks_msec() - t0 > int(_secs * 500.0):
						frames += 1
				print("[weather] %s %s at %d h: %.2f ms a frame, fog %.4f / %.4f, driven snow %s, near %s" % [k, view[0], int(hour),
					_secs * 500.0 / maxf(1.0, frames), weather.env.fog_density, weather.env.volumetric_fog_density,
					weather.get_node("Streaks").emitting, (map.get_node("VfxAtmosphere") as VfxAtmosphere).near_snow_emitting()])
				if view[0] == "road":
					var to: Vector3 = Vector3(view[2][0] - eye.x, 0.0, view[2][2] - eye.z).normalized()
					var dead: Array = map.director.active_zombies()
					for i: int in mini(3, dead.size()):
						var z: Node3D = dead[i]
						z.global_position = eye + to * [10.0, 20.0, 32.0][i] + Vector3(0, 0.05 - eye.y, [1.2, -1.6, 0.6][i])
						z.rotation.y = atan2(to.x, to.z)
					for i: int in 4:
						await get_tree().process_frame
				if not headless and _out != "":
					await RenderingServer.frame_post_draw
					get_viewport().get_texture().get_image().save_jpg("%s/%s_%s_%02d.jpg" % [_out, view[0], k, int(hour)], 0.88)
				saved += 1
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ProfileSave.path))
	print("RESULT shots_weather PASS (%d views)" % saved)
	get_tree().quit(0)
