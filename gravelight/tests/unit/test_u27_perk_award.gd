extends GutTest
## UPDATE 27 (T-367): PerkManager.award_free / award_tier, the free reward of a V2 shot down (and the airship's loot).
## A free perk the player does not own; else one tier up on one they hold; else Scrip. The cap and tier rules are a
## purchase's, minus the price and the power switch.

const PID: int = 1
const SCRIP: int = 1500

var _saved_classic: Variant
var _scrip0: int = 0


func before_all() -> void:
	_saved_classic = GLSettings.values.get("classic_rules", false)


func before_each() -> void:
	GLSettings.values["classic_rules"] = false
	GameState.player_ids = [PID]
	GameState.power_on = false      # the reward does not need the machines' power
	RoundManager.current_round = 20
	PerkManager.reset_match()
	PerkManager.meta_gate_override = 0
	PerkManager.award_rng.seed = 1234
	Economy.reset([PID])
	_scrip0 = Economy.get_scrip(PID)


func after_all() -> void:
	GLSettings.values["classic_rules"] = _saved_classic
	PerkManager.meta_gate_override = -1
	PerkManager.reset_match()
	RoundManager.current_round = 0


func _all_perks() -> Array:
	return (GLData.table("perks")["perks"] as Dictionary).keys()


func _fill_to_cap(pid: int) -> void:
	var i: int = 0
	for id: Variant in _all_perks():
		if PerkManager.capped_count(pid) >= PerkManager.cap_for(pid):
			break
		PerkManager.grant(pid, StringName(str(id)), true)
		i += 1


func test_free_perk_below_the_cap() -> void:
	var res: Dictionary = PerkManager.award_free(PID, &"v2")
	assert_eq(res["kind"], &"perk")
	assert_true(PerkManager.has_perk(PID, res["perk"]), "it is theirs now")
	assert_eq(PerkManager.tier_of(PID, res["perk"]), 1)
	assert_eq(PerkManager.capped_count(PID), 1)
	assert_eq(Economy.get_scrip(PID), _scrip0, "a perk, not Scrip")
	assert_eq(PerkManager.award_text(res), "FREE TONIC: " + PerkManager.display_name(res["perk"]))


func test_never_one_they_own_and_always_within_the_cap() -> void:
	var cap: int = mini(PerkManager.cap_for(PID), _all_perks().size())   # (T-635: no cap: every tonic there is)
	var seen: Dictionary = {}
	for i: int in cap:
		var res: Dictionary = PerkManager.award_free(PID, &"v2")
		assert_eq(res["kind"], &"perk", "award %d is a perk below the cap" % i)
		assert_false(seen.has(res["perk"]), "no repeat")
		seen[res["perk"]] = true
	assert_eq(PerkManager.capped_count(PID), cap)
	var after: Dictionary = PerkManager.award_free(PID, &"v2", SCRIP)
	assert_eq(after["kind"], &"tier", "at the cap: a tier up on a tonic they hold")
	assert_eq(PerkManager.capped_count(PID), cap, "the cap holds")
	assert_true(seen.has(after["perk"]), "on a tonic they hold")
	assert_eq(PerkManager.tier_of(PID, after["perk"]), 2)
	assert_eq(PerkManager.award_text(after), "TONIC UP: " + PerkManager.tier_name(after["perk"], 2))


func test_owning_them_all_gives_a_tier() -> void:
	PerkManager.grant_all(PID)   # (the dev console's: ignores the cap)
	assert_true(PerkManager.award_perk_options(PID).is_empty(), "nothing left to give")
	var res: Dictionary = PerkManager.award_free(PID, &"v2", SCRIP)
	assert_eq(res["kind"], &"tier")
	assert_eq(PerkManager.tier_of(PID, res["perk"]), 2)
	assert_eq(Economy.get_scrip(PID), _scrip0)


func test_scrip_when_neither_is_possible() -> void:
	_fill_to_cap(PID)
	GLSettings.values["classic_rules"] = true   # Classic Rules keeps every tier off (and the cap lower)
	PerkManager.reset_match()
	_fill_to_cap(PID)
	assert_true(PerkManager.award_tier_options(PID).is_empty(), "tiers are off under Classic Rules")
	var res: Dictionary = PerkManager.award_free(PID, &"v2", SCRIP)
	assert_eq(res["kind"], &"scrip")
	assert_eq(int(res["scrip"]), Economy.get_scrip(PID) - _scrip0)
	assert_gte(int(res["scrip"]), SCRIP, "the fallback is paid (Ledger Lager only adds)")
	assert_eq(PerkManager.award_text(res), "+%d SCRIP" % int(res["scrip"]))
	var none: Dictionary = PerkManager.award_free(PID, &"v2", 0)
	assert_eq(none["kind"], &"none", "no fallback given: nothing")
	assert_eq(PerkManager.award_text(none), "")


func test_the_round_gate_and_the_top_tier_hold() -> void:
	PerkManager.grant(PID, &"ironhide_stout", true)
	RoundManager.current_round = 2   # under tier II's minimum round
	assert_true(PerkManager.award_tier_options(PID).is_empty(), "a purchase would say 'round': so does the reward")
	RoundManager.current_round = 40
	var top: int = PerkManager.max_tier()
	for t: int in range(2, top + 1):
		var res: Dictionary = PerkManager.award_tier(PID, &"airship")
		assert_eq(res["kind"], &"tier", "tier %d" % t)
		assert_eq(PerkManager.tier_of(PID, &"ironhide_stout"), t)
	assert_true(PerkManager.award_tier_options(PID).is_empty(), "at its top")
	assert_eq(PerkManager.award_tier(PID, &"airship")["kind"], &"perk", "award_tier falls back to a free perk")


func test_award_tier_prefers_a_tier() -> void:
	PerkManager.grant(PID, &"hawkeye_brandy", true)
	var res: Dictionary = PerkManager.award_tier(PID, &"airship", SCRIP)
	assert_eq(res["kind"], &"tier")
	assert_eq(res["perk"], &"hawkeye_brandy")
	assert_eq(PerkManager.tier_of(PID, &"hawkeye_brandy"), 2)
	var fresh: Dictionary = PerkManager.award_tier(2, &"airship", SCRIP)
	assert_eq(fresh["kind"], &"perk", "holding nothing: a free perk")


func test_the_mastery_lock_is_a_purchases() -> void:
	PerkManager.meta_gate_override = 1
	var pm: Dictionary = ProfileSave.profile.get("perk_mastery", {})
	pm["hawkeye_brandy"] = 0
	ProfileSave.profile["perk_mastery"] = pm
	PerkManager.grant(PID, &"hawkeye_brandy", true)
	GameState.power_on = true
	assert_eq(PerkManager.can_upgrade(PID, &"hawkeye_brandy"), &"locked")
	GameState.power_on = false
	assert_true(PerkManager.award_tier_options(PID).is_empty(), "a locked tier is not a free one")


func test_the_award_is_announced() -> void:
	var got: Array = []
	var cb: Callable = func(pid: int, source: StringName, res: Dictionary) -> void: got.append([pid, source, res["kind"]])
	PerkManager.award_given.connect(cb)
	PerkManager.award_free(PID, &"v2")
	PerkManager.award_given.disconnect(cb)
	assert_eq(got, [[PID, &"v2", &"perk"]])
