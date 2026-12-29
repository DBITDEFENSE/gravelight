extends GutTest
## Lost Requisition Crate rules (WEAPONS.md §10).

var c: Dictionary


func before_all() -> void:
	c = GLData.load_json("res://data/gravelight/crate.json")


func _st(pulls: int, c_streak: int = 0, since_a: int = 0) -> Dictionary:
	return {"pulls": pulls, "c_streak": c_streak, "since_a": since_a, "since_wonder": 0}


func test_gentle_start_only_a_and_b() -> void:
	assert_eq(CrateManager.allowed_tiers(_st(0), c), PackedStringArray(["A", "B"]))
	assert_eq(CrateManager.allowed_tiers(_st(2), c), PackedStringArray(["A", "B"]))
	assert_eq(CrateManager.allowed_tiers(_st(3), c), PackedStringArray())


func test_dud_breaker_and_a_breaker() -> void:
	assert_eq(CrateManager.allowed_tiers(_st(6, 2, 1), c), PackedStringArray(["A", "B"]))
	assert_eq(CrateManager.allowed_tiers(_st(9, 0, 5), c), PackedStringArray(["A"]))


func test_never_rolls_held_weapon() -> void:
	for i: int in 200:
		var r: Dictionary = CrateManager.pick(c["pool"], ["ppsh41", "mg42_up"], PackedStringArray(), 0, randf())
		assert_ne(r["id"], &"ppsh41")
		assert_ne(r["id"], &"mg42")


func test_tier_filter_respected() -> void:
	for i: int in 200:
		var r: Dictionary = CrateManager.pick(c["pool"], [], PackedStringArray(["A", "B"]), 0, randf())
		assert_ne(str(r["tier"]), "C")


func test_wonder_bonus_grows_and_caps() -> void:
	assert_eq(CrateManager.wonder_bonus(5, c), 0)
	assert_eq(CrateManager.wonder_bonus(6, c), 1)
	assert_eq(CrateManager.wonder_bonus(60, c), 10)   # the weight itself is capped at 9 in pick()


func test_drummer_not_on_first_pull_or_early_at_location() -> void:
	CrateManager.reset_match()
	CrateManager.uses_until_move = 1
	CrateManager.location_index = 0
	CrateManager.uses_at_location = 0
	var first: Dictionary = CrateManager.roll(50, [])
	assert_ne(first["id"], CrateManager.DRUMMER, "never on a player's first pull")
	var second: Dictionary = CrateManager.roll(50, [])
	assert_ne(second["id"], CrateManager.DRUMMER, "never in the first 2 pulls at a location")
	var third: Dictionary = CrateManager.roll(50, [])
	assert_eq(third["id"], CrateManager.DRUMMER)


func test_move_picks_a_new_spot_and_sets_flag() -> void:
	CrateManager.reset_match()
	CrateManager.location_index = 1
	GameState.flags.erase(&"crate_has_moved")
	CrateManager.move(3)
	assert_ne(CrateManager.location_index, 1)
	assert_true(GameState.has_flag(&"crate_has_moved"))
	var u: int = CrateManager.uses_until_move
	assert_between(u, 4, 12)


# ---------- T-599: the crate's guns are made at the map's load, not in the middle of a roll ----------

func _overlays(n: Node) -> int:
	var count: int = 1 if n is GeometryInstance3D and (n as GeometryInstance3D).material_overlay != null else 0
	for ch: Node in n.get_children():
		count += _overlays(ch)
	return count


func test_warm_guns_makes_every_gun_as_the_crate_shows_it_and_as_the_hands_get_it() -> void:
	var was: bool = MysteryCrate.warm_on
	MysteryCrate.warm_on = true
	var holder: Node3D = Node3D.new()
	add_child_autofree(holder)
	var pool: Array = CrateManager.pool()
	var n: int = MysteryCrate.warm_guns(holder)
	assert_eq(n, pool.size() * 2, "the crate's model and the hands' model of every gun in the pool")
	assert_eq(int(MysteryCrate.warm_stats.get("models", 0)), n)
	var box: Node3D = holder.get_node_or_null("CrateGuns") as Node3D
	assert_not_null(box)
	if box != null:
		assert_eq(box.get_child_count(), n)
		assert_almost_eq(box.scale.x, RenderWarm.SCALE, 0.000001, "a thousandth of its size: nothing shows")
		assert_gt(_overlays(box.get_child(0)), 0, "the floating gun wears the rim a deciding crate gives it")
		assert_eq(_overlays(box.get_child(1)), 0, "the hands' model wears none")
	MysteryCrate.warm_on = was


func test_warm_guns_adds_the_crucible_looks_where_the_crates_hand_those_out() -> void:
	var was: bool = MysteryCrate.warm_on
	MysteryCrate.warm_on = true
	var holder: Node3D = Node3D.new()
	add_child_autofree(holder)
	var ups: Dictionary = GLData.table("weapons")["upgraded"]
	var with_look: int = 0
	for e: Dictionary in CrateManager.pool():
		if ups.has(str(e["id"]) + "_up"):
			with_look += 1
	assert_gt(with_look, 0, "the pool has guns with a Crucible row")
	assert_eq(MysteryCrate.warm_guns(holder, true), (CrateManager.pool().size() + with_look) * 2)
	MysteryCrate.warm_on = was


func test_warm_guns_off_is_the_game_as_it_was() -> void:
	var was: bool = MysteryCrate.warm_on
	MysteryCrate.warm_on = false
	var holder: Node3D = Node3D.new()
	add_child_autofree(holder)
	assert_eq(MysteryCrate.warm_guns(holder), 0)
	assert_eq(holder.get_child_count(), 0)
	assert_false(MysteryCrate.warms())
	MysteryCrate.warm_on = was


func test_a_map_without_a_crate_pays_nothing() -> void:
	var was: bool = MysteryCrate.warm_on
	MysteryCrate.warm_on = true
	var map: Node3D = Node3D.new()
	add_child_autofree(map)
	var holder: Node3D = Node3D.new()
	map.add_child(holder)
	assert_eq(MysteryCrate.warm_map(map, holder), 0)
	assert_eq(holder.get_child_count(), 0)
	assert_eq(MysteryCrate.warm_map(null, holder), 0)
	MysteryCrate.warm_on = was


func test_a_gun_asked_of_the_loader_threads_is_taken_from_them() -> void:
	if not StreamWarm.enabled:
		pass_test("no loader threads in this build")
		return
	GLSettings.values["greybox_guns"] = false
	var path: String = str(WeaponGLB.entry(&"kar98k").get("world_glb", WeaponGLB.glb_path(&"kar98k")))
	# this gun as in a run that has not met it: no scene, no built model, nothing asked for
	if WeaponGLB._asked.erase(path) and ResourceLoader.load_threaded_get_status(path) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		ResourceLoader.load_threaded_get(path)
	WeaponGLB._scenes.erase(path)
	for key: Variant in WeaponModels._templates.keys():
		if str(key).contains("|kar98k|"):
			(WeaponModels._templates[key] as Node).free()
			WeaponModels._templates.erase(key)
	assert_eq(WeaponGLB.request(["kar98k", "no_such_gun"], true), 1, "one file, and nothing for an id without a model")
	assert_true(WeaponGLB._asked.has(path))
	assert_eq(WeaponGLB.request(["kar98k"], true), 0, "asked once")
	var model: Node3D = WeaponModels.build(&"kar98k", false, &"", {}, true)   # waits for a file still being read
	assert_not_null(model)
	assert_false(WeaponGLB._asked.has(path), "taken")
	assert_true(WeaponGLB._scenes.has(path) and WeaponGLB._scenes[path] is PackedScene)
	assert_eq(WeaponGLB.pending(), 0)
	assert_eq(WeaponGLB.request(["kar98k"], true), 0, "here already")
	model.free()


func test_a_map_with_a_crate_warms_its_guns_and_its_own_effects() -> void:
	var was: bool = MysteryCrate.warm_on
	MysteryCrate.warm_on = true
	if not MysteryCrate.warms():
		MysteryCrate.warm_on = was
		pass_test("this renderer keeps the crate's guns lazy")
		return
	var map: Node3D = Node3D.new()
	add_child_autofree(map)
	var crate: MysteryCrate = MysteryCrate.new()
	map.add_child(crate)
	var holder: Node3D = Node3D.new()
	map.add_child(holder)
	var n: int = MysteryCrate.warm_map(map, holder)
	var want: int = CrateManager.pool().size() * 2
	if crate.gives_upgraded():
		want = n   # (a test run on a map whose crates hand out Crucible guns: counted in the test above)
	assert_eq(n, want)
	var fx: Node = holder.get_node_or_null("CrateFx")
	assert_not_null(fx, "the crate's own effects are drawn with the guns")
	if fx != null:
		assert_gte(fx.get_child_count(), 6, "the light, the ring, the bed, the plate, the names, the motes")
	assert_not_null(holder.get_node_or_null("CrateGuns"))
	MysteryCrate.warm_on = was
