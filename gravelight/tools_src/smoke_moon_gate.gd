extends Node
## Headless smoke for the Moon Gate (DECISIONS T-622): a solo run with 2 bots on the joined map.
##   1. the gate stands in its chamber under the galleries; no power, then asleep, then woken for its price; alone at
##      the desk with nobody out of the ring it goes, with the human outside the ring it does not
##   2. the squad is on the Moon's plate with its kit, in the same round; the gate rests until that round is over
##   3. back: One Front is as it was left (doors, zones, power, flags, the crate, Bruno, a quest's step), the round goes on
##   4. up again: the Moon's own doors are open too, and its act goes on counting
## Usage: godot --headless --audio-driver Dummy --path . res://gravelight/tools_src/smoke_moon_gate.tscn
const TIMEOUT: float = 540.0

var _fails: PackedStringArray = []
var _t: float = 0.0
var _done: bool = false


func _ready() -> void:
	ProfileSave.path = "user://_qa_moon_gate_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_moon_gate_settings.cfg"
	GLSettings.values["bot_local_ai"] = false
	GLSettings.values["homage_bosses"] = false
	Campaign.reset()
	GameState.character_id = &"peg"
	GameState.bot_count = 2
	GameState.bot_skill = "regular"
	GameState.god_mode = true
	MoonGate.speed = 4.0
	var map: Node3D = (load("res://gravelight/maps/front_inn.tscn") as PackedScene).instantiate() as Node3D
	get_tree().root.add_child.call_deferred(map)
	get_tree().set_deferred("current_scene", map)
	_run.call_deferred()


func _process(_delta: float) -> void:
	_t = Time.get_ticks_msec() / 1000.0
	if not _done and _t > TIMEOUT:
		_check(false, "timeout")
		_finish()


func _check(cond: bool, what: String) -> void:
	print("[gate] %-86s %s" % [what, "PASS" if cond else "FAIL"])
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


func _finish() -> void:
	if _done:
		return
	_done = true
	for f: String in _fails:
		print("[gate] FAIL: ", f)
	print("[gate] RESULT %s" % ("PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size()))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ProfileSave.path))
	get_tree().quit(0 if _fails.is_empty() else 1)


func _gate() -> MoonGate:
	return get_tree().get_first_node_in_group(&"moon_gate") as MoonGate


## The human at the desk (inside the ring), the bots wherever they are.
func _to_desk(g: MoonGate, out: float = 3.2) -> void:
	var p: Player = _map().player
	p.global_position = g.global_position + g.global_basis.z * out + Vector3.UP * 0.12
	p.velocity = Vector3.ZERO
	await _frames(4)


func _jump(to: StringName) -> bool:
	var by: int = Time.get_ticks_msec() + 150000   # (real seconds: a map comes off the disk)
	while Time.get_ticks_msec() < by:
		var m: MapRoot = _map()
		if m != null and m.map_id == to and m.is_node_ready() and is_instance_valid(m.player):
			return true
		await get_tree().process_frame
	return false


func _doors() -> Array:
	var out: Array = []
	for n: Node in get_tree().get_nodes_in_group(&"doors"):
		if bool(n.get("is_open")) and _map().is_ancestor_of(n):
			out.append(String(_map().get_path_to(n)))
	out.sort()
	return out


func _run() -> void:
	await _secs(2.0)
	var map: MapRoot = _map()
	_check(map != null and map.one_front, "the joined map loaded")
	var opening: Node = map.get_node_or_null("Gameplay/InnOpening")
	if opening != null:
		opening.call("cancel")
	await _secs(1.0)
	var g: MoonGate = _gate()
	_check(g != null, "the Moon Gate stands on One Front")
	if g == null:
		_finish()
		return
	_check(g.global_position.y < -9.0, "it is underground (y %.1f)" % g.global_position.y)
	_check(ZoneVolume.zone_at(get_tree(), g.global_position + Vector3.UP) == &"GALLERIES", "in the galleries' zone")
	var human: Player = map.player
	# ---- can one walk there from the galleries, and does the floor hold
	var rid: RID = map.get_world_3d().navigation_map
	var route: PackedVector3Array = NavigationServer3D.map_get_path(rid, Vector3(10, -10, 50), g.global_position + Vector3(0, 0, -7), true)
	_check(not route.is_empty() and route[route.size() - 1].distance_to(g.global_position + Vector3(0, 0, -7)) < 1.6, "the walk mesh leads from the Loading into the chamber (%d points)" % route.size())
	# ---- no power, asleep, woken
	map.director.kill_all(true)
	RoundManager.debug_set_round(12)
	await _until(func() -> bool: return RoundManager.current_round == 12 and RoundManager.state == RoundManager.State.ROUND, 20.0)
	map.director.kill_all(true)
	await _to_desk(g)
	_check(human.is_on_floor() and absf(human.global_position.y - g.global_position.y) < 0.4, "the chamber's floor holds (y %.2f)" % human.global_position.y)
	_check(not g.can_interact(human) and str(g.get_prompt(human)) == str(g.cfg["text"]["power"]), "without power it says so: %s" % g.get_prompt(human))
	for sw: Node in map.find_children("*", "PowerSwitch", true, false):
		if not GameState.power_on:
			sw.call("interact", human)
	if not GameState.power_on:
		GameState.power_on = true
		GLBus.power_activated.emit()
	Economy.grant(1, 20000)
	_check(g.can_interact(human) and g.hindrance() == "wake", "with power it can be woken: %s" % g.get_prompt(human))
	var had: int = Economy.get_scrip(1)
	human.use_interactable(g)
	await _frames(3)
	_check(g.awake() and had - Economy.get_scrip(1) == int(g.cfg["price"]), "woken for %d" % (had - Economy.get_scrip(1)))
	# ---- One Front gets a past
	for path: String in ["Gameplay/Door_Front", "Gameplay/Door_Cellar", "Gameplay/Door_Upstairs", "Kaltenbrunn/Gameplay/Door_Admin"]:
		var d: Node = map.get_node_or_null(path)
		if d != null:
			d.call("open", 1)
	GameState.set_flag(&"deep_well", true)
	GameState.set_flag(&"deep_light", true)
	GameState.set_flag(&"front_ruins", 5)
	var house: DogHouse = WorldMemory._dog_house(map)
	if house != null:
		house.dog.apply_state(2, 1)
	human.weapons.give_weapon(&"kar98k")
	human.weapons.give_weapon(&"m1911_up")
	PerkManager.grant(1, &"ironhide_stout")
	await _frames(2)
	var kit: Array = human.weapons.slots.map(func(w: WeaponInstance) -> String: return String(w.id))
	var left: Dictionary = {"doors": _doors(), "zones": GameState.open_zones.keys(), "crate": CrateManager.location_index, "seed": QuestManager.match_seed,
		"scrip": Economy.get_scrip(1), "quests": QuestManager.quest_ids().size()}
	# ---- out of the ring it does not go, a boss up it does not go
	GameState.set_flag(&"boss_fight", true)
	_check(not g.can_interact(human) and g.hindrance() == "boss", "not while a boss stands: %s" % g.get_prompt(human))
	GameState.set_flag(&"boss_fight", false)
	await _to_desk(g, 7.0)
	g.interact(human)
	await _frames(2)
	_check(not g.going, "with somebody outside the ring it stays")
	await _to_desk(g)
	_check(g.can_interact(human), "in the ring: %s" % g.get_prompt(human))
	human.use_interactable(g)
	await _frames(2)
	_check(g.going and RoundManager.state == RoundManager.State.IDLE and GameState.input_blocked, "it goes: the rounds stop, the squad is held")
	_check(await _jump(&"map04d_mondlicht"), "the Moon loaded")
	# ---- on the Moon
	await _secs(1.5)
	map = _map()
	g = _gate()
	human = map.player
	_check(g != null and g.in_ring(human), "the squad stands on the Moon's plate (%s)" % str(human.global_position.snapped(Vector3.ONE * 0.1)))
	_check(map.players.size() == 3 and map.players.values().all(func(p: Player) -> bool: return g.in_ring(p) or p.is_bot), "all three came")
	_check(human.weapons.slots.map(func(w: WeaponInstance) -> String: return String(w.id)) == kit and PerkManager.owned(1).has(&"ironhide_stout"), "with their guns and drinks (%s)" % str(kit))
	_check(RoundManager.current_round == 11 and RoundManager.state == RoundManager.State.BREAK, "round 12 begins again here (the count stands at %d)" % RoundManager.current_round)
	_check(not GameState.input_blocked, "input is free")
	_check(g.awake() and g.hindrance() == "rest", "the gate here is awake and rests: %s" % g.get_prompt(human))
	RoundManager.break_left = 0.5
	_check(await _until(func() -> bool: return RoundManager.current_round == 12 and RoundManager.state == RoundManager.State.ROUND, 20.0), "round 12 runs on the Moon")
	_check(RoundManager.act_round() == 1, "it is the act's first round (%d)" % RoundManager.act_round())
	var opened: Node = null
	for n: Node in get_tree().get_nodes_in_group(&"doors"):
		if n is BuyDoor and map.is_ancestor_of(n) and not (n as BuyDoor).is_open and (n as BuyDoor).requires_flag == &"":
			opened = n
			break
	if opened != null:
		opened.call("open", 1)
	GameState.set_flag(&"column_1_dark", true)
	GameState.open_zone(&"F_CORE")
	var radio := get_tree().get_first_node_in_group(&"mondlicht_controller") as MondlichtController
	_check(radio.renewal_left > 180.0, "opening the bunker starts the signal clock")
	radio.renewal_left = 117.5
	var moon_doors: Array = _doors()
	# the round ends: the gate is ready
	var over: bool = await _until(func() -> bool:
		RoundManager.to_spawn = 0
		map.director.kill_all(true)
		return RoundManager.state == RoundManager.State.BREAK, 40.0)
	_check(over and g.hindrance() in ["", "boss"], "the round over, the gate is charged: %s" % g.get_prompt(human))
	GameState.set_flag(&"boss_fight", false)
	await _to_desk(g)
	human.use_interactable(g)
	await _frames(2)
	_check(g.going, "back: it goes")
	if not g.going:
		_finish()
		return
	_check(await _jump(&"map00_crossroads"), "One Front loaded")
	# ---- back on One Front
	await _secs(1.5)
	map = _map()
	g = _gate()
	human = map.player
	_check(map.one_front and g != null and g.in_ring(human) and human.global_position.y < -9.0, "the squad is back in the chamber under One Front")
	_check(_doors() == left["doors"], "its doors are as they were (%d of %d open)" % [_doors().size(), (left["doors"] as Array).size()])
	_check((left["zones"] as Array).all(func(z: Variant) -> bool: return GameState.is_zone_open(z)), "its zones too (%d)" % GameState.open_zones.size())
	_check(GameState.power_on, "the power is still on")
	_check(GameState.has_flag(&"deep_well") and GameState.has_flag(&"deep_light") and int(GameState.flags.get(&"front_ruins", 0)) == 5, "the flags came back")
	var bar: Barrage = map.get_node_or_null("Barrage") as Barrage
	_check(bar != null and bar.ruins.fallen.has(0) and bar.ruins.fallen.has(2) and not bar.ruins.fallen.has(1), "what had fallen lies fallen")
	_check(CrateManager.location_index == int(left["crate"]), "the crate is where it was (%d)" % CrateManager.location_index)
	_check(QuestManager.match_seed == int(left["seed"]), "dealt from the same seed")
	house = WorldMemory._dog_house(map)
	_check(house != null and house.dog.level == 2 and house.dog.owner_pid == 1, "Bruno keeps his gear and his master")
	_check(QuestManager.quest_ids().size() == int(left["quests"]), "its quests are loaded (%d)" % QuestManager.quest_ids().size())
	_check(not Campaign.active, "the joined map is no campaign map")
	RoundManager.break_left = 0.5
	_check(await _until(func() -> bool: return RoundManager.current_round == 13 and RoundManager.state == RoundManager.State.ROUND, 20.0), "round 13 follows (%d)" % RoundManager.current_round)
	over = await _until(func() -> bool:
		RoundManager.to_spawn = 0
		map.director.kill_all(true)
		return RoundManager.state == RoundManager.State.BREAK, 60.0)
	_check(over, "and ends")
	GameState.set_flag(&"boss_fight", false)
	# ---- up again: the Moon remembers
	await _to_desk(g)
	human.use_interactable(g)
	await _frames(2)
	_check(g.going, "up again")
	if not g.going:
		print("[gate] prompt: ", g.get_prompt(human), " phase ", GameState.phase)
		_finish()
		return
	_check(await _jump(&"map04d_mondlicht"), "the Moon loaded again")
	await _secs(1.5)
	map = _map()
	_check(_doors() == moon_doors and moon_doors.size() > 0, "the Moon's doors are as they were (%s)" % str(_doors()))
	_check(GameState.has_flag(&"column_1_dark"), "and its first column is still dark")
	radio = get_tree().get_first_node_in_group(&"mondlicht_controller") as MondlichtController
	_check(radio.renewal_left > 0.0 and radio.renewal_left < 117.5 and radio.renewal_warned.has(0),
		"the radio resumes without resetting the timer or repeating its first warning (%.1f s left)" % radio.renewal_left)
	RoundManager.break_left = 0.5
	await _until(func() -> bool: return RoundManager.state == RoundManager.State.ROUND, 20.0)
	_check(RoundManager.current_round == 14 and RoundManager.act_round() == 2, "round 14, the act's second (%d, %d)" % [RoundManager.current_round, RoundManager.act_round()])
	_finish()
