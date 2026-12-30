extends "res://gravelight/tools_src/film_town.gd"
## T-615: round 35's barrage as one film with sound, through the engine's own movie writer (in a window, never headless):
##   godot --write-movie C:/x.avi --fixed-fps 30 --resolution 1920x1080 --path . res://gravelight/tools_src/film_barrage.tscn -- --cuts=C:/cuts.json
## cuts.json: [["name", from, to, [eye a], [eye b], [target a], [target b], fov], ...]: from / to in seconds after the
## siren. The eye is in place LEAD seconds early (the districts stream in round it). Prints the movie frames of each cut.

const LEAD: float = 1.6


func _ready() -> void:
	tag = "film"
	ProfileSave.path = "user://_qa_profile_film.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_settings_film.cfg"
	GameState.character_id = &"wren"
	_map = (load("res://gravelight/maps/front_inn.tscn") as PackedScene).instantiate() as MapRoot
	get_tree().root.add_child.call_deferred(_map)
	get_tree().set_deferred("current_scene", _map)
	GameState.god_mode = true
	_go.call_deferred()


func _go() -> void:
	await _frames(120)
	_p = _map.get_node("Player1") as Player
	RoundManager.stop()
	(get_tree().get_first_node_in_group(&"director") as ZombieDirector).kill_all()
	var b: Barrage = _map.get_node("Barrage") as Barrage
	b._round(32, false)
	while not b.ruins.ready_all():
		await get_tree().process_frame
	get_tree().root.canvas_cull_mask = FILM_LAYER
	_put_marks_away()
	_eye = Camera3D.new()
	_eye.cull_mask &= ~WeaponHolder.VM_LAYER
	_eye.far = 2500.0
	_map.add_child(_eye)
	_eye.make_current()
	var cuts: Array = JSON.parse_string(FileAccess.get_file_as_string(_arg("cuts", "")))
	GLBus.round_started.emit(35, false)
	RoundManager.stop()
	_p.global_position = Vector3(6, 0.2, 118)   # (after the siren: the table goes by where the players stood)
	for s: Dictionary in b.shots:
		print("[film] %s falls at %.1f" % [str(b.rows[int(s["b"])]["id"]), float(s["at"]) + float(s["time"])])
	print("[film] siren at frame %d" % Engine.get_process_frames())
	var clock: float = 0.0
	var at: int = 0
	var told: int = -1
	while at < cuts.size():
		var c: Array = cuts[at]
		var k: float = clampf((clock - float(c[1])) / maxf(0.1, float(c[2]) - float(c[1])), 0.0, 1.0)
		if clock >= float(c[1]) - LEAD:
			_eye.fov = float(c[7])
			_eye.global_position = _v(c[3]).lerp(_v(c[4]), k)
			_eye.look_at(_v(c[5]).lerp(_v(c[6]), smoothstep(0.0, 1.0, k)))
			_eye.make_current()
		if clock >= float(c[1]) and told < at:
			told = at
			print("[film] cut %s frame %d" % [str(c[0]), Engine.get_process_frames()])
		if clock >= float(c[2]):
			print("[film] end %s frame %d" % [str(c[0]), Engine.get_process_frames()])
			at += 1
		await get_tree().process_frame
		clock = b.clock if b.clock >= 0.0 and not b.done else clock + 1.0 / 30.0
		_p.hp = 100.0
	_finish()


func _v(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))
