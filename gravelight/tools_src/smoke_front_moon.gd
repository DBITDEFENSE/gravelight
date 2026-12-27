extends Node
## Headless smoke for the Moon line (DECISIONS T-585): a solo run with 2 bots on the joined map, begun in the
## valley so the squad and the Express are at Kaltenbrunn.
##   1. the lever stands on Kaltenbrunn's platform, shut: its prompt says until when, the gate's beam is down, the
##      engines carry no boosters; round 37 changes nothing
##   2. round 38 starts: the line opens (beam hoisted, boosters on both engines, the lever answers); a bot cannot
##      use it, a player too far cannot, and with the Express away it only says to call it
##   3. the human holds the lever with the Express idle at Kaltenbrunn: the round loop stops, everyone is frozen
##      and safe, the launch plays (speeded up) and the train leaves the rails and climbs
##   4. Mondlicht loads: a campaign run, the end of round 38 with round 39 next, every player's weapons, ammo,
##      Scrip and perks are back, input is free
## Usage: godot --headless --fixed-fps 60 --audio-driver Dummy --path . res://gravelight/tools_src/smoke_front_moon.tscn
## Prints "[moon] ..." lines and RESULT PASS/FAIL (exit code 0/1).
const MoonLine := preload("res://gravelight/world/front_moon_line.gd")
const TIMEOUT: float = 480.0

var _fails: PackedStringArray = []
var _t: float = 0.0
var _done: bool = false
var _expect: Dictionary = {}
var _rounds: Array[int] = []


func _ready() -> void:
	ProfileSave.path = "user://_qa_front_moon_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_front_moon_settings.cfg"   # never write the player's own settings file
	GLSettings.values["bot_local_ai"] = false
	GLSettings.values["homage_bosses"] = false
	Campaign.reset()
	GameState.character_id = &"peg"
	GameState.bot_count = 2
	GameState.bot_skill = "regular"
	GameState.god_mode = true
	MoonLine.speed = 6.0
	GLBus.round_started.connect(func(r: int, _s: bool) -> void:
		_rounds.append(r)
		print("[moon] round %d started on %s t=%.0f" % [r, GameState.map_id, _t]))
	var map: Node3D = (load("res://gravelight/maps/front_valley.tscn") as PackedScene).instantiate() as Node3D
	get_tree().root.add_child.call_deferred(map)
	get_tree().set_deferred("current_scene", map)
	_run.call_deferred()


func _process(delta: float) -> void:
	_t += delta
	if not _done and _t > TIMEOUT:
		_fail("timeout")
		_finish()


func _fail(msg: String) -> void:
	_fails.append(msg)
	print("[moon] FAIL: ", msg)


func _check(cond: bool, what: String) -> void:
	print("[moon] %-78s %s" % [what, "PASS" if cond else "FAIL"])
	if not cond:
		_fails.append(what)


func _secs(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _map() -> MapRoot:
	return get_tree().current_scene as MapRoot


func _until(pred: Callable, seconds: float) -> bool:
	var t: float = 0.0
	while t < seconds:
		if pred.call():
			return true
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	return pred.call()


func _record(map: MapRoot) -> void:
	for pid: Variant in map.players.keys():
		var p: Player = map.players[pid] as Player
		var ws: Array = []
		var ups: Array = []
		for w: WeaponInstance in p.weapons.slots:
			ws.append([String(w.id), w.mag, w.reserve])
			ups.append(w.upgraded)
		_expect[int(pid)] = {"weapons": ws, "upgraded": ups, "scrip": Economy.get_scrip(int(pid)) + BankAccount.bot_balance(int(pid)), "perks": PerkManager.owned(int(pid)).duplicate(),
			"grenades": p.weapons.grenades, "character": String(p.character_id)}
		print("[moon] P%d (%s) leaves with %s, %d Scrip, perks %s" % [int(pid), p.character_id, str(ws), Economy.get_scrip(int(pid)), str(PerkManager.owned(int(pid)))])


static func _totals(ws: Array) -> Array:
	var out: Array = []
	for w: Variant in ws:
		out.append([str((w as Array)[0]), int((w as Array)[1]) + int((w as Array)[2])])
	return out


func _verify(map: MapRoot) -> void:
	for pid: Variant in _expect.keys():
		var e: Dictionary = _expect[pid]
		var p: Player = map.players.get(int(pid)) as Player
		if p == null:
			_fail("player %d missing on the Moon" % int(pid))
			continue
		var ws: Array = []
		var ups: Array = []
		for w: WeaponInstance in p.weapons.slots:
			ws.append([String(w.id), w.mag, w.reserve])
			ups.append(w.upgraded)
		if p.is_bot:   # a bot may reload in the arrival grace: the guns and their total rounds must match
			_check(_totals(ws) == _totals(e["weapons"]), "P%d (bot) weapons + total rounds restored: %s" % [int(pid), str(ws)])
		else:
			_check(ws == e["weapons"], "P%d weapons + ammo restored: %s" % [int(pid), str(ws)])
		_check(ups == e["upgraded"], "P%d upgraded state restored" % int(pid))
		var held: int = Economy.get_scrip(int(pid)) + BankAccount.bot_balance(int(pid))
		_check(held == int(e["scrip"]), "P%d Scrip restored (%d)" % [int(pid), held])
		_check(PerkManager.owned(int(pid)) == e["perks"], "P%d perks restored (%s)" % [int(pid), str(PerkManager.owned(int(pid)))])
		_check(String(p.character_id) == str(e["character"]), "P%d is still %s" % [int(pid), str(e["character"])])
		_check(p.is_alive() and not p.spectating and p.visible, "P%d is alive and seen on arrival" % int(pid))


func _finish() -> void:
	if _done:
		return
	_done = true
	print("[moon] rounds seen: %s" % str(_rounds))
	if _fails.is_empty():
		print("[moon] RESULT PASS")
	else:
		for f: String in _fails:
			print("[moon] FAIL: ", f)
		print("[moon] RESULT FAIL (%d)" % _fails.size())
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ProfileSave.path))
	get_tree().quit(0 if _fails.is_empty() else 1)


func _run() -> void:
	await _secs(2.0)
	var map: MapRoot = _map()
	_check(map != null and map.map_id == &"map00_crossroads" and map.one_front, "the joined map loaded")
	if map == null:
		_finish()
		return
	var opening: Node = map.get_node_or_null("Gameplay/InnOpening")
	if opening != null:
		opening.call("cancel")
	await _secs(1.0)
	var human: Player = map.player
	var ex: Node = get_tree().get_first_node_in_group(&"front_express")
	var lever: Variant = ex.get("moon") if ex != null else null
	_check(lever != null and lever is Interactable, "the Express has its Moon line")
	if lever == null:
		_finish()
		return
	var words: Dictionary = lever.spec.text
	var after: int = int(lever.spec.after_round)
	var lift: float = float(lever.spec.gate.lift_m)
	var beam: Node3D = ex.get_node_or_null("MoonGate/StopBeam") as Node3D
	var pods: Array = [ex.get("engine").get_node_or_null("MoonPods"), ex.get("tail").get_node_or_null("MoonPods")]
	_check(after == 37, "it waits for round 37 to be over")
	_check(int(ex.get("dock")) == 1 and ex.get("state") == &"idle", "the Express stands idle at Kaltenbrunn")
	_check((lever.global_position as Vector3).distance_to((ex.get("platforms") as Array)[1]) < 12.0, "the lever is on Kaltenbrunn's platform (%.1f m from its middle)" % (lever.global_position as Vector3).distance_to((ex.get("platforms") as Array)[1]))
	_check(ex.get_node_or_null("MoonRamp") != null and (ex.get_node_or_null("Buffer") == null or not (ex.get_node("Buffer") as Node3D).visible), "the ramp is built and the old buffer is gone")

	# ---- shut
	_check(not lever.open and not lever.can_interact(human), "round %d: the line is shut" % RoundManager.current_round)
	_check(str(lever.get_prompt(human)) == str(words.shut) % 37, "its prompt says until when: %s" % str(lever.get_prompt(human)))
	_check(beam != null and absf(beam.position.y) < 0.01, "the gate's beam is down")
	_check(pods[0] != null and pods[1] != null and not (pods[0] as Node3D).visible and not (pods[1] as Node3D).visible, "the engines carry no boosters")
	map.director.kill_all(true)
	RoundManager.debug_set_round(37)
	await _until(func() -> bool: return _rounds.has(37), 20.0)
	await _frames(5)
	_check(_rounds.has(37) and not lever.open and not lever.can_interact(human), "round 37: still shut")
	human.global_position = (lever.global_position as Vector3) + (lever.global_basis as Basis) * Vector3(0, 0.1, -1.2)
	human.velocity = Vector3.ZERO
	await _frames(3)
	human.use_interactable(lever)
	await _frames(2)
	_check(not lever.departing and lever.votes.is_empty(), "holding the lever in round 37 does nothing")

	# ---- round 38: open
	map.director.kill_all(true)
	RoundManager.debug_set_round(38)
	var opened: bool = await _until(func() -> bool: return lever.open, 20.0)
	_check(opened and _rounds.has(38), "round 38 starts: the line opens")
	_check((pods[0] as Node3D).visible and (pods[1] as Node3D).visible, "both engines carry their boosters")
	await _secs(float(lever.spec.gate.lift_s) + 0.6)
	_check(absf(beam.position.y - lift) < 0.05, "the gate's beam is hoisted (%.2f m)" % beam.position.y)
	var bot: Player = map.players[GameState.bot_ids[0]] as Player
	_check(not lever.can_interact(bot), "a bot cannot pull it")
	ex.set("dock", 0)
	_check(not lever.can_interact(human) and str(lever.get_prompt(human)) == str(words.away), "with the Express away it says to call it: %s" % str(lever.get_prompt(human)))
	ex.set("dock", 1)
	human.global_position = (lever.global_position as Vector3) + (lever.global_basis as Basis) * Vector3(0, 0.1, -12.0)
	await _frames(3)
	lever.interact(human)
	await _frames(2)
	_check(not lever.departing and lever.votes.is_empty(), "a player 12 m off cannot pull it")

	# ---- loot, then the squad at the lever
	human.weapons.give_weapon(&"kar98k")
	human.weapons.give_weapon(&"m1911_up")
	await _frames(2)
	for w: WeaponInstance in human.weapons.slots:
		w.mag = 2 if w.id == &"kar98k" else 3
		w.reserve = 17 if w.id == &"kar98k" else 29
	var j: int = 0
	for pid: int in GameState.bot_ids:
		var b: Player = map.players[pid] as Player
		b.global_position = (lever.global_position as Vector3) + (lever.global_basis as Basis) * Vector3(1.2 * (j - 0.5), 0.1, -2.6)
		j += 1
	for pid2: int in GameState.player_ids:
		Economy.grant(pid2, 1000 + pid2 * 111)
		PerkManager.grant(pid2, &"ironhide_stout")
	human.global_position = (lever.global_position as Vector3) + (lever.global_basis as Basis) * Vector3(0, 0.1, -1.2)
	human.velocity = Vector3.ZERO
	await _frames(4)
	_check(lever.can_interact(human) and str(lever.get_prompt(human)).begins_with("Hold ["), "the lever answers: %s" % str(lever.get_prompt(human)))
	_record(map)
	var rail: float = float(lever.rail_m)
	var seen: Dictionary = {"y": -INF, "run": 0.0, "start": (ex.get("engine") as Node3D).global_position}
	human.use_interactable(lever)
	await _frames(2)
	_check(lever.departing, "the hold sends the train")
	_check(RoundManager.state == RoundManager.State.IDLE, "the round loop stopped")
	_check(GameState.input_blocked and GameState.god_mode, "players are frozen and safe")
	_check(not human.camera.current and not human.visible, "the launch's camera took over; the squad is aboard")
	_check(str(Campaign.carry.get("to", "")) == "map04d_mondlicht", "the squad's kit is packed for the Moon")
	_check((ex.get("engine") as Node3D).global_position.distance_to(seen["start"]) < 0.05, "nothing jumps when the lever is pulled")
	var swapped: bool = await _until(func() -> bool:
		if is_instance_valid(ex) and is_instance_valid(lever):
			seen["y"] = maxf(float(seen["y"]), (ex.get("engine") as Node3D).global_position.y)
			seen["run"] = maxf(float(seen["run"]), float(lever.run_m))
		var m: MapRoot = _map()
		return m != null and m.map_id == &"map04d_mondlicht" and m.is_node_ready(), 240.0)
	_check(float(seen["run"]) > rail + 100.0, "the train ran off the end of the rails (%.0f m of run, %.0f m of rail)" % [float(seen["run"]), rail])
	_check(float(seen["y"]) > 80.0, "and climbed into the sky (%.0f m up)" % float(seen["y"]))
	_check(swapped, "Mondlicht loaded after the launch")
	if not swapped:
		_finish()
		return

	# ---- arrival on the Moon
	await _secs(2.0)
	map = _map()
	_check(Campaign.active and Campaign.carry.is_empty(), "a campaign run now; the carry was used up")
	_check(not GameState.input_blocked, "input is free on the Moon")
	_check(RoundManager.current_round == 38 and RoundManager.state == RoundManager.State.BREAK, "the Moon starts at the end of round 38 (round %d, state %d)" % [RoundManager.current_round, RoundManager.state])
	_check(map.players.size() == 3 and get_tree().get_nodes_in_group(&"bots").size() == 2, "the same squad arrived (1 human + 2 bots)")
	_verify(map)
	_check(ProfileSave.is_map_unlocked(&"map04d_mondlicht"), "profile: Mondlicht unlocked by the trip")
	RoundManager.break_left = 1.0
	var r39: bool = await _until(func() -> bool: return RoundManager.current_round == 39 and RoundManager.state == RoundManager.State.ROUND, 12.0)
	_check(r39, "round 39 began on the Moon")
	_finish()
