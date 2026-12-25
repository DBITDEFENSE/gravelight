extends "res://gravelight/tools_src/smoke_evac_online.gd"
## One host, one reserve seat. A real guest takes over just before the
## split, then sees the ending and rewards from the replicated cursor.
const Roll := preload("res://gravelight/world/last_roll_call.gd")
const Route := preload("res://gravelight/tools_src/smoke_last_roll_call.gd")
var accepted := false
var restored := false
var route := Route.new()
var split := -1


func _start_host() -> void:
	if Net.host_game(_port, "127.0.0.1") != OK:
		_fail(Net.last_error)
		_finish()
		return
	Net.fill_bots = true
	Net.slots = 2
	Net.player_rejoined.connect(func(pid: int) -> void: accepted = pid == 2)
	Net.start_match.call_deferred(Route.FRONT)
	_goto("loading")


func _host_tick(_dt: float) -> void:
	var map := get_tree().current_scene as MapRoot
	if map == null or map.session == null or not map.session.begun:
		return
	var relay := map.get_node("RollCall") as Roll
	match _step:
		"loading":
			if NavigationServer3D.map_get_iteration_id(map.get_world_3d().navigation_map) == 0:
				return
			_goto("preparing")
			map.get_node("Gameplay/InnOpening").cancel()
			GameState.god_mode = true
			map.squad.process_mode = Node.PROCESS_MODE_DISABLED
			map.director.set_physics_process(false)
			map.player.set_physics_process(false)
			GameState.open_zone(&"MINE_GATE")
			GameState.open_zone(&"SWITCH")
			relay.set_physics_process(false)
			var guest: Player = map.players[2]
			guest.set_physics_process(false)
			for i in relay.cfg.steps.size():
				if relay.cfg.steps[i].id == "split":
					split = i
			await route.stage(map, guest, 0, split)
			if route.failed or relay.index() != split:
				_fail("host did not reach the split")
				_finish()
				return
			guest.global_position = Vector3(210,0.1,158)
			map.player.global_position = guest.global_position
			relay.set_physics_process(true)
			_goto("reserve")
		"reserve":
			if Net.front_open_slot() == 2:
				_child_pid = OS.create_process(OS.get_executable_path(), ["--headless","--audio-driver","Dummy","--path",
					ProjectSettings.globalize_path("res://"), (get_script() as Script).resource_path.get_basename()+".tscn",
					"--","--role=client","--port=%d" % _port])
				_goto("join")
		"join":
			if accepted and restored and relay.index() == split:
				map.player.global_position = Vector3(10,0,8)
				_goto("split")
		"split":
			if relay.index() == split + 1:
				_goto("ending")
				relay.set_physics_process(false)
				await route.stage(map, map.players[2], split+1, relay.cfg.steps.size())
				if route.failed:
					_fail("host route")
				relay.set_physics_process(true)
				_goto("confirm")
		"confirm":
			if not _client_result.is_empty():
				_host_report()


func _start_client() -> void:
	Net.session_token = "roll_call_" + str(_port)
	super._start_client()


func _client_tick(_dt: float) -> void:
	var map := get_tree().current_scene as MapRoot
	if map == null or map.session == null or not map.session.begun or Net.rejoining:
		return
	var relay := map.get_node("RollCall") as Roll
	if relay.current().get("id", "") == "split":
		map.player.global_position = Vector3(210,0.1,158)
		map.player.velocity = Vector3.ZERO
		if _step != "saw_split":
			_goto("saw_split")
			_restored.rpc_id(1)
	if relay.index() == relay.cfg.steps.size() and Citations.earned("last_roll_call"):
		if _step != "saw_split" or "CARD_LAST_ROLL_CALL" not in ProfileSave.profile.get("calling_cards", []):
			_fail("missing split or reward on guest")
		_client_finish()


@rpc("any_peer", "call_remote", "reliable")
func _restored() -> void:
	if _role == "host":
		restored = true


func _exit_tree() -> void:
	route.free()
