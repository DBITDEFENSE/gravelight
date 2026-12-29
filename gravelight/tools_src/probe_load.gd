extends Node
## T-595 (the owner's performance brief of 27 December: "identify CPU, GPU, memory and asset-loading bottlenecks ...
## Benchmark ... before and after each optimization"): one real load through the loading card, timed. The card is the
## plain one (no clip, no comic), so nothing is waited for but the load itself. It prints what the card's own record
## says (when the map's scene and the scenes it mounts were in, the build's seconds, the frames the card drew
## meanwhile and the longest gap between two of them), the time from the start to the match's first frames, and what
## the engine holds by then. With `--profile` also the build's steps by what they took (LoadPump.steps) and the gaps
## of a quarter second or more, each with the step it came after.
## Run (rendered, in a window off the screen): --audio-driver Dummy --position -4000,-4000 --path .
##   res://gravelight/tools_src/probe_load.tscn -- --map=front_inn [--preset=high] [--profile] [--bots=3] [--mem]
## (`--mem`: what the match holds once it has started, MemCensus. `--card`: the card as a player gets it, with the
## map's comic or a clip, which is then waited for too. `--trace`: a line every quarter second of the load with
## what the engine holds by then (static and video memory, resources, nodes), the step the build is in and the node
## that entered the tree last: where the memory arrives, and where a build that does not come back stood.)
## Headless runs too (the renderer's share of the build is missing then). A scratch profile and scratch settings.
## Map ids as perf_marks takes them. Prints "[load] ..." and "[load] RESULT: ..." (exit 0 when the match started).

var _map_id: String = "front_inn"
var _profile: bool = false
var _mem: bool = false
var _plain: bool = true
var _trace: bool = false
var _last_node: Node = null
var _traced_us: int = 0
var _t0: int = 0


func _ready() -> void:
	ProfileSave.path = "user://_qa_load_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_load_settings.cfg"
	GLSettings.values["bot_local_ai"] = false
	Campaign.reset()
	GameState.character_id = &"dutch"
	GameState.bot_count = 3
	GameState.bot_ai_mode = "off"
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--map="):
			_map_id = a.substr(6)
		elif a.begins_with("--preset="):
			GLSettings.values["graphics_preset"] = a.substr(9)
		elif a.begins_with("--bots="):
			GameState.bot_count = clampi(int(a.substr(7)), 0, 3)
		elif a == "--profile":
			_profile = true
		elif a == "--mem":
			_mem = true
		elif a == "--card":
			_plain = false
		elif a == "--trace":
			_trace = true
	for i: int in AudioServer.bus_count:
		AudioServer.set_bus_mute(i, true)
	LoadingClips.disabled = _plain
	LoadingComic.disabled = _plain
	LoadPump.profile = _profile
	_run.call_deferred()


func _run() -> void:
	var tree: SceneTree = get_tree()
	var scene: String = MapPacks.scene_of("front_inn" if _map_id == "front" else _map_id)
	if not ResourceLoader.exists(scene):
		print("[load] RESULT: FAIL (no scene for %s)" % _map_id)
		tree.quit(1)
		return
	print("[load] map %s (%s), renderer %s, adapter %s, preset %s, window %s" % [_map_id, scene, RenderingServer.get_current_rendering_method(),
		RenderingServer.get_video_adapter_name(), str(GLSettings.values.get("graphics_preset", "high")), str(DisplayServer.window_get_size())])
	tree.current_scene = null   # this node stays under root through both scene changes
	var t0: int = Time.get_ticks_usec()
	_t0 = t0
	if _trace:
		tree.node_added.connect(func(n: Node) -> void: _last_node = n)
		LoadPump.on_frame = _trace_frame
	LoadingScreen.go(tree, scene)
	var card: LoadingScreen = null
	var had_card: bool = false
	var started: bool = false
	var deadline: int = Time.get_ticks_msec() + 900000
	while Time.get_ticks_msec() < deadline:
		await tree.process_frame
		if _trace:
			_trace_frame()   # (the frames before and after the build come here; the build's own through LoadPump.on_frame)
		if not had_card:
			for c: Node in tree.root.get_children():
				if c is LoadingScreen:
					card = c as LoadingScreen
					had_card = true
			continue
		if is_instance_valid(card):
			continue
		if tree.current_scene is MapRoot:
			started = true
			break
	var t1: int = Time.get_ticks_usec()
	LoadPump.on_frame = Callable()
	var last: Dictionary = LoadingScreen.last
	var stats: Dictionary = LoadPump.stats
	print("[load] %s: scene files in after %.2f s, the build began at %.2f s and took %.2f s (%d frames of the card drawn, %.2f s drawing them, longest gap %d ms after \"%s\"), the card was gone %.2f s after the start" % [
		_map_id, float(last.get("loaded_at", -1.0)), float(last.get("left_at", -1.0)), float(last.get("built_s", -1.0)), int(stats.get("frames", 0)),
		float(stats.get("draw_us", 0)) / 1000000.0, int(stats.get("longest_us", 0)) / 1000, str(stats.get("longest_at", "")), float(t1 - t0) / 1000000.0])
	var stalls: Array = stats.get("stalls", [])
	var stall_ms: int = 0
	for s: Array in stalls:
		stall_ms += int(s[0])
	print("[load] gaps of a quarter second or more: %d, %.2f s in all" % [stalls.size(), stall_ms / 1000.0])
	if _profile:
		var rows: Array = []
		var sum: int = 0
		for k: Variant in LoadPump.steps:
			rows.append([int(LoadPump.steps[k]), String(k)])
			sum += int(LoadPump.steps[k])
		rows.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) > int(b[0]))
		print("[load] steps, %.2f s in all (the time before each step's tick; a step that builds by adding nodes is counted up to its last drawn frame):" % (sum / 1000000.0))
		for r: Array in rows.slice(0, 40):
			print("[load]   %7.2f s  %s" % [int(r[0]) / 1000000.0, str(r[1])])
		var worst: Array = stalls.duplicate()
		worst.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) > int(b[0]))
		for s: Array in worst.slice(0, 20):
			print("[load]   gap %5d ms after %s" % [int(s[0]), str(s[1])])
	for i: int in 30:
		await tree.process_frame
	var mb: float = 1.0 / 1048576.0
	print("[load] at the match's start: engine static memory %.0f MB (peak %.0f MB), video %.0f MB, textures %.0f MB, buffers %.0f MB, objects %d, resources %d, nodes %d" % [
		Performance.get_monitor(Performance.MEMORY_STATIC) * mb, Performance.get_monitor(Performance.MEMORY_STATIC_MAX) * mb,
		float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)) * mb,
		float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)) * mb,
		float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED)) * mb,
		int(Performance.get_monitor(Performance.OBJECT_COUNT)), int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))])
	if _mem and started:
		MemCensus.report(tree.root)
	print("[load] the load's warm-ups: %s" % str(HitchWarm.last_stats))
	print("[load] RESULT: %s" % ("PASS (the match started)" if started else "FAIL (no match within the time)"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ProfileSave.path))
	tree.quit(0 if started else 1)


## `--trace`: after a frame the card drew for itself in the middle of the build.
func _trace_frame() -> void:
	var now: int = Time.get_ticks_usec()
	if now - _traced_us < 250000:
		return
	_traced_us = now
	var mb: float = 1.0 / 1048576.0
	print("[load] trace %.2f s: static %.0f MB, video %.0f MB, resources %d, nodes %d, after step \"%s\", last in %s" % [float(now - _t0) / 1000000.0,
		Performance.get_monitor(Performance.MEMORY_STATIC) * mb, float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)) * mb,
		int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)), int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), String(LoadPump._step),
		str(_last_node.get_path()).right(110) if is_instance_valid(_last_node) and _last_node.is_inside_tree() else "-"])
