extends Node3D
## T-599 (the owner, 28 December: "using the mystery box on mac causes some lag"): what a roll of the Lost
## Requisition Crate costs, frame by frame. A crate alone on a floor with a camera on it, opened `--rolls` times with
## the same roll each time (the random numbers are seeded). Run it with the engine flag `--fixed-fps 60` before the
## `--`: a frame's wall time is then the work of one 60 Hz frame. For each roll it prints the frames' mean, p95 and
## worst, how many were over 16.7 and 33 ms, how many guns the roll showed, how many of those had not been built
## in this run, and the slowest frames with the gun that came up in each.
## `--warm` first does what a match's load does since T-599: the crate asks the loader threads for the model files
## as it enters the tree, the probe waits `--build=<seconds>` (default 3: the rest of a map's build) and then
## MysteryCrate.warm_map builds and draws the guns and the crate's own effects. It prints what that took on the
## main thread, the frames it was drawn in, and the memory before and after. Without --warm,
## MysteryCrate.warm_on is off: the game as it was.
## `--map=<map id>`: the crate behaves as on that map (crate.json upgraded_maps: its guns come from the Crucible).
## `--over=<ms>`: the frames listed for each roll are those over this (default 16.7).
## `--times` rolls nothing: it reads every model file of the crate's pool, builds each gun once, then again, and
## prints what each took (the file, the model the crate shows, its Crucible look, and the model the hands get).
## Rendered, in a window off the screen:
##   godot --audio-driver Dummy --position -4000,-4000 --disable-vsync --fixed-fps 60 --path .
##     res://gravelight/tools_src/probe_crate_roll.tscn -- [--rolls=3] [--warm] [--build=3] [--map=<id>]
##     [--result=kar98k] [--over=16.7] [--times]
## Prints "[crate] ..." lines and "[crate] RESULT: ...".

var _rolls: int = 3
var _warm: bool = false
var _times: bool = false
var _result: String = "kar98k"
var _build: float = 3.0
var _map: String = ""
var _over: float = 16.7
var _cam: Camera3D
var _crate: MysteryCrate
var _frames: PackedInt64Array = []      # this roll's frame times (us)
var _shown: PackedStringArray = []      # this roll's frames: the gun that came up in it ("" for none)
var _last_us: int = 0
var _recording: bool = false
var _seen: Dictionary = {}              # the crate's models of the last frame
var _ever: Dictionary = {}              # every gun built in this run


func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--rolls="):
			_rolls = maxi(1, int(a.substr(8)))
		elif a == "--warm":
			_warm = true
		elif a == "--times":
			_times = true
		elif a.begins_with("--result="):
			_result = a.substr(9)
		elif a.begins_with("--build="):
			_build = maxf(0.0, float(a.substr(8)))
		elif a.begins_with("--map="):
			_map = a.substr(6)
		elif a.begins_with("--over="):
			_over = maxf(0.0, float(a.substr(7)))
	MysteryCrate.warm_on = _warm and not _times
	if _map != "":
		GameState.map_id = StringName(_map)
	ProfileSave.path = "user://_qa_crate_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), true)
	var env: WorldEnvironment = WorldEnvironment.new()
	var e: Environment = Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.06, 0.06, 0.08)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.45, 0.45, 0.52)
	e.ambient_light_energy = 0.35
	e.glow_enabled = true
	env.environment = e
	add_child(env)
	var lamp: OmniLight3D = OmniLight3D.new()
	lamp.position = Vector3(0, 2.8, -2.5)
	lamp.omni_range = 10.0
	add_child(lamp)
	var floor_mi: MeshInstance3D = MeshInstance3D.new()
	var fm: BoxMesh = BoxMesh.new()
	fm.size = Vector3(10, 0.02, 10)
	floor_mi.mesh = fm
	floor_mi.position = Vector3(0, -0.01, -3)
	add_child(floor_mi)
	var cam: Camera3D = Camera3D.new()
	cam.position = Vector3(0, 1.5, -3.4)
	cam.rotation_degrees = Vector3(-12, 180, 0)
	add_child(cam)
	cam.make_current()
	_cam = cam
	if _times:
		_run_times.call_deferred()
		return
	CrateManager.location_index = 0
	_crate = MysteryCrate.new()
	_crate.spot_index = 0
	_crate.position = Vector3(0, 0, -1.2)
	add_child(_crate)
	_run.call_deferred()


func _process(_delta: float) -> void:
	var now: int = Time.get_ticks_usec()
	if _recording and _last_us > 0:
		_frames.append(now - _last_us)
		var came: String = ""
		var models: Dictionary = _crate.get("_models")
		for key: Variant in models:
			if not _seen.has(key):
				came = str(key)
		_seen = models.duplicate()
		_shown.append(came)
	_last_us = now


func _wait(frames: int) -> void:
	for _i: int in frames:
		await get_tree().process_frame


func _run() -> void:
	await _wait(30)
	print("[crate] renderer %s, adapter %s, the pool has %d guns, the roll ends on %s%s" % [RenderingServer.get_current_rendering_method(),
		RenderingServer.get_video_adapter_name(), (_crate.get("_ids") as PackedStringArray).size(), _result, ", warmed as a match's load does" if _warm else ""])
	if not _warm:
		print("[crate] before the first roll: %s" % _mem())
	if _warm:
		# the rest of the map is built meanwhile: the loader threads read the files
		var b0: int = Time.get_ticks_msec()
		var read_ms: int = -1
		while Time.get_ticks_msec() - b0 < int(_build * 1000.0):
			if read_ms < 0 and WeaponGLB.pending() == 0:
				read_ms = Time.get_ticks_msec() - b0
			await get_tree().process_frame
		print("[crate] before the warm-up: %s; the loader threads %s" % [_mem(),
			("had read the model files after %.2f s" % (float(read_ms) / 1000.0)) if read_ms >= 0 else ("are still reading %d model files after %.1f s" % [WeaponGLB.pending(), _build])])
		var holder: Node3D = Node3D.new()
		add_child(holder)
		holder.global_position = _cam.global_transform * Vector3(0.0, 0.0, -0.8)
		var t0: int = Time.get_ticks_usec()
		var made: int = MysteryCrate.warm_map(self, holder)   # as HitchWarm does at a map's load
		var built_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
		var drawn: PackedFloat64Array = []
		for _i: int in RenderWarm.FRAMES + 1:
			var f0: int = Time.get_ticks_usec()
			await get_tree().process_frame
			drawn.append(snappedf(float(Time.get_ticks_usec() - f0) / 1000.0, 0.1))
		holder.queue_free()
		await _wait(30)
		print("[crate] the warm-up made %d models in %.0f ms on the main thread; the frames they were drawn in took %s ms" % [made, built_ms, str(drawn)])
		print("[crate] after the warm-up: %s" % _mem())
	var cyc: float = float(GLData.table("crate")["cycle_seconds"])
	var worst_first: float = 0.0
	var worst_later: float = 0.0
	for r: int in _rolls:
		seed(4711)
		_frames.clear()
		_shown.clear()
		_seen = (_crate.get("_models") as Dictionary).duplicate()
		_recording = true
		_crate.call("_net_open", 1, _result)
		var guard: int = int(cyc * 60.0) + 600
		while _crate.phase == MysteryCrate.Phase.CYCLING and guard > 0:
			guard -= 1
			await get_tree().process_frame
		await _wait(45)   # the settle, with the offered gun in view
		_recording = false
		var worst: float = _report(r + 1)
		if r == 0:
			worst_first = worst
		else:
			worst_later = maxf(worst_later, worst)
		_crate.call("_close")
		await _wait(90)
	print("[crate] RESULT: the first roll's worst frame %.1f ms%s" % [worst_first, (", the later rolls' %.1f ms" % worst_later) if _rolls > 1 else ""])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ProfileSave.path))
	get_tree().quit(0)


func _mem() -> String:
	return "static memory %.0f MB, video memory %.0f MB" % [Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0]


## Prints one roll and returns its worst frame (ms).
func _report(n: int) -> float:
	var ms: PackedFloat64Array = []
	for us: int in _frames:
		ms.append(float(us) / 1000.0)
	var sorted: PackedFloat64Array = ms.duplicate()
	sorted.sort()
	var count: int = sorted.size()
	if count == 0:
		print("[crate] roll %d: no frames" % n)
		return 0.0
	var sum: float = 0.0
	var over16: int = 0
	var over33: int = 0
	for v: float in ms:
		sum += v
		if v > 16.7:
			over16 += 1
		if v > 33.0:
			over33 += 1
	var guns: int = 0
	var fresh: int = 0
	for s: String in _shown:
		if s != "":
			guns += 1
			if not _ever.has(s):
				fresh += 1
				_ever[s] = true
	print("[crate] roll %d: %d frames, mean %.2f ms, p95 %.2f, worst %.2f; over 16.7 ms %d, over 33 ms %d; %d guns came up, %d of them for the first time in this run" % [
		n, count, sum / float(count), sorted[int(float(count - 1) * 0.95)], sorted[count - 1], over16, over33, guns, fresh])
	var order: Array = []
	for i: int in count:
		order.append([ms[i], i])
	order.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) > float(b[0]))
	for k: int in mini(8, order.size()):
		var i: int = int(order[k][1])
		if float(order[k][0]) <= _over:
			break
		print("[crate]   frame %3d (%.2f s into the roll): %.1f ms%s" % [i, float(i) / 60.0, float(order[k][0]), (", " + _shown[i] + " came up") if _shown[i] != "" else ""])
	print("[crate]   after roll %d: %s" % [n, _mem()])
	return sorted[count - 1]


func _run_times() -> void:
	await _wait(10)
	var ids: PackedStringArray = []
	for e: Dictionary in CrateManager.pool():
		ids.append(str(e["id"]))
	var ups: Dictionary = GLData.table("weapons").get("upgraded", {})
	var sum: PackedFloat64Array = [0.0, 0.0, 0.0, 0.0]
	print("[crate] %s" % _mem())
	print("[crate] the pool's %d guns, ms: its model files read; the crate's model built, and again; its Crucible look; the hands' model, and again" % ids.size())
	for id: String in ids:
		var t0: int = Time.get_ticks_usec()
		var kept: Array = []   # held until the gun is built, as the loader threads' result is in the game
		var e: Dictionary = WeaponGLB.entry(StringName(id))
		for path: String in ([str(e.get("world_glb", e.glb)), str(e.glb)] if not e.is_empty() else []):
			if ResourceLoader.exists(path):
				kept.append(load(path))
		var file_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
		var t: PackedFloat64Array = []
		for look: Array in [[false, true], [false, true], [true, true], [false, false], [false, false]]:
			if bool(look[0]) and not ups.has(id + "_up"):
				t.append(0.0)
				continue
			t0 = Time.get_ticks_usec()
			var m: Node3D = WeaponModels.build(StringName(id), bool(look[0]), &"", {}, bool(look[1]))
			t.append(float(Time.get_ticks_usec() - t0) / 1000.0)
			m.free()
		sum[0] += file_ms
		sum[1] += t[0]
		sum[2] += t[2]
		sum[3] += t[3]
		print("[crate]   %-18s %7.1f   %7.1f %6.2f   %7.1f   %7.1f %6.2f   %s" % [id, file_ms, t[0], t[1], t[2], t[3], t[4], "a model file" if WeaponGLB.wants(StringName(id)) else "made in code"])
		await get_tree().process_frame
	print("[crate] %s" % _mem())
	print("[crate] RESULT: %d guns; reading the files %.0f ms, the crate's models %.0f ms, their Crucible looks %.0f ms, the hands' models %.0f ms" % [ids.size(), sum[0], sum[1], sum[2], sum[3]])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ProfileSave.path))
	get_tree().quit(0)
