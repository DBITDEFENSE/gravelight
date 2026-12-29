extends "res://gravelight/tools_src/smoke_parade.gd"
## T-606: what a feature costs, measured inside one match: the same fight goes on (24 dead kept coming, the squad on),
## and each feature is switched off and on again in turn, so the two halves differ by nothing else. Rendered, vsync off:
##   ... --disable-vsync res://gravelight/tools_src/bench_toggle.tscn -- --front [--rounds=6] [--secs=2.5] [--at=x,z] [--only=town,weather]
## Prints the frame's mean with the feature on and off, and the difference, for each; and the whole frame's median,
## 99th percentile and frames a second.


func _set_on(what: String, on: bool) -> void:
	var node: Node = null
	match what:
		"town":
			node = _map.get_node_or_null("InnTown")
		"town_seen", "town_lights", "town_run":   # its picture alone; its lamps alone; its scripts alone
			var t: Node3D = _map.get_node_or_null("InnTown") as Node3D
			if what == "town_seen":
				t.visible = on
			elif what == "town_lights":
				for l: Node in t.find_children("*", "OmniLight3D", true, false):
					(l as OmniLight3D).visible = on
			else:
				t.set_process(on)
			return
		"weather":
			node = _map.get_node_or_null("Weather")
		"bruno":
			node = _map.get_node_or_null("InnTown/Bruno")
		"parade":
			node = _map.get_node_or_null("BossParade")
		"minimap":
			node = _map.hud
		"dogs", "boss":
			for z: Zombie in _dir.active_zombies():
				if (what == "dogs" and z is ZombieDog) or (what == "boss" and z is HomageBoss):
					z.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
					z.visible = on
			return
	if node == null:
		return
	node.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
	if node is Node3D or node is CanvasLayer:
		node.set(&"visible", on)


func _go() -> void:
	tag = "bench"
	await _frames(120)
	_p = _map.get_node("Player1") as Player
	_dir = get_tree().get_first_node_in_group(&"director") as ZombieDirector
	var at: PackedStringArray = _arg("at", "14,40").split(",")
	await _tp(Vector3(float(at[0]), 0.2, float(at[1])))
	RoundManager.current_round = 7
	RoundManager.state = RoundManager.State.ROUND
	RoundManager.to_spawn = 0
	var list: PackedStringArray = _arg("only", "none,town,weather,bruno,dogs,boss,minimap").split(",")
	if list.has("dogs"):
		_dir.send_dogs(5)
	if list.has("boss"):
		(_map.get_node("BossParade") as BossParade).call_up("hoellenhund")
	await _secs(12.0)
	var secs: float = float(_arg("secs", "2.5"))
	var sums: Dictionary = {}
	var all: PackedFloat32Array = []
	for k: String in list:
		sums[k] = [0.0, 0, 0.0, 0]
	for r: int in int(_arg("rounds", "6")):
		for k: String in list:
			for on: bool in [r % 2 == 0, r % 2 != 0]:
				_set_on(k, on)
				_keep_alive()
				await _frames(8)
				var t0: int = Time.get_ticks_usec()
				var n: int = 0
				var last: int = t0
				while Time.get_ticks_usec() - t0 < int(secs * 1000000.0):
					await get_tree().process_frame
					n += 1
					var t: int = Time.get_ticks_usec()
					if on:
						all.append(float(t - last) / 1000.0)
					last = t
				var i: int = 0 if on else 2
				sums[k][i] += float(last - t0) / 1000.0
				sums[k][i + 1] += n
			_set_on(k, true)
	all.sort()
	print("[bench] all on: median %.2f ms, p99 %.2f ms, mean %.2f ms (%.1f fps), over 40 ms: %d of %d" % [all[all.size() / 2], all[int(all.size() * 0.99)],
		_mean(all), 1000.0 / _mean(all), Array(all).filter(func(v: float) -> bool: return v > 40.0).size(), all.size()])
	for k: String in list:
		var a: float = sums[k][0] / maxf(1.0, float(sums[k][1]))
		var b: float = sums[k][2] / maxf(1.0, float(sums[k][3]))
		print("[bench] %-10s on %.2f ms  off %.2f ms  costs %+.2f ms" % [k, a, b, a - b])
	_finish()


func _mean(a: PackedFloat32Array) -> float:
	var s: float = 0.0
	for v: float in a:
		s += v
	return s / maxf(1.0, float(a.size()))


## 24 of the ordinary dead round the player, whole again each time.
func _keep_alive() -> void:
	_p.hp = _p.max_hp if "max_hp" in _p else 100.0
	var n: int = 0
	for z: Zombie in _dir.active_zombies():
		z.hp = maxf(z.hp, 40000.0)
		if not z is ZombieDog and not z is HomageBoss:
			n += 1
	if n < 24:
		var spots: Array[Vector3] = []
		for i: int in 24 - n:
			var a: float = TAU * float(i) / 24.0
			spots.append(_p.global_position + Vector3(cos(a) * 9.0, 0.1, sin(a) * 9.0))
		_dir.spawn_burst(spots, 24 - n)
