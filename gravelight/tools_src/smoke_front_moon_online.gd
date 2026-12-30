extends "res://gravelight/tools_src/smoke_evac_online.gd"
## Two actual processes on the joined map, begun in the valley (DECISIONS T-585): the Moon line online.
##   host: starts round 25, waits for the client's hold (1 of 2: nothing leaves), holds too: the train goes; it
##         changes the map for both and checks its own arrival on Mondlicht
##   client: learns the line is open from the round alone, sends a real use request at the lever, plays the launch
##         from the host's one call (frozen, the launch's camera, the train off the rails), follows to Mondlicht
##         and arrives with its guns
## Usage: godot --headless --audio-driver Dummy --path . res://gravelight/tools_src/smoke_front_moon_online.tscn
const VALLEY := "res://gravelight/maps/front_valley.tscn"
const MoonLine := preload("res://gravelight/world/front_moon_line.gd")
const TARGET := &"map04d_mondlicht"

var _asked := -9.0
var _saw_launch := false
var _ran := 0.0
var _rail := 0.0
var _guns: Array = []


func _lever(map: MapRoot) -> Variant:
	var ex: Node = map.get_node_or_null("FrontExpress")
	return ex.get("moon") if ex != null else null


func _at_lever(lever: Variant, side: float) -> Vector3:
	return (lever.global_position as Vector3) + (lever.global_basis as Basis) * Vector3(side, 0.1, -1.3)


func _host_tick(_dt: float) -> void:
	var map := get_tree().current_scene as MapRoot
	if _step == "lobby":
		if Net.roster.size() >= 2 and Net.all_ready():
			Net.start_match(VALLEY)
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
	var lever: Variant = _lever(map)
	match _step:
		"loading":
			var opening: Node = map.get_node_or_null("Gameplay/InnOpening")
			if opening != null:
				opening.call("cancel")
			GameState.god_mode = true
			MoonLine.speed = 6.0
			if lever == null or lever.open:
				_fail("host: no Moon line, or open before round 25")
				_finish()
				return
			map.director.set_physics_process(false)
			RoundManager.debug_set_round(25)
			GameState.set_flag(&"moon_qa", true)
			_goto("open")
		"open":
			if lever.open and lever.train_ready():
				map.player.global_position = _at_lever(lever, -0.7)
				map.player.velocity = Vector3.ZERO
				_goto("vote")
			elif _step_t > 20.0:
				_fail("host: the line did not open in round %d (open %s, train ready %s)" % [RoundManager.current_round, str(lever.open), str(lever.train_ready())])
				_finish()
		"vote":
			if int(GameState.flags.get("moon_count", 0)) == 1 and lever.votes.has(2):
				if lever.departing:
					_fail("one hold of two sent the train")
				lever.interact(map.player)
				_log("host held too: votes %s" % str(lever.votes.keys()))
				if not lever.departing or RoundManager.state != RoundManager.State.IDLE or not GameState.input_blocked:
					_fail("host: the full vote did not send the train")
					_finish()
					return
				_goto("departure")
			elif _step_t > 30.0:
				_fail("host: the client's hold never came (count %s)" % str(GameState.flags.get("moon_count", 0)))
				_finish()
		"departure":
			if map.map_id == TARGET:
				if not Campaign.active or RoundManager.current_round != 25 or map.players.size() != 2 or GameState.input_blocked:
					_fail("host arrival: campaign %s, round %d, players %d, blocked %s" % [str(Campaign.active), RoundManager.current_round, map.players.size(), str(GameState.input_blocked)])
				_log("host is on Mondlicht, round %d" % RoundManager.current_round)
				_goto("report")
			elif _step_t > 120.0:
				_fail("host never reached Mondlicht")
				_finish()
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
	if _step in ["hold", "launch"] and map.map_id == TARGET:
		_goto("arrive")   # (the map changed before this peer's last look at the launch)
	if _step == "arrive":
		if map.map_id != TARGET:
			if _step_t > 120.0:
				_fail("client never reached Mondlicht")
				_client_finish()
			return
		if _step_t < 2.0:
			return
		var now: Array = []
		for w: WeaponInstance in map.player.weapons.slots:
			now.append(String(w.id))
		_log("client on Mondlicht with %s (left with %s), ran %.0f m of %.0f m of rail" % [str(now), str(_guns), _ran, _rail])
		if not _saw_launch or _ran < _rail + 100.0:
			_fail("client did not see the train leave the rails (%.0f m)" % _ran)
		if not Campaign.active or GameState.input_blocked or not map.player.is_alive() or now != _guns or now.is_empty():
			_fail("client arrival: campaign %s, blocked %s, alive %s, guns %s" % [str(Campaign.active), str(GameState.input_blocked), str(map.player.is_alive()), str(now)])
		_client_finish()
		return
	var lever: Variant = _lever(map)
	if lever == null:
		return
	match _step:
		"lobby":
			if GameState.has_flag(&"moon_qa"):
				var opening: Node = map.get_node_or_null("Gameplay/InnOpening")
				if opening != null:
					opening.call("cancel")
				MoonLine.speed = 6.0
				_goto("open")
		"open":
			if lever.open:
				_goto("opened")
			elif _step_t > 30.0:
				_fail("client: the line never opened")
				_client_finish()
		"opened":   # (the round's number reaches a peer a moment after the signal that opened the line)
			if RoundManager.current_round == 25 or _step_t > 3.0:
				var pods: Node3D = (map.get_node("FrontExpress").get("engine") as Node).get_node_or_null("MoonPods") as Node3D
				_log("client sees the line open: round %d, boosters %s, beam %.2f" % [RoundManager.current_round, str(pods != null and pods.visible), (map.get_node("FrontExpress/MoonGate/StopBeam") as Node3D).position.y])
				if RoundManager.current_round != 25:
					_fail("client: open in round %d" % RoundManager.current_round)
				if pods == null or not pods.visible:
					_fail("client: open without boosters")
				map.player.global_position = _at_lever(lever, 0.7)
				map.player.velocity = Vector3.ZERO
				_rail = float(lever.rail_m)
				for w: WeaponInstance in map.player.weapons.slots:
					_guns.append(String(w.id))
				_goto("hold")
		"hold":
			if lever.departing:
				_goto("launch")
			elif _step_t - _asked > 0.5 and lever.can_interact(map.player) and int(GameState.flags.get("moon_count", 0)) == 0:
				_asked = _step_t   # a request to the host, not a call on this peer's copy
				map.player.use_interactable(lever)
			elif _step_t > 40.0:
				_fail("client: the hold never counted")
				_client_finish()
		"launch":
			if not _saw_launch:
				_saw_launch = true
				if not GameState.input_blocked or map.player.camera.current or map.player.visible:
					_fail("client: not frozen, or not watching the launch")
				_log("client plays the launch")
			_ran = maxf(_ran, float(lever.run_m))
			if _ran > _rail + 100.0:
				_goto("arrive")
			elif _step_t > 40.0:
				_fail("client: the launch stalled at %.0f m" % _ran)
				_client_finish()
