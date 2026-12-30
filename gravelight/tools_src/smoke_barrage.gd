extends "res://gravelight/tools_src/film_town.gd"
## T-615: round 35's barrage from the siren to the last building, checked, and with --views photographed.
##   godot [--headless] --fixed-fps 60 --audio-driver Dummy --path . res://gravelight/tools_src/smoke_barrage.tscn --
##     [--scene=front_inn] [--views=C:/views.json --label=x] [--shoot=2] [--prep] [--until=60]
## views.json: [["name", [eye], [target], fov, clock], ...] in the order of their clocks (seconds after the siren).
## --shoot=n: the first n rockets are brought down by the launcher. --real: the frame time is measured, no fixed step.

const LOOK := "res://.smoke_logs/look/"
var _b: Barrage


func _ready() -> void:
	tag = "barrage"
	ProfileSave.path = "user://_qa_profile_barrage.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_settings_barrage.cfg"
	GameState.character_id = &"wren"
	_map = (load("res://gravelight/maps/%s.tscn" % _arg("scene", "front_inn")) as PackedScene).instantiate() as MapRoot
	get_tree().root.add_child.call_deferred(_map)
	get_tree().set_deferred("current_scene", _map)
	GameState.god_mode = true
	get_tree().create_timer(900.0).timeout.connect(func() -> void:
		_check(false, "finished in time")
		_finish())
	_go.call_deferred()


func _go() -> void:
	Engine.max_fps = 0
	var seen: bool = DisplayServer.get_name() != "headless"
	if seen:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await _frames(150)
	_p = _map.get_node("Player1") as Player
	RoundManager.stop()
	(get_tree().get_first_node_in_group(&"director") as ZombieDirector).kill_all()
	_b = _map.get_node_or_null("Barrage") as Barrage
	_check(_b != null and _b.silos != null, "the battery stands and the barrage waits")
	if _b == null:
		_finish()
		return
	var n: int = _b.here.size()
	print("[barrage] %d buildings here" % n)
	# --- round 32: the ruins are cut ahead
	var t0: int = Time.get_ticks_msec()
	_b._round(32, false)
	var worst: float = 0.0
	var frames: int = 0
	while not _b.ruins.ready_all() and frames < 20000:
		var f0: int = Time.get_ticks_usec()
		await get_tree().process_frame
		worst = maxf(worst, (Time.get_ticks_usec() - f0) / 1000.0)
		frames += 1
	print("[barrage] cut ahead: %d frames, %.1f s, worst frame %.1f ms, %s" % [frames, (Time.get_ticks_msec() - t0) / 1000.0, worst, str(_b.ruins.stats)])
	for j: FrontRuins.Job in _b.ruins.jobs:
		print("[barrage]   %-10s meshes %3d solids %3d stubs %3d lamps %2d hides %3d multis %2d gates %d links %d spawns %d anchors %d top %.1f..%.1f" % [str(j.row.get("id", "")), j.entries.size(), j.solids.size(), j.stubs.size(), j.lamps.size(), j.hides.size(),
			j.multis.size(), j.gates.size(), j.links.size(), j.spawns.size(), j.anchors.size(), j.lowest, j.highest])
		for g: Node3D in j.gates:
			print("[barrage]      goes: %s at %s" % [str(_map.get_path_to(g)), str(g.global_position.snapped(Vector3.ONE * 0.1))])
	if OS.get_cmdline_user_args().has("--prep"):
		_finish()
		return
	# --- round 35
	var views: Array = JSON.parse_string(FileAccess.get_file_as_string(_arg("views", ""))) if _arg("views", "") != "" else []
	if seen:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(LOOK))
		get_tree().root.canvas_cull_mask = FILM_LAYER
		_put_marks_away()
		_eye = Camera3D.new()
		_eye.cull_mask &= ~WeaponHolder.VM_LAYER
		_eye.far = 2000.0
		_map.add_child(_eye)
		_eye.current = true
		_eye.global_position = Vector3(60, 40, 120)
		_eye.look_at(Vector3(40, 10, 0))
	if _arg("stand", "") != "":
		var s: PackedStringArray = _arg("stand", "").split(",")
		_p.global_position = Vector3(float(s[0]), float(s[1]), float(s[2]))
	if OS.get_cmdline_user_args().has("--without"):   # what round 35 costs by itself
		_b.done = true
		GLBus.round_started.emit(35, false)
		var a: int = Time.get_ticks_usec()
		for i: int in 900:
			await get_tree().process_frame
			var b: int = Time.get_ticks_usec()
			if b - a > 45000:
				print("[barrage]   without it: slow frame %.0f ms at %.2f s" % [(b - a) / 1000.0, i / 60.0])
			a = b
		_finish()
		return
	GLBus.round_started.emit(35, false)
	_check(_b.clock >= 0.0 and _b.shots.size() >= n - 1, "round 35 starts it: %d rockets on the table" % _b.shots.size())
	var line: PackedStringArray = PackedStringArray()
	for s: Dictionary in _b.shots:
		line.append("%s %.1f>%.1f" % [str(_b.rows[int(s["b"])]["id"]), float(s["at"]), float(s["at"]) + float(s["time"])])
	print("[barrage] table: %s" % ", ".join(line))
	var shoot: int = int(_arg("shoot", "0"))
	var shot: int = 0
	var next: int = 0
	var until: float = float(_arg("until", "400"))
	var ms: PackedFloat32Array = PackedFloat32Array()
	var last: int = Time.get_ticks_usec()
	var scrip: int = Economy.scrip(1) if Economy.has_method("scrip") else -1
	while not _b.done and _b.clock < until and _b.clock >= 0.0:
		await get_tree().process_frame
		var now: int = Time.get_ticks_usec()
		ms.append((now - last) / 1000.0)
		if ms[-1] > 45.0:
			print("[barrage]   slow frame %.0f ms at %.2f s" % [ms[-1], _b.clock])
		last = now
		if shot < shoot:
			for s: Dictionary in _b.shots:
				if int(s["state"]) == Barrage.FLYING and not bool(s["low"]) and is_instance_valid(s["node"]) and (s["node"] as Node3D).global_position.y > 30.0:
					(s["node"] as Barrage.Shot).launcher_struck(1, (s["node"] as Node3D).global_position)
					shot += 1
					break
		while seen and next < views.size() and _b.clock >= float(views[next][4]):
			var v: Array = views[next]
			next += 1
			_eye.fov = float(v[3])
			_eye.global_position = Vector3(v[1][0], v[1][1], v[1][2])
			_eye.look_at(Vector3(v[2][0], v[2][1], v[2][2]))
			_eye.current = true
			await _frames(3)
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_jpg(ProjectSettings.globalize_path(LOOK + "%s_%s.jpg" % [_arg("label", "x"), str(v[0])]), 0.9)
			last = Time.get_ticks_usec()
	while seen and until > 399.0 and next < views.size():   # what is left of it, with time for the districts to stream in
		var v: Array = views[next]
		next += 1
		_eye.fov = float(v[3])
		_eye.global_position = Vector3(v[1][0], v[1][1], v[1][2])
		_eye.look_at(Vector3(v[2][0], v[2][1], v[2][2]))
		_eye.current = true
		await _frames(150)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg(ProjectSettings.globalize_path(LOOK + "%s_%s.jpg" % [_arg("label", "x"), str(v[0])]), 0.9)
	ms.sort()
	if ms.size() > 10:
		print("[barrage] frames %d: median %.1f ms, 95%% %.1f, 99%% %.1f, worst %.1f ms" % [ms.size(), ms[ms.size() / 2], ms[int(ms.size() * 0.95)], ms[int(ms.size() * 0.99)], ms[-1]])
	print("[barrage] after: %s" % str(_b.ruins.stats))
	if until > 399.0:
		_check(_b.done, "it ends")
		var up: PackedStringArray = PackedStringArray()
		for i: int in _b.here:
			if not _b.ruins.fallen.has(i):
				up.append(str(_b.rows[i]["id"]))
		_check(up.is_empty(), "every building is down (%s)" % ", ".join(up))
		_check(shoot == 0 or _b.downed == shoot, "%d shot down, and fired at again" % _b.downed)
		_check(_station_whole(), "the station stands")
		_after_checks()
	_finish()


## The station's own roof is where it was.
func _station_whole() -> bool:
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(Vector3(6.8, 30, 124.2), Vector3(6.8, 1, 124.2), 1)
	var hit: Dictionary = _map.get_world_3d().direct_space_state.intersect_ray(q)
	return not hit.is_empty() and (hit["position"] as Vector3).y > 5.0


## Nothing solid is left over a ruin; the ground floors can still be walked.
func _after_checks() -> void:
	var space: PhysicsDirectSpaceState3D = _map.get_world_3d().direct_space_state
	for j: FrontRuins.Job in _b.ruins.jobs:
		var over: int = 0
		var who: Dictionary = {}
		var r: Rect2 = j.rect
		for i: int in 12:
			for k: int in 12:
				var p: Vector3 = Vector3(r.position.x + r.size.x * (i + 0.5) / 12.0, 45, r.position.y + r.size.y * (k + 0.5) / 12.0)
				var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(p, Vector3(p.x, -1, p.z), 1))
				if not hit.is_empty() and (hit["position"] as Vector3).y > j.top_at(p.x, p.z) + 1.2:
					over += 1
					who[str(_map.get_path_to(hit["collider"]))] = snappedf((hit["position"] as Vector3).y, 0.1)
		if over > 0:
			print("[barrage]   over %s: %d of 144 cells: %s" % [str(j.row["id"]), over, str(who).substr(0, 300)])
		_check(over < 24, "%s has come down" % str(j.row["id"]))
