extends Node
## The look check for One Front's three districts: the same kinds of view at the Inn, at Kaltenbrunn and at
## Totenhafen, at the game's own night, plus the coast ropeway from a rider's seat. One map load, every view.
## The views are rows in shots_par.json (next to this file):
##   {"name", "frame": "inn" | "valley" | "harbour", "pos": [x, y, z] (feet), "yaw", "pitch"}   a standing player
##       (yaw 0 = north / -Z, positive turns west, as data/gravelight/capture_cams.json)
##   {"name", "eye": [x, y, z], "at": [x, y, z]}                      a free camera in world metres
##   {"name", "ride": <node name>, "u": 0..1, "seat": 0..3, "yaw", "pitch"}   a rider's eye on a train service,
##       `u` of the way along the ride; yaw is from the way the car travels
##   {"name", "road_m": metres along the coast road, "yaw", "pitch"}  standing on the coast road
## Optional on any row: "hour" (default 0, the night; 12 = noon), "power": true (the lights on from here on),
## "fov". Rendered runs only through WSL + Xvfb, one at a time:
##   WSL_GL=d3d12 sh tools/wsl_godot.sh --res=1280x720 --path . res://gravelight/tools_src/shots_par.tscn -- --out=morning/screenshots/par/after
## `--only=a,b` keeps the rows whose name starts with a or b. Headless it visits every view and saves nothing.
const SCENE := "res://gravelight/maps/front_inn.tscn"
const VIEWS := "res://gravelight/tools_src/shots_par.json"
const EYE := 1.62

var _out := "res://morning/screenshots/par/after"
var _only: PackedStringArray = []
var _headless := false
var _saved := 0
var _map: MapRoot
var _cam: Camera3D
var _frames: Dictionary = {"inn": Vector3.ZERO}


func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--only="):
			_only = a.substr(7).split(",", false)
	if not _out.begins_with("res://") and not _out.is_absolute_path():
		_out = "res://" + _out
	_headless = DisplayServer.get_name() == "headless"
	if not _headless:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), true)
	ProfileSave.path = "user://_qa_shots_par_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_shots_par_settings.cfg"
	_run.call_deferred()


func _run() -> void:
	GameState.bot_count = 1
	Campaign.reset()
	_map = (load(SCENE) as PackedScene).instantiate() as MapRoot
	get_tree().root.add_child(_map)
	get_tree().current_scene = _map
	for i in 60:
		await get_tree().physics_frame
	GameState.god_mode = true
	RoundManager.stop()
	_map.director.set_physics_process(false)
	var opening := _map.get_node_or_null("Gameplay/InnOpening")
	if opening != null:
		opening.cancel()
	var links: Dictionary = GLData.load_json("res://data/gravelight/world_links.json")
	for row: Dictionary in links.districts:
		var o: Variant = row.get("origin")
		if o is String:
			o = links.get(o)
		if o is Array:
			_frames[str(row.id)] = Vector3(o[0], o[1], o[2])
	for zone: String in ["GROUNDS", "FRIEDHOF", "COAST", "HARBOUR_GATE", "A_QUAY", "SWITCH", "MINE_GATE"]:
		GameState.open_zone(StringName(zone))
	if _map.hud != null:
		_map.hud.visible = false
	_cam = Camera3D.new()
	_cam.far = 1200.0
	_map.add_child(_cam)
	var bot: Player = null
	if _map.squad != null and not _map.squad.brains.is_empty():
		bot = _map.squad.brains[0].player
		_map.squad.brains[0].set_physics_process(false)
		bot.set_physics_process(false)
	var day := get_tree().get_first_node_in_group(&"day_cycle") as DayCycle
	var road := Curve3D.new()
	for p: Array in links.coast_road.points:
		road.add_point(Vector3(p[0], p[1], p[2]))
	var rows: Array = GLData.load_json(VIEWS).views
	for row: Dictionary in rows:
		var name_ := str(row.name)
		if not _only.is_empty():
			var keep := false
			for want: String in _only:
				keep = keep or name_.begins_with(want)
			if not keep:
				continue
		if bool(row.get("power", false)) and not GameState.power_on:
			GameState.power_on = true
			GameState.set_flag(&"power_on", true)
			var sw := get_tree().get_first_node_in_group(&"power_switch")
			if sw != null and sw.has_method("_sequence_visual"):
				sw.call("_sequence_visual")
			GLBus.power_activated.emit()
			await get_tree().create_timer(2.5).timeout
		_cam.fov = float(row.get("fov", 75.0))
		var eye := Vector3.ZERO
		var feet := Vector3.ZERO
		var standing := true
		if row.has("ride"):
			var line := _map.get_node_or_null(str(row.ride))
			if line == null:
				print("[shots_par] no node %s for %s" % [row.ride, name_])
				continue
			line.set_physics_process(false)
			line.state = &"ride"
			line.elapsed = float(row.u) * line.seconds()
			line._update_cars()
			var seat := int(row.get("seat", 0))
			feet = line.seat_position(seat)
			eye = feet + Vector3.UP * EYE
			var car: Node3D = line.art.cars[seat / 2]
			var ahead := car.global_basis.x * (1.0 if line.dock == 0 else -1.0)
			var yaw := atan2(-ahead.x, -ahead.z) + deg_to_rad(float(row.get("yaw", 0.0)))
			_cam.global_position = eye
			_cam.global_rotation = Vector3(deg_to_rad(float(row.get("pitch", 0.0))), yaw, 0.0)
			if bot != null:
				bot.global_position = line.seat_position(seat ^ 1)
				bot.rotation.y = atan2(-ahead.x, -ahead.z)
			standing = false
		elif row.has("eye"):
			eye = _v(row.eye)
			feet = Vector3(eye.x, _map.player.global_position.y if eye.y > 10.0 else eye.y - EYE, eye.z)
			_cam.global_position = eye
			_cam.look_at(_v(row.at), Vector3.UP)
			standing = false
		else:
			if row.has("road_m"):
				feet = road.sample_baked(clampf(float(row.road_m), 0.0, road.get_baked_length()))
			else:
				feet = _v(row.pos) + (_frames.get(str(row.get("frame", "inn")), Vector3.ZERO) as Vector3)
			if not bool(row.get("exact", false)):
				var ray := PhysicsRayQueryParameters3D.create(feet + Vector3(0, 1.2, 0), feet - Vector3(0, 6, 0))
				ray.exclude = [_map.player.get_rid()]
				var hit := _map.get_world_3d().direct_space_state.intersect_ray(ray)
				if not hit.is_empty():
					feet.y = hit.position.y
			eye = feet + Vector3.UP * EYE
			_cam.global_position = eye
			_cam.global_rotation = Vector3(deg_to_rad(float(row.get("pitch", 0.0))), deg_to_rad(float(row.get("yaw", 0.0))), 0.0)
		# the player stands under the camera, so the streamer and the view cells show what a player there would get
		_map.player.global_position = feet
		_map.player.velocity = Vector3.ZERO
		_map.player.set_physics_process(false)
		if standing and bot != null:
			bot.global_position = feet + Vector3.DOWN * 60.0
		_cam.current = true
		if day != null:
			day.hold_hour(float(row.get("hour", 0.0)))
		await _settle()
		await _shot(name_)
	print("RESULT shots_par %s (%d frames%s)" % ["PASS" if _saved > 0 else "FAIL", _saved, ", headless: nothing saved" if _headless else ""])
	get_tree().quit(0 if _saved > 0 else 1)


static func _v(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


func _settle() -> void:
	var frames := 20 if _headless else 50
	for i in frames:
		if i == frames / 2:   # the roof over the new place is known by now: let the air land on it
			var cycle := DayCycle.of(_map)
			if cycle != null:
				cycle.hold_hour(cycle.held_hour)
			await get_tree().physics_frame
		await get_tree().process_frame


func _shot(name_: String) -> void:
	_saved += 1
	# the air the view was taken in: the grade a district gets is half of how it looks
	var cycle := DayCycle.of(_map)
	var env := get_viewport().find_world_3d().environment
	if env != null:
		print("[shots_par] %s air: exposure %.2f, fill %.2f %s, fog %s, place %d x%.2f, roof %.1f, below %.1f" % [name_, env.tonemap_exposure,
			env.ambient_light_energy, env.ambient_light_color.to_html(false), env.fog_light_color.to_html(false),
			cycle.place if cycle != null else -1, cycle.place_share if cycle != null else 0.0,
			cycle.indoor if cycle != null else 0.0, cycle.cellar if cycle != null else 0.0])
	if _headless:
		print("[shots_par] (headless) visited %s" % name_)
		return
	await RenderingServer.frame_post_draw
	var path := ProjectSettings.globalize_path(_out.path_join(name_ + ".png"))
	get_viewport().get_texture().get_image().save_png(path)
	print("[shots_par] saved ", path)
