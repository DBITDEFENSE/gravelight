extends "res://gravelight/tools_src/smoke_front_online.gd"
## --headless --audio-driver Dummy res://gravelight/tools_src/smoke_front_train_online.tscn -- --port=29273
## P2 sends a real use request to join a paid train. Check both owners and
## the delayed host-side P2 body after the train has stopped.
const Train := preload("res://gravelight/world/front_train.gd")
var surface := false
# On the express, both riders buy a return trip from the marked landings.
var origin := 0
var saw_attack := false
var peer_credit := 0
var rescues := 0
var _asked := -9.0
## T-588: the farthest the other machine's rider was from its seat while the train ran: as the network has it (a
## tenth of a second late, so behind its seat by that much of the train's way), and as it is drawn (Train._draw_guests).
var _guest_net := 0.0
var _guest_drawn := 0.0
## ... and how far behind its seat the body runs on average while the train is at speed: [metres as the network
## has it, metres as drawn, frames counted].
var _guest_late := [0.0, 0.0, 0]
var _seat_was := Vector3.INF
## On average the drawn body keeps within GUEST_SEAT_M of its seat; a late packet may leave it GUEST_LATE_M behind for a moment.
const GUEST_SEAT_M := 0.35
const GUEST_LATE_M := 1.5


func _stage(map: MapRoot, train: Train) -> void:
	map.get_node("Gameplay/InnOpening").cancel()
	GameState.god_mode = true
	map.player.global_position = train.platforms[0] + Vector3(0.0, 0.08, 0.65 if Net.is_client() else -0.65)
	map.player.velocity = Vector3.ZERO
	rescues = BoundsGuard.rescues_total


func _host_tick(_dt: float) -> void:
	var map := get_tree().current_scene as MapRoot
	if _step == "lobby":
		if Net.roster.size() >= 2 and Net.all_ready():
			Net.start_match(FRONT)
			_goto("loading")
		return
	if map == null or map.session == null or not map.session.begun:
		return
	var train: Train = map.get_node("FrontExpress" if surface else "FrontTrain")
	var other: Player = map.players[2]
	if not _client_result.is_empty() and _step != "report":
		_fail("peer quit before host verified arrival")
		_host_report()
		return
	match _step:
		"loading":
			map.director.set_physics_process(false)
			RoundManager.stop()
			if surface:
				GameState.open_zone(&"GROUNDS")
			else:
				GameState.open_zone(&"GALLERIES")
				GameState.open_zone(&"F_CHAPEL")
				GameState.power_on = true
			Economy.grant_raw(1, 5000)
			peer_credit = Economy.get_scrip(2)
			_stage(map, train)
			GameState.set_flag(&"train_qa")
			_goto("rendezvous")
		"rendezvous":
			if train.state == &"idle" and train.reach(train.terminals[origin], other) <= 3.25:
				var credit := Economy.get_scrip(1)
				map.player.use_interactable(train.terminals[origin])
				if train.state != &"boarding" or Economy.get_scrip(1) != credit - int(train.link.cost):
					_fail("host fare")
					_finish()
					return
				_goto("boarding")
		"boarding":
			if train.state == &"ride":
				if train.riders != [1, 2] or Economy.get_scrip(2) != peer_credit:
					_fail("client missing or charged for second ticket: %s" % str(train.riders))
					_finish()
					return
				_goto("crossing")
		"crossing":
			# T-568: the express waits at the far stop with its riders aboard; each gets off through its ticket line
			if train.state == &"dwell" and 1 in train.riders:
				map.player.use_interactable(train.terminals[train.dock])
			if train.state == &"cooldown":
				if not surface and (train.raid.landed < 2 or train.raid.hits < 1):
					_fail("train attack did not reach the riders")
				_goto("report")
		"report":
			if _step_t < 1.0:
				return
			if surface and origin == 0:
				if _step_t < float(train.cfg.step_max_s) + 0.5:
					return
				_verify(map, train)
				origin = 1
				_goto("rendezvous")
			elif not _client_result.is_empty():
				_verify(map, train)
				_host_report()
	if _step_t > 45.0:
		_fail("host timed out in " + _step)
		_finish()


## T-588: once a drawn frame, after the train has stood its cars for it (its _process runs first).
func _process(_dt: float) -> void:
	var map := get_tree().current_scene as MapRoot
	if map == null or map.session == null or not map.session.begun:
		return
	var train := map.get_node_or_null("FrontExpress" if surface else "FrontTrain") as Train
	# (not the first and last half second: a machine hears of the start and the stop a moment after the other,
	# and the mine train sets its riders down as it stops)
	if train == null or train.state != &"ride" or train.elapsed < 0.5 or train.elapsed > train.seconds() - 0.5:
		_seat_was = Vector3.INF
		return
	var pid := 2 if Net.is_host() else 1
	var other := map.players.get(pid) as Player
	var seat := train.riders.find(pid)
	if other == null or seat < 0 or other.interp == null:
		return
	var at := train.seat_position(seat)
	_guest_drawn = maxf(_guest_drawn, other.global_position.distance_to(at))
	_guest_net = maxf(_guest_net, other.interp.pos.distance_to(at))
	if _seat_was.is_finite() and _dt > 0.0:
		var step := at - _seat_was
		if step.length() > 5.0 * _dt:
			_guest_late[0] += (at - other.interp.pos).dot(step.normalized())
			_guest_late[1] += (at - other.global_position).dot(step.normalized())
			_guest_late[2] += 1
	_seat_was = at


func _verify(map: MapRoot, train: Train) -> void:
	_log("the other machine's rider during the ride: up to %.2f m from its seat as the network has it, %.2f m as drawn" % [_guest_net, _guest_drawn])
	if _guest_drawn > GUEST_LATE_M:
		_fail("a rider from the other machine was drawn %.2f m from its seat" % _guest_drawn)
	if int(_guest_late[2]) > 0:
		var n := float(int(_guest_late[2]))
		_log("at speed its body runs %.2f m behind its seat on average as the network has it, %.2f m as drawn (%d frames)" % [float(_guest_late[0]) / n, float(_guest_late[1]) / n, int(n)])
		if absf(float(_guest_late[1]) / n) > GUEST_SEAT_M:
			_fail("a rider from the other machine was drawn %.2f m behind its seat on average" % (float(_guest_late[1]) / n))
	var exits: Dictionary = GameState.flags[train.flag_key].x
	var destination := 1 - origin
	if train.dock != destination or map.player.carry != null or exits.size() != 2 or BoundsGuard.rescues_total != rescues:
		_fail("invalid landing state " + str(exits))
		return
	if surface and map.player._probe_interactable() != train.terminals[destination]:
		_fail("return gate out of sight on arrival")
	for pid in [1, 2]:
		var p: Player = map.players[pid]
		_log("P%d at %s, expected %s" % [pid, p.global_position, exits[pid]])
		# T-567: on a raised platform a rider is set down by its own car's door, at one of that platform's marked places
		var on_platform := p.global_position.distance_to(train.platforms[destination]) <= 3.0
		if not train.stages.is_empty():
			on_platform = train.exit_spots[destination].any(func(spot: Vector3) -> bool: return spot.distance_to(exits[pid]) < 0.3)
		if p.global_position.distance_to(exits[pid]) > 0.6 or not on_platform:
			_fail("wrong platform or dismount for P%d" % pid)
	if exits[1].distance_to(exits[2]) < 0.9:
		_fail("riders share a landing")


func _client_tick(_dt: float) -> void:
	var map := get_tree().current_scene as MapRoot
	if map == null or map.session == null or not map.session.begun:
		return
	var train: Train = map.get_node("FrontExpress" if surface else "FrontTrain")
	match _step:
		"lobby":
			if GameState.has_flag(&"train_qa"):
				_stage(map, train)
				_goto("boarding")
		"boarding":
			if train.state == &"boarding" and train.terminals[origin].can_interact(map.player):
				map.player.use_interactable(train.terminals[origin])
				_goto("ride")
		"ride":
			if train.state == &"ride":
				saw_attack = saw_attack or map.director.living_count() > 0
				observed = observed or (map.player.carry == train and map.player.carry_fire and map.player.global_position.distance_to(train.platforms[origin]) > 50.0)
			if train.state == &"dwell" and map.player.player_id in train.riders and _step_t - _asked > 0.5:
				_asked = _step_t   # a request to the host, not a call on this peer's copy
				map.player.use_interactable(train.terminals[train.dock])
			if train.state == &"cooldown":
				if not observed or (not surface and not saw_attack):
					_fail("missing live train or attack")
				_goto("report")
		"report":
			if _step_t >= 2.0:
				_verify(map, train)
				if surface and origin == 0:
					origin = 1
					observed = false
					_asked = -9.0
					_goto("boarding")
				else:
					_client_finish()
	if _step_t > 45.0:
		_fail("client timed out in " + _step)
		_client_finish()
