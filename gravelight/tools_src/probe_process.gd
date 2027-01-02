extends Node
## Dev tool (T-638): who in a running match takes the frame. Every node that has a `_process` or `_physics_process` is
## switched off and called from here instead, with a clock round each call; calls over --over ms are printed with the
## node's path and its script, and at the end the worst and the sums by script.
##   Godot --headless --audio-driver Dummy --fixed-fps 60 --path . res://gravelight/tools_src/probe_process.tscn -- [--secs=60] [--over=4] [--bots=3]

var _secs: float = 60.0
var _over: float = 4.0
var _bots: int = 3
var map: MapRoot
var _t: float = -1.0
var _scan: float = 0.0
var _proc: Dictionary = {}
var _phys: Dictionary = {}
var _sum: Dictionary = {}
var _worst: Dictionary = {}


func _ready() -> void:
	process_priority = -1000
	process_physics_priority = -1000
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--secs="):
			_secs = float(a.substr(7))
		elif a.begins_with("--over="):
			_over = float(a.substr(7))
		elif a.begins_with("--bots="):
			_bots = int(a.substr(7))
	ProfileSave.path = "user://_qa_probe_process_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.values["bot_local_ai"] = false
	Campaign.reset()
	GameState.bot_count = _bots
	_run.call_deferred()


func _run() -> void:
	map = (load("res://gravelight/maps/map00_crossroads/map00.tscn") as PackedScene).instantiate() as MapRoot
	get_tree().root.add_child(map)
	get_tree().current_scene = map
	GameState.god_mode = true
	await get_tree().create_timer(3.0).timeout
	_t = 0.0


func _take(n: Node) -> void:
	if n != self and n.get_script() != null:
		if n.is_processing() and n.has_method(&"_process"):
			n.set_process(false)
			_proc[n.get_instance_id()] = n
		if n.is_physics_processing() and n.has_method(&"_physics_process"):
			n.set_physics_process(false)
			_phys[n.get_instance_id()] = n
	for c: Node in n.get_children():
		_take(c)


func _step(list: Dictionary, method: StringName, delta: float) -> void:
	for id: int in list.keys():
		if not is_instance_id_valid(id):
			list.erase(id)
			continue
		var n: Node = list[id] as Node
		if not n.is_inside_tree() or not n.can_process():
			continue
		var t0: int = Time.get_ticks_usec()
		n.call(method, delta)
		var ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
		var key: String = "%s %s" % [(n.get_script() as Script).resource_path.get_file() if is_instance_valid(n) else "?", method]
		_sum[key] = float(_sum.get(key, 0.0)) + ms
		_worst[key] = maxf(float(_worst.get(key, 0.0)), ms)
		if ms >= _over:
			print("[proc] t=%.2f %.1f ms %s %s" % [_t, ms, key, str(n.get_path()) if is_instance_valid(n) and n.is_inside_tree() else "-"])


func _physics_process(delta: float) -> void:
	if _t >= 0.0:
		_step(_phys, &"_physics_process", delta)


func _process(delta: float) -> void:
	if _t < 0.0:
		return
	_t += delta
	_scan -= delta
	if _scan <= 0.0:
		_scan = 1.0
		_take(get_tree().root)
	_step(_proc, &"_process", delta)
	if _t >= _secs:
		var keys: Array = _sum.keys()
		keys.sort_custom(func(a: String, b: String) -> bool: return float(_sum[a]) > float(_sum[b]))
		for k: String in keys.slice(0, 25):
			print("[proc] sum %8.1f ms  worst %6.1f  %s" % [_sum[k], _worst[k], k])
		get_tree().quit()
