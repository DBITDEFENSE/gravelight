extends Node
## UPDATE 41 (T-565), the coast's looking pass: the joined map's new north shore from the places a player sees it.
## The churchyard gate, the road north, the dock basin, the shingle, the harbour gate, the quay and its ropeway lever,
## the sea, the Inn's mast, the pen bunker's west wall from the road, and three views from the air. Each view at noon (DayCycle.hold_hour) so the surfaces read
## under the software renderer; `--night` adds the game's own night for the views marked so.
## Rendered runs only through WSL + Xvfb, one at a time:
##   sh tools/wsl_godot.sh --res=1280x720 --path . res://gravelight/tools_src/shots_front_coast.tscn -- --out=morning/screenshots/u41
## Headless it loads the map, visits every view and saves nothing.
const SCENE := "res://gravelight/maps/front_inn.tscn"
## [name, eye, target, night too]
const VIEWS := [
	["01_churchyard_gate", [6.8, 1.7, -53.8], [6.8, 1.2, -58.5], true],
	["02_bridge_north", [6.8, 1.7, -61.0], [-4.0, 1.0, -90.0], false],
	["03_road_to_basin", [-19.0, 1.7, -150.0], [20.0, 2.0, -200.0], true],
	["04_basin_and_pens", [-19.0, 2.2, -165.0], [50.0, 4.0, -150.0], false],
	["05_shingle_east", [-17.0, 1.7, -257.5], [25.0, 2.0, -256.0], false],
	["06_harbour_gate", [19.0, 1.7, -258.5], [25.2, 1.0, -250.0], true],
	["07_quay_ropeway", [30.0, 1.7, -241.0], [40.9, 3.5, -248.7], true],
	["08_quay_to_sea", [30.0, 1.7, -241.0], [70.0, 1.0, -300.0], false],
	["09_quay_to_land", [30.0, 1.7, -241.0], [38.0, 12.0, -205.0], false],
	["10_inn_mast", [44.0, 1.7, -8.0], [55.4, 6.0, -16.5], true],
	["11_rope_north", [58.0, 3.0, -30.0], [50.0, 22.0, -110.0], false],
	["12_cove_from_sea", [-50.0, 60.0, -340.0], [30.0, 0.0, -225.0], false],
	["13_coast_from_inn", [20.0, 55.0, -20.0], [20.0, 0.0, -230.0], false],
	["14_basin_from_south", [40.0, 14.0, -105.0], [40.0, 0.0, -170.0], false],
	["15_bunker_west", [-17.0, 1.7, -192.0], [1.0, 9.0, -196.0], true],
]

var _out := "res://morning/screenshots/u41"
var _night := false
var _only: PackedStringArray = []
var _headless := false
var _saved := 0


func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--only="):
			_only = a.substr(7).split(",", false)
		elif a == "--night":
			_night = true
	if not _out.begins_with("res://") and not _out.is_absolute_path():
		_out = "res://" + _out
	_headless = DisplayServer.get_name() == "headless"
	if not _headless:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), true)
	ProfileSave.path = "user://_qa_shots_front_coast_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_shots_front_coast_settings.cfg"
	_run.call_deferred()


func _run() -> void:
	GameState.bot_count = 0
	Campaign.reset()
	var map := (load(SCENE) as PackedScene).instantiate() as MapRoot
	get_tree().root.add_child(map)
	get_tree().current_scene = map
	for i in 60:
		await get_tree().physics_frame
	GameState.god_mode = true
	RoundManager.stop()
	map.director.set_physics_process(false)
	var opening := map.get_node_or_null("Gameplay/InnOpening")
	if opening != null:
		opening.cancel()
	for zone: StringName in [&"GROUNDS", &"FRIEDHOF", &"COAST", &"HARBOUR_GATE", &"A_QUAY"]:
		GameState.open_zone(zone)
	if map.hud != null:
		map.hud.visible = false
	var cam := Camera3D.new()
	cam.far = 1200.0
	cam.fov = 70.0
	map.add_child(cam)
	var day := get_tree().get_first_node_in_group(&"day_cycle") as DayCycle
	for view: Array in VIEWS:
		if not _only.is_empty() and not _only.has(str(view[0]).substr(0, 2)):
			continue
		var eye := Vector3(view[1][0], view[1][1], view[1][2])
		var aim := Vector3(view[2][0], view[2][1], view[2][2])
		if eye.y < 10.0:   # a ground view stands on whatever floor is there (the churchyard is not at y 0)
			var ray := PhysicsRayQueryParameters3D.create(eye + Vector3(0, 6, 0), eye - Vector3(0, 12, 0))
			ray.exclude = [map.player.get_rid()]
			var hit := map.get_world_3d().direct_space_state.intersect_ray(ray)
			if not hit.is_empty():
				var lift: float = hit.position.y + 1.7 - eye.y
				eye.y += lift
				aim.y += lift
		# the player stands under the camera, so the streamer and the view cells show what a player there would get
		map.player.global_position = Vector3(eye.x, map.player.global_position.y if eye.y > 10.0 else eye.y - 1.6, eye.z)
		map.player.velocity = Vector3.ZERO
		map.player.set_physics_process(false)
		cam.global_position = eye
		cam.look_at(aim, Vector3.UP)
		cam.current = true
		if day != null:
			day.hold_hour(12.0)
		await _settle()
		await _shot(str(view[0]))
		if _night and bool(view[3]) and day != null:
			day.hold_hour(0.0)
			await _settle()
			await _shot(str(view[0]) + "_night")
	print("RESULT shots_front_coast %s (%d frames%s)" % ["PASS" if _saved > 0 else "FAIL", _saved, ", headless: nothing saved" if _headless else ""])
	get_tree().quit(0 if _saved > 0 else 1)


func _settle() -> void:
	for i in (20 if _headless else 45):
		await get_tree().process_frame


func _shot(name_: String) -> void:
	_saved += 1
	if _headless:
		print("[shots_front_coast] (headless) visited %s" % name_)
		return
	await RenderingServer.frame_post_draw
	var path := ProjectSettings.globalize_path(_out.path_join(name_ + ".png"))
	get_viewport().get_texture().get_image().save_png(path)
	print("[shots_front_coast] saved ", path)
