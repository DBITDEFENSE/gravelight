extends GutTest
## UPDATE 27 section 7 (T-367): the Wiederkehr rocket at Map 0's site. The schedule (nothing before the airfield gate,
## the gaps growing, the climb shortening), the rocket as a jet_target, an interception with each weapon kind, the
## free tonic and the assists, one tonic per launch, the miss (a STAUB strike that hides and slows and never hurts),
## the ground sabotage reward, and the words a player reads. PerkManager.award_free itself: test_u27_perk_award.

const PID: int = 1
const OTHER: int = 2
const ZONE_AT: Vector3 = Vector3(400.0, 0.0, 400.0)

var _saved_profile: Dictionary
var _saved_zones: Dictionary
var _saved_flags: Dictionary


func before_all() -> void:
	_saved_profile = ProfileSave.profile.duplicate(true)
	_saved_zones = GameState.open_zones.duplicate()
	_saved_flags = GameState.flags.duplicate()


func before_each() -> void:
	GameState.player_ids = [PID, OTHER]
	GameState.power_on = false
	RoundManager.current_round = 12
	PerkManager.reset_match()
	PerkManager.meta_gate_override = 0
	PerkManager.award_rng.seed = 99
	Economy.reset([PID, OTHER])
	GLSettings.values["classic_rules"] = false


func after_all() -> void:
	ProfileSave.profile = _saved_profile
	GameState.open_zones = _saved_zones
	GameState.flags = _saved_flags
	PerkManager.meta_gate_override = -1
	PerkManager.reset_match()
	RoundManager.current_round = 0


func _launch() -> RocketLaunch:
	var rl: RocketLaunch = RocketLaunch.new()
	add_child_autofree(rl)
	return rl


## A launch in the air `secs` after lift-off, for the n-th launch.
func _flying(rl: RocketLaunch, secs: float = 3.0, n: int = 0) -> void:
	rl.net_begin(V2Schedule.window_s(n))
	rl._lift_t = secs


func _zone(id: StringName, at: Vector3, size: Vector3) -> ZoneVolume:
	var zv: ZoneVolume = ZoneVolume.new()
	zv.zone_id = id
	zv.size = size
	add_child_autofree(zv)
	zv.global_position = at
	GameState.open_zones[id] = true
	return zv


func _player(pid: int, at: Vector3) -> Player:
	var p: Player = Player.new()
	p.player_id = pid
	add_child_autofree(p)
	p.set_physics_process(false)
	p.set_process_unhandled_input(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	p.global_position = at
	return p


# ---------------------------------------------------------------- the schedule

func test_the_table_is_data_driven_and_in_order() -> void:
	var t: Dictionary = GLData.table("v2_intercept")
	for k: String in ["schedule", "flight", "reward", "pad", "strike", "text", "archive", "sounds", "names"]:
		assert_true(t.has(k), k)
	assert_true(V2Schedule.enabled())
	assert_eq(int(t["schedule"]["first_after_gate"]), 3, "the lead's first launch: 3 rounds after the gate")
	assert_eq(int(t["schedule"]["gap_first"]), 4, "then every 4 rounds")
	assert_eq(int(t["schedule"]["gap_step"]), 1, "one more each time")
	assert_eq(int(t["schedule"]["gap_max"]), 8, "at most 8")
	assert_eq(float(t["flight"]["lock_mult"]), 2.0, "a missile's lock takes twice as long")


func test_nothing_before_the_gate_is_open() -> void:
	for r: int in range(0, 60):
		assert_false(V2Schedule.is_due(r, 0, -1, -1), "round %d" % r)
	var rl: RocketLaunch = _launch()
	assert_eq(rl.gate_round, -1, "the gate is shut")
	for r2: int in range(0, 40):
		assert_false(rl.launch_due(r2), "no launch in round %d with the gate shut" % r2)


func test_the_first_launch_comes_three_rounds_after_the_gate() -> void:
	var rl: RocketLaunch = _launch()
	RoundManager.current_round = 2
	rl._on_zone_opened(&"SCHNEISE")
	assert_eq(rl.gate_round, 2)
	assert_false(rl.launch_due(4))
	assert_true(rl.launch_due(5), "gate round 2 + 3")
	rl._on_zone_opened(&"YARD")
	assert_eq(rl.gate_round, 2, "only the airfield's zone counts")


func test_the_gaps_grow_and_stop_at_eight() -> void:
	var gaps: Array = []
	for n: int in range(1, 9):
		gaps.append(V2Schedule.gap(n))
	assert_eq(gaps, [4, 5, 6, 7, 8, 8, 8, 8])
	var last: int = V2Schedule.due_round(0, -1, 2)
	assert_eq(last, 5)
	var rounds: Array = [last]
	for n2: int in range(1, 5):
		last = V2Schedule.due_round(n2, last, 2)
		rounds.append(last)
	assert_eq(rounds, [5, 9, 14, 20, 27])


func test_a_launch_that_slipped_stays_due() -> void:
	assert_false(V2Schedule.is_due(8, 1, 5, 2), "launch 1 is due 4 rounds after round 5: round 9")
	assert_true(V2Schedule.is_due(9, 1, 5, 2))
	assert_true(V2Schedule.is_due(10, 1, 5, 2), "the round before it ended too soon: it slips")


func test_the_climb_shortens_and_is_slow_at_first() -> void:
	var w: Array = []
	for n: int in 8:
		w.append(V2Schedule.window_s(n))
	assert_eq(w, [12.0, 11.0, 10.0, 9.0, 8.0, 7.0, 6.0, 6.0], "a second less each launch, at least 6")
	var fc: Dictionary = GLData.table("v2_intercept")["flight"]
	for n2: int in [0, 3, 6]:
		var win: float = V2Schedule.window_s(n2)
		var prev: float = 0.0
		for i: int in range(1, 41):
			var d: float = V2Schedule.climb_distance(win * 2.0 * float(i) / 40.0, win)
			assert_gt(d, prev, "it only goes up (launch %d, step %d)" % [n2, i])
			prev = d
		assert_almost_eq(V2Schedule.climb_distance(win, win), float(fc["ceiling_m"]), 0.01, "the ceiling at the window's end")
		assert_lt(V2Schedule.climb_distance(1.0, win), 4.0, "it leaves the table slowly")
		assert_gt(V2Schedule.climb_speed(win + 1.5, win), V2Schedule.climb_speed(win, win) * 1.5, "then it accelerates away")
		assert_almost_eq(V2Schedule.climb_speed(win, win), (V2Schedule.climb_distance(win + 0.001, win) - V2Schedule.climb_distance(win - 0.001, win)) / 0.002, 0.2, "no jump in speed at the ceiling")
	assert_lt(V2Schedule.time_at(float(fc["ceiling_m"]), V2Schedule.window_s(5)), V2Schedule.time_at(float(fc["ceiling_m"]), V2Schedule.window_s(0)), "a later launch gets to the ceiling sooner")
	assert_almost_eq(V2Schedule.time_at(V2Schedule.climb_distance(7.3, 12.0), 12.0), 7.3, 0.01, "the inverse")


func test_the_window_goes_out_with_the_launch() -> void:
	var rl: RocketLaunch = _launch()
	rl.sched_n = 3
	rl.begin_launch()
	assert_almost_eq(rl.window, 9.0, 0.001, "the fourth launch climbs in 9 s")
	assert_eq(rl.sched_n, 4, "used up")
	assert_eq(rl.sched_last, RoundManager.current_round)
	var rl2: RocketLaunch = _launch()
	rl2.sched_n = 3
	rl2.begin_launch(false)
	assert_eq(rl2.sched_n, 3, "the console's launch does not use the schedule up")


func test_the_warning_comes_at_the_round_start_and_the_launch_a_minute_on() -> void:
	var rl: RocketLaunch = _launch()
	RoundManager.current_round = 2
	rl._on_zone_opened(&"SCHNEISE")
	rl._on_round_started(5, false)
	assert_true(rl.armed, "warned at the round's start")
	assert_true(rl.due)
	var lead: float = float(rl.cfg["delay"]) + float(rl.cfg["liftoff_at"])
	assert_gte(lead, 50.0, "about a minute to get airborne")
	assert_lte(lead, 70.0)
	assert_almost_eq(rl._pending_start, float(rl.cfg["delay"]), 0.001, "the sequence starts 20 s in")


# ---------------------------------------------------------------- the rocket as a jet target

func test_the_rocket_answers_as_a_jet_target() -> void:
	var rl: RocketLaunch = _launch()
	assert_eq(rl.target.get_path(), NodePath(str(rl.get_path()) + "/V2Target"), "the same name under the launch on every peer")
	assert_true(rl.target.is_in_group(JetTargets.GROUP))
	assert_false(JetTargets.alive(rl.target), "nothing to shoot at until a launch is warned")
	rl.net_warn()
	var pad: Dictionary = JetTargets.info(rl.target)
	assert_true(JetTargets.alive(rl.target), "armed: the rocket on the table is a target")
	assert_eq(pad["kind"], &"v2")
	assert_false(bool(pad["air"]), "a ground target on the table")
	assert_false(bool(pad["lock"]), "a missile cannot lock it there")
	_flying(rl)
	var air: Dictionary = JetTargets.info(rl.target)
	assert_true(bool(air["air"]))
	assert_true(bool(air["lock"]))
	assert_eq(float(air["lock_mult"]), 2.0)
	assert_eq(air["label"], "WIEDERKEHR")
	assert_true(bool(air["hostile"]))
	assert_false(bool(air["remote"]), "the host's copy simulates it")
	assert_gt((air["vel"] as Vector3).length(), 0.0, "the lead marker has a velocity")
	assert_gt((air["pos"] as Vector3).y, rl.global_position.y + RocketSite.TABLE_TOP, "the middle of the body is above its base")
	assert_true(JetTargets.all(get_tree()).has(rl.target), "T-365's marks and lock read it")


# ---------------------------------------------------------------- an interception, each weapon

func _shoot_down(kind: StringName, amount: float, pid: int = PID) -> int:
	var rl: RocketLaunch = _launch()
	rl.net_warn()
	_flying(rl)
	var shots: int = 0
	while shots < 200:
		shots += 1
		if JetTargets.hit(rl.target, amount, pid, kind):
			break
	assert_eq(rl.intercepts, 1, "%s: shot down" % kind)
	assert_false(JetTargets.alive(rl.target), "and gone from the group's live list")
	return shots


func test_the_cannon_takes_about_three_seconds() -> void:
	var rounds: int = _shoot_down(&"cannon", float(GLData.table("jet")["cannon"]["demon_damage"]))
	var secs: float = float(rounds) / (float(GLData.table("jet")["cannon"]["rpm"]) / 60.0)
	assert_gt(secs, 2.0, "%.1f s on target" % secs)
	assert_lt(secs, 3.5, "%.1f s on target" % secs)


func test_two_irrlicht_kill_it_and_one_does_not() -> void:
	var dmg: float = float(GLData.table("jet_weapons")["missile"]["target_damage"])
	assert_eq(_shoot_down(&"missile", dmg), 2, "two missiles")


func test_hagel_rockets_in_the_dozen() -> void:
	var dmg: float = float(GLData.table("jet_weapons")["rocket"]["target_damage"])
	var n: int = _shoot_down(&"rocket", dmg)
	assert_gte(n, 8)
	assert_lte(n, 12, "twelve fired at a hit rate of three in four always kill it")


func test_a_jets_bomb_reaches_the_rocket_on_the_table_through_the_burst() -> void:
	var rl: RocketLaunch = _launch()
	rl.net_warn()
	var at: Vector3 = rl.rocket_center()
	var r: Vector2i = JetTargets.burst(get_tree(), at + Vector3(3.0, -6.0, 0.0), 9.0, 1500.0, PID, &"bomb")
	assert_eq(r.x, 1, "the bomb's burst reaches it")
	assert_eq(r.y, 0, "one bomb does not finish it on the table")
	JetTargets.burst(get_tree(), at, 9.0, 3600.0, PID, &"bomb")
	assert_eq(rl.pad_kills, 1)


# ---------------------------------------------------------------- the reward

func test_the_killer_gets_a_free_tonic_and_nobody_gets_a_second() -> void:
	var rl: RocketLaunch = _launch()
	rl.net_warn()
	_flying(rl)
	JetTargets.hit(rl.target, 1000.0, OTHER, &"cannon")
	var killed: bool = JetTargets.hit(rl.target, 1500.0, PID, &"cannon")
	assert_true(killed)
	assert_eq(rl.last_result["pid"], PID, "the pilot who landed the killing hit")
	assert_eq(rl.last_result["award"]["kind"], &"perk")
	assert_eq(PerkManager.owned(PID).size(), 1, "one free tonic")
	assert_eq(PerkManager.owned(OTHER).size(), 0, "nothing for the assist but Scrip")
	assert_eq(PerkManager.award_text(rl.last_result["award"]), rl.last_result["text"])
	assert_false(JetTargets.hit(rl.target, 5000.0, PID, &"cannon"), "a dead rocket is not hit again")
	assert_false(JetTargets.hit(rl.target, 5000.0, OTHER, &"cannon"))
	assert_eq(PerkManager.owned(PID).size(), 1, "one tonic per launch")
	assert_eq(rl.intercepts, 1)


func test_the_assist_pays_scrip_to_those_who_hurt_it() -> void:
	var rl: RocketLaunch = _launch()
	rl.net_warn()
	_flying(rl)
	var s_other: int = Economy.get_scrip(OTHER)
	var s_pid: int = Economy.get_scrip(PID)
	JetTargets.hit(rl.target, 900.0, OTHER, &"cannon")
	JetTargets.hit(rl.target, 30.0, 3, &"cannon")   # a graze (a third player's) pays nothing
	assert_true(JetTargets.hit(rl.target, 2000.0, PID, &"missile"))
	assert_eq(Economy.get_scrip(OTHER) - s_other, int(GLData.table("v2_intercept")["reward"]["assist_scrip"]), "the assist")
	assert_eq(Economy.get_scrip(PID), s_pid, "the killer got a tonic, not Scrip")
	assert_eq(Economy.get_scrip(3), 0, "a graze under the minimum pays nothing")
	assert_eq(rl.last_result["assists"], [OTHER])


func test_at_the_cap_the_reward_is_a_tier_and_with_nothing_possible_scrip() -> void:
	var cap: int = mini(PerkManager.cap_for(PID), (GLData.table("perks")["perks"] as Dictionary).size())
	for id: Variant in (GLData.table("perks")["perks"] as Dictionary).keys():
		if PerkManager.capped_count(PID) < cap:
			PerkManager.grant(PID, StringName(str(id)), true)
	var rl: RocketLaunch = _launch()
	rl.net_warn()
	_flying(rl)
	assert_true(JetTargets.hit(rl.target, 5000.0, PID, &"missile"))
	assert_eq(rl.last_result["award"]["kind"], &"tier", "at the cap: a tier up")
	assert_eq(PerkManager.capped_count(PID), cap, "the cap holds")
	GLSettings.values["classic_rules"] = true
	var rl2: RocketLaunch = _launch()
	rl2.net_warn()
	_flying(rl2)
	var before: int = Economy.get_scrip(PID)
	assert_true(JetTargets.hit(rl2.target, 5000.0, PID, &"missile"))
	assert_eq(rl2.last_result["award"]["kind"], &"scrip", "under Classic Rules tiers are off: Scrip")
	assert_gte(Economy.get_scrip(PID) - before, int(GLData.table("v2_intercept")["reward"]["scrip_fallback"]), "(more with Ledger Lager among the tonics held)")
	GLSettings.values["classic_rules"] = false


func test_nobody_is_paid_without_a_killer_to_name() -> void:
	var rl: RocketLaunch = _launch()
	rl.net_warn()
	_flying(rl)
	assert_true(JetTargets.hit(rl.target, 5000.0, 0, &"flak"))
	assert_eq(rl.last_result["pid"], 0)
	assert_eq(rl.last_result["award"], {}, "no one to pay")


func test_the_interception_is_shown_and_ends_the_climb() -> void:
	var rl: RocketLaunch = _launch()
	rl.net_warn()
	_flying(rl)
	JetTargets.hit(rl.target, 5000.0, PID, &"cannon")
	assert_true(rl.shot_down)
	assert_false(rl.rocket.visible, "the rocket is gone")
	assert_eq(rl.target_mode(), &"off")
	assert_eq(rl._lift_t, -1.0)
	assert_false(rl.armed, "nothing more to shoot at")


# ---------------------------------------------------------------- ground sabotage

func test_explosives_on_the_pad_pay_scrip_split_by_damage_and_no_tonic() -> void:
	var rl: RocketLaunch = _launch()
	rl.net_warn()
	var axis: Array = rl.pad_axis()
	var near: Vector3 = (axis[0] as Vector3) + Vector3(3.0, 1.0, 0.0)
	var s1: int = Economy.get_scrip(PID)
	var s2: int = Economy.get_scrip(OTHER)
	var cfg: Dictionary = GLData.table("v2_intercept")
	var pad_hp: float = float(cfg["flight"]["pad_health"])
	var blast: float = pad_hp * 0.5   # (3 m off the axis: 0.6 of it lands)
	# player 1 does three blasts, player 2 the one that finishes it
	for i: int in 3:
		RocketLaunch.blast_at(get_tree(), near, 6.0, blast, 0.2, PID, &"frag")
	assert_eq(rl.pad_kills, 0, "not yet")
	RocketLaunch.blast_at(get_tree(), near, 6.0, blast, 0.2, OTHER, &"panzerschreck")
	assert_eq(rl.pad_kills, 1, "the rocket on the table is destroyed")
	var d1: int = Economy.get_scrip(PID) - s1
	var d2: int = Economy.get_scrip(OTHER) - s2
	assert_almost_eq(float(d1 + d2), float(cfg["reward"]["pad_scrip"]), 2.0, "the Scrip is the table's total")
	assert_gt(d1, 0)
	assert_gt(d2, 0)
	assert_almost_eq(float(d1) / float(d2), 3.0, 0.05, "split by damage share (three blasts to one)")
	assert_eq(PerkManager.owned(PID).size() + PerkManager.owned(OTHER).size(), 0, "Scrip, not a tonic")
	assert_eq(rl.phase, RocketLaunch.Phase.GONE, "the table stands empty: no launch")
	assert_false(rl.rocket.visible)
	assert_eq(int(GameState.flags.get(RocketLaunch.FLAG, 0)), 1, "a late joiner sees an empty table")


func test_the_pad_ignores_what_is_not_sabotage() -> void:
	var rl: RocketLaunch = _launch()
	var axis: Array = rl.pad_axis()
	var near: Vector3 = (axis[0] as Vector3) + Vector3(2.0, 1.0, 0.0)
	RocketLaunch.blast_at(get_tree(), near, 6.0, 9000.0, 0.2, PID, &"frag")
	assert_eq(rl.pad_kills, 0, "nothing is armed: the table is only dressing")
	assert_eq(rl.target.hp, 0.0)
	rl.net_warn()
	RocketLaunch.blast_at(get_tree(), near, 6.0, 9000.0, 0.2, PID, &"jet_bomb")
	RocketLaunch.blast_at(get_tree(), near, 6.0, 9000.0, 0.2, PID, &"jet_missile")
	RocketLaunch.blast_at(get_tree(), near, 6.0, 9000.0, 0.2, PID, &"rocket_jump")
	RocketLaunch.blast_at(get_tree(), near, 6.0, 9000.0, 0.2, 0, &"frag")
	RocketLaunch.blast_at(get_tree(), (axis[0] as Vector3) + Vector3(60.0, 0.0, 0.0), 6.0, 9000.0, 0.2, PID, &"frag")
	assert_eq(rl.pad_kills, 0, "the jet's own go through the burst, a jump is a movement, a far blast misses")
	RocketLaunch.blast_at(get_tree(), near, 6.0, 9000.0, 0.2, PID, &"frag")
	assert_eq(rl.pad_kills, 1, "a grenade does")


func test_a_blast_up_the_rockets_length_reaches_it() -> void:
	var rl: RocketLaunch = _launch()
	rl.net_warn()
	var axis: Array = rl.pad_axis()
	var high: Vector3 = (axis[0] as Vector3) + Vector3(2.0, 12.0, 0.0)   # near the nose, far from the base
	assert_gt(V2Schedule.blast_damage(V2Schedule.dist_to_segment(high, axis[0], axis[1]), 6.0, 1000.0, 0.2, 1.0), 0.0)
	assert_eq(V2Schedule.blast_damage(20.0, 6.0, 1000.0, 0.2, 1.0), 0.0, "past radius + reach")


func test_a_launch_destroyed_on_the_table_is_used_up() -> void:
	var rl: RocketLaunch = _launch()
	RoundManager.current_round = 2
	rl._on_zone_opened(&"SCHNEISE")
	RoundManager.current_round = 5
	rl._on_round_started(5, false)
	assert_true(rl.due)
	JetTargets.hit(rl.target, 99999.0, PID, &"bomb")
	assert_eq(rl.pad_kills, 1)
	assert_false(rl.due)
	assert_eq(rl.sched_n, 1, "the launch is used up: sabotage cannot be farmed every round")
	assert_eq(rl.sched_last, 5)
	assert_lt(rl._pending_start, 0.0, "and the sequence does not start")


# ---------------------------------------------------------------- the miss

func test_a_rocket_that_gets_away_puts_a_dust_cloud_on_one_zone_next_round() -> void:
	_zone(&"GROUNDS", ZONE_AT, Vector3(40, 3, 40))
	var rl: RocketLaunch = _launch()
	rl.net_warn()
	_flying(rl)
	rl._host_missed()
	assert_eq(rl.misses, 1)
	rl._process_strike(100.0)
	assert_eq(rl.strike_zone, &"GROUNDS", "picked by data among the zones that exist and are open")
	assert_eq(rl.strike_zone_ids()[int(GameState.flags.get(RocketLaunch.FLAG_STRIKE, 0)) - 1], "GROUNDS", "a late joiner reads it")
	assert_false(rl.strike.active, "the cloud waits for the next round")
	rl._on_round_started(RoundManager.current_round, false)
	assert_false(rl.strike.active, "not in the round it was announced in")
	rl._on_round_started(RoundManager.current_round + 1, false)
	assert_true(rl.strike.active, "next round")
	assert_true(rl.strike_active)
	assert_eq(int(GameState.flags.get(RocketLaunch.FLAG_STRIKE_ON, 0)), 1)
	rl._on_round_ended(RoundManager.current_round + 1)
	assert_false(rl.strike_active, "ends with the round")
	assert_eq(rl.strike_zone, &"")
	rl.strike._process(float(GLData.table("v2_intercept")["strike"]["fade_out_s"]) + 1.0)
	assert_false(rl.strike.active, "and the cloud is gone")
	assert_eq(int(GameState.flags.get(RocketLaunch.FLAG_STRIKE_ON, 1)), 0)


func test_the_zone_pick_is_weighted_and_only_among_candidates() -> void:
	var zones: Dictionary = GLData.table("v2_intercept")["strike"]["zones"]
	assert_eq(V2Schedule.pick_zone(zones, [], 0.5), "")
	assert_eq(V2Schedule.pick_zone(zones, ["YARD"], 0.99), "YARD")
	var seen: Dictionary = {}
	for i: int in 40:
		seen[V2Schedule.pick_zone(zones, ["GROUNDS", "YARD"], float(i) / 40.0)] = true
	assert_eq(seen.size(), 2, "both come up over the rolls")


func test_the_cloud_slows_and_never_hurts() -> void:
	_zone(&"GROUNDS", ZONE_AT, Vector3(40, 3, 40))
	var inside: Player = _player(PID, ZONE_AT + Vector3(5.0, 0.2, 5.0))
	var outside: Player = _player(OTHER, ZONE_AT + Vector3(100.0, 0.2, 0.0))
	var rl: RocketLaunch = _launch()
	assert_true(rl.strike.begin(&"GROUNDS"))
	assert_true(rl.strike.contains(inside.global_position))
	assert_false(rl.strike.contains(outside.global_position))
	var hp_in: float = inside.hp
	var hp_out: float = outside.hp
	rl.strike._process(float(GLData.table("v2_intercept")["strike"]["fade_in_s"]))   # thick
	rl.strike._apply_slow(1.0)
	assert_almost_eq(inside.extra_move_mult(), float(GLData.table("v2_intercept")["strike"]["slow_mult"]), 0.0001, "slows")
	assert_eq(outside.extra_move_mult(), 1.0, "not outside it")
	for i: int in 200:   # a long time in the cloud
		rl.strike._process(1.0 / 60.0 * 30.0)
		rl.strike._apply_slow(1.0)
	assert_eq(inside.hp, hp_in, "it never hurts: not a kill and never the last hit")
	assert_eq(outside.hp, hp_out)
	assert_false(rl.strike.has_method(&"take_damage"))
	inside.global_position = ZONE_AT + Vector3(100.0, 0.2, 100.0)
	rl.strike._apply_slow(1.0)
	assert_eq(inside.extra_move_mult(), 1.0, "released the moment they step out")


func test_the_cloud_ends_by_itself_even_if_nobody_ends_it() -> void:
	_zone(&"GROUNDS", ZONE_AT, Vector3(40, 3, 40))
	var p: Player = _player(PID, ZONE_AT + Vector3(1.0, 0.2, 1.0))
	var rl: RocketLaunch = _launch()
	rl.strike.begin(&"GROUNDS")
	rl.strike._process(1.0)
	rl.strike._apply_slow(1.0)
	assert_lt(p.extra_move_mult(), 1.0)
	rl.strike.age = float(GLData.table("v2_intercept")["strike"]["max_s"]) - 0.1
	rl.strike._process(0.2)
	assert_false(rl.strike.active, "max_s is the backstop")
	assert_eq(p.extra_move_mult(), 1.0, "and the slow is lifted with it")


func test_the_cloud_thickens_and_thins_on_an_analytic_curve() -> void:
	_zone(&"GROUNDS", ZONE_AT, Vector3(40, 3, 40))
	var sc: Dictionary = GLData.table("v2_intercept")["strike"]
	var seen: Array = []
	for hz: int in [30, 60, 144]:
		var rl: RocketLaunch = _launch()
		rl.strike.begin(&"GROUNDS")
		var steps: int = int(float(sc["fade_in_s"]) * 0.5 * float(hz))
		for i: int in steps:
			rl.strike._process(1.0 / float(hz))
		seen.append(rl.strike.thickness())
	assert_almost_eq(float(seen[0]), 0.5, 0.01, "half-way through the fade-in at 30 Hz")
	assert_almost_eq(float(seen[1]), float(seen[0]), 0.01, "the same at 60 Hz")
	assert_almost_eq(float(seen[2]), float(seen[0]), 0.01, "and at 144 Hz")


# ---------------------------------------------------------------- the words a player reads, the medal, the Archive

func test_no_real_designation_in_what_a_player_reads() -> void:
	var t: Dictionary = GLData.table("v2_intercept")
	var strings: Array = []
	for sec: String in ["text", "names"]:
		for k: Variant in (t[sec] as Dictionary).keys():
			strings.append(str(t[sec][k]))
	strings.append(str(t["archive"]["title"]))
	strings.append(str(t["archive"]["text"]))
	for z: Variant in (t["strike"]["zones"] as Dictionary).values():
		strings.append(str((z as Dictionary)["label"]))
	var lines: Dictionary = GLData.load_json("res://data/gravelight/vo/lines.json")
	for id: Variant in lines.keys():
		if str(id).contains("_V2_"):
			strings.append(str((lines[id] as Dictionary)["text"]))
	var med: Dictionary = MedalJudge.medal_def("medal_v2_down")
	strings.append(str(med.get("name", "")))
	strings.append(str(med.get("desc", "")))
	assert_gt(strings.size(), 20)
	var banned: RegEx = RegEx.create_from_string("(?i)\\bV-?2\\b|V-?weapon|vengeance|peenem|aggregat")
	for s: String in strings:
		assert_null(banned.search(s), "no real designation in: " + s)


func test_the_launch_banners_use_the_games_own_name() -> void:
	var cfg: Dictionary = RocketLaunch.block_for(&"map00_crossroads")
	assert_false(str(cfg["banner"]).to_upper().contains("V2"), "map00.json's fallback banner too")


func test_the_squad_has_a_line_for_each_call_in_each_voice() -> void:
	var lines: Dictionary = GLData.load_json("res://data/gravelight/vo/lines.json")
	for sp: String in ["DUT", "PEG", "DEA", "WRN"]:
		for cat: String in ["V2_WARN", "V2_DOWN", "V2_MISS"]:
			assert_true(lines.has("%s_%s_01" % [sp, cat]), "%s %s" % [sp, cat])


func test_the_medal_and_the_archive_entry_exist() -> void:
	var med: Dictionary = MedalJudge.medal_def("medal_v2_down")
	assert_false(med.is_empty())
	assert_true(PlayerIdentity.is_showcase_id("medal_v2_down"))
	assert_gt(int(med["xp"]), 0)
	assert_eq(str(GLData.table("v2_intercept")["reward"]["medal"]), "medal_v2_down")
	var arc_id: String = str(GLData.table("v2_intercept")["archive"]["id"])
	var found: bool = false
	for row: Variant in ProfileSave.intel_rows():
		if str((row as Dictionary).get("id", "")) == arc_id:
			found = true
	assert_true(found, "the first interception's entry is in the Archive")
