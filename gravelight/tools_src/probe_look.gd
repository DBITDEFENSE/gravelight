extends "res://gravelight/tools_src/film_town.gd"
## T-611: pictures of any place on any map, and the census of its lights. In a window for pictures, headless for a census:
##   godot --fixed-fps 60 --resolution 1920x1080 --audio-driver Dummy --path . res://gravelight/tools_src/probe_look.tscn --
##     --scene=front_inn --views=C:/views.json --label=x [--census=C:/lights.json] [--doors] [--flags=a,b] [--bright]
## views.json: [["name", [eye], [target], fov?], ...]; an eye of ["here"] is where the player starts, its target a
## direction. Pictures: .smoke_logs/look/<label>_<name>.jpg.

const LOOK := "res://.smoke_logs/look/"


func _ready() -> void:
	tag = "look"
	ProfileSave.path = "user://_qa_profile_look.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_settings_look.cfg"
	GameState.character_id = &"wren"
	var want: String = _arg("scene", "front_inn")
	var path: String = want if want.begins_with("res://") else "res://gravelight/maps/%s.tscn" % want
	_map = (load(path) as PackedScene).instantiate() as MapRoot
	get_tree().root.add_child.call_deferred(_map)
	get_tree().set_deferred("current_scene", _map)
	GameState.god_mode = true
	get_tree().create_timer(900.0).timeout.connect(func() -> void:
		_check(false, "finished in time")
		_finish())
	_go.call_deferred()


func _out() -> int:
	var a: LampAudit = _map.get_node_or_null("LampAudit") as LampAudit
	return int(a.stats["out"]) if a != null else 0


func _go() -> void:
	Engine.max_fps = 0
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await _frames(120)
	_p = _map.get_node("Player1") as Player
	_dir = get_tree().get_first_node_in_group(&"director") as ZombieDirector
	RoundManager.stop()
	_dir.kill_all()
	if OS.get_cmdline_user_args().has("--doors"):
		for n: Node in get_tree().get_nodes_in_group(&"doors"):
			(n as BuyDoor).open(0)
	for f: String in _arg("flags", "").split(",", false):
		GameState.set_flag(StringName(f), true)
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--night="):   # (Mondlicht: how far the night has come, 0 to 1)
			get_tree().call_group(&"terminator", &"debug_progress", float(a.trim_prefix("--night=")))
	if OS.get_cmdline_user_args().has("--power"):
		GameState.power_on = true
		GLBus.power_activated.emit()
	if OS.get_cmdline_user_args().has("--env"):
		_env_dump()
	if _arg("set", "") != "":
		_env_set(_arg("set", ""))
	if _arg("lights", "") == "none":
		for n: Node in _map.find_children("*", "Light3D", true, false):
			if not n is DirectionalLight3D:
				(n as Light3D).light_cull_mask = 0
				(n as Light3D).visible = false
				(n as Node).process_mode = Node.PROCESS_MODE_DISABLED
	if _arg("census", "") != "":
		await _frames(30)
		_census(_arg("census", ""))
	for one: String in _arg("what", "").split(";", false):
		_what(one)
	if _arg("plan", "") != "":
		await _frames(20)
		_plan(_arg("plan", ""))
	if _arg("tall", "") != "":
		await _frames(20)
		_tall(_arg("tall", ""))
	if _arg("views", "") != "" and DisplayServer.get_name() != "headless":
		await _pictures(JSON.parse_string(FileAccess.get_file_as_string(_arg("views", ""))))
	_finish()


## --what=x0,y0,z0,x1,y1,z1[;...]: everything whose box touches that one.
func _what(one: String) -> void:
	var a: PackedStringArray = one.split(",")
	var lo: Vector3 = Vector3(float(a[0]), float(a[1]), float(a[2]))
	var box: AABB = AABB(lo, Vector3(float(a[3]), float(a[4]), float(a[5])) - lo)
	print("[what] %s" % one)
	for n: Node in _map.find_children("*", "Node3D", true, false):
		var b: AABB = AABB()
		var more: String = ""
		if n is CollisionShape3D and (n as CollisionShape3D).shape is BoxShape3D:
			var s: Vector3 = ((n as CollisionShape3D).shape as BoxShape3D).size
			b = (n as Node3D).global_transform * AABB(-s * 0.5, s)
			var par: Node = n.get_parent()
			more = "layer %s%s" % [str(par.get("collision_layer")), " off" if (n as CollisionShape3D).disabled else ""]
		elif n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			b = (n as MeshInstance3D).global_transform * (n as MeshInstance3D).get_aabb()
			more = "%s %d surf%s" % [(n as MeshInstance3D).mesh.get_class(), (n as MeshInstance3D).mesh.get_surface_count(), "" if (n as Node3D).is_visible_in_tree() else " hidden"]
		elif n is OccluderInstance3D and (n as OccluderInstance3D).occluder is BoxOccluder3D:
			var o: Vector3 = ((n as OccluderInstance3D).occluder as BoxOccluder3D).size
			b = (n as Node3D).global_transform * AABB(-o * 0.5, o)
			more = "occluder"
		elif n is OccluderInstance3D:
			more = "occluder array"
			b = AABB((n as Node3D).global_position, Vector3.ZERO)
		elif n is Barricade or n is ZombieSpawn:
			b = AABB((n as Node3D).global_position, Vector3.ZERO)
			more = "spawn/barricade"
		if b.size.length() < 60.0 and b.intersects(box) or (more.begins_with("spawn") and box.has_point(b.position)):
			print("  %s  %s  %s..%s" % [str(_map.get_path_to(n)), more, str(b.position.snapped(Vector3.ONE * 0.01)), str(b.end.snapped(Vector3.ONE * 0.01))])
		elif b.size.length() >= 60.0 and b.intersects(box):
			print("  BIG %s %s" % [str(_map.get_path_to(n)), more])


func _env() -> Environment:
	for n: Node in _map.find_children("*", "WorldEnvironment", true, false):
		return (n as WorldEnvironment).environment
	return null


## --env: what the picture's environment is set to now.
func _env_dump() -> void:
	var e: Environment = _env()
	if e == null:
		return
	for p: Dictionary in e.get_property_list():
		var n: String = str(p["name"])
		if int(p["usage"]) & PROPERTY_USAGE_STORAGE and not n.begins_with("glow_levels") and e.get(n) != ClassDB.class_get_property_default_value("Environment", n):
			print("[env] %s = %s" % [n, str(e.get(n))])
	for n: Node in _map.find_children("*", "DirectionalLight3D", true, false):
		print("[env] sun %s energy %.2f colour %s shadow %s vol %.2f visible %s" % [n.name, (n as Light3D).light_energy, str((n as Light3D).light_color), str((n as Light3D).shadow_enabled), (n as Light3D).light_volumetric_fog_energy, str((n as Node3D).is_visible_in_tree())])
	for n: Node in _map.find_children("*", "FogVolume", true, false):
		print("[env] fog volume %s at %s size %s" % [str(_map.get_path_to(n)), str((n as Node3D).global_position), str((n as FogVolume).size)])


## --set=name:value,name:value: the environment for a trial picture (kept over whatever writes it each frame).
func _env_set(all: String) -> void:
	var e: Environment = _env()
	var want: Dictionary = {}
	for one: String in all.split(",", false):
		want[one.get_slice(":", 0)] = str_to_var(one.get_slice(":", 1))
	for n: String in want:
		e.set(n, want[n])
	get_tree().process_frame.connect(func() -> void:
		for n: String in want:
			e.set(n, want[n]))


## --tall=x,z,width,depth,min height,name: every standing block of solid ground plan there (one metre cells whose top is
## over the minimum), with its box, its top, whose colliders it is and how many triangles of the merged art stand in it.
func _tall(one: String) -> void:
	var a: PackedStringArray = one.split(",")
	var r: Rect2i = Rect2i(int(a[0]), int(a[1]), int(a[2]), int(a[3]))
	var low: float = float(a[4])
	var space: PhysicsDirectSpaceState3D = _map.get_world_3d().direct_space_state
	var top: Dictionary = {}
	var owner_of: Dictionary = {}
	var img: Image = Image.create(r.size.x * 3, r.size.y * 3, false, Image.FORMAT_RGB8)
	for x: int in range(r.position.x, r.end.x):
		for z: int in range(r.position.y, r.end.y):
			var p: Vector3 = Vector3(x + 0.5, 60, z + 0.5)
			var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(p, p + Vector3.DOWN * 70.0, 1))
			if hit.is_empty():
				continue
			var y: float = (hit["position"] as Vector3).y
			img.fill_rect(Rect2i((x - r.position.x) * 3, (z - r.position.y) * 3, 3, 3), Color.from_hsv(0.6 - clampf(y * 0.04, 0.0, 0.6), 0.7 if y > low else 0.0, clampf(0.3 + y * 0.06, 0.1, 1.0)))
			if y > low:
				top[Vector2i(x, z)] = y
				owner_of[Vector2i(x, z)] = str(_map.get_path_to(hit["collider"]))
	img.save_png(LOOK + "tall_%s.png" % a[5])
	var seen: Dictionary = {}
	for c: Vector2i in top:
		if seen.has(c):
			continue
		var line: Array[Vector2i] = [c]
		seen[c] = true
		var box: Rect2i = Rect2i(c, Vector2i.ONE)
		var high: float = 0.0
		var names: Dictionary = {}
		var n: int = 0
		while not line.is_empty():
			var q: Vector2i = line.pop_back()
			n += 1
			box = box.merge(Rect2i(q, Vector2i.ONE))
			high = maxf(high, top[q])
			names[owner_of[q]] = int(names.get(owner_of[q], 0)) + 1
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if top.has(q + d) and not seen.has(q + d):
					seen[q + d] = true
					line.append(q + d)
		if n < 6:
			continue
		var keys: Array = names.keys()
		keys.sort_custom(func(k: String, l: String) -> bool: return names[k] > names[l])
		print("[tall] %s top %.1f cells %d  %s" % [str(box), high, n, " | ".join(PackedStringArray(keys.slice(0, 5)))])


## --plan=x,z,width,depth,name[;...]: a plan of the ground there, 4 pixels to the half metre: height by grey, walk mesh green,
## the walls nobody sees red, spawn places yellow, doors blue. A line every 10 m.
func _plan(all: String) -> void:
	var space: PhysicsDirectSpaceState3D = _map.get_world_3d().direct_space_state
	var nav: RID = _map.get_world_3d().navigation_map
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(LOOK))
	for one: String in all.split(";", false):
		var a: PackedStringArray = one.split(",")
		var r: Rect2 = Rect2(float(a[0]), float(a[1]), float(a[2]), float(a[3]))
		var img: Image = Image.create(int(r.size.x * 8.0), int(r.size.y * 8.0), false, Image.FORMAT_RGB8)
		for i: int in int(r.size.x * 2.0):
			for j: int in int(r.size.y * 2.0):
				var p: Vector3 = Vector3(r.position.x + 0.25 + i * 0.5, 0, r.position.y + 0.25 + j * 0.5)
				var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 60.0, p + Vector3.DOWN * 6.0, 1))
				var h: float = (hit["position"] as Vector3).y if not hit.is_empty() else -6.0
				var c: Color = Color.from_hsv(0, 0, clampf(0.18 + h * 0.055, 0.0, 1.0)) if h > -0.4 else Color(0, 0, 0.25 if h < -5.0 else 0.4)
				var q: Vector3 = NavigationServer3D.map_get_closest_point(nav, p + Vector3.UP * 0.3)
				if Vector2(q.x - p.x, q.z - p.z).length() < 0.2 and absf(q.y) < 1.2:
					c = c.lerp(Color(0.1, 0.75, 0.25), 0.55)
				var pq: PhysicsPointQueryParameters3D = PhysicsPointQueryParameters3D.new()
				pq.position = p + Vector3.UP * 1.5
				pq.collision_mask = 1 << 10
				if not space.intersect_point(pq, 1).is_empty():
					c = Color(0.9, 0.15, 0.1)
				if absf(fposmod(p.x + 0.25, 10.0) - 0.25) < 0.3 or absf(fposmod(p.z + 0.25, 10.0) - 0.25) < 0.3:
					c = c.lightened(0.18)
				img.fill_rect(Rect2i(i * 4, j * 4, 4, 4), c)
		for n: Node in get_tree().get_nodes_in_group(&"zombie_spawns") + get_tree().get_nodes_in_group(&"doors"):
			var at: Vector3 = (n as Node3D).global_position
			if r.has_point(Vector2(at.x, at.z)):
				img.fill_rect(Rect2i(int((at.x - r.position.x) * 8.0) - 4, int((at.z - r.position.y) * 8.0) - 4, 8, 8), Color.DODGER_BLUE if n is BuyDoor else Color.YELLOW)
				print("[plan] %s %s at %s" % ["door" if n is BuyDoor else "spawn", n.name, str(at.snapped(Vector3.ONE * 0.1))])
		img.save_png(LOOK + "plan_%s.png" % a[4])


func _pictures(views: Array) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(LOOK))
	get_tree().root.canvas_cull_mask = FILM_LAYER
	_put_marks_away()
	_eye = Camera3D.new()
	_eye.cull_mask &= ~WeaponHolder.VM_LAYER
	_eye.far = 2000.0
	_map.add_child(_eye)
	var vp: RID = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	for v: Array in views:
		var here: bool = (v[1] as Array).size() == 1
		var a: Vector3 = (_map.get_node("Player1") as Node3D).global_position + Vector3(0, 1.65, 0) if here else Vector3(v[1][0], v[1][1], v[1][2])
		_eye.fov = float(v[3]) if v.size() > 3 else 70.0
		_p.global_position = Vector3(a.x, maxf(a.y - 1.6, 0.05) if a.y > -3.0 else a.y - 1.6, a.z)   # (the viewer's own district is what streams)
		_p.velocity = Vector3.ZERO
		_eye.global_position = a
		_eye.look_at(Vector3(v[2][0], v[2][1], v[2][2]) + (a if here else Vector3.ZERO))
		_eye.make_current()
		_eye.reset_physics_interpolation()
		for i: int in 130:
			await get_tree().process_frame
			_p.global_position = Vector3(a.x, maxf(a.y - 1.6, 0.05) if a.y > -3.0 else a.y - 1.6, a.z)
			_eye.make_current()
		var t0: int = Time.get_ticks_usec()
		var gpu: float = 0.0
		for i: int in 60:
			await RenderingServer.frame_post_draw
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		var ms: float = float(Time.get_ticks_usec() - t0) / 60000.0
		var img: Image = get_viewport().get_texture().get_image()
		img.save_jpg(LOOK + "%s_%s.jpg" % [_arg("label", "now"), v[0]], 0.92)
		print("[look] %-16s %5.1f ms gpu %4.1f draws %5d lights in sight %4d (%d of the map put away) luma %.3f" % [v[0], ms, gpu / 60.0,
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), _in_sight().size(), _out(), _luma(img)])


static func _luma(img: Image) -> float:
	var s: Image = img.duplicate()
	s.resize(32, 18, Image.INTERPOLATE_BILINEAR)
	var sum: float = 0.0
	for x: int in 32:
		for y: int in 18:
			sum += s.get_pixel(x, y).get_luminance()
	return sum / 576.0


## The positional lights whose ball touches the view and that are not faded out: what the renderer clusters.
func _in_sight() -> Array:
	var planes: Array[Plane] = _eye.get_frustum()
	return _map.find_children("*", "Light3D", true, false).filter(func(l: Light3D) -> bool:
		if l is DirectionalLight3D or not l.is_visible_in_tree() or l.light_energy <= 0.0:
			return false
		var r: float = _range_of(l)
		var p: Vector3 = l.global_position
		if l.distance_fade_enabled and _eye.global_position.distance_to(p) > l.distance_fade_begin + l.distance_fade_length:
			return false
		return planes.all(func(pl: Plane) -> bool: return pl.distance_to(p) < r))


static func _range_of(l: Light3D) -> float:
	return (l as OmniLight3D).omni_range if l is OmniLight3D else (l as SpotLight3D).spot_range


func _census(out: String) -> void:
	var rows: Array = []
	for l: Light3D in get_tree().root.find_children("*", "Light3D", true, false):
		var p: Vector3 = l.global_position
		var owner_: Node = l
		while owner_.get_parent() != null and owner_.get_parent() != _map:
			owner_ = owner_.get_parent()
		rows.append({"path": str(_map.get_path_to(l)), "top": str(owner_.name), "type": l.get_class(), "p": [snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01)],
			"on": l.is_visible_in_tree(), "e": l.light_energy, "r": 0.0 if l is DirectionalLight3D else _range_of(l), "sh": l.shadow_enabled,
			"c": l.light_color.to_html(false), "fade": l.distance_fade_enabled, "fb": l.distance_fade_begin, "fl": l.distance_fade_length, "fs": l.distance_fade_shadow,
			"spec": l.light_specular, "vol": l.light_volumetric_fog_energy, "bake": l.light_bake_mode, "size": l.light_size, "cull": l.light_cull_mask,
			"att": (l as OmniLight3D).omni_attenuation if l is OmniLight3D else ((l as SpotLight3D).spot_attenuation if l is SpotLight3D else 0.0),
			"script": (l.get_script() as Script).resource_path.get_file() if l.get_script() != null else ""})
	var f: FileAccess = FileAccess.open(out, FileAccess.WRITE)
	f.store_string(JSON.stringify(rows))
	print("[look] census: %d lights" % rows.size())
