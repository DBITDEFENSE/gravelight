extends GutTest
## T-600: the weather. The chain is the same for the same seed and round, begins as the map was built, keeps a
## blizzard for later rounds and only after a gale; the fog factor is capped and the other fog scripts get their
## own value back; every kind and every step of the chain in the file exists.


func _c() -> Dictionary:
	return GLData.load_json(Weather.CONFIG)


func _m() -> Dictionary:
	return Weather.rules_for(_c(), "map00_crossroads")


func test_the_file_names_only_kinds_it_has() -> void:
	var c: Dictionary = _c()
	for k: Variant in c["kinds"]:
		for ch: String in Weather.CHANNELS:
			assert_true((c["kinds"][k] as Dictionary).has(ch), "%s has %s" % [k, ch])
	for id: Variant in c["maps"]:
		var m: Dictionary = Weather.rules_for(c, str(id))
		assert_true((c["kinds"] as Dictionary).has(m["first"]), str(id))
		for k: Variant in c["kinds"]:
			assert_true((m["next"] as Dictionary).has(k), "%s: something follows %s" % [id, k])
			for n: Variant in m["next"][k]:
				assert_true((c["kinds"] as Dictionary).has(n), "%s after %s" % [n, k])
	assert_true(Weather.rules_for(c, "map04d_mondlicht").is_empty(), "no weather on the Moon")


func test_every_peer_deals_the_same_weather() -> void:
	for s: int in [0, 7, 1571024943, 4294967295]:
		for r: int in [1, 2, 9, 40]:
			assert_eq(Weather.kind_for(s, r, _m(), ["blizzard"]), Weather.kind_for(s, r, _m(), ["blizzard"]))


func test_round_one_is_the_map_as_it_was_built() -> void:
	for s: int in 20:
		assert_eq(Weather.kind_for(s * 7919, 1, _m(), ["blizzard"]), "snow")
	var k: Dictionary = _c()["kinds"]["snow"]
	assert_eq([k["snow"], k["fog"], k["dark"], k["storm"]], [1.0, 1.0, 0.0, 0.0])


func test_a_blizzard_waits_and_comes_out_of_a_gale() -> void:
	var seen: Dictionary = {}
	for s: int in 200:
		var before: String = ""
		for r: int in range(1, 25):
			var k: String = Weather.kind_for(s * 104729, r, _m(), ["blizzard"])
			seen[k] = int(seen.get(k, 0)) + 1
			assert_ne(k, before, "the weather changes every round")
			if k == "blizzard":
				assert_gte(r, 4)
				assert_eq(before, "gale")
			before = k
	assert_eq(seen.size(), 6, "all six kinds come up: %s" % seen)
	assert_between(int(seen["blizzard"]), 200, 1200, "a blizzard now and then: %s of 4800 rounds" % seen["blizzard"])


func test_the_fog_is_held_under_its_cap() -> void:
	var cap: Vector2 = Vector2(0.034, 0.042)
	assert_almost_eq(Weather.fog_at(Vector2(0.016, 0.022), 2.1, cap).x, 0.0336, 0.0001)
	assert_eq(Weather.fog_at(Vector2(0.02, 0.03), 3.0, cap), cap)
	assert_eq(Weather.fog_at(Vector2(0.06, 0.05), 2.0, cap), Vector2(0.06, 0.05), "a map's own thicker fog stays")


func test_other_scripts_get_their_own_fog_back() -> void:
	var map: Node3D = preload("res://gravelight/tests/unit/day_cycle_map_stub.gd").new()
	map.set("map_id", &"map00_crossroads")
	var we: WorldEnvironment = WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = Environment.new()
	we.environment.fog_density = 0.01
	we.environment.volumetric_fog_density = 0.01
	map.add_child(we)
	add_child_autofree(map)
	var w: Weather = Weather.attach(map)
	assert_not_null(w)
	var f: float = float(w.cfg["kinds"]["mist"]["fog"])
	assert_true(w.hold("mist"))
	assert_false(w.hold("frogs"))
	w._process(0.016)
	assert_almost_eq(we.environment.fog_density, 0.01 * f, 0.0002)
	assert_almost_eq(Weather.clean_fog(we.environment).x, 0.01, 0.00001)
	# a special round thickens its own value, and the weather goes over it
	var combat := preload("res://gravelight/world/look/combat_fog.gd").new()
	combat.transition(self, we.environment, Vector2.ONE * 1.25, 0.0)
	assert_almost_eq(we.environment.fog_density, 0.0125, 0.0001)
	w._process(0.016)
	assert_almost_eq(we.environment.fog_density, 0.0125 * f, 0.0003)
	combat.transition(self, we.environment, Vector2.ONE, 0.0)
	w._process(0.016)
	assert_almost_eq(we.environment.fog_density, 0.01 * f, 0.0002, "nothing left behind")
	map.remove_child(w)
	assert_almost_eq(we.environment.fog_density, 0.01, 0.00001, "taken away, the map has its fog back")
	w.free()


func test_the_change_is_eased() -> void:
	var map: Node3D = preload("res://gravelight/tests/unit/day_cycle_map_stub.gd").new()
	map.set("map_id", &"map00_crossroads")
	add_child_autofree(map)
	var w: Weather = Weather.attach(map)
	w.hold("clear")
	w._process(0.016)
	assert_almost_eq(float(w.now["storm"]), 0.0, 0.001)
	w.hold("blizzard")
	w._process(20.0)
	assert_between(float(w.now["storm"]), 0.3, 0.7, "halfway after half the time")
	w._process(25.0)
	assert_almost_eq(float(w.now["storm"]), 1.0, 0.001)


func test_snowfall_takes_its_share_and_motes_do_not() -> void:
	for motes: bool in [false, true]:
		var s: Snowfall = Snowfall.new()
		s.motes = motes
		s.areas = [AABB(Vector3.ZERO, Vector3(10, 5, 10))]
		add_child_autofree(s)
		s.set_fall(0.25)
		assert_almost_eq((s.get_child(0) as GPUParticles3D).amount_ratio, 1.0 if motes else 0.25, 0.001)
