extends "res://gravelight/tools_src/film_town.gd"
## T-610: the joined map from the air. A flight camera (group flight_camera, as the jet's) goes round One Front and
## stops at each view; what the streamer has taken out of the world there is counted, and a picture is kept in
## .smoke_logs/air/<label>_<view>.jpg. In a window, never headless:
##   godot --fixed-fps 60 --resolution 1920x1080 --audio-driver Dummy --path . res://gravelight/tools_src/probe_air.tscn -- --front [--label=x]

const AIR := "res://.smoke_logs/air/"
const VIEWS: Array = [
	["boarding", Vector3(-60, 40, 30), Vector3(60, 0, 60)], ["inn_low", Vector3(20, 60, 190), Vector3(10, 0, 40)], ["inn_high", Vector3(-40, 170, 260), Vector3(10, 0, 0)],
	["between", Vector3(140, 90, 20), Vector3(230, 0, 170)], ["back_to_inn", Vector3(330, 110, 260), Vector3(20, 0, 50)], ["valley", Vector3(360, 80, 90), Vector3(225, 0, 200)],
	["harbour", Vector3(110, 80, -110), Vector3(35, 0, -230)], ["from_the_sea", Vector3(40, 90, -380), Vector3(20, 0, 0)], ["west", Vector3(-420, 120, 120), Vector3(0, 0, 20)], ["over_all", Vector3(120, 420, -60), Vector3(115, 0, 10)],
	["strip_end", Vector3(330, 42, 215), Vector3(225, 0, 175)], ["valley_rim", Vector3(262, 38, 250), Vector3(290, 0, 150)]]


func _go() -> void:
	tag = "air"
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await _frames(120)
	_p = _map.get_node("Player1") as Player
	_dir = get_tree().get_first_node_in_group(&"director") as ZombieDirector
	RoundManager.stop()
	_dir.kill_all()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(AIR))
	get_tree().root.canvas_cull_mask = FILM_LAYER
	_put_marks_away()
	_eye = Camera3D.new()
	_eye.fov = 75.0
	_eye.cull_mask &= ~WeaponHolder.VM_LAYER
	_eye.add_to_group(&"flight_camera")
	_map.add_child(_eye)
	var bad: int = 0
	for v: Array in VIEWS:
		_eye.global_position = v[1]
		_eye.look_at(v[2])
		_eye.make_current()
		_eye.reset_physics_interpolation()
		await _frames(170)
		var t0: int = Time.get_ticks_usec()
		for i: int in 90:
			await RenderingServer.frame_post_draw
		var ms: float = float(Time.get_ticks_usec() - t0) / 90000.0
		var out: Dictionary = _missing()
		bad += int(out["detached"]) + int(out["hidden"])
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg(AIR + "%s_%s.jpg" % [_arg("label", "now"), v[0]], 0.92)
		print("[air] %-13s %.1f ms a frame, missing: %s" % [v[0], ms, str(out)])
	if _arg("cost", "") != "":
		await _cost()
	_check(bad == 0, "nothing of the map is taken out from under a flight")
	var fv: FlightView = FlightView.of(get_tree())
	_eye.remove_from_group(&"flight_camera")
	_p.global_position = Vector3(18, 0.1, 50)
	_eye.global_position = Vector3(18, 1.7, 50)
	await _frames(240)
	var ground: Dictionary = _missing()
	_check(not fv.active and int(ground["detached"]) > 0, "on the ground the far districts are put away again (%s)" % str(ground))
	_finish()


func _missing() -> Dictionary:
	var s: Node = _map.get_node_or_null("FrontStream")
	var out: Dictionary = {"detached": 0, "hidden": 0, "who": []}
	if s == null:
		return out
	for i: int in 2:
		for item: Variant in (s.get("_static") as Array)[i]:
			if is_instance_valid(item) and (item as Node).get_parent() == null:
				out["detached"] += 1
		for b: Node3D in (s.get("_batches") as Array)[i]:
			if is_instance_valid(b) and not b.visible:
				out["hidden"] += 1
				(out["who"] as Array).append(("Inn/" if i == 0 else "Kaltenbrunn/") + String(b.name))
	for d: Dictionary in s.get("_sets"):
		for pair: Array in d.leaves:
			if is_instance_valid(pair[0]) and (pair[0] as Node).get_parent() == null:
				out["detached"] += 1
		for b: Node3D in d.branches:
			if is_instance_valid(b) and not b.visible:
				out["hidden"] += 1
				(out["who"] as Array).append("Harbour/" + String(b.name))
	return out


## --cost=1: what a frame over the Inn is made of: each part switched off in turn.
func _cost() -> void:
	_eye.global_position = VIEWS[2][1]
	_eye.look_at(VIEWS[2][2])
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	await _sample("all of it")
	var suns: Array = _map.find_children("*", "DirectionalLight3D", true, false).filter(func(l: DirectionalLight3D) -> bool: return l.shadow_enabled)
	for l: DirectionalLight3D in suns:
		l.shadow_enabled = false
	await _sample("no sun shadow")
	for l: DirectionalLight3D in suns:
		l.shadow_enabled = true
	for reach: float in [600.0, 450.0]:
		var was: Array = suns.map(func(l: DirectionalLight3D) -> float: return l.directional_shadow_max_distance)
		for l: DirectionalLight3D in suns:
			l.directional_shadow_max_distance = reach
		await _sample("sun shadow to %d m (it was %s)" % [reach, str(was)])
		for i: int in suns.size():
			suns[i].directional_shadow_max_distance = was[i]
	var lamps: Array = _map.find_children("*", "Light3D", true, false).filter(func(l: Light3D) -> bool: return not l is DirectionalLight3D and l.is_visible_in_tree())
	for l: Light3D in lamps:
		l.visible = false
	await _sample("no lamps (%d, %d with a shadow)" % [lamps.size(), lamps.filter(func(l: Light3D) -> bool: return l.shadow_enabled).size()])
	for l: Light3D in lamps:
		l.visible = true
	var rows: Array = []
	for c: Node in _map.get_children():
		var list: Array = c.find_children("*", "GeometryInstance3D", true, false)
		if c is GeometryInstance3D:
			list.append(c)
		var small: int = 0
		for g: GeometryInstance3D in list:
			small += int((g.global_transform * g.get_aabb()).get_longest_axis_size() < 3.0)
		if list.size() > 60:
			rows.append([list.size(), "%s: %d drawn things, %d under 3 m" % [c.name, list.size(), small], c])
	rows.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for r: Array in rows.slice(0, 14):
		var top: float = -INF
		for g: GeometryInstance3D in (r[2] as Node).find_children("*", "GeometryInstance3D", true, false):
			if g.is_visible_in_tree():
				top = maxf(top, (g.global_transform * g.get_aabb()).end.y)
		print("[air] %s reaches up to y %.1f" % [(r[2] as Node).name, top])
	for r: Array in rows.slice(0, 14):
		if r[2] is Node3D and (r[2] as Node3D).visible:
			(r[2] as Node3D).visible = false
			await _sample("without " + str(r[1]))
			(r[2] as Node3D).visible = true
	_map.process_mode = Node.PROCESS_MODE_DISABLED
	await _sample("the map's scripts stopped")
	_map.process_mode = Node.PROCESS_MODE_INHERIT


func _sample(what: String) -> void:
	await _frames(25)
	var t0: int = Time.get_ticks_usec()
	var vp: RID = get_viewport().get_viewport_rid()
	var cpu: float = 0.0
	var gpu: float = 0.0
	for i: int in 60:
		await RenderingServer.frame_post_draw
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp)
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
	print("[air] %5.1f ms  render cpu %5.1f gpu %5.1f  script %5.1f  draws %5d objects %6d  %s" % [float(Time.get_ticks_usec() - t0) / 60000.0, cpu / 60.0, gpu / 60.0,
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME), what])
