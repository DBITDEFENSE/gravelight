extends Node
## Fernflug. The first three acts summon a boss on a reserved round. Check
## the boss title, attacks, late phase, scaled HP and payout in each arena.
## In Act IV opening the command bunker must leave the squad to the radio.
## godot --headless --audio-driver Dummy --path . res://gravelight/tools_src/smoke_act_bosses.tscn

const TIMEOUT: float = 900.0
const CASES: Array[Dictionary] = [
	{"label": "Act I: DER KRANFÜHRER on act round 13", "map": &"map04a_thalbach", "scene": "res://gravelight/maps/map04_fernflug/map04a.tscn",
		"start": 1, "id": "kranfuehrer", "round": 13, "arena": &"H_HALLE", "flags": [&"halle_unlocked"],
		"stand": Vector3(-20.0, 0.2, 175.0), "counters": ["drops_done", "sweeps_done", "rings_done"], "act_window": 30.0},
	{"label": "Act II: DER BORDWART on act round 4", "map": &"map04b_kranich", "scene": "res://gravelight/maps/map04_fernflug/map04b.tscn",
		"start": 15, "id": "bordwart", "round": 18, "arena": &"D_TRIEBWERK", "flags": [],
		"stand": Vector3(-66.0, 0.2, 38.0), "counters": ["vents_done", "lashes_done", "pulls_done"], "act_window": 30.0},
	{"label": "Act III: THE TEST PILOT on act round 6", "map": &"map04c_groomlake", "scene": "res://gravelight/maps/map04_fernflug/map04c.tscn",
		"start": 21, "id": "testpilot", "round": 26, "arena": &"F_LAB", "flags": [],
		"stand": Vector3(-32.0, -5.8, 128.0), "counters": ["leaps_done", "landings", "drags_done"], "act_window": 30.0},
]

var _map: Node3D
var _fails: PackedStringArray = []
var _t: float = 0.0
var _done: bool = false
var _drops: Array[String] = []


func _ready() -> void:
	ProfileSave.path = "user://_qa_profile_actboss.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_actboss_settings.cfg"
	GLSettings.values["bot_ee_help"] = "off"
	GLSettings.values["homage_bosses"] = false
	GameState.character_id = &"dutch"
	GameState.bot_count = 0
	GLBus.powerup_spawned.connect(func(id: StringName, _p: Vector3) -> void: _drops.append(String(id)))
	_run.call_deferred()


func _process(delta: float) -> void:
	_t += delta
	if not _done and _t > TIMEOUT:
		_fails.append("timeout after %.0f s" % _t)
		_finish()


func _run() -> void:
	for c: Dictionary in CASES:
		await _case(c)
	await _command_bunker()
	_finish()


func _command_bunker() -> void:
	_note("---- Act IV: command bunker")
	await _load({"map": &"map04d_mondlicht", "start": 30, "scene": "res://gravelight/maps/map04_fernflug/map04d.tscn"})
	_check(_player() != null and not RoundManager.act.has("boss"), "Mondlicht loaded without an act boss")
	var spawned: Array[StringName] = []
	var watch := func(id: StringName) -> void: spawned.append(id)
	GLBus.boss_spawned.connect(watch)
	GameState.set_flag(&"account_open")
	await _open_doors(true)
	_place(Vector3(28.0, 0.2, -24.0))
	await _frames(10)
	GLBus.boss_spawned.disconnect(watch)
	_check(GameState.is_zone_open(&"F_CORE"), "the command bunker opened")
	_check(_map.get_node_or_null("Gameplay/AccountConsole") != null, "the bunker has a command radio")
	_check(spawned.is_empty() and not GameState.has_flag(&"manager_present"), "no boss spawned on entry (%s)" % str(spawned))
	var hud: BossHud = _hud()
	_check(hud == null or hud.cards_shown.is_empty(), "no boss title card in the bunker")


# ================================================================== one act

func _case(c: Dictionary) -> void:
	_note("---- %s" % str(c["label"]))
	await _load(c)
	var p: Player = _player()
	if p == null:
		_check(false, "%s: the act loaded (no player)" % str(c["id"]))
		return
	var table: Dictionary = GLData.table("bosses/map04")
	var bcfg: Dictionary = (table.get("bosses", {}) as Dictionary).get(str(c["id"]), {})
	var title: String = str(bcfg.get("title", ""))
	_check(not bcfg.is_empty() and title != "", "%s has a bosses/map04.json row" % str(c["id"]))
	# the act opened as a squad would have it by the boss's round: every door bought, the arena's zone open
	for f: Variant in c["flags"]:
		GameState.set_flag(f as StringName)
	var arena: StringName = c["arena"] as StringName
	await _open_doors(true)
	if not GameState.is_zone_open(arena):
		GameState.open_zone(arena)
	await _frames(3)
	_place(c["stand"] as Vector3)
	_cull()
	var ac := get_tree().get_first_node_in_group(&"act_controllers") as ActController
	_check(ac != null, "the act's controller is in the scene")
	if ac == null:
		return
	var expect_round: int = int(c["round"])
	ac._reserve_boss()
	var r: int = ac.boss_round_match
	_check(r == expect_round and RoundManager.is_reserved(r), "%s's round is reserved: match round %d, act round %d (wanted %d)" % [title, r, r - RoundManager.act_start + 1, expect_round])
	RoundManager.debug_set_round(r)
	var began: bool = await _until(func() -> bool: return RoundManager.current_round == r and ac.boss_spawned, 25.0)
	_check(began, "round %d starts and the act controller summons him (round %d, spawned %s)" % [r, RoundManager.current_round, str(ac.boss_spawned)])
	var boss: HomageBoss = ac.boss
	_check(boss != null and is_instance_valid(boss) and boss.is_active(), "%s arrived and stands (hp %d)" % [title, int(boss.max_hp) if boss != null else 0])
	if boss == null or not is_instance_valid(boss):
		return
	var want_hp: float = HomageBoss.scaled_hp(float(bcfg.get("hp_base", 0)), RoundManager.players, float(table.get("hp_player_step", 0.75)))
	_check(is_equal_approx(boss.max_hp, want_hp), "his health is the data's, scaled (%d)" % int(boss.max_hp))
	# the title card
	await _frames(2)
	var hud: BossHud = _hud()
	_check(hud != null and hud.cards_shown.has(title), "the title card says %s (%s)" % [title, str(hud.cards_shown) if hud != null else "no BossHud"])
	# one attack or one move
	var p0: Vector3 = boss.global_position
	var counters: Array = c["counters"]
	var acted: bool = await _until(func() -> bool: return _acted(boss, p0, counters), float(c["act_window"]))
	_check(acted, "he moves or attacks within %.0f s (moved %.1f m; %s)" % [float(c["act_window"]), boss.global_position.distance_to(p0) if is_instance_valid(boss) else 0.0, _counts(boss, counters)])
	# T-234: the kit's data and the rework's beat in his late phase
	var dread: Dictionary = bcfg.get("dread", {})
	_check(["iron", "flesh", "glass"].has(str(dread.get("surface", ""))), "%s's dread block names a surface (%s)" % [title, str(dread.get("surface", ""))])
	_check(str(dread.get("step_sound", "")) == "" and float(dread.get("step_shake", 0.0)) <= 0.0, "no footfalls through the base (only the Pilot's landings stomp)")
	if is_instance_valid(boss) and boss.is_active():
		await _beat(str(c["id"]), boss)
	# the scripted kill and its payout
	var scrip0: int = Economy.get_scrip(p.player_id)
	_drops.clear()
	if is_instance_valid(boss):
		boss.debug_kill(p.player_id)
	await _secs(1.5)
	var flag: StringName = StringName(str(bcfg.get("flag", "")))
	var pay: int = int(bcfg.get("kill_scrip_per_player", 0))
	_check(not is_instance_valid(boss) or not boss.is_active(), "the kill takes him down")
	_check(GameState.has_flag(flag), "he drops his flag %s" % flag)
	_check(Economy.get_scrip(p.player_id) >= scrip0 + pay, "the kill pays %d Scrip each (%d -> %d)" % [pay, scrip0, Economy.get_scrip(p.player_id)])
	for d: Variant in bcfg.get("drops", []):
		_check(_drops.has(str(d)), "his %s drop" % str(d))


# ================================================================== the rework's beats (T-234)

func _beat(id: String, boss: HomageBoss) -> void:
	match id:
		"kranfuehrer":
			var kf: Kranfuehrer = boss as Kranfuehrer
			_check(not kf.alone_now, "a squad of one is never 'alone' (the alone rule needs teammates)")
			kf.hp = kf.max_hp * 0.55
			var queued: bool = await _until(func() -> bool: return kf.lights_phase_done >= 2, 8.0)
			_check(queued and kf.phase == 2, "phase 2 queues the hangar's work lights to die (phase %d, step %d)" % [kf.phase, kf.lights_phase_done])
			var swept: bool = await _until(func() -> bool: return kf.hook_down or kf.sweeps_done > 0 or kf.drops_done > 0, 20.0)
			_check(swept, "phase 2: the hook comes down for a sweep (or a casing fell; hook down %s, %s)" % [str(kf.hook_down), _counts(kf, ["drops_done", "sweeps_done"])])
			_note("the hangar has %d lit work lights" % kf.work_lights.size())
			if kf.work_lights.size() > 0:
				var dropped: bool = await _until(func() -> bool: return kf.lights_dropped > 0, 6.0)
				_check(dropped, "one work light gutters out (%d dropped)" % kf.lights_dropped)
				var want: int = Kranfuehrer.lights_to_drop(kf.work_lights.size(), kf.work_lights.size(), 0.35, 3)
				_check(want + 3 <= kf.work_lights.size() or want == 0, "never below the three nearest the ramp (%d of %d)" % [want, kf.work_lights.size()])
		"bordwart":
			var bw: Bordwart = boss as Bordwart
			bw.hp = bw.max_hp * 0.25
			var over: bool = await _until(func() -> bool: return bw.overspeed_on, 6.0)
			_check(over and bw.phase == 3, "Overspeed: the room banks into darkness (phase %d)" % bw.phase)
			var core: OmniLight3D = bw.get("_core_light") as OmniLight3D
			var lit: bool = await _until(func() -> bool: return core != null and core.light_energy > 0.5, 4.0)
			_check(lit, "only the core's white remains (core light %.1f)" % (core.light_energy if core != null else 0.0))
			_check(bw.vent_flashes > 0, "the core flared at the Overspeed (%d flashes)" % bw.vent_flashes)
			_check(bw.fx != null and bw.fx.dimmed_count() >= 0, "the kit holds the room's lights (%d captured)" % (bw.fx.dimmed_count() if bw.fx != null else -1))
		"testpilot":
			var tp: TestPilot = boss as TestPilot
			tp.on_lake = true   # the Burrowers come up on the lakebed: pretend the fight went up the hatch
			tp.hp = tp.max_hp * 0.25
			var stalled: bool = await _until(func() -> bool: return tp.stalled, 30.0)
			_check(stalled, "the Stall on his next landing (phase %d, landings %d, state %d)" % [tp.phase, tp.landings, tp.pstate])
			if stalled:
				_check(tp.stall_dark, "the lights round him die for the Stall (the one window)")
				_check(tp.cracks_made > 0, "the landing cracked the floor (%d cracks)" % tp.cracks_made)
				_check(tp.burrowers_raised > 0, "the Burrowers come up during the Stall (%d raised)" % tp.burrowers_raised)
				var rose: bool = await _until(func() -> bool: return not tp.stalled, 10.0)
				_check(rose and not tp.stall_dark and tp.fx.dimmed_count() == 0, "he rises and the lights come back (dimmed %d)" % tp.fx.dimmed_count())


# ================================================================== helpers

func _load(c: Dictionary) -> void:
	if _map != null and is_instance_valid(_map):
		_map.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
	ProfileSave.profile = ProfileSave.new_profile()
	GameState.bot_count = 0
	GameState.god_mode = true
	Campaign.begin_at(c["map"] as StringName, int(c["start"]), Campaign.arrival_kit(c["map"] as StringName))
	Campaign.cutscene_speed = 12.0
	_map = (load(str(c["scene"])) as PackedScene).instantiate() as Node3D
	get_tree().root.add_child(_map)
	get_tree().current_scene = _map
	await _until(func() -> bool: return _player() != null and _player().is_inside_tree(), 20.0)
	await _frames(40)
	GameState.god_mode = true
	if _player() != null:
		_player().set_process_unhandled_input(false)


func _hud() -> BossHud:
	if _map == null:
		return null
	for n: Node in _map.get_children():
		if n is BossHud:
			return n as BossHud
	return null


func _acted(boss: HomageBoss, p0: Vector3, counters: Array) -> bool:
	if boss == null or not is_instance_valid(boss):
		return false
	if boss.global_position.distance_to(p0) > 1.0:
		return true
	for k: Variant in counters:
		if int(boss.get(str(k))) > 0:
			return true
	return false


func _counts(boss: HomageBoss, counters: Array) -> String:
	var parts: PackedStringArray = []
	for k: Variant in counters:
		parts.append("%s %d" % [str(k), int(boss.get(str(k))) if is_instance_valid(boss) else 0])
	return ", ".join(parts)


func _root() -> MapRoot:
	return _map as MapRoot


func _player() -> Player:
	return _root().player if _map != null and is_instance_valid(_map) else null


func _place(p: Vector3) -> void:
	var pl: Player = _player()
	if pl == null:
		return
	pl.global_position = p
	pl.velocity = Vector3.ZERO


## Every active zombie but a boss away (the boss has the stage; the round stays open on his reserve).
func _cull() -> void:
	if _map == null or not is_instance_valid(_map) or _root().director == null:
		return
	for z: Zombie in _root().director.active_zombies():
		if not (z is HomageBoss) and is_instance_valid(z):
			z.kill_silently()


func _open_doors(include_power: bool = false) -> void:
	for n: Node in get_tree().get_nodes_in_group(&"doors"):
		var bd: BuyDoor = n as BuyDoor
		if bd != null and not bd.is_open and (include_power or not bd.requires_power):
			bd.open(0)
	await _frames(3)


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _secs(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _until(pred: Callable, seconds: float) -> bool:
	var t: float = 0.0
	while t < seconds:
		_cull()
		if pred.call():
			return true
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	return pred.call()


func _note(msg: String) -> void:
	print("[actboss] ", msg)


func _check(cond: bool, what: String) -> void:
	print("[actboss] %-78s %s" % [what, "ok" if cond else "FAIL"])
	if not cond:
		_fails.append(what)


func _finish() -> void:
	if _done:
		return
	_done = true
	print("[actboss] RESULT: %s" % ("PASS" if _fails.is_empty() else "FAIL (%d): %s" % [_fails.size(), "; ".join(_fails)]))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ProfileSave.path))
	get_tree().quit(0 if _fails.is_empty() else 1)
