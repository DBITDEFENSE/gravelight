extends GutTest
## T-601 to T-604: the boss of every round, the settings file that had them off, the dead dogs, Bruno, the town's data.

const ALL: PackedStringArray = ["hammer", "reach", "alix", "hammer_reach", "cousins", "hoellenhund", "der_koloss", "foreman", "totenross", "totenross_fuhrmann", "testpilot", "paul"]


func test_every_round_past_the_fifth_has_a_boss_and_never_the_same_twice_running() -> void:
	var c: Dictionary = BossParade.table()
	for sd: int in [1, 77, 90210]:
		var last: String = ""
		for r: int in range(1, 80):
			var p: Array = BossParade.pick(r, sd, c, ALL)
			if r < 6:
				assert_eq(p[0], "", "round %d is quiet" % r)
				continue
			assert_true(ALL.has(str(p[0])), "round %d has a boss" % r)
			assert_ne(p[0], last, "round %d is not round %d's boss again" % [r, r - 1])
			last = str(p[0])


func test_all_the_cousins_come_by_round_ten() -> void:
	var got: PackedStringArray = []
	for r: int in range(6, 12):
		got.append(str(BossParade.pick(r, 5, BossParade.table(), ALL)[0]))
	for k: String in ["hammer", "reach", "cousins", "alix"]:
		assert_has(got, k)


func test_the_first_visit_is_plain_and_later_ones_have_a_twist() -> void:
	var c: Dictionary = BossParade.table()
	assert_eq(BossParade.pick(6, 3, c, ALL)[1], {})
	assert_ne(BossParade.pick(30, 3, c, ALL)[1], {})


func test_boss_health_grows_with_the_round_and_the_squad() -> void:
	var c: Dictionary = BossParade.table()
	assert_gt(BossParade.hp_for(12, 1, 1.0, c), BossParade.hp_for(6, 1, 1.0, c))
	assert_gt(BossParade.hp_for(6, 4, 1.0, c), BossParade.hp_for(6, 1, 1.0, c))


func test_a_settings_file_from_before_gets_its_bosses_back_once() -> void:
	var was_path: String = GLSettings.path
	var was: Dictionary = GLSettings.values.duplicate(true)
	GLSettings.path = "user://_qa_homage_rev.cfg"
	var f: ConfigFile = ConfigFile.new()
	f.set_value("settings", "homage_bosses", false)
	f.save(GLSettings.path)
	GLSettings.load_settings()
	assert_true(GLSettings.values["homage_bosses"], "an old file's Off is lifted")
	GLSettings.values["homage_bosses"] = false
	GLSettings.save_settings()
	GLSettings.load_settings()
	assert_false(GLSettings.values["homage_bosses"], "his own Off afterwards stands")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GLSettings.path))
	GLSettings.path = was_path
	GLSettings.values = was


func test_a_test_run_never_writes_the_players_file() -> void:
	assert_true(GLSettings._tool_run())


func test_the_hounds_howls_and_its_cone() -> void:
	assert_eq(HoundBoss.howls_due(1.0), 0)
	assert_eq(HoundBoss.howls_due(0.6), 1)
	assert_eq(HoundBoss.howls_due(0.2), 2)
	assert_true(HoundBoss.in_cone(Vector3.ZERO, Vector3.FORWARD, Vector3(1, 0, -5), 9.0, 34.0))
	assert_false(HoundBoss.in_cone(Vector3.ZERO, Vector3.FORWARD, Vector3(5, 0, -1), 9.0, 34.0))


func test_brunos_levels_only_get_better() -> void:
	var ls: Array = FarmDog.table()["levels"]
	assert_eq(ls.size(), 5)
	for i: int in range(1, ls.size()):
		for k: String in ["price", "speed", "bite", "boss"]:
			assert_gt(float(ls[i][k]), float(ls[i - 1][k]), "%s at level %d" % [k, i])


func test_the_shelves_sell_things_that_exist() -> void:
	var known: Dictionary = GLData.table("powerups")["names"]
	for row: Dictionary in InnTown.table()["shelves"]:
		assert_true(known.has(str(row["powerup"])), str(row["powerup"]))
	for g: Dictionary in InnTown.table()["guns"]:
		var w: Dictionary = GLData.table("weapons")
		assert_true((w["weapons"] as Dictionary).has(g["weapon"]) or (w["lethal"] as Dictionary).has(g["weapon"]))


## T-625: the Moon deals its own; the egg's king is not dealt; every one has its rows.
func test_the_moon_has_bosses_of_its_own() -> void:
	var c: Dictionary = BossParade.table()
	var o: Dictionary = c["by_map"]["map04d_mondlicht"]
	var mine: PackedStringArray = ["first_man", "weaver", "first_weaver"]
	var d: Dictionary = BossParade.dealt_for(c, o, 26)
	assert_eq(BossParade.pick(26, 9, d, mine)[0], "", "the round one arrives in is quiet")
	assert_eq([BossParade.pick(27, 9, d, mine)[0], BossParade.pick(28, 9, d, mine)[0], BossParade.pick(29, 9, d, mine)[0]], ["first_man", "weaver", "first_weaver"])
	assert_ne(BossParade.pick(33, 9, d, mine)[1], {}, "later ones have a twist")
	assert_eq(BossParade.pick(5, 9, BossParade.dealt_for(c, o, 1), mine)[0], "", "a match that begins there keeps the first five quiet")
	assert_eq(BossParade.pick(6, 9, BossParade.dealt_for(c, o, 1), mine)[0], "first_man")
	assert_false(bool(c["entries"]["tide_king"].get("deck", true)))
	for k: String in ["first_man", "weaver", "tide_king"]:
		assert_eq(CloseQuarters.flag_rows()[k]["shove"], CloseQuarters.IMMUNE, k)
		assert_true((GLData.load_json("res://data/gravelight/moments.json")["bosses"] as Dictionary).has(k), k)
		assert_true((Takedowns.sec("boss")["bosses"] as Dictionary).has(k), k)
		assert_true(bool(GLData.load_json("res://data/gravelight/ai/ai_counters.json")[k]["boss"]), k)
		var b: Dictionary = MoonBoss.block(k)
		assert_eq(str(b["boss_id"]), k)
		for m: Variant in b.values():
			if m is Dictionary and (m as Dictionary).has("cooldown"):
				assert_gte(float(m["telegraph"]), 0.5, "%s: nothing comes without a warning" % k)
				assert_lte(float(m.get("damage", 0.0)), 80.0, "%s: no blow kills a whole man" % k)


func test_the_new_bodies_have_their_rows() -> void:
	assert_eq(CloseQuarters.flag_rows()["hoellenhund"]["shove"], CloseQuarters.IMMUNE)
	assert_true((GLData.load_json("res://data/gravelight/moments.json")["bosses"] as Dictionary).has("hoellenhund"))
	assert_false(bool(Takedowns.sec("boss")["bosses"]["hoellenhund"]["ok"]))
	var ai: Dictionary = GLData.load_json("res://data/gravelight/ai/ai_counters.json")
	assert_true(bool(ai["hoellenhund"]["boss"]))
	assert_true(ai.has("totenhund"))
