extends "res://gravelight/tools_src/smoke_evac_online.gd"
## Two actual processes on the joined map (DECISIONS T-622): the Moon Gate online, there and back.
##   host: opens doors, puts the power on, wakes the gate; nothing goes while the client is outside the ring; on the
##         Moon it plays a round and pulls the lever back; One Front has the doors it left
##   client: walks into the ring, pulls the lever by a real request to the host, lands on the Moon's plate with its
##         guns, comes back with the host and sees the same open doors, the power and the flags
## Usage (real time, never --fixed-fps): godot --headless --audio-driver Dummy --path . res://gravelight/tools_src/smoke_moon_gate_online.tscn
const INN := "res://gravelight/maps/front_inn.tscn"
const MOON := &"map04d_mondlicht"
const FRONT := &"map00_crossroads"

var _asked := -9.0
var _doors_left: Array = []
var _kit: Array = []


func _gate() -> MoonGate:
	return get_tree().get_first_node_in_group(&"moon_gate") as MoonGate


func _doors(map: MapRoot) -> Array:
	var out: Array = []
	for n: Node in get_tree().get_nodes_in_group(&"doors"):
		if bool(n.get("is_open")) and map.is_ancestor_of(n):
			out.append(String(map.get_path_to(n)))
	out.sort()
	return out


func _stand(map: MapRoot, g: MoonGate, side: float, out: float = 3.2) -> void:
	map.player.global_position = g.global_position + g.global_basis.z * out + g.global_basis.x * side + Vector3.UP * 0.12
	map.player.velocity = Vector3.ZERO


func _guns(map: MapRoot) -> Array:
	return map.player.weapons.slots.map(func(w: WeaponInstance) -> String: return String(w.id))


func _all_in(map: MapRoot, g: MoonGate) -> bool:
	return map.players.size() == 2 and map.players.values().all(func(p: Player) -> bool: return g.in_ring(p))


func _host_tick(_dt: float) -> void:
	var map := get_tree().current_scene as MapRoot
	if _step == "lobby":
		if Net.roster.size() >= 2 and Net.all_ready():
			Net.start_match(INN)
			_goto("loading")
		elif _step_t > 60.0:
			_fail("the client never joined (roster %d)" % Net.roster.size())
			_finish()
		return
	if map == null or map.session == null or not map.session.begun:
		if _step_t > 150.0:
			_fail("host: no map in step " + _step)
			_finish()
		return
	if not _client_result.is_empty() and _step != "report":
		_fail("the client finished while the host was in step " + _step)
		_host_report()
		return
	var g: MoonGate = _gate()
	match _step:
		"loading":
			var opening: Node = map.get_node_or_null("Gameplay/InnOpening")
			if opening != null:
				opening.call("cancel")
			GameState.god_mode = true
			map.director.set_physics_process(false)
			RoundManager.debug_set_round(12)
			for sw: Node in map.find_children("*", "PowerSwitch", true, false):
				if not GameState.power_on:
					sw.call("interact", map.player)
			for path: String in ["Gameplay/Door_Front", "Gameplay/Door_Cellar", "Gameplay/Door_Upstairs", "Kaltenbrunn/Gameplay/Door_Admin"]:
				var d: Node = map.get_node_or_null(path)
				if d != null:
					d.call("open", 1)
			Economy.grant(1, 20000)
			GameState.set_flag(&"gate_qa", true)
			_goto("wake")
		"wake":
			if _step_t < 1.0:
				return
			if not g.awake() and g.can_interact(map.player):
				_stand(map, g, -0.9)
				map.player.use_interactable(g)
			elif g.awake():
				g.interact(map.player)
				if g.going:
					_fail("host: it went without the client")
				_doors_left = _doors(map)
				_log("host woke the gate, %d doors open, %d of %d in the ring" % [_doors_left.size(), g._there(), g.needed().size()])
				_goto("wait")
			elif _step_t > 20.0:
				_fail("host: the gate can't be woken: %s, power %s" % [g.hindrance(), str(GameState.power_on)])
				_finish()
		"wait":
			_stand(map, g, -0.9)
			if GameState.has_flag(&"boss_fight"):   # (the parade's boss of round 12: not what is tried here)
				map.director.kill_all(true)
				GameState.set_flag(&"boss_fight", false)
			if g.going:
				_log("the client's lever sent both")
				_goto("jump")
			elif _step_t > 40.0:
				_fail("host: the client's request never came (%d of %d in the ring, %s)" % [g._there(), g.needed().size(), g.hindrance()])
				_finish()
		"jump":
			if map.map_id != MOON or _step_t < 3.0:
				if _step_t > 150.0:
					_fail("host never reached the Moon")
					_finish()
				return
			if not _all_in(map, g):
				_fail("host: %d players on the Moon, not all on the plate" % map.players.size())
			if RoundManager.current_round != 11 or GameState.input_blocked or g.hindrance() != "rest":
				_fail("host arrival: round %d, blocked %s, gate %s" % [RoundManager.current_round, str(GameState.input_blocked), g.hindrance()])
			RoundManager.break_left = 0.5
			_goto("round")
		"round":
			if RoundManager.current_round == 12 and RoundManager.state == RoundManager.State.ROUND:
				RoundManager.to_spawn = 0
				map.director.kill_all(true)
			elif RoundManager.current_round == 12 and RoundManager.state == RoundManager.State.BREAK:
				GameState.set_flag(&"boss_fight", false)
				_goto("again")
			elif _step_t > 60.0:
				_fail("host: round 12 on the Moon did not end (round %d, state %d)" % [RoundManager.current_round, RoundManager.state])
				_finish()
		"again":
			_stand(map, g, -0.9)
			if GameState.has_flag(&"boss_fight"):
				GameState.set_flag(&"boss_fight", false)
			if g.going:
				_goto("back")
			elif _step_t > 2.0 and g.can_interact(map.player):
				map.player.use_interactable(g)
			elif _step_t > 30.0:
				_fail("host: no way back: %s, %d of %d" % [g.hindrance(), g._there(), g.needed().size()])
				_finish()
		"back":
			if map.map_id != FRONT or _step_t < 3.0:
				if _step_t > 150.0:
					_fail("host never came back")
					_finish()
				return
			if not _all_in(map, g) or map.player.global_position.y > -9.0:
				_fail("host: not everybody is back in the chamber")
			if _doors(map) != _doors_left or not GameState.power_on:
				_fail("host: One Front is not as it was left: %s, power %s" % [str(_doors(map)), str(GameState.power_on)])
			_log("host is back under One Front, %d doors open" % _doors(map).size())
			_goto("report")
		"report":
			if not _client_result.is_empty():
				_host_report()
			elif _step_t > 90.0:
				_fail("the client never reported")
				_finish()


func _client_tick(_dt: float) -> void:
	var map := get_tree().current_scene as MapRoot
	if map == null or map.session == null or not map.session.begun:
		return
	var g: MoonGate = _gate()
	if g == null:
		return
	match _step:
		"lobby":
			if GameState.has_flag(&"gate_qa"):
				var opening: Node = map.get_node_or_null("Gameplay/InnOpening")
				if opening != null:
					opening.call("cancel")
				_goto("asleep")
		"asleep":
			if g.awake() and _step_t > 3.0:   # (outside the ring for a while: the host must not leave alone)
				_doors_left = _doors(map)
				_kit = _guns(map)
				_goto("hold")
			elif _step_t > 60.0:
				_fail("client: the gate never woke here")
				_client_finish()
		"hold":
			if g.going:
				if not GameState.input_blocked:
					_fail("client: not held during the jump")
				_goto("jump")
				return
			_stand(map, g, 0.9)
			if _step_t - _asked > 0.7 and _step_t > 1.0 and g.can_interact(map.player):
				_asked = _step_t   # a request to the host, not a call on this peer's copy
				map.player.use_interactable(g)
			elif _step_t > 40.0:
				_fail("client: the lever did nothing (%s, %d of %d)" % [g.hindrance(), g._there(), g.needed().size()])
				_client_finish()
		"jump":
			if map.map_id != MOON or _step_t < 2.5:
				if _step_t > 150.0:
					_fail("client never reached the Moon")
					_client_finish()
				return
			_log("client on the Moon with %s, plate %s, gate awake %s" % [str(_guns(map)), str(g.in_ring(map.player)), str(g.awake())])
			if not g.in_ring(map.player) or not map.player.is_alive() or GameState.input_blocked or _guns(map) != _kit or not g.awake():
				_fail("client arrival: plate %s, alive %s, blocked %s, guns %s (had %s), awake %s" % [str(g.in_ring(map.player)), str(map.player.is_alive()), str(GameState.input_blocked), str(_guns(map)), str(_kit), str(g.awake())])
			_goto("moon")
		"moon":
			if map.map_id == FRONT:
				_goto("home")
			elif not g.going:
				_stand(map, g, 0.9)
			if _step_t > 200.0:
				_fail("client: never fetched back")
				_client_finish()
		"home":
			if _step_t < 2.0:
				return
			_log("client is back, %d doors open (left %d), power %s" % [_doors(map).size(), _doors_left.size(), str(GameState.power_on)])
			if _doors(map) != _doors_left or not GameState.power_on or not GameState.has_flag(&"gate_qa"):
				_fail("client: One Front is not as it was left: %s" % str(_doors(map)))
			if map.player.global_position.y > -9.0 or not map.player.is_alive() or GameState.input_blocked or _guns(map) != _kit:
				_fail("client home: y %.1f, alive %s, blocked %s, guns %s" % [map.player.global_position.y, str(map.player.is_alive()), str(GameState.input_blocked), str(_guns(map))])
			_client_finish()
