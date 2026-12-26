extends "res://gravelight/tools_src/smoke_front_train_online.gd"
## Two actual processes. Use --late to connect during the first moving leg,
## reclaim a bot's seat, and verify the ongoing raid and return to the Inn.
var late := "--late" in OS.get_cmdline_user_args()
var joined := false
var legs := {}
var arrived := false

func _init() -> void:
	surface = true

func _start_host() -> void:
	if not late:
		super._start_host()
		return
	if Net.host_game(_port,"127.0.0.1") != OK:
		_fail(Net.last_error)
		_finish()
		return
	Net.fill_bots = true
	Net.slots = 2
	Net.player_rejoined.connect(func(pid: int) -> void:
		joined = pid == 2
		_log("joined moving train in slot %d" % pid))
	Net.start_match.call_deferred(FRONT)
	_goto("loading")

func _host_tick(dt: float) -> void:
	if _step == "lobby":
		super._host_tick(dt)
		return
	var map := get_tree().current_scene as MapRoot
	if map == null or map.session == null or not map.session.begun:
		return
	var train: Train = map.get_node("FrontExpress")
	if _step == "loading" and late:
		map.director.set_physics_process(false)
		RoundManager.stop()
		GameState.open_zone(&"GROUNDS")
		Economy.grant_raw(1,5000)
		_stage(map,train)
		var bot := map.players[2] as Player
		bot.global_position = train.platforms[0] + Vector3(1,.08,0)
		bot.velocity = Vector3.ZERO
		_goto("ready")
		return
	if _step == "ready":
		map.player.use_interactable(train.terminals[0])
		if train.state == &"boarding":
			_goto("await_bot")
		return
	if _step == "await_bot":
		if train.state == &"ride" and train.elapsed > 1.0:
			if Net.front_open_slot() != 2 or 2 not in train.riders:
				_fail("missing reserve %s, riders %s" % [Net.front_open_slot(),train.riders])
				_finish()
				return
			_child_pid = OS.create_process(OS.get_executable_path(),["--headless","--audio-driver","Dummy","--path",ProjectSettings.globalize_path("res://"),(get_script() as Script).resource_path.get_basename()+".tscn","--","--role=client","--late","--port=%d"%_port])
			_goto("crossing")
		return
	if _step not in ["crossing","report"]:
		super._host_tick(dt)
		return
	if train.state == &"ride":
		legs[train.dock] = true
	if train.state == &"cooldown" and not arrived:
		arrived = true
		if train.dock != 0 or train.raid.boarded < 1 or legs.size() != 3 or (late and not joined):
			_fail("loop, reserve or boarding missing %s" % [legs])
		_goto("report")
	if not _client_result.is_empty():
		if not arrived:
			_fail("early client report")
		_host_report()

func _client_tick(dt: float) -> void:
	var map := get_tree().current_scene as MapRoot
	if map == null or map.session == null or not map.session.begun or Net.rejoining:
		return
	if late and _step == "lobby":
		_goto("ride")
	if _step not in ["ride","report"]:
		super._client_tick(dt)
		return
	var train: Train = map.get_node("FrontExpress")
	if train.state == &"ride" and map.player.carry == train:
		legs[train.dock] = true
		saw_attack = saw_attack or (map.director.living_count() > 0 and not train.raid.alert.is_empty())
	if train.state == &"cooldown" and _step != "report":
		_goto("report")
	if _step == "report" and _step_t > 2.0:
		if legs.size() < (1 if late else 3) or not saw_attack or train.dock != 0 or map.player.carry != null:
			_fail("client loop %s attack %s" % [legs,saw_attack])
		_client_finish()
