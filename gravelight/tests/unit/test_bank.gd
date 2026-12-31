extends GutTest
## T-136: the savings bank. Interest is 1% a round (rounded down, at least 1, capped), deposits and withdrawals
## move Scrip and the profile's balance (kept between matches: it is in the saved profile), never count as
## earnings, and the bank is shut in Classic Rules. Branches on Map 0 and Kaltenbrunn only; the teller has a body,
## a voice and lines.

var _saved_profile: Dictionary
var _saved_path: String
var _saved_settings: Dictionary


func before_each() -> void:
	_saved_profile = ProfileSave.profile.duplicate(true)
	_saved_path = ProfileSave.path
	_saved_settings = GLSettings.values.duplicate(true)
	ProfileSave.path = "user://_test_bank_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.values["classic_rules"] = false
	Economy.reset([1])
	Economy._scrip[1] = 0   # (no starting Scrip: the sums are exact)


func after_each() -> void:
	ProfileSave.profile = _saved_profile
	ProfileSave.path = _saved_path
	GLSettings.values = _saved_settings


func test_interest_is_one_percent_rounded_down_at_least_one_capped() -> void:
	assert_eq(BankAccount.interest_for(10000, 0.01, 1, 1000000), 100)
	assert_eq(BankAccount.interest_for(1999, 0.01, 1, 1000000), 19)
	assert_eq(BankAccount.interest_for(50, 0.01, 1, 1000000), 1, "something on any balance")
	assert_eq(BankAccount.interest_for(0, 0.01, 1, 1000000), 0)
	assert_eq(BankAccount.interest_for(999990, 0.01, 1, 1000000), 10, "never past the cap")
	assert_eq(BankAccount.interest_for(1000000, 0.01, 1, 1000000), 0)


func test_deposit_withdraw_and_interest_move_the_profile_balance() -> void:
	Economy.grant(1, 5000)
	assert_eq(BankAccount.deposit(1, 3000), 3000)
	assert_eq(Economy.get_scrip(1), 2000)
	assert_eq(BankAccount.balance(), 3000)
	assert_eq(BankAccount.deposit(1, 9999), 2000, "only what you have")
	assert_eq(BankAccount.accrue(), 50, "1% of 5000")
	assert_eq(BankAccount.balance(), 5050)
	assert_eq(BankAccount.withdraw(1, 1000), 1000)
	assert_eq(Economy.get_scrip(1), 1000)
	assert_eq(BankAccount.withdraw(1, 999999), 4050, "only what is saved")
	assert_eq(BankAccount.balance(), 0)
	var rec: Dictionary = ProfileSave.profile["bank"]
	assert_eq(int(rec["deposited"]), 5000)
	assert_eq(int(rec["interest"]), 50)


func test_the_balance_is_saved_with_the_profile() -> void:
	Economy.grant(1, 2000)
	BankAccount.deposit(1, 2000)
	ProfileSave.profile = {}
	ProfileSave.load_profile()
	assert_eq(BankAccount.balance(), 2000, "back from the saved file: a later match has it")


func test_moving_scrip_is_no_earning() -> void:
	Economy.grant(1, 1000)
	BankAccount.deposit(1, 1000)
	var before: int = int(GameState.stats.get(&"scrip_earned", 0))
	BankAccount.withdraw(1, 1000)
	assert_eq(int(GameState.stats.get(&"scrip_earned", 0)), before, "a withdrawal is not earned Scrip")
	assert_false(Economy.moving)


func test_shut_in_classic_rules() -> void:
	Economy.grant(1, 1000)
	GLSettings.values["classic_rules"] = true
	assert_eq(BankAccount.closed_reason(), "classic")
	assert_eq(BankAccount.deposit(1, 1000), 0)
	assert_eq(BankAccount.accrue(), 0)


func test_branches_and_the_teller() -> void:
	assert_false(BankBranch.branch_for("map00_crossroads").is_empty())
	assert_false(BankBranch.branch_for("map01_kaltenbrunn").is_empty())
	var people: Dictionary = (GLData.load_json("res://data/gravelight/art/people.json") as Dictionary).get("people", {})
	assert_true(people.has("teller"))
	var cast: Dictionary = (GLData.load_json("res://data/gravelight/vo/voice_cast.json") as Dictionary).get("cast", {})
	assert_true(cast.has("TEL"))
	var lines: Dictionary = GLData.load_json("res://data/gravelight/vo/lines.json")
	for c: String in ["BANK_GREET", "BANK_GREET_M1", "BANK_DEPOSIT", "BANK_WITHDRAW", "BANK_BROKE", "BANK_SCARED", "BANK_CLOSED"]:
		assert_true(lines.has("TEL_%s_01" % c), c)


## T-141 (UPDATE 09 contract C6): a branch on every map, a teller per map, 6-8+ lines each.
func test_a_branch_and_a_teller_on_every_map() -> void:
	var people: Dictionary = (GLData.load_json("res://data/gravelight/art/people.json") as Dictionary).get("people", {})
	var cast: Dictionary = (GLData.load_json("res://data/gravelight/vo/voice_cast.json") as Dictionary).get("cast", {})
	var lines: Dictionary = GLData.load_json("res://data/gravelight/vo/lines.json")
	var maps: Array = ["map00_crossroads", "map01_kaltenbrunn", "map02_totenhafen", "map04a_thalbach", "map04b_kranich", "map04c_groomlake", "map04d_mondlicht"]
	var seen_spk: Dictionary = {}
	for m: String in maps:
		var br: Dictionary = BankBranch.branch_for(m)
		assert_false(br.is_empty(), "%s has a branch" % m)
		assert_true(br.has("at") and br.has("yaw") and br.has("width") and br.has("greet") and br.has("title"), "%s: a complete row" % m)
		var t: Dictionary = BankAccount.teller_for(m)
		assert_false(t.is_empty(), "%s has a teller" % m)
		var spk: String = str(t["speaker"])
		if not bool(t.get("construct", false)):
			assert_true(people.has(str(t["id"])), "%s: the teller %s has a body row" % [m, t["id"]])
			assert_true(cast.has(spk), "%s: %s has a voice" % [m, spk])
		else:
			assert_eq(spk, "OPR", "the Accounts window answers in the Operator's voice")
		var greet: String = str(br["greet"])
		var greet_n: int = 0
		for id: String in lines.keys():
			var rec: Dictionary = lines[id]
			if str(rec.get("speaker", "")) == spk and str(rec.get("category", "")) == greet:
				greet_n += 1
		assert_gte(greet_n, 1, "%s: %s has %s lines" % [m, spk, greet])
		for c: String in ["BANK_DEPOSIT", "BANK_WITHDRAW", "BANK_BROKE", "BANK_SCARED", "BANK_CLOSED"]:
			assert_true(lines.has("%s_%s_01" % [spk, c]), "%s: %s_%s_01" % [m, spk, c])
		seen_spk[spk] = true
	assert_true(seen_spk.has("TEL") and seen_spk.has("JES") and seen_spk.has("RUH") and seen_spk.has("PRU") and seen_spk.has("OPR"))
	# each new teller has at least six lines (the Operator's Accounts window and the three clerks)
	for spk2: String in ["JES", "RUH", "PRU", "OPR"]:
		var n: int = 0
		for id2: String in lines.keys():
			if id2.begins_with(spk2 + "_BANK_"):
				n += 1
		assert_gte(n, 6, "%s has 6+ bank lines" % spk2)
	assert_eq(str(BankAccount.teller_for("map00_crossroads")["speaker"]), "TEL")
	assert_eq(str(BankAccount.teller_for("map04b_kranich")["speaker"]), "RUH", "the Thalbach clerk stowed away on the Kranich")


func test_a_moved_branch_has_a_footprint_cut_from_the_walk_mesh() -> void:
	for key: String in ["map00", "map01", "map02"]:
		var br: Dictionary = BankBranch.branch_for(key)
		assert_true(br.has("foot"), "%s: foot" % key)
		var f: Array = br["foot"][0]
		assert_true(float(f[0]) < 0.0 and float(f[2]) > 0.0 and float(f[1]) < 0.0 and float(f[3]) > 0.0, "%s: the counter is inside its footprint" % key)
		var l: Dictionary = br.get("ledger", br.get("cabinet", {}))
		assert_false(l.is_empty(), "%s: the savers' tonic beside it" % key)
		assert_lt(Vector2(float(l["at"][0]), float(l["at"][1])).length(), 6.0, "%s: ... within a few steps" % key)
		assert_true((br["foot"] as Array).any(func(r2: Array) -> bool: return float(r2[0]) <= float(l["at"][0]) and float(l["at"][0]) <= float(r2[2]) and float(r2[1]) <= float(l["at"][1]) and float(l["at"][1]) <= float(r2[3])), "%s: ... and in the footprint" % key)


## T-627 (the owner: "dont put the bank in everyroom ... the bank in toten and kalten can be there"): One Front has the
## hall in the town and one in each of the two districts, no other; only those two are kiosks.
func test_one_front_has_three_banks_and_no_more() -> void:
	var cfg: Dictionary = BankAccount.cfg()
	var more: Array = cfg["more"]
	assert_eq(more.map(func(r: Dictionary) -> String: return str(r.get("district", ""))), ["Kaltenbrunn", "Totenhafen"])
	for r: Dictionary in more:
		assert_true(bool(r["front"]), "on the joined map only")
		assert_false(BankAccount.teller_for(str(r["teller_of"])).is_empty(), "%s: somebody at its window" % str(r["district"]))
	for key: String in (cfg["branches"] as Dictionary).keys():
		assert_eq((cfg["branches"][key] as Dictionary).has("kiosk"), key in ["map01", "map02"], key)
	var hall: Array = GLData.load_json("res://data/gravelight/inn_town.json")["plots"]["bank"]
	var at: Array = BankBranch.branch_for("map00")["at"]
	assert_lt(Vector2(float(at[0]) - float(hall[0]), float(at[2]) - float(hall[1])).length(), 4.0, "the Crossroads' counter is in the hall on the square")


## T-627 (the owner: "they will hold different amounts").
func test_kaltenbrunn_and_totenhafen_hold_money_of_their_own() -> void:
	assert_eq(str(BankBranch.branch_for("map01")["account"]), "kaltenbrunn")
	assert_eq(str(BankBranch.branch_for("map02")["account"]), "totenhafen")
	for key: String in ["map00", "map04a", "map04b", "map04c", "map04d"]:
		assert_false(BankBranch.branch_for(key).has("account"), key + " opens the main account")
	assert_eq(BankAccount.accounts(), ["", "kaltenbrunn", "totenhafen"] as Array[String])
	Economy.grant_raw(1, 10000)
	BankAccount.deposit(1, 5000)
	BankAccount.deposit(1, 3000, "kaltenbrunn")
	BankAccount.deposit(1, 2000, "totenhafen")
	assert_eq([BankAccount.balance(), BankAccount.balance("kaltenbrunn"), BankAccount.balance("totenhafen")], [5000, 3000, 2000])
	assert_eq(BankAccount.total(), 10000)
	assert_eq(BankAccount.withdraw(1, 999999, "totenhafen"), 2000, "a bank pays out what is in it, no more")
	assert_eq([BankAccount.balance(), BankAccount.balance("kaltenbrunn"), BankAccount.balance("totenhafen")], [5000, 3000, 0], "the others are as they were")
	assert_eq(BankAccount.accrue_all(), 80, "1% of each")
	assert_eq([BankAccount.balance(), BankAccount.balance("kaltenbrunn")], [5050, 3030])
	assert_eq(BankAccount.interest_earned("kaltenbrunn"), 30)
	ProfileSave.profile = {}
	ProfileSave.load_profile()
	assert_eq([BankAccount.balance(), BankAccount.balance("kaltenbrunn"), BankAccount.balance("totenhafen")], [5050, 3030, 0], "all of it is in the saved profile")


## An account of its own opens with the starting balance too, once, and an older profile's savings stay where they are.
func test_every_account_opens_with_the_starting_balance() -> void:
	ProfileSave.profile["bank"] = {"balance": 42000, "deposited": 42000, "withdrawn": 0, "interest": 0, "opening": 0}
	var start: int = int(BankAccount.cfg()["starting_balance"])
	assert_eq(BankAccount.open_account(), 0)
	assert_eq(BankAccount.open_account("kaltenbrunn"), start)
	assert_eq(BankAccount.open_account("totenhafen"), start)
	assert_eq(BankAccount.open_account("kaltenbrunn"), 0, "once")
	assert_eq(BankAccount.balance(), 42000)
	assert_eq(BankAccount.total(), 42000 + 2 * start)


## Online the host answers in the order it was asked: the money lands in the account the request was about.
func test_the_hosts_answer_finds_its_account() -> void:
	BankAccount._asked.assign(["totenhafen", "", "kaltenbrunn"])
	BankAccount.on_host_reply("deposit", 700, 700)
	BankAccount.on_host_reply("deposit", 500, 500)
	BankAccount.on_host_reply("withdraw", 300, 100)
	assert_eq([BankAccount.balance(), BankAccount.balance("kaltenbrunn"), BankAccount.balance("totenhafen")], [500, 200, 700])
	assert_true(BankAccount._asked.is_empty())


func test_the_interest_rate_follows_the_savers_tonic() -> void:
	assert_almost_eq(BankAccount.rate_for(-1), 0.01, 0.00001)
	assert_almost_eq(BankAccount.rate_for(1), 0.01, 0.00001)
	PerkManager.reset_match()
	PerkManager.meta_gate_override = 0
	PerkManager.grant(1, &"ledger_lager")
	PerkManager.set_tier(1, &"ledger_lager", 2)
	assert_almost_eq(BankAccount.rate_for(1), 0.03, 0.00001, "Ledger Lager II: 3% a round")
	Economy._scrip[1] = 0
	Economy.grant_raw(1, 20000)
	BankAccount.deposit(1, 20000)
	assert_eq(BankAccount.accrue(1), 600)
	PerkManager.reset_match()
	PerkManager.meta_gate_override = -1


## T-586 (the owner: "every new player to start with at least 5,000 ... in there").
func test_a_new_account_opens_with_the_starting_balance() -> void:
	var start: int = int(BankAccount.cfg()["starting_balance"])
	assert_eq(start, 5000, "the owner's number")
	assert_eq(BankAccount.balance(), 0, "nothing before the bank has opened it")
	assert_eq(BankAccount.open_account(), start, "a new profile gets all of it")
	assert_eq(BankAccount.balance(), start)
	assert_eq(BankAccount.open_account(), 0, "once")
	assert_eq(BankAccount.withdraw(1, start), start, "it comes out like any savings")
	assert_eq(Economy.get_scrip(1), start)
	assert_eq(BankAccount.open_account(), 0, "and spending it does not bring it back")
	assert_eq(BankAccount.balance(), 0)
	ProfileSave.profile = {}
	ProfileSave.load_profile()
	assert_eq(int((ProfileSave.profile["bank"] as Dictionary)["opening"]), start, "what the bank put in is in the saved file")


func test_an_older_account_is_brought_up_to_the_starting_balance_once() -> void:
	var start: int = int(BankAccount.cfg()["starting_balance"])
	ProfileSave.profile["bank"] = {"balance": 1200, "deposited": 1200, "withdrawn": 0, "interest": 0}
	assert_eq(BankAccount.open_account(), start - 1200, "the difference")
	assert_eq(BankAccount.balance(), start)
	ProfileSave.profile = ProfileSave.new_profile()
	ProfileSave.profile["bank"] = {"balance": 9000, "deposited": 9000, "withdrawn": 0, "interest": 0}
	assert_eq(BankAccount.open_account(), 0, "an account over it gets nothing")
	assert_eq(BankAccount.balance(), 9000)
	assert_eq(BankAccount.open_account(), 0)


## T-586 (the owner: "I want the ledger perk to always be by the bank").
func test_ledger_lager_is_pinned_to_the_banks_spot_on_every_map() -> void:
	var perk: String = str(BankAccount.cfg()["ledger_perk"])
	assert_eq(perk, "ledger_lager")
	var scenes: Dictionary = {"map00": "res://gravelight/maps/map00_crossroads/map00.tscn", "map02": "res://gravelight/maps/map02_totenhafen/map02.tscn",
		"map04a": "res://gravelight/maps/map04_fernflug/map04a.tscn", "map04b": "res://gravelight/maps/map04_fernflug/map04b.tscn",
		"map04c": "res://gravelight/maps/map04_fernflug/map04c.tscn", "map04d": "res://gravelight/maps/map04_fernflug/map04d.tscn"}
	for key: String in scenes.keys():
		var want: String = BankBranch.ledger_spot(key)
		assert_ne(want, "", "%s: the branch names a spot" % key)
		var rules: Dictionary = PerkLayout.rules_for(key)
		assert_eq(str((rules["fixed"] as Dictionary)[perk]), want, "%s: pinned in the deal's rules" % key)
		var spots: Array = PerkLayout.scene_spot_rows(str(scenes[key]))
		var own: Dictionary = BankBranch.ledger_row(key)
		if not own.is_empty():
			spots.append(own)
		var sid: String = PerkShuffle.fixed_spot(want, spots)
		assert_ne(sid, "", "%s: the map has the spot %s" % [key, want])
		var perks: Array = PerkLayout.map_perk_rows(key)
		for seed_v: int in [0, 1, 7, 1944, 40503]:
			var deal: Dictionary = PerkShuffle.assign(seed_v, spots, perks, rules)
			assert_eq(deal.size(), perks.size(), "%s seed %d: every machine is dealt" % [key, seed_v])
			assert_eq(str(deal.get(perk, "")), sid, "%s seed %d: Ledger Lager by the bank" % [key, seed_v])
	assert_eq(BankBranch.ledger_spot("map01"), "", "Kaltenbrunn's cabinet is the branch's own (bank.json cabinet)")
	assert_false((PerkLayout.rules()["fixed"] as Dictionary).has(perk), "the file's own rules are not changed")
	assert_eq(str(PerkLayout.rules()["one_front"][perk]["inn"]), "bank", "the joined map: the Inn's stands in the Darlehenskasse")


## T-586 (the owner: the teller "can have a pack-a-punch revolver in which he will shoot zombies behind you while
## you're depositing money ... Add some voice quotes as well to him").
func test_the_tellers_revolver_and_his_lines() -> void:
	var g: Dictionary = BankAccount.cfg()["guard"]
	var weapons: Dictionary = GLData.table("weapons")
	var id: String = str(g["weapon"])
	assert_true((weapons["weapons"] as Dictionary).has(id), "his weapon is one of the game's")
	assert_true(bool(g["upgraded"]), "in its Crucible form")
	var up: Dictionary = (weapons["upgraded"] as Dictionary)[str(weapons["weapons"][id]["upgraded"])]
	assert_almost_eq(BankBranch.shot_damage(g, false), float(up["damage"]), 0.01, "a shot does the upgraded weapon's own damage")
	assert_almost_eq(BankBranch.shot_damage(g, true), float(up["damage"]) * float(g["head_mult"]), 0.01, "a head more")
	assert_gt(BankBranch.shot_damage(g, false), float(weapons["weapons"][id]["damage"]), "more than the plain one")
	assert_gt(float(g["threat_m"]), float(g["cover_m"]), "he sees them before they reach the customer")
	assert_gt(float(g["range_m"]), float(g["threat_m"]))
	assert_between(float(g["hit_chance"]), 0.5, 1.0)
	assert_false(bool(g["bosses"]), "a boss is the squad's to deal with")
	assert_eq(BankBranch.steady_of("BANK_GREET_M1"), "BANKER_GREET_M1")
	assert_eq(BankBranch.steady_of("PEOPLE_TALK"), "PEOPLE_TALK", "only the bank's own categories")
	var lines: Dictionary = GLData.load_json("res://data/gravelight/vo/lines.json")
	var cds: Dictionary = BankAccount.cfg()["line_cooldown_s"]
	for spk: String in ["TEL", "JES", "RUH", "PRU"]:
		for c: String in ["BANK_COVER", "BANK_KILL", "BANK_WATCH"]:
			assert_true(lines.has("%s_%s_01" % [spk, BankBranch.steady_of(c)]), "%s has a line for %s" % [spk, c])
			assert_true(cds.has(c), "%s has a cooldown" % c)
	for c2: String in ["BANK_GREET", "BANK_GREET_M1", "BANK_DEPOSIT", "BANK_WITHDRAW", "BANK_BROKE", "BANK_CLOSED"]:
		assert_true(lines.has("TEL_%s_01" % BankBranch.steady_of(c2)), "Lassmann has his own %s lines" % c2)


## T-586: the teller's body: the revolver lies on the counter, comes up when he is shown something and goes back.
func test_the_teller_takes_the_revolver_up_and_lays_it_down() -> void:
	var g: Dictionary = BankAccount.cfg()["guard"]
	var holder: Node3D = add_child_autofree(Node3D.new())
	var bt: BankTeller = BankTeller.new()
	holder.add_child(bt)
	bt.build("teller", PI, g)
	bt.lay_gun(holder, Vector3(-0.24, 1.08, 0.42), 0.0)
	assert_not_null(bt.person, "a modelled body")
	assert_not_null(bt.gun, "the revolver for his hand")
	assert_not_null(bt.gun_rest, "and the one on the counter")
	assert_almost_eq(bt.rotation.y, PI, 0.001, "facing the way he was built to")
	for i: int in 8:
		bt._process(0.05)   # (a frame of his: the pose weights, then the body)
	assert_false(bt.drawn)
	assert_true(bt.gun_rest.visible and not bt.gun.visible, "at rest it lies on the counter")
	bt.aim_at(holder.global_position + Vector3(2.0, 1.2, 5.0))
	assert_true(bt.drawn)
	for i2: int in 30:
		bt._process(0.05)   # (a frame of his: the pose weights, then the body)
	assert_true(bt.gun.visible and not bt.gun_rest.visible, "shown something, it is in his hand")
	assert_ne(bt.rotation.y, PI, "and he has turned to it")
	assert_lte(absf(wrapf(bt.rotation.y - PI, -PI, PI)), deg_to_rad(float(g["turn_deg"])) + 0.001, "as far as the window lets him")
	assert_gt(bt.muzzle().distance_to(bt.global_position), 0.5, "the muzzle is out in front of him")
	bt.stand_down()
	for i3: int in 40:
		bt._process(0.05)   # (a frame of his: the pose weights, then the body)
	assert_true(bt.gun_rest.visible and not bt.gun.visible, "and back on the counter")
	assert_almost_eq(bt.rotation.y, PI, 0.02, "facing the window again")


func test_the_bank_poi_is_in_the_scan() -> void:
	var ps: PackedScene = load("res://gravelight/maps/map02_totenhafen/map02.tscn") as PackedScene
	var root: Node = ps.instantiate()
	var scan: Dictionary = MapScan.scan_gl(root)
	root.free()
	var found: Array = (scan["pois"] as Array).filter(func(p: Dictionary) -> bool: return str(p["type"]) == "bank")
	assert_eq(found.size(), 1, "one bank POI on Totenhafen")
	assert_eq(str(found[0]["node_path"]), "BankBranch/Counter")
