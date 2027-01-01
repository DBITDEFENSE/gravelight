extends GutTest
## T-635: two perks picked before round 1, kept all match, and levels that start them at a higher tier.

const PID: int = 1

var _mastery: Dictionary = {}
var _picks: Variant = null
var _ids: Array = []
var _solo: Array = []


class FakeMap extends Node:
	var players: Dictionary = {}


func before_each() -> void:
	_mastery = (ProfileSave.profile.get("perk_mastery", {}) as Dictionary).duplicate()
	_picks = ProfileSave.profile.get("perma_picks")
	_ids = GameState.player_ids.duplicate()
	GameState.player_ids = [PID] as Array[int]
	ProfileSave.profile["perk_mastery"] = {}
	ProfileSave.profile["perma_picks"] = []
	PerkManager.reset_match()


func after_each() -> void:
	ProfileSave.profile["perk_mastery"] = _mastery
	if _picks == null:
		ProfileSave.profile.erase("perma_picks")
	else:
		ProfileSave.profile["perma_picks"] = _picks
	GameState.player_ids.assign(_ids)
	RoundManager.start_gate.clear()
	GameState.input_blocked = false
	PermaPerks.mode = -1
	PerkManager.reset_match()


func test_levels_rise_with_points_and_the_last_one_starts_at_tier_four() -> void:
	var t: Array = PermaPerks.thresholds()
	for i: int in range(1, t.size()):
		assert_gt(int(t[i]), int(t[i - 1]), "level %d" % (i + 1))
		assert_eq(PermaPerks.level_for(int(t[i])), i + 1)
		assert_eq(PermaPerks.level_for(int(t[i]) - 1), i)
	assert_eq(PermaPerks.level_for(0), 1)
	assert_eq(PermaPerks.tier_for(1), 1, "a new profile starts at tier I")
	assert_eq(PermaPerks.tier_for(PermaPerks.max_level()), 4, "and can come to start at tier IV")
	var last: int = 1
	for l: int in range(1, PermaPerks.max_level() + 1):
		assert_gte(PermaPerks.tier_for(l), last)
		last = PermaPerks.tier_for(l)
	assert_eq(PermaPerks.next_tier_level(PermaPerks.max_level()), 0)
	assert_eq(PermaPerks.tier_for(PermaPerks.next_tier_level(1)), 2)


func test_progress_inside_a_level() -> void:
	var t: Array = PermaPerks.thresholds()
	var mid: int = (int(t[1]) + int(t[2])) / 2
	var p: Dictionary = PermaPerks.progress(mid)
	assert_eq(p["level"], 2)
	assert_almost_eq(float(p["frac"]), 0.5, 0.02)
	assert_eq(float(PermaPerks.progress(9999999)["frac"]), 1.0)


func test_picks_are_cleaned_and_filled() -> void:
	assert_eq(PermaPerks.clean(["hawkeye_brandy", "nonsense", "hawkeye_brandy", "twin_barrel", "trigger_tonic"], 2), ["hawkeye_brandy", "twin_barrel"])
	assert_eq(PermaPerks.clean("no list", 2), [])
	assert_eq(PermaPerks.filled(["twin_barrel"], 2, ["twin_barrel", "ironhide_stout"]), ["twin_barrel", "ironhide_stout"])
	assert_eq(PermaPerks.filled([], 2, PermaPerks.cfg()["default"]).size(), 2, "a player who never chose still gets two")


func test_a_picked_perk_survives_every_down_and_comes_at_its_tier() -> void:
	PerkManager.grant_perma(PID, &"hawkeye_brandy", 3)
	PerkManager.grant(PID, &"marathon_malt")
	assert_eq(PerkManager.tier_of(PID, &"hawkeye_brandy"), 3)
	for i: int in 3:
		PerkManager.on_player_downed(PID)
	assert_eq(PerkManager.owned(PID), [&"hawkeye_brandy"], "the bought one is gone, the picked one stays")
	assert_eq(PerkManager.tier_of(PID, &"hawkeye_brandy"), 3)
	PerkManager.grant_perma(PID, &"twin_barrel", 9)
	assert_eq(PerkManager.tier_of(PID, &"twin_barrel"), 4, "never over the top tier")


func test_the_match_waits_for_the_choice_and_gives_it_once() -> void:
	var map: FakeMap = FakeMap.new()
	add_child_autofree(map)
	map.players[PID] = autofree(Player.new())
	PermaPerks.mode = 1
	var phase: int = GameState.phase
	GameState.phase = GameState.Phase.PLAYING
	var p: PermaPerks = PermaPerks.attach(map)
	p.begin(false)
	assert_false(RoundManager.start_gate.is_empty(), "round 1 waits")
	p._process(0.1)
	assert_not_null(p.card, "the card is up")
	assert_true(GameState.input_blocked)
	assert_true(PermaPerks.choosing(map))
	PerkManager.add_mastery(&"twin_barrel", int(PermaPerks.thresholds()[3]))
	p.card.call(&"toggle", "twin_barrel")
	p.card.call(&"toggle", "marathon_malt")
	p.card.call(&"toggle", "magpie_mead")
	assert_eq(p.card.get("marked"), ["marathon_malt", "magpie_mead"], "a third pick takes the place of the first")
	p.card.call(&"toggle", "twin_barrel")
	p.card.call(&"take")
	assert_eq(PerkManager.owned(PID), [&"magpie_mead", &"twin_barrel"])
	assert_eq(PerkManager.tier_of(PID, &"twin_barrel"), PermaPerks.tier_for(4), "at the tier its level starts at")
	assert_eq(PerkManager.tier_of(PID, &"magpie_mead"), 1)
	assert_true(PerkManager.is_sealed(PID, &"magpie_mead"))
	assert_eq(PermaPerks.saved(), ["magpie_mead", "twin_barrel"], "marked again next time")
	p._process(0.1)
	assert_true(RoundManager.start_gate.is_empty(), "and round 1 goes on")
	p.give(PID, [["ironhide_stout", 4]])
	assert_false(PerkManager.has_perk(PID, &"ironhide_stout"), "once a match")
	GameState.phase = phase


func test_the_host_checks_what_a_client_sends() -> void:
	var map: FakeMap = FakeMap.new()
	add_child_autofree(map)
	var p: PermaPerks = PermaPerks.attach(map)
	p._open = true
	p.net_by_picks(2, [["hawkeye_brandy", 99], ["hawkeye_brandy", 2], ["no_such_perk", 1], "rubbish", ["twin_barrel", 0], ["trigger_tonic", 1]])
	assert_eq(PerkManager.owned(2), [&"hawkeye_brandy", &"twin_barrel"], "two, known, each once")
	assert_eq(PerkManager.tier_of(2, &"hawkeye_brandy"), 4)
	p.net_by_picks(2, [["ironhide_stout", 1]])
	assert_eq(PerkManager.owned(2).size(), 2, "and only the first answer counts")


func test_no_card_in_a_test_run_or_on_arrival() -> void:
	var map: FakeMap = FakeMap.new()
	add_child_autofree(map)
	var p: PermaPerks = PermaPerks.attach(map)
	assert_true(PermaPerks.automated(), "headless")
	p.begin(false)
	assert_true(RoundManager.start_gate.is_empty())
	PermaPerks.mode = 1
	p.begin(true)
	assert_true(RoundManager.start_gate.is_empty(), "a squad that came by exfil has its picks with it")


func test_a_level_is_said_once() -> void:
	watch_signals(PerkManager)
	var t: Array = PermaPerks.thresholds()
	PerkManager.add_mastery(&"ledger_lager", int(t[1]) - 1)
	assert_signal_emit_count(PerkManager, "perk_levelled", 0)
	PerkManager.add_mastery(&"ledger_lager", 1)
	assert_signal_emitted_with_parameters(PerkManager, "perk_levelled", [&"ledger_lager", 2])
	PerkManager.add_mastery(&"ledger_lager", 1)
	assert_signal_emit_count(PerkManager, "perk_levelled", 1)
