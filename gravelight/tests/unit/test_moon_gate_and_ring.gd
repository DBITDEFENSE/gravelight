extends GutTest
## T-621 to T-626: the rules of the Moon Gate, the Ring of Nine and the Moon's guns that need no map. (Played:
## smoke_moon_gate, smoke_moon_ring, smoke_moon_bosses.)

const Q: String = "res://data/gravelight/quests/map04d_ring.json"


# ---------------------------------------------------------------- the gate

func test_the_gate_has_two_ends_that_lead_to_each_other() -> void:
	var t: Dictionary = MoonGate.table()["sides"]
	assert_eq(t.size(), 2)
	for id: String in t:
		var other: String = str(t[id]["target"])
		assert_eq(str(t[other]["target"]), id)
		assert_true(ResourceLoader.exists(str(t[id]["scene"])), str(t[id]["scene"]))
	assert_lt(float(t["map00_crossroads"]["at"][1]), -5.0, "One Front's is underground")


func test_a_jump_skips_no_round() -> void:
	assert_eq(MoonGate.left_round(12, false), 11, "the round under way begins again over there")
	assert_eq(MoonGate.left_round(12, true), 12, "between rounds the next one comes")
	assert_eq(MoonGate.left_round(0, false), 0)


func test_the_gate_costs_nothing_once_the_king_is_down() -> void:
	var was: Dictionary = GameState.flags.duplicate()
	var g: MoonGate = autofree(MoonGate.new()) as MoonGate
	g.cfg = MoonGate.table()
	GameState.flags.erase(&"tide_settled")
	assert_eq(g.cost(), int(MoonGate.table()["price"]))
	GameState.flags[&"tide_settled"] = true
	assert_eq(g.cost(), 0)
	GameState.flags = was
	var carried: Array = GLData.load_json("res://data/gravelight/campaign.json")["carry_flags"]
	assert_has(carried, "moon_gate_awake")
	assert_has(carried, "tide_settled")


func test_only_what_lasts_is_remembered() -> void:
	var kept: Dictionary = WorldMemory.lasting({&"power_lab": true, &"boss_fight": true, &"deaths_door": true, &"tide_settled": true, &"a_node": self})
	assert_true(kept.has(&"power_lab") or kept.has("power_lab"))
	assert_true(kept.has(&"tide_settled") or kept.has("tide_settled"))
	for k: String in ["boss_fight", "deaths_door", "a_node"]:
		assert_false(kept.has(k) or kept.has(StringName(k)), k)


# ---------------------------------------------------------------- the Ring

func test_the_quest_is_sound() -> void:
	var d: Dictionary = GLData.load_json(Q)
	assert_eq(QuestManager.validate(d), PackedStringArray())
	assert_eq((d["steps"] as Array).size(), 8)
	var texts: Dictionary = {}
	for m: Variant in GLData.load_json("res://data/gravelight/objectives.json").values():
		if m is Dictionary and (m as Dictionary).has("map04d_ring"):
			texts = m["map04d_ring"]["steps"]
	for s: Dictionary in d["steps"]:
		assert_eq(BotEECatalog.validate(BotEECatalog.task_def(s)), PackedStringArray(), str(s["id"]))
		for k: String in ["done", "hint", "guide"]:
			assert_ne(str((texts.get(str(s["id"]), {}) as Dictionary).get(k, "")), "", "%s has its %s" % [s["id"], k])


func test_five_faces_are_dealt_and_never_one_twice() -> void:
	var spec: Dictionary = GLData.load_json(Q)["random"]
	var seen: Dictionary = {}
	for sd: int in 40:
		var o: Array = QuestManager.roll_random(spec, sd, "map04d_ring")["order"]
		assert_eq(o.size(), 5)
		var once: Dictionary = {}
		for v: Variant in o:
			once[v] = true
			assert_between(int(str(v)), 0, 8)
		assert_eq(once.size(), 5, "no face twice")
		seen[str(o)] = true
	assert_gt(seen.size(), 30, "another order in another match")


func test_nine_faces_look_like_nine() -> void:
	assert_eq(MoonRing.FACES.size(), 9)
	var tris: Dictionary = {}
	for i: int in 9:
		var m: ArrayMesh = MoonRing.face_mesh(i, 0.4)
		var b: AABB = m.get_aabb()
		assert_lt(b.size.x, 1.3)
		var c: Vector3 = Vector3.ZERO
		var area: float = 0.0
		var v: PackedVector3Array = m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		for t: int in v.size() / 3:
			var a: float = (v[t * 3 + 1] - v[t * 3]).cross(v[t * 3 + 2] - v[t * 3]).length() * 0.5
			area += a
			c += (v[t * 3] + v[t * 3 + 1] + v[t * 3 + 2]) / 3.0 * a
		tris["%.3f %.2f" % [area, c.x / area]] = true
	assert_eq(tris.size(), 9, "each has its own light and its own side")


func test_the_parts_lie_on_ground_one_can_stand_on() -> void:
	for id: String in MoonRing.PLACES:
		assert_eq((MoonRing.PLACES[id] as Array).size(), 2, id)
		for p: Array in MoonRing.PLACES[id]:
			assert_eq(MoonGround.outside(p[0], p[1]), 0.0)
			assert_gt(MoonGround.normal(p[0], p[1]).y, 0.85, "%s at %s" % [id, str(p)])


# ---------------------------------------------------------------- the bosses' own rules

func test_the_kings_stones_guard_him() -> void:
	assert_almost_eq(TideKing.guard(6, false), 0.3, 0.001)
	assert_almost_eq(TideKing.guard(0, false), 1.0, 0.001)
	assert_almost_eq(TideKing.guard(6, true), 2.0, 0.001, "the tide bares his heart")


func test_the_weavers_broods_and_the_fins_arc() -> void:
	assert_eq([Weaver.broods_due(1.0), Weaver.broods_due(0.6), Weaver.broods_due(0.2)], [0, 1, 2])
	assert_true(MoonBoss.in_arc(Vector3.ZERO, Vector3.FORWARD, Vector3(2, 0, -3), 4.5, 78.0))
	assert_false(MoonBoss.in_arc(Vector3.ZERO, Vector3.FORWARD, Vector3(0, 0, 3), 4.5, 78.0), "behind him is safe")


# ---------------------------------------------------------------- the guns

func test_the_sickle_comes_back_to_the_hand() -> void:
	assert_almost_eq(MoonSickle.bow(0.0, 20.0, 3.4).length(), 0.0, 0.05)
	assert_almost_eq(MoonSickle.bow(1.0, 20.0, 3.4).length(), 0.0, 0.05)
	assert_almost_eq(MoonSickle.bow(0.5, 20.0, 3.4).x, 20.0, 0.6, "all the way out half way through")
	var c: Dictionary = GLData.table("weapons")["weapons"]["moon_sickle"]["sickle"]
	assert_gt(MoonSickle.damage_at(5000.0, c), 5000.0, "a cut is a kill in any round")
	assert_gte(MoonSickle.damage_at(10.0, c), float(c["flat"]))


func test_the_suncatcher_drinks_light() -> void:
	var a: Array = Suncatcher.drink(1.0, 7.0, 0.0, 50, 60, 100, 180)
	assert_eq([a[0], a[1]], [7, 0], "the magazine first")
	a = Suncatcher.drink(1.0, 7.0, 0.0, 58, 60, 100, 180)
	assert_eq([a[0], a[1]], [2, 5], "then the reserve")
	a = Suncatcher.drink(1.0, 7.0, 0.0, 60, 60, 180, 180)
	assert_eq([a[0], a[1], a[2]], [0, 0, 0.0], "full is full")


func test_each_gun_has_its_crucible_look_and_stays_on_the_moon() -> void:
	var w: Dictionary = GLData.table("weapons")
	for e: Array in [["frost_fan", "Absolute Zero"], ["moon_sickle", "Full Moon"], ["suncatcher", "High Noon"]]:
		var up: String = str(w["weapons"][e[0]]["upgraded"])
		assert_eq(str(w["upgraded"][up]["name"]), e[1])
		assert_eq(str(w["upgraded"][up]["base"]), e[0])
	var found: int = 0
	for v: Variant in GLData.load_json("res://data/gravelight/crate.json").values():
		if v is Array:
			for r: Variant in v:
				if r is Dictionary and str((r as Dictionary).get("id", "")) in ["frost_fan", "moon_sickle", "suncatcher"]:
					found += 1
					assert_eq((r as Dictionary).get("maps", []), ["map04d_mondlicht"], str(r["id"]))
	assert_gt(found, 0, "the crate on the Moon has them")
